public interface rja_finreportpromptservice {
    /** Runs the Financial Report Extractor prompt for the ContentDocument and returns the raw text response. */
    String generate(Id contentDocumentId);
}
