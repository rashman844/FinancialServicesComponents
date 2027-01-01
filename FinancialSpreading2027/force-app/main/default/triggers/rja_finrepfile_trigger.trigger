trigger rja_finrepfile_trigger on ContentDocument (after insert, after update) {
    rja_finreportextractor.enqueueFor(Trigger.new, Trigger.oldMap);
}
