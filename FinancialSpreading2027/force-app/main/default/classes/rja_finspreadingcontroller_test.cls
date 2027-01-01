@IsTest
private class rja_finspreadingcontroller_test {
    @IsTest
    static void returnsActiveCalcsAndBenchmarks() {
        Account acc = new Account(Name = 'Spread Test Account');
        insert acc;
        rja_finReports__c rep = new rja_finReports__c(Name = '2025', rja_account__c = acc.Id, rja_revenue__c = 24.8);
        insert rep;
        // The report trigger creates the active 2025 calc.
        insert new rja_finSpreadingCalc__c(Name = '2024', rja_account__c = acc.Id, rja_active__c = false);
        Test.startTest();
        rja_finspreadingcontroller.SpreadData data = rja_finspreadingcontroller.getSpreadData(acc.Id);
        Test.stopTest();
        System.assertEquals(1, data.calcs.size(), 'Only active records are returned');
        System.assertEquals('2025', data.calcs[0].Name);
        System.assertEquals(24.8, data.calcs[0].rja_finreport__r.rja_revenue__c);
        System.assert(!data.benchmarks.isEmpty(), 'Industry averages come from custom metadata');
        System.assertEquals(0, data.files.size(), 'No source file recorded');
    }

    @IsTest
    static void noAccountReturnsNoCalcs() {
        rja_finspreadingcontroller.SpreadData data = rja_finspreadingcontroller.getSpreadData(null);
        System.assertEquals(0, data.calcs.size());
    }

    @IsTest
    static void renameAppendsSuffixBeforeExtension() {
        ContentVersion cv = new ContentVersion(Title = 'file1', PathOnClient = 'file1.pdf', VersionData = Blob.valueOf('x'));
        insert cv;
        Id docId = [SELECT ContentDocumentId FROM ContentVersion WHERE Id = :cv.Id].ContentDocumentId;
        Map<Id, String> names = rja_finspreadingcontroller.renameUploadedFiles(new List<Id>{ docId });
        System.assertEquals('file1_FinRep.pdf', names.get(docId));
        System.assertEquals('file1_FinRep', [SELECT Title FROM ContentDocument WHERE Id = :docId].Title);
        // Idempotent
        names = rja_finspreadingcontroller.renameUploadedFiles(new List<Id>{ docId });
        System.assertEquals('file1_FinRep.pdf', names.get(docId));
        System.assertEquals(0, rja_finspreadingcontroller.renameUploadedFiles(null).size());
    }

    @IsTest
    static void returnsSourceFilesForReports() {
        Account acc = new Account(Name = 'Source Test');
        insert acc;
        ContentVersion cv = new ContentVersion(Title = 'annual_FinRep', PathOnClient = 'annual_FinRep.pdf', VersionData = Blob.valueOf('x'));
        insert cv;
        Id docId = [SELECT ContentDocumentId FROM ContentVersion WHERE Id = :cv.Id].ContentDocumentId;
        insert new rja_finReports__c(Name = '2025', rja_account__c = acc.Id, rja_sourcefileid__c = String.valueOf(docId));
        insert new rja_finReports__c(Name = '2024', rja_account__c = acc.Id, rja_sourcefileid__c = String.valueOf(docId));
        rja_finspreadingcontroller.SpreadData data = rja_finspreadingcontroller.getSpreadData(acc.Id);
        System.assertEquals(1, data.files.size(), 'One file covers both years');
        System.assertEquals('annual_FinRep', data.files[0].title);
        System.assertEquals('pdf', data.files[0].extension);
        System.assertEquals(2, data.files[0].fiscalYears.size());
    }

    @IsTest
    static void labelsAreReturnedInFrenchForRjaKeysOnly() {
        Map<String, String> fr = rja_finspreadingcontroller.getLabels('fr', new List<String>{ 'rja_fs_export', 'rja_does_not_exist', 'Other_Label', null });
        System.assertEquals('Exporter en CSV', fr.get('rja_fs_export'));
        System.assert(!fr.containsKey('Other_Label'), 'Only rja_ labels are served');
        System.assertEquals('Export CSV', rja_finspreadingcontroller.getLabels('en_US', new List<String>{ 'rja_fs_export' }).get('rja_fs_export'));
        System.assertEquals(0, rja_finspreadingcontroller.getLabels('de', new List<String>{ 'rja_fs_export' }).size(), 'Unsupported language');
    }
}
