/**
 * Handler for RJA_PartyProfileTrigger.
 *
 * Keeps rja_riskrating__c in step with Risk Impact and Risk Likelihood.
 *
 * Rules:
 *  - Insert: the rating is calculated unless the caller supplied one.
 *  - Update: the rating is recalculated when Impact or Likelihood changed, UNLESS the
 *    same save also changed the rating. Users are allowed to override the rating by hand
 *    (field history records who and when), and that includes reverting to an old value.
 *  - Editing the rating on its own, or any other field, never triggers a recalculation.
 */
public with sharing class RJA_PartyProfileTriggerHandler {

    /**
     * Before insert / before update entry point.
     *
     * @param newRecords records being saved (Trigger.new)
     * @param oldRecords previous versions keyed by Id; null on insert
     */
    public static void setRiskRatings(List<PartyProfile> newRecords, Map<Id, SObject> oldRecords) {
        List<PartyProfile> toRate = new List<PartyProfile>();

        for (PartyProfile profile : newRecords) {
            PartyProfile previous = oldRecords == null ? null : (PartyProfile) oldRecords.get(profile.Id);
            if (needsRating(profile, previous)) {
                toRate.add(profile);
            }
        }

        // One matrix lookup for the whole batch - no queries inside the loop above.
        if (!toRate.isEmpty()) {
            RJA_RiskRatingService.applyRatings(toRate);
        }
    }

    /**
     * Decides whether the rating should be calculated for this record.
     */
    @TestVisible
    private static Boolean needsRating(PartyProfile current, PartyProfile previous) {
        if (previous == null) {
            // Insert: "-" is the picklist default, so treat it (and blank) as "not supplied".
            return String.isBlank(current.rja_riskrating__c) || current.rja_riskrating__c == RJA_RiskRatingService.NONE;
        }
        Boolean ratingEditedByUser = current.rja_riskrating__c != previous.rja_riskrating__c;
        return inputsChanged(current, previous) && !ratingEditedByUser;
    }

    @TestVisible
    private static Boolean inputsChanged(PartyProfile current, PartyProfile previous) {
        return current.rja_riskimpact__c != previous.rja_riskimpact__c
            || current.rja_risklikelihood__c != previous.rja_risklikelihood__c;
    }
}
