/**
 * Calculates the Financial Spreading ratios from a Financial Report (rja_finReports__c).
 * 1. Makes sure each report's account has a Financial Spreading record (creates one if missing).
 * 2. Looks for a Financial Spreading Calculation with the same Name (fiscal year) on the same account:
 *    updates it if found, creates it if not.
 * Existing calcs keep their Active flag and Financial Spreading link (the link is filled if blank).
 */
public without sharing class rja_finreportcalchandler {
    // Deliberately without sharing: spreading and calculation records are shared data keyed by
    // account, and a user who cannot see an existing record must not cause a duplicate to be created.

    /** True when the running user has the rja_bypasstriggers custom permission (e.g. a data load). */
    public static Boolean bypass() {
        return FeatureManagement.checkPermission('rja_bypasstriggers');
    }

    /** Before insert/update: one Financial Report per account and fiscal year. */
    public static void validateUnique(List<rja_finReports__c> reports) {
        Set<Id> accountIds = new Set<Id>();
        Set<String> names = new Set<String>();
        for (rja_finReports__c r : reports) {
            if (r.rja_account__c != null && r.Name != null) {
                accountIds.add(r.rja_account__c);
                names.add(r.Name);
            }
        }
        if (accountIds.isEmpty()) {
            return;
        }
        Map<String, Id> existing = new Map<String, Id>();
        for (rja_finReports__c e : [SELECT Id, Name, rja_account__c FROM rja_finReports__c WHERE rja_account__c IN :accountIds AND Name IN :names]) {
            existing.put(key(e.rja_account__c, e.Name), e.Id);
        }
        Set<String> seen = new Set<String>();
        for (rja_finReports__c r : reports) {
            if (r.rja_account__c == null || r.Name == null) {
                continue;
            }
            String k = key(r.rja_account__c, r.Name);
            Id other = existing.get(k);
            if ((other != null && other != r.Id) || !seen.add(k)) {
                r.addError('A Financial Report for fiscal year ' + r.Name + ' already exists on this account. Edit that record instead.');
            }
        }
    }

    public static void syncCalcs(List<rja_finReports__c> reports) {
        Set<Id> accountIds = new Set<Id>();
        Set<String> names = new Set<String>();
        for (rja_finReports__c r : reports) {
            if (r.rja_account__c != null) {
                accountIds.add(r.rja_account__c);
            }
            names.add(r.Name);
        }

        // 1. Financial Spreading: use the account's most recent one, otherwise create it.
        Map<Id, Id> spreadingByAccount = new Map<Id, Id>();
        for (rja_finSpreading__c sp : [SELECT Id, rja_account__c FROM rja_finSpreading__c WHERE rja_account__c IN :accountIds ORDER BY CreatedDate ASC]) {
            spreadingByAccount.put(sp.rja_account__c, sp.Id);
        }
        List<rja_finSpreading__c> newSpreadings = new List<rja_finSpreading__c>();
        for (Id accId : accountIds) {
            if (!spreadingByAccount.containsKey(accId)) {
                newSpreadings.add(new rja_finSpreading__c(rja_account__c = accId));
            }
        }
        if (!newSpreadings.isEmpty()) {
            insert newSpreadings;
            for (rja_finSpreading__c sp : newSpreadings) {
                spreadingByAccount.put(sp.rja_account__c, sp.Id);
            }
        }

        // 2. Financial Spreading Calculation: match on account + Name (= report Name).
        Map<String, rja_finSpreadingCalc__c> byKey = new Map<String, rja_finSpreadingCalc__c>();
        for (rja_finSpreadingCalc__c c : [
            SELECT Id, Name, rja_account__c, rja_finspreading__c FROM rja_finSpreadingCalc__c
            WHERE Name IN :names AND rja_account__c IN :accountIds
        ]) {
            byKey.put(key(c.rja_account__c, c.Name), c);
        }
        List<rja_finSpreadingCalc__c> upserts = new List<rja_finSpreadingCalc__c>();
        for (rja_finReports__c r : reports) {
            String k = key(r.rja_account__c, r.Name);
            rja_finSpreadingCalc__c calc = byKey.get(k);
            if (calc == null) {
                calc = new rja_finSpreadingCalc__c(rja_active__c = true);
                byKey.put(k, calc);
                upserts.add(calc);
            } else if (calc.Id != null) {
                upserts.add(calc);
            }
            calc.rja_finreport__c = r.Id;
            if (calc.rja_finspreading__c == null) {
                calc.rja_finspreading__c = spreadingByAccount.get(r.rja_account__c);
            }
            apply(calc, r);
        }
        upsert upserts;
    }

    private static String key(Id accountId, String name) {
        return accountId + '|' + (name == null ? '' : name.toLowerCase());
    }

    public static void apply(rja_finSpreadingCalc__c c, rja_finReports__c r) {
        c.Name = r.Name;
        c.rja_account__c = r.rja_account__c;
        c.rja_revenue__c = r.rja_revenue__c;
        c.rja_grossmargin__c = pct(minus(r.rja_revenue__c, r.rja_cogs__c), r.rja_revenue__c);
        c.rja_ebitdamargin__c = pct(r.rja_ebitda__c, r.rja_revenue__c);
        c.rja_operatingmargin__c = pct(r.rja_ebit__c, r.rja_revenue__c);
        c.rja_netmargin__c = pct(r.rja_net__c, r.rja_revenue__c);
        c.rja_roa__c = pct(r.rja_net__c, r.rja_avgassets__c);
        c.rja_roe__c = pct(r.rja_net__c, r.rja_avgequity__c);
        c.rja_currentratio__c = div(r.rja_currentassets__c, r.rja_currentliabilities__c);
        c.rja_quickratio__c = div(plus(r.rja_cash__c, r.rja_receivables__c), r.rja_currentliabilities__c);
        c.rja_cashratio__c = div(r.rja_cash__c, r.rja_currentliabilities__c);
        c.rja_workingcapitalrevenue__c = pct(minus(r.rja_currentassets__c, r.rja_currentliabilities__c), r.rja_revenue__c);
        c.rja_debtequity__c = div(r.rja_debt__c, r.rja_equity__c);
        c.rja_debtassets__c = pct(r.rja_debt__c, r.rja_assets__c);
        c.rja_debtebitda__c = div(r.rja_debt__c, r.rja_ebitda__c);
        c.rja_interestcoverage__c = div(r.rja_ebit__c, r.rja_interest__c);
        c.rja_dscr__c = div(r.rja_ebitda__c, plus(r.rja_interest__c, r.rja_principal__c));
        c.rja_assetturnover__c = div(r.rja_revenue__c, r.rja_avgassets__c);
        c.rja_inventoryturnover__c = div(r.rja_cogs__c, r.rja_avginventory__c);
        c.rja_dio__c = days(r.rja_avginventory__c, r.rja_cogs__c);
        c.rja_dso__c = days(r.rja_avgreceivables__c, r.rja_revenue__c);
        c.rja_ocfmargin__c = pct(r.rja_ocf__c, r.rja_revenue__c);
        c.rja_fcfmargin__c = pct(minus(r.rja_ocf__c, r.rja_capex__c), r.rja_revenue__c);
        c.rja_ocfdebt__c = div(r.rja_ocf__c, r.rja_debt__c);
    }

    private static Decimal plus(Decimal a, Decimal b) { return a == null || b == null ? null : a + b; }
    private static Decimal minus(Decimal a, Decimal b) { return a == null || b == null ? null : a - b; }
    private static Decimal div(Decimal a, Decimal b) { return a == null || b == null || b == 0 ? null : (a / b).setScale(4); }
    private static Decimal pct(Decimal a, Decimal b) { Decimal v = div(a, b); return v == null ? null : (v * 100).setScale(2); }
    private static Decimal days(Decimal a, Decimal b) { Decimal v = div(a, b); return v == null ? null : (v * 365).setScale(0); }
}
