/** Read-only data for the Financial Spreading HXL widget (up to the three latest fiscal years). */
public with sharing class rja_finspreadingwidgetaction {
    public class Request {
        @InvocableVariable(label='Account Id' required=true) public Id accountId;
    }
    public class Metric {
        @InvocableVariable public String label;
        @InvocableVariable public String value;
        @InvocableVariable public String trend;
    }
    public class RatioRow {
        @InvocableVariable public String section;
        @InvocableVariable public String ratio;
        @InvocableVariable public String benchmark;
        @InvocableVariable public String year1;
        @InvocableVariable public String year2;
        @InvocableVariable public String year3;
    }
    public class Result {
        @InvocableVariable public String accountName;
        @InvocableVariable public String message;
        @InvocableVariable public String fiscalYear1;
        @InvocableVariable public String fiscalYear2;
        @InvocableVariable public String fiscalYear3;
        @InvocableVariable public List<Metric> metrics = new List<Metric>();
        @InvocableVariable public List<RatioRow> rows = new List<RatioRow>();
    }

    // section, ratio label, benchmark key (rja_industryavg__mdt DeveloperName suffix), unit, field
    private static final List<List<String>> RATIOS = new List<List<String>>{
        new List<String>{'Profitability', 'Gross margin', 'gross', '%', 'rja_grossmargin__c'},
        new List<String>{'Profitability', 'EBITDA margin', 'ebitda', '%', 'rja_ebitdamargin__c'},
        new List<String>{'Profitability', 'Operating margin', 'operating', '%', 'rja_operatingmargin__c'},
        new List<String>{'Profitability', 'Net margin', 'net', '%', 'rja_netmargin__c'},
        new List<String>{'Profitability', 'ROA', 'roa', '%', 'rja_roa__c'},
        new List<String>{'Profitability', 'ROE', 'roe', '%', 'rja_roe__c'},
        new List<String>{'Liquidity', 'Current ratio', 'current', 'x', 'rja_currentratio__c'},
        new List<String>{'Liquidity', 'Quick ratio', 'quick', 'x', 'rja_quickratio__c'},
        new List<String>{'Liquidity', 'Cash ratio', 'cash', 'x', 'rja_cashratio__c'},
        new List<String>{'Liquidity', 'Working capital / revenue', 'workingcapital', '%', 'rja_workingcapitalrevenue__c'},
        new List<String>{'Leverage', 'Debt / equity', 'de', 'x', 'rja_debtequity__c'},
        new List<String>{'Leverage', 'Debt / assets', 'da', '%', 'rja_debtassets__c'},
        new List<String>{'Leverage', 'Debt / EBITDA', 'debtebitda', 'x', 'rja_debtebitda__c'},
        new List<String>{'Leverage', 'Interest coverage', 'interest', 'x', 'rja_interestcoverage__c'},
        new List<String>{'Leverage', 'DSCR', 'dscr', 'x', 'rja_dscr__c'},
        new List<String>{'Efficiency', 'Asset turnover', 'assets', 'x', 'rja_assetturnover__c'},
        new List<String>{'Efficiency', 'Inventory turnover', 'inv', 'x', 'rja_inventoryturnover__c'},
        new List<String>{'Efficiency', 'Days inventory', 'invdays', 'days', 'rja_dio__c'},
        new List<String>{'Efficiency', 'Days sales outstanding', 'dso', 'days', 'rja_dso__c'},
        new List<String>{'Cash flow', 'Operating cash flow margin', 'ocf', '%', 'rja_ocfmargin__c'},
        new List<String>{'Cash flow', 'Free cash flow margin', 'fcf', '%', 'rja_fcfmargin__c'},
        new List<String>{'Cash flow', 'Operating cash flow / debt', 'ocfdebt', 'x', 'rja_ocfdebt__c'}
    };

    @InvocableMethod(label='Get Financial Spread' description='Latest fiscal-year ratios and key metrics for an account.')
    public static List<Result> getSpread(List<Request> requests) {
        List<Result> out = new List<Result>();
        for (Request req : requests) {
            out.add(build(req.accountId));
        }
        return out;
    }

    private static Result build(Id accountId) {
        Result r = new Result();
        for (Account a : [SELECT Name FROM Account WHERE Id = :accountId WITH USER_MODE]) {
            r.accountName = a.Name;
        }
        rja_finspreadingcontroller.SpreadData data = rja_finspreadingcontroller.getSpreadData(accountId);
        List<rja_finSpreadingCalc__c> calcs = new List<rja_finSpreadingCalc__c>();
        for (Integer i = 0; i < Math.min(3, data.calcs.size()); i++) {
            calcs.add(data.calcs[i]);
        }
        if (calcs.isEmpty()) {
            r.message = 'No active financial spreading calculations for this account.';
            return r;
        }
        r.fiscalYear1 = 'FY ' + calcs[0].Name;
        r.fiscalYear2 = calcs.size() > 1 ? 'FY ' + calcs[1].Name : '';
        r.fiscalYear3 = calcs.size() > 2 ? 'FY ' + calcs[2].Name : '';

        List<List<String>> cards = new List<List<String>>{
            new List<String>{'Revenue', '$', 'rja_revenue__c'},
            new List<String>{'EBITDA margin', '%', 'rja_ebitdamargin__c'},
            new List<String>{'Current ratio', 'x', 'rja_currentratio__c'},
            new List<String>{'DSCR', 'x', 'rja_dscr__c'}
        };
        for (List<String> c : cards) {
            Metric m = new Metric();
            m.label = c[0];
            m.value = fmt(calcs[0].get(c[2]), c[1]);
            m.trend = trend(calcs, c[1], c[2]);
            r.metrics.add(m);
        }
        for (List<String> d : RATIOS) {
            RatioRow row = new RatioRow();
            row.section = d[0];
            row.ratio = d[1];
            row.benchmark = fmt(data.benchmarks.get('rja_' + d[2]), d[3]);
            row.year1 = fmt(calcs[0].get(d[4]), d[3]);
            row.year2 = calcs.size() > 1 ? fmt(calcs[1].get(d[4]), d[3]) : '';
            row.year3 = calcs.size() > 2 ? fmt(calcs[2].get(d[4]), d[3]) : '';
            r.rows.add(row);
        }
        return r;
    }

    // Amounts are USD millions, e.g. 2.3 -> $2.3M, 1250 -> $1.3B, 0.4 -> $400K (as in the spread component).
    @TestVisible
    private static String fmt(Object v, String unit) {
        if (v == null) {
            return '—';
        }
        Decimal n = (Decimal) v;
        if (unit == '$') {
            Decimal a = n.abs();
            String sign = n < 0 ? '-' : '';
            if (a >= 1000000) { return sign + '$' + (a / 1000000).setScale(1).format() + 'T'; }
            if (a >= 1000) { return sign + '$' + (a / 1000).setScale(1).format() + 'B'; }
            if (a >= 1) { return sign + '$' + a.setScale(1).format() + 'M'; }
            return sign + '$' + Math.round(a * 1000) + 'K';
        }
        if (unit == '%') { return n.setScale(1).format() + '%'; }
        if (unit == 'days') { return Math.round(n) + ' days'; }
        return n.setScale(2).format() + 'x';
    }

    private static String trend(List<rja_finSpreadingCalc__c> calcs, String unit, String field) {
        if (calcs.size() < 2 || calcs[0].get(field) == null || calcs[1].get(field) == null) {
            return 'No prior year';
        }
        Decimal now = (Decimal) calcs[0].get(field);
        Decimal prior = (Decimal) calcs[1].get(field);
        if (unit == '$' && prior == 0) {
            return 'No prior year';
        }
        Decimal change = unit == '$' ? (now - prior) / prior * 100 : now - prior;
        Decimal rounded = change.setScale(unit == 'x' ? 2 : 1);
        String suffix = unit == '$' ? '%' : unit == '%' ? ' pp' : 'x';
        return (rounded > 0 ? '+' : '') + rounded.format() + suffix + ' vs FY ' + calcs[1].Name;
    }
}
