@IsTest
private class rja_finreportextractor_test {
    private static final String RESPONSE = '```json\n[' +
        '{"fiscalYear":2025,"periodEnd":"2025-12-31","unitMultiplier":1000000,"revenue":24.8,"costOfGoodsSold":15.7,"ebitda":null,"operatingIncome":4.3,"depreciationAndAmortization":0.9,"netIncome":3.1,"currentAssets":10.2,"currentLiabilities":5.4,"inventory":3.2,"cash":3.6,"receivables":3.4,"totalAssets":31.2,"totalEquity":15.8,"totalDebt":10.9,"interestExpense":-0.85,"principalPayments":1.65,"operatingCashFlow":4.6,"capitalExpenditures":1.4,"priorTotalAssets":28.2,"priorTotalEquity":13.8,"priorInventory":2.9,"priorReceivables":3.1},' +
        '{"fiscalYear":"FY2024","unitMultiplier":1000,"revenue":22100,"costOfGoodsSold":14400,"totalAssets":28200}]\n```';

    private static Id uploadFinRep(Id accountId, String title) {
        ContentVersion cv = new ContentVersion(Title = title, PathOnClient = title + '.pdf', VersionData = Blob.valueOf('x'), FirstPublishLocationId = accountId);
        insert cv;
        return [SELECT ContentDocumentId FROM ContentVersion WHERE Id = :cv.Id].ContentDocumentId;
    }

    @IsTest
    static void uploadExtractsAllYearsCreatingReportsAndCalcs() {
        Account acc = new Account(Name = 'Extract Test');
        insert acc;
        rja_finreportextractor.testResponse = RESPONSE;
        Test.startTest();
        Id docId = uploadFinRep(acc.Id, 'annual_FinRep');
        Test.stopTest();
        Map<String, rja_finReports__c> reports = new Map<String, rja_finReports__c>();
        for (rja_finReports__c r : [SELECT Name, rja_revenue__c, rja_ebitda__c, rja_interest__c, rja_avgassets__c, rja_periodend__c, rja_sourcefileid__c FROM rja_finReports__c WHERE rja_account__c = :acc.Id]) {
            reports.put(r.Name, r);
        }
        System.assertEquals(2, reports.size(), 'One report per fiscal year');
        System.assertEquals(24.8, reports.get('2025').rja_revenue__c);
        System.assertEquals(5.2, reports.get('2025').rja_ebitda__c, 'EBITDA derived from operating income + D&A');
        System.assertEquals(0.85, reports.get('2025').rja_interest__c);
        System.assertEquals(29.7, reports.get('2025').rja_avgassets__c);
        System.assertEquals(Date.newInstance(2025, 12, 31), reports.get('2025').rja_periodend__c);
        System.assertEquals(22.1, reports.get('2024').rja_revenue__c, 'Thousands converted to millions');
        System.assertEquals(2, [SELECT COUNT() FROM rja_finSpreadingCalc__c WHERE rja_account__c = :acc.Id], 'Report trigger created calcs');
        System.assertEquals(docId, (Id) reports.get('2025').rja_sourcefileid__c, 'Source file recorded');
        System.assertEquals('Success', [SELECT rja_status__c FROM rja_extractionlog__c WHERE rja_documentid__c = :String.valueOf(docId)].rja_status__c);
    }

    @IsTest
    static void existingFiscalYearIsUpdatedNotDuplicated() {
        Account acc = new Account(Name = 'Extract Test');
        insert acc;
        insert new rja_finReports__c(Name = '2025', rja_account__c = acc.Id, rja_revenue__c = 1);
        rja_finreportextractor.testResponse = RESPONSE;
        Test.startTest();
        uploadFinRep(acc.Id, 'annual_FinRep');
        Test.stopTest();
        System.assertEquals(2, [SELECT COUNT() FROM rja_finReports__c WHERE rja_account__c = :acc.Id]);
        System.assertEquals(24.8, [SELECT rja_revenue__c FROM rja_finReports__c WHERE Name = '2025'].rja_revenue__c);
    }

    @IsTest
    static void filesWithoutMarkerAreIgnoredAndRenameTriggersExtraction() {
        Account acc = new Account(Name = 'Extract Test');
        insert acc;
        rja_finreportextractor.testResponse = RESPONSE;
        Id docId = uploadFinRep(acc.Id, 'plain');
        System.assertEquals(0, [SELECT COUNT() FROM rja_finReports__c], 'No marker, no extraction');
        // The component renames the file after upload; the title update fires the trigger.
        Test.startTest();
        rja_finspreadingcontroller.renameUploadedFiles(new List<Id>{ docId });
        Test.stopTest();
        System.assertEquals(2, [SELECT COUNT() FROM rja_finReports__c WHERE rja_account__c = :acc.Id]);
    }

    @IsTest
    static void badResponseIsRejected() {
        try {
            rja_finreportextractor.parse('no json here', null);
            System.assert(false, 'Expected exception');
        } catch (rja_finreportextractor.ExtractException e) {
            System.assert(e.getMessage().contains('JSON'));
        }
    }

    @IsTest
    static void ebitIsDerivedFromProfitBeforeTaxWhenNoOperatingIncome() {
        String resp = '[{"fiscalYear":2025,"unitMultiplier":1000000,"revenue":100,"operatingIncome":null,"profitBeforeTax":10,"interestIncome":2,"interestExpense":5,"depreciationAndAmortization":8,"ebitda":null}]';
        rja_finReports__c r = rja_finreportextractor.parse(resp, null)[0];
        System.assertEquals(13.0, r.rja_ebit__c, 'PBT 10 + interest expense 5 - interest income 2');
        System.assertEquals(21.0, r.rja_ebitda__c, 'EBIT + D&A');
    }

    @IsTest
    static void failureIsLogged() {
        Account acc = new Account(Name = 'Fail Test');
        insert acc;
        rja_finreportextractor.testResponse = 'not json';
        Test.startTest();
        Id docId = uploadFinRep(acc.Id, 'bad_FinRep');
        Test.stopTest();
        rja_extractionlog__c l = [SELECT Id, rja_status__c, rja_message__c, rja_account__c FROM rja_extractionlog__c WHERE rja_documentid__c = :String.valueOf(docId)];
        System.assertEquals('Failed', l.rja_status__c);
        System.assertEquals(acc.Id, l.rja_account__c);
        System.assertEquals(0, [SELECT COUNT() FROM rja_finReports__c WHERE rja_account__c = :acc.Id]);
        // Administrator notification is attempted without throwing
        rja_finreportextractor.notifyAdmins(l.Id, docId, 'test failure');
    }

    @IsTest
    static void filesNotLinkedToAnAccountAreLoggedNotProcessed() {
        rja_finreportextractor.testResponse = RESPONSE;
        ContentVersion cv = new ContentVersion(Title = 'orphan_FinRep', PathOnClient = 'orphan_FinRep.pdf', VersionData = Blob.valueOf('x'));
        insert cv;
        Id docId = [SELECT ContentDocumentId FROM ContentVersion WHERE Id = :cv.Id].ContentDocumentId;
        Test.startTest();
        System.enqueueJob(new rja_finreportextractor(new List<Id>{ docId }));
        Test.stopTest();
        for (rja_extractionlog__c l : [SELECT rja_status__c FROM rja_extractionlog__c WHERE rja_documentid__c = :String.valueOf(docId)]) {
            System.assertEquals('Failed', l.rja_status__c);
        }
        System.assert([SELECT COUNT() FROM rja_extractionlog__c WHERE rja_documentid__c = :String.valueOf(docId)] > 0, 'Failure logged');
    }
}
