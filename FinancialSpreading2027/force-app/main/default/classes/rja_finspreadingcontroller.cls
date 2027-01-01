public with sharing class rja_finspreadingcontroller {
    public class SpreadData {
        @AuraEnabled public List<rja_finSpreadingCalc__c> calcs;
        @AuraEnabled public Map<String, Decimal> benchmarks;
        @AuraEnabled public List<SourceFile> files;
    }

    /** A _FinRep file the report values were extracted from. */
    public class SourceFile {
        @AuraEnabled public Id documentId;
        @AuraEnabled public String title;
        @AuraEnabled public String extension;
        @AuraEnabled public Datetime uploaded;
        @AuraEnabled public List<String> fiscalYears = new List<String>();
    }

    /**
     * Active Financial Spreading Calculation records for the account (newest fiscal year first)
     * plus the industry averages held in rja_industryavg__mdt keyed by DeveloperName.
     */
    @AuraEnabled(cacheable=true)
    public static SpreadData getSpreadData(Id accountId) {
        SpreadData result = new SpreadData();
        result.calcs = new List<rja_finSpreadingCalc__c>();
        result.files = new List<SourceFile>();
        result.benchmarks = new Map<String, Decimal>();
        for (rja_industryavg__mdt rec : rja_industryavg__mdt.getAll().values()) {
            result.benchmarks.put(rec.DeveloperName, rec.rja_benchmark__c);
        }
        if (accountId == null) {
            return result;
        }
        result.calcs = [
            SELECT Id,
                Name,
                rja_account__c,
                rja_finreport__c,
                rja_finreport__r.Name,
                rja_finreport__r.rja_sourcefileid__c,
                rja_revenue__c,
                rja_grossmargin__c,
                rja_ebitdamargin__c,
                rja_operatingmargin__c,
                rja_netmargin__c,
                rja_roa__c,
                rja_roe__c,
                rja_currentratio__c,
                rja_quickratio__c,
                rja_cashratio__c,
                rja_workingcapitalrevenue__c,
                rja_debtequity__c,
                rja_debtassets__c,
                rja_debtebitda__c,
                rja_interestcoverage__c,
                rja_dscr__c,
                rja_assetturnover__c,
                rja_inventoryturnover__c,
                rja_dio__c,
                rja_dso__c,
                rja_ocfmargin__c,
                rja_fcfmargin__c,
                rja_ocfdebt__c,
                rja_finreport__r.rja_periodend__c,
                rja_finreport__r.rja_revenue__c,
                rja_finreport__r.rja_cogs__c,
                rja_finreport__r.rja_ebitda__c,
                rja_finreport__r.rja_ebit__c,
                rja_finreport__r.rja_net__c,
                rja_finreport__r.rja_currentassets__c,
                rja_finreport__r.rja_currentliabilities__c,
                rja_finreport__r.rja_inventory__c,
                rja_finreport__r.rja_cash__c,
                rja_finreport__r.rja_receivables__c,
                rja_finreport__r.rja_assets__c,
                rja_finreport__r.rja_equity__c,
                rja_finreport__r.rja_debt__c,
                rja_finreport__r.rja_interest__c,
                rja_finreport__r.rja_principal__c,
                rja_finreport__r.rja_ocf__c,
                rja_finreport__r.rja_capex__c,
                rja_finreport__r.rja_avgassets__c,
                rja_finreport__r.rja_avgequity__c,
                rja_finreport__r.rja_avginventory__c,
                rja_finreport__r.rja_avgreceivables__c
            FROM rja_finSpreadingCalc__c
            WHERE rja_account__c = :accountId AND rja_active__c = true
            WITH USER_MODE
            ORDER BY Name DESC
            LIMIT 50
        ];
        // Source files: the _FinRep documents the linked reports were extracted from.
        Map<Id, SourceFile> byDoc = new Map<Id, SourceFile>();
        for (rja_finSpreadingCalc__c c : result.calcs) {
            String fileId = c.rja_finreport__r == null ? null : c.rja_finreport__r.rja_sourcefileid__c;
            if (String.isBlank(fileId)) {
                continue;
            }
            Id docId = (Id) fileId;
            if (!byDoc.containsKey(docId)) {
                SourceFile f = new SourceFile();
                f.documentId = docId;
                byDoc.put(docId, f);
            }
            byDoc.get(docId).fiscalYears.add(c.Name);
        }
        for (ContentDocument d : [SELECT Id, Title, FileExtension, CreatedDate FROM ContentDocument WHERE Id IN :byDoc.keySet() WITH USER_MODE ORDER BY CreatedDate DESC]) {
            SourceFile f = byDoc.get(d.Id);
            f.title = d.Title;
            f.extension = d.FileExtension;
            f.uploaded = d.CreatedDate;
            result.files.add(f);
        }
        return result;
    }

    public static final String FILE_SUFFIX = '_FinRep';

    /**
     * Appends _FinRep to the title of each uploaded file (before the extension, which Salesforce
     * stores separately), e.g. file1.pdf becomes file1_FinRep.pdf. Files already suffixed are skipped.
     * Returns the resulting file names (title + extension) keyed by ContentDocument Id.
     */
    @AuraEnabled
    public static Map<Id, String> renameUploadedFiles(List<Id> documentIds) {
        Map<Id, String> names = new Map<Id, String>();
        if (documentIds == null || documentIds.isEmpty()) {
            return names;
        }
        List<ContentDocument> toUpdate = new List<ContentDocument>();
        for (ContentDocument doc : [SELECT Id, Title, FileExtension FROM ContentDocument WHERE Id IN :documentIds WITH USER_MODE]) {
            String title = doc.Title;
            if (!title.endsWith(FILE_SUFFIX)) {
                title = title + FILE_SUFFIX;
                // Fresh instance: only Id and Title are written.
                toUpdate.add(new ContentDocument(Id = doc.Id, Title = title));
            }
            names.put(doc.Id, String.isBlank(doc.FileExtension) ? title : title + '.' + doc.FileExtension);
        }
        if (!toUpdate.isEmpty()) {
            // Access was already verified by the USER_MODE query above; ContentDocument.Title fails FLS-enforced DML.
            update toUpdate;
        }
        return names;
    }

    /**
     * Custom Label values in a given language, for users whose browser language is French but whose
     * Salesforce language is English (the component otherwise gets labels in the user's language).
     * Only rja_ labels and the languages en_US and fr are served.
     */
    @AuraEnabled(cacheable=true)
    public static Map<String, String> getLabels(String language, List<String> keys) {
        Map<String, String> result = new Map<String, String>();
        if ((language != 'fr' && language != 'en_US') || keys == null) {
            return result;
        }
        for (String key : keys) {
            if (key != null && key.startsWith('rja_')) {
                try {
                    result.put(key, Label.get('', key, language));
                } catch (Exception e) {
                    // label missing: the component keeps its default text
                }
            }
        }
        return result;
    }
}
