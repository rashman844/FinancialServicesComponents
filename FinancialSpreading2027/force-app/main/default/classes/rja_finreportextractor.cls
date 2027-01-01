/**
 * Extracts Financial Report values from an uploaded _FinRep file.
 *
 * Flow: ContentDocument trigger (rja_finrepfile_trigger) -> this Queueable -> Prompt Builder template
 * rja_financialreportextractor (input: Input:rja_file = ContentDocument Id) -> JSON array, one object
 * per fiscal year -> create/update rja_finReports__c (matched on Account + Name = fiscal year).
 * Saving a report fires rja_finreports_trigger, which creates/updates the calculation records.
 */
public with sharing class rja_finreportextractor implements Queueable {
    public static final String PROMPT_TEMPLATE = 'rja_financialreportextractor';
    public static final String FILE_MARKER = '_FinRep';

    // Test seam: Prompt Builder cannot be invoked from tests.
    @TestVisible private static String testResponse;

    public class ExtractException extends Exception {}

    private final List<Id> documentIds;

    public rja_finreportextractor(List<Id> documentIds) {
        this.documentIds = documentIds;
    }

    /** Called by the trigger: keeps files whose title newly contains _FinRep. */
    public static void enqueueFor(List<ContentDocument> docs, Map<Id, ContentDocument> oldDocs) {
        List<Id> ids = new List<Id>();
        for (ContentDocument d : docs) {
            // FileExtension is not reliably populated in trigger context, so PDFs are confirmed in execute().
            Boolean marked = d.Title != null && d.Title.contains(FILE_MARKER);
            Boolean wasMarked = oldDocs != null && oldDocs.get(d.Id) != null && oldDocs.get(d.Id).Title != null && oldDocs.get(d.Id).Title.contains(FILE_MARKER);
            if (marked && !wasMarked) {
                ids.add(d.Id);
            }
        }
        if (!ids.isEmpty()) {
            System.enqueueJob(new rja_finreportextractor(ids));
        }
    }

    /**
     * Processes one file per job (each prompt call can take many seconds and a transaction has a
     * 120 second callout limit), then chains a job for the remaining files.
     */
    public void execute(QueueableContext context) {
        Id docId = documentIds[0];
        Id accountId;
        try {
            accountId = accountsFor(new List<Id>{ docId }).get(docId);
            Boolean isPdf = ![SELECT Id FROM ContentDocument WHERE Id = :docId AND FileExtension = 'pdf'].isEmpty();
            if (isPdf) {
                if (accountId == null) {
                    throw new ExtractException('The file is not linked to an Account.');
                }
                List<rja_finReports__c> parsed = parse(testResponse != null ? testResponse : generate(docId), accountId);
                for (rja_finReports__c r : parsed) {
                    r.rja_sourcefileid__c = String.valueOf(docId);
                }
                save(parsed, accountId);
                log(docId, accountId, 'Success', parsed.size() + ' fiscal year(s) saved: ' + years(parsed), parsed.size());
            }
        } catch (Exception e) {
            log(docId, accountId, 'Failed', e.getTypeName() + ': ' + e.getMessage(), 0);
        }
        if (documentIds.size() > 1) {
            List<Id> rest = new List<Id>(documentIds);
            rest.remove(0);
            System.enqueueJob(new rja_finreportextractor(rest));
        }
    }

    private static String years(List<rja_finReports__c> reports) {
        List<String> names = new List<String>();
        for (rja_finReports__c r : reports) {
            names.add(r.Name);
        }
        return String.join(names, ', ');
    }

    /** Writes an Extraction Log row; logging must never break the job. Failures also notify administrators. */
    @TestVisible
    private static void log(Id docId, Id accountId, String status, String message, Integer count) {
        rja_extractionlog__c entry = new rja_extractionlog__c(
            rja_documentid__c = String.valueOf(docId), rja_account__c = accountId, rja_status__c = status,
            rja_message__c = message == null ? null : message.abbreviate(32000), rja_reportcount__c = count
        );
        try {
            insert entry;
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Extraction log failed: ' + e.getMessage());
        }
        if (status == 'Failed') {
            System.debug(LoggingLevel.ERROR, 'Financial report extraction failed for file ' + docId + ': ' + message);
            notifyAdmins(entry.Id, docId, message);
        }
    }

    /**
     * Bell/mobile notification (custom notification type rja_extractionfailed) to active System Administrators
     * and users holding the LabsRJAFSAdmin permission set. Never throws.
     */
    @TestVisible
    private static void notifyAdmins(Id logId, Id docId, String message) {
        try {
            List<CustomNotificationType> types = [SELECT Id FROM CustomNotificationType WHERE DeveloperName = 'rja_extractionfailed' LIMIT 1];
            if (types.isEmpty() || logId == null) {
                return;
            }
            Set<String> recipients = new Set<String>();
            for (User u : [SELECT Id FROM User WHERE IsActive = true AND Profile.Name = 'System Administrator' LIMIT 200]) {
                recipients.add(u.Id);
            }
            for (PermissionSetAssignment a : [SELECT AssigneeId FROM PermissionSetAssignment WHERE PermissionSet.Name = 'rja_labsrjafsadmin' AND Assignee.IsActive = true LIMIT 200]) {
                recipients.add(a.AssigneeId);
            }
            if (recipients.isEmpty()) {
                return;
            }
            List<ContentDocument> docs = [SELECT Title FROM ContentDocument WHERE Id = :docId LIMIT 1];
            String fileName = docs.isEmpty() ? String.valueOf(docId) : docs[0].Title;
            Messaging.CustomNotification n = new Messaging.CustomNotification();
            n.setNotificationTypeId(types[0].Id);
            n.setTitle(Label.rja_notif_title);
            n.setBody(String.format(Label.rja_notif_body, new List<String>{ fileName, (message == null ? '' : message).abbreviate(300) }));
            n.setTargetId(logId);
            n.send(recipients);
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Admin notification failed: ' + e.getMessage());
        }
    }

    private static Map<Id, Id> accountsFor(List<Id> docIds) {
        Map<Id, Id> result = new Map<Id, Id>();
        String prefix = Account.SObjectType.getDescribe().getKeyPrefix();
        for (ContentDocumentLink l : [SELECT ContentDocumentId, LinkedEntityId FROM ContentDocumentLink WHERE ContentDocumentId IN :docIds]) {
            if (String.valueOf(l.LinkedEntityId).startsWith(prefix)) {
                result.put(l.ContentDocumentId, l.LinkedEntityId);
            }
        }
        return result;
    }

    /**
     * The Prompt Builder call lives in rja_finreportpromptcaller so this class compiles in orgs where
     * Einstein generative AI (ConnectApi.EinsteinLLM) is not enabled.
     */
    private static String generate(Id contentDocumentId) {
        Type t = Type.forName('rja_finreportpromptcaller');
        if (t == null) {
            throw new ExtractException('rja_finreportpromptcaller is not deployed. Enable Einstein generative AI, then deploy it and the rja_financialreportextractor prompt template.');
        }
        return ((rja_finreportpromptservice) t.newInstance()).generate(contentDocumentId);
    }

    /** Turns the prompt's JSON array into Financial Report records (one per fiscal year, unsaved). */
    @TestVisible
    private static List<rja_finReports__c> parse(String raw, Id accountId) {
        String text = (raw == null) ? '' : raw.trim();
        Integer start = text.indexOf('[');
        Integer finish = text.lastIndexOf(']');
        if (start < 0 || finish < start) {
            throw new ExtractException('The prompt response did not contain a JSON array.');
        }
        List<Object> items = (List<Object>) JSON.deserializeUntyped(text.substring(start, finish + 1));
        Map<String, rja_finReports__c> byYear = new Map<String, rja_finReports__c>();
        for (Object o : items) {
            Map<String, Object> m = (Map<String, Object>) o;
            String year = fiscalYear(m.get('fiscalYear'));
            if (year == null) {
                continue;
            }
            byYear.put(year, build(year, m, accountId));
        }
        if (byYear.isEmpty()) {
            throw new ExtractException('No fiscal year was found in the file.');
        }
        return byYear.values();
    }

    private static rja_finReports__c build(String year, Map<String, Object> m, Id accountId) {
        Decimal unit = num(m, 'unitMultiplier');
        Decimal toMillions = (unit == null || unit <= 0 ? 1 : unit) / 1000000;
        rja_finReports__c r = new rja_finReports__c(Name = year, rja_account__c = accountId);
        Object pe = m.get('periodEnd');
        if (pe != null) {
            try { r.rja_periodend__c = Date.valueOf(String.valueOf(pe)); } catch (Exception e) { /* leave blank */ }
        }
        Decimal revenue = scale(m, 'revenue', toMillions);
        Decimal ebit = scale(m, 'operatingIncome', toMillions);
        Decimal interestExpense = abs(scale(m, 'interestExpense', toMillions));
        Decimal da = abs(scale(m, 'depreciationAndAmortization', toMillions));
        Decimal ebitda = scale(m, 'ebitda', toMillions);
        // No operating income line: EBIT = profit before tax + interest expense - interest income.
        Decimal pbt = scale(m, 'profitBeforeTax', toMillions);
        if (ebit == null && pbt != null && interestExpense != null) {
            Decimal income = abs(scale(m, 'interestIncome', toMillions));
            ebit = pbt + interestExpense - (income == null ? 0 : income);
        }
        if (ebitda == null && ebit != null && da != null) {
            ebitda = ebit + da;
        }
        if (ebit == null && ebitda != null && da != null) {
            ebit = ebitda - da;
        }
        Decimal assets = scale(m, 'totalAssets', toMillions);
        Decimal equity = scale(m, 'totalEquity', toMillions);
        Decimal inventory = scale(m, 'inventory', toMillions);
        Decimal receivables = scale(m, 'receivables', toMillions);
        r.rja_revenue__c = revenue;
        r.rja_cogs__c = abs(scale(m, 'costOfGoodsSold', toMillions));
        r.rja_ebitda__c = ebitda;
        r.rja_ebit__c = ebit;
        r.rja_net__c = scale(m, 'netIncome', toMillions);
        r.rja_currentassets__c = scale(m, 'currentAssets', toMillions);
        r.rja_currentliabilities__c = scale(m, 'currentLiabilities', toMillions);
        r.rja_inventory__c = inventory;
        r.rja_cash__c = scale(m, 'cash', toMillions);
        r.rja_receivables__c = receivables;
        r.rja_assets__c = assets;
        r.rja_equity__c = equity;
        r.rja_debt__c = scale(m, 'totalDebt', toMillions);
        r.rja_interest__c = interestExpense;
        r.rja_principal__c = abs(scale(m, 'principalPayments', toMillions));
        r.rja_ocf__c = scale(m, 'operatingCashFlow', toMillions);
        r.rja_capex__c = abs(scale(m, 'capitalExpenditures', toMillions));
        // Averages = (opening + closing) / 2 when the comparative balance is printed, else the closing balance.
        r.rja_avgassets__c = average(scale(m, 'priorTotalAssets', toMillions), assets);
        r.rja_avgequity__c = average(scale(m, 'priorTotalEquity', toMillions), equity);
        r.rja_avginventory__c = average(scale(m, 'priorInventory', toMillions), inventory);
        r.rja_avgreceivables__c = average(scale(m, 'priorReceivables', toMillions), receivables);
        return r;
    }

    /** Creates a report per new fiscal year, updates the existing one (Account + Name) otherwise. */
    @TestVisible
    private static void save(List<rja_finReports__c> parsed, Id accountId) {
        Set<String> years = new Set<String>();
        for (rja_finReports__c r : parsed) {
            years.add(r.Name);
        }
        Map<String, Id> existing = new Map<String, Id>();
        for (rja_finReports__c e : [SELECT Id, Name FROM rja_finReports__c WHERE rja_account__c = :accountId AND Name IN :years]) {
            existing.put(e.Name, e.Id);
        }
        List<rja_finReports__c> toInsert = new List<rja_finReports__c>();
        List<rja_finReports__c> toUpdate = new List<rja_finReports__c>();
        for (rja_finReports__c r : parsed) {
            if (existing.containsKey(r.Name)) {
                r.Id = existing.get(r.Name);
                toUpdate.add(r);
            } else {
                toInsert.add(r);
            }
        }
        if (!toInsert.isEmpty()) {
            insert Security.stripInaccessible(AccessType.CREATABLE, toInsert).getRecords();
        }
        if (!toUpdate.isEmpty()) {
            update Security.stripInaccessible(AccessType.UPDATABLE, toUpdate).getRecords();
        }
    }

    private static String fiscalYear(Object v) {
        if (v == null) {
            return null;
        }
        Matcher m = Pattern.compile('(19|20)\\d{2}').matcher(String.valueOf(v));
        return m.find() ? m.group() : null;
    }

    private static Decimal num(Map<String, Object> m, String key) {
        Object v = m.get(key);
        if (v == null) {
            return null;
        }
        if (v instanceof Decimal) {
            return (Decimal) v;
        }
        try {
            return Decimal.valueOf(String.valueOf(v).replace(',', '').trim());
        } catch (Exception e) {
            return null;
        }
    }

    private static Decimal scale(Map<String, Object> m, String key, Decimal toMillions) {
        Decimal v = num(m, key);
        return v == null ? null : (v * toMillions).setScale(2);
    }

    private static Decimal abs(Decimal v) { return v == null ? null : Math.abs(v); }

    private static Decimal average(Decimal opening, Decimal closing) {
        if (closing == null) {
            return null;
        }
        return opening == null ? closing : ((opening + closing) / 2).setScale(2);
    }
}
