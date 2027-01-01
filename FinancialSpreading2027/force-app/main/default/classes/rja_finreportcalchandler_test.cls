@IsTest
private class rja_finreportcalchandler_test {
    private static rja_finReports__c report(Id accId, String year) {
        return new rja_finReports__c(Name = year, rja_account__c = accId, rja_revenue__c = 24.8, rja_cogs__c = 15.7, rja_ebitda__c = 5.2, rja_ebit__c = 4.3, rja_net__c = 3.1,
            rja_currentassets__c = 10.2, rja_currentliabilities__c = 5.4, rja_inventory__c = 3.2, rja_cash__c = 3.6, rja_receivables__c = 3.4, rja_assets__c = 31.2,
            rja_equity__c = 15.8, rja_debt__c = 10.9, rja_interest__c = 0.85, rja_principal__c = 1.65, rja_ocf__c = 4.6, rja_capex__c = 1.4,
            rja_avgassets__c = 29.7, rja_avgequity__c = 14.8, rja_avginventory__c = 3.05, rja_avgreceivables__c = 3.25);
    }

    @IsTest
    static void insertCreatesCalcWithRatios() {
        Account acc = new Account(Name = 'Calc Test');
        insert acc;
        rja_finSpreading__c spread = new rja_finSpreading__c(rja_account__c = acc.Id);
        insert spread;
        insert report(acc.Id, '2025');
        rja_finSpreadingCalc__c c = [SELECT Name, rja_active__c, rja_account__c, rja_finspreading__c, rja_ebitdamargin__c, rja_currentratio__c, rja_dscr__c, rja_dio__c, rja_fcfmargin__c FROM rja_finSpreadingCalc__c];
        System.assertEquals('2025', c.Name);
        System.assertEquals(true, c.rja_active__c);
        System.assertEquals(acc.Id, c.rja_account__c);
        System.assertEquals(spread.Id, c.rja_finspreading__c);
        System.assertEquals(20.97, c.rja_ebitdamargin__c);
        System.assertEquals(1.8889, c.rja_currentratio__c);
        System.assertEquals(2.08, c.rja_dscr__c);
        System.assertEquals(12.9, c.rja_fcfmargin__c);
    }

    @IsTest
    static void updateRecalculatesAndKeepsActiveFlag() {
        Account acc = new Account(Name = 'Calc Test');
        insert acc;
        rja_finReports__c r = report(acc.Id, '2025');
        insert r;
        rja_finSpreadingCalc__c c = [SELECT Id FROM rja_finSpreadingCalc__c];
        c.rja_active__c = false;
        update c;
        r.rja_ebitda__c = 6.2;
        update r;
        c = [SELECT rja_active__c, rja_ebitdamargin__c FROM rja_finSpreadingCalc__c];
        System.assertEquals(1, [SELECT COUNT() FROM rja_finSpreadingCalc__c], 'No duplicate calc');
        System.assertEquals(false, c.rja_active__c, 'Active flag preserved');
        System.assertEquals(25.0, c.rja_ebitdamargin__c);
    }

    @IsTest
    static void missingOrZeroInputsGiveBlankRatios() {
        Account acc = new Account(Name = 'Calc Test');
        insert acc;
        insert new rja_finReports__c(Name = '2024', rja_account__c = acc.Id, rja_revenue__c = 0);
        rja_finSpreadingCalc__c c = [SELECT rja_ebitdamargin__c, rja_currentratio__c FROM rja_finSpreadingCalc__c];
        System.assertEquals(null, c.rja_ebitdamargin__c);
        System.assertEquals(null, c.rja_currentratio__c);
    }

    @IsTest
    static void createsFinancialSpreadingWhenMissing() {
        Account acc = new Account(Name = 'Calc Test');
        insert acc;
        System.assertEquals(0, [SELECT COUNT() FROM rja_finSpreading__c WHERE rja_account__c = :acc.Id]);
        insert new List<rja_finReports__c>{ report(acc.Id, '2025'), report(acc.Id, '2024') };
        System.assertEquals(1, [SELECT COUNT() FROM rja_finSpreading__c WHERE rja_account__c = :acc.Id], 'One spreading created for the account');
        Id spId = [SELECT Id FROM rja_finSpreading__c WHERE rja_account__c = :acc.Id].Id;
        System.assertEquals(2, [SELECT COUNT() FROM rja_finSpreadingCalc__c WHERE rja_finspreading__c = :spId]);
    }

