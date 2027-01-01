trigger rja_finreports_trigger on rja_finReports__c (before insert, before update, after insert, after update) {
    if (rja_finreportcalchandler.bypass()) {
        return;
    }
    if (Trigger.isBefore) {
        rja_finreportcalchandler.validateUnique(Trigger.new);
    } else {
        rja_finreportcalchandler.syncCalcs(Trigger.new);
    }
}
