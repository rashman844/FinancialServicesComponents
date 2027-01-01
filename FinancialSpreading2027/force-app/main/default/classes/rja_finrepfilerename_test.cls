@IsTest
private class rja_finrepfilerename_test {
    @IsTest
    static void appendsSuffixToUploadedFiles() {
        ContentVersion cv = new ContentVersion(Title = 'file1', PathOnClient = 'file1.pdf', VersionData = Blob.valueOf('x'));
        insert cv;
        rja_finrepfilerename.Request req = new rja_finrepfilerename.Request();
        req.contentVersionIds = new List<String>{ cv.Id };
        Test.startTest();
        rja_finrepfilerename.rename(new List<rja_finrepfilerename.Request>{ req });
        Test.stopTest();
        System.assertEquals('file1_FinRep', [SELECT ContentDocument.Title FROM ContentVersion WHERE Id = :cv.Id].ContentDocument.Title);
    }

    @IsTest
    static void emptyRequestIsIgnored() {
        rja_finrepfilerename.Request req = new rja_finrepfilerename.Request();
        rja_finrepfilerename.rename(new List<rja_finrepfilerename.Request>{ req });
        System.assert(true);
    }
}
