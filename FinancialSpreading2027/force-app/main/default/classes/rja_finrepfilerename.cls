/**
 * Flow action for the Upload Financial Report screen flow (rja_uploadfinrep): appends _FinRep to the
 * title of the files the file upload component just stored. Renaming fires rja_finrepfile_trigger,
 * which queues the Financial Report Extractor.
 */
public with sharing class rja_finrepfilerename {
    public class Request {
        @InvocableVariable(label='Content Version Ids' description='contentVersionIds output of the file upload component' required=true)
        public List<String> contentVersionIds;
    }

    @InvocableMethod(label='Append _FinRep to uploaded file names' description='Adds _FinRep before the extension of the uploaded files')
    public static void rename(List<Request> requests) {
        Set<Id> versionIds = new Set<Id>();
        for (Request r : requests) {
            if (r.contentVersionIds != null) {
                for (String v : r.contentVersionIds) {
                    versionIds.add((Id) v);
                }
            }
        }
        if (versionIds.isEmpty()) {
            return;
        }
        Set<Id> docIds = new Set<Id>();
        for (ContentVersion cv : [SELECT ContentDocumentId FROM ContentVersion WHERE Id IN :versionIds WITH USER_MODE]) {
            docIds.add(cv.ContentDocumentId);
        }
        rja_finspreadingcontroller.renameUploadedFiles(new List<Id>(docIds));
    }
}
