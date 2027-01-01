/**
 * Thin trigger for PartyProfile. All logic lives in RJA_PartyProfileTriggerHandler
 * so it can be unit tested and reused. Runs before save so the Risk Rating is
 * written in the same transaction (no extra DML, no recursion).
 */
trigger RJA_PartyProfileTrigger on PartyProfile(before insert, before update) {
    RJA_PartyProfileTriggerHandler.setRiskRatings(Trigger.new, Trigger.oldMap);
}