    @IsTest
    static void updatesExistingCalcMatchedByName() {
        Account acc = new Account(Name = 'Calc Test');
        insert acc;
        rja_finSpreadingCalc__c manual = new rja_finSpreadingCalc__c(Name = '2025', rja_account__c = acc.Id, rja_active__c = false);
        insert manual;
        insert report(acc.Id, '2025');
        System.assertEquals(1, [SELECT COUNT() FROM rja_finSpreadingCalc__c WHERE rja_account__c = :acc.Id], 'Existing calc reused');
        rja_finSpreadingCalc__c c = [SELECT Id, rja_active__c, rja_finreport__c, rja_finspreading__c, rja_ebitdamargin__c FROM rja_finSpreadingCalc__c];
        System.assertEquals(manual.Id, c.Id);
        System.assertEquals(false, c.rja_active__c);
        System.assertNotEquals(null, c.rja_finreport__c);
        System.assertNotEquals(null, c.rja_finspreading__c);
        System.assertEquals(20.97, c.rja_ebitdamargin__c);
    }

    @IsTest
    static void duplicateFiscalYearIsRejected() {
        Account acc = new Account(Name = 'Dup Test');
        insert acc;
        insert report(acc.Id, '2025');
        Database.SaveResult res = Database.insert(report(acc.Id, '2025'), false);
        System.assert(!res.isSuccess(), 'Second 2025 report on the account is rejected');
        System.assert(res.getErrors()[0].getMessage().contains('already exists'));
        List<rja_finReports__c> batch = new List<rja_finReports__c>{ report(acc.Id, '2024'), report(acc.Id, '2024') };
        System.assertEquals(1, countSuccess(Database.insert(batch, false)), 'Duplicate inside one batch is rejected');
    }

    @IsTest
    static void invalidFiscalYearAndMissingAccountAreRejected() {
        Account acc = new Account(Name = 'Val Test');
        insert acc;
        System.assert(!Database.insert(report(acc.Id, 'FY25'), false).isSuccess(), 'Fiscal year must be 4 digits');
        System.assert(!Database.insert(report(null, '2025'), false).isSuccess(), 'Account is required');
    }

    private static Integer countSuccess(List<Database.SaveResult> results) {
        Integer n = 0;
        for (Database.SaveResult r : results) {
            if (r.isSuccess()) {
                n++;
            }
        }
        return n;
    }

    @IsTest
    static void bypassPermissionSkipsTriggerLogic() {
        Account acc = new Account(Name = 'Bypass Test');
        insert acc;
        User u = new User(Alias = 'bypass', Email = 'bypass@example.com', Username = 'bypass' + System.currentTimeMillis() + '@example.com.test', LastName = 'Bypass',
            ProfileId = UserInfo.getProfileId(), TimeZoneSidKey = 'GMT', LocaleSidKey = 'en_US', EmailEncodingKey = 'UTF-8', LanguageLocaleKey = 'en_US');
        System.runAs(new User(Id = UserInfo.getUserId())) { // separate setup-object DML from the Account insert
            insert u;
            List<PermissionSetAssignment> assignments = new List<PermissionSetAssignment>();
            for (PermissionSet ps : [SELECT Id FROM PermissionSet WHERE Name IN ('rja_labsrjafsbypass', 'rja_labsrjafsadmin')]) {
                assignments.add(new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = ps.Id));
            }
            insert assignments;
        }
        System.runAs(u) {
            System.assert(rja_finreportcalchandler.bypass());
            insert report(acc.Id, '2025');
        }
        System.assertEquals(0, [SELECT COUNT() FROM rja_finSpreadingCalc__c WHERE rja_account__c = :acc.Id], 'Bypassed: no calculation created');
    }
}
