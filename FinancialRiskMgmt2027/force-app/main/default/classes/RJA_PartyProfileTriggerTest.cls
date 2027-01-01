/**
 * Tests for RJA_PartyProfileTrigger and RJA_PartyProfileTriggerHandler.
 */
@IsTest
private class RJA_PartyProfileTriggerTest {

    @TestSetup
    static void setup() {
        RJA_TestDataFactory.createAccount();
    }

    private static Id accountId() {
        return [SELECT Id FROM Account LIMIT 1].Id;
    }

    @IsTest
    static void insertSetsRating() {
        PartyProfile profile = RJA_TestDataFactory.buildProfile(accountId(), 'Med/High', 'Likely');
        insert profile;
        Assert.areEqual('High', [SELECT rja_riskrating__c FROM PartyProfile WHERE Id = :profile.Id].rja_riskrating__c);
    }

    @IsTest
    static void insertWithoutInputsGivesDash() {
        PartyProfile profile = new PartyProfile(Name = 'Blank', AccountId = accountId());
        insert profile;
        PartyProfile saved = [SELECT rja_riskimpact__c, rja_risklikelihood__c, rja_riskrating__c FROM PartyProfile WHERE Id = :profile.Id];
        // Picklists default to "-", and so must the rating.
        Assert.areEqual('-', saved.rja_riskimpact__c);
        Assert.areEqual('-', saved.rja_risklikelihood__c);
        Assert.areEqual('-', saved.rja_riskrating__c);
    }

    @IsTest
    static void changingInputsRecalculatesRating() {
        PartyProfile profile = RJA_TestDataFactory.buildProfile(accountId(), 'Low', 'Rare');
        insert profile;
        Assert.areEqual('Low', [SELECT rja_riskrating__c FROM PartyProfile WHERE Id = :profile.Id].rja_riskrating__c);

        profile.rja_risklikelihood__c = 'Frequent';
        update profile;
        Assert.areEqual('Med/High', [SELECT rja_riskrating__c FROM PartyProfile WHERE Id = :profile.Id].rja_riskrating__c);

        profile.rja_riskimpact__c = 'High';
        update profile;
        Assert.areEqual('High', [SELECT rja_riskrating__c FROM PartyProfile WHERE Id = :profile.Id].rja_riskrating__c);
    }

    @IsTest
    static void unrelatedUpdateLeavesRatingAlone() {
        PartyProfile profile = RJA_TestDataFactory.buildProfile(accountId(), 'Low', 'Rare');
        insert profile;

        // Renaming the record must not trigger a recalculation.
        profile.rja_riskrating__c = 'High';
        update profile;
        profile.Name = 'Renamed';
        update profile;
        Assert.areEqual('High', [SELECT rja_riskrating__c FROM PartyProfile WHERE Id = :profile.Id].rja_riskrating__c);
    }

    @IsTest
    static void manualRatingEditSticks() {
        PartyProfile profile = RJA_TestDataFactory.buildProfile(accountId(), 'Low', 'Rare');
        insert profile;

        profile.rja_riskrating__c = 'Med/High';
        update profile;
        Assert.areEqual('Med/High', [SELECT rja_riskrating__c FROM PartyProfile WHERE Id = :profile.Id].rja_riskrating__c);
    }

    @IsTest
    static void ratingEditedAlongsideInputsIsRespected() {
        PartyProfile profile = RJA_TestDataFactory.buildProfile(accountId(), 'Low', 'Rare');
        insert profile;

        // Matrix would say High; the user (or a revert) explicitly asks for Medium.
        profile.rja_riskimpact__c = 'High';
        profile.rja_risklikelihood__c = 'Frequent';
        profile.rja_riskrating__c = 'Medium';
        update profile;
        Assert.areEqual('Medium', [SELECT rja_riskrating__c FROM PartyProfile WHERE Id = :profile.Id].rja_riskrating__c);
    }

    @IsTest
    static void ratingSuppliedOnInsertIsKept() {
        PartyProfile profile = RJA_TestDataFactory.buildProfile(accountId(), 'Low', 'Rare');
        profile.rja_riskrating__c = 'High';
        insert profile;
        Assert.areEqual('High', [SELECT rja_riskrating__c FROM PartyProfile WHERE Id = :profile.Id].rja_riskrating__c);
    }

    @IsTest
    static void bulkInsertIsRatedWithOneMatrixLoad() {
        Id acctId = accountId();
        List<PartyProfile> profiles = new List<PartyProfile>();
        for (Integer i = 0; i < 200; i++) {
            profiles.add(RJA_TestDataFactory.buildProfile(acctId, 'Medium', 'Frequent'));
        }
        Test.startTest();
        insert profiles;
        Test.stopTest();
        Assert.areEqual(200, [SELECT COUNT() FROM PartyProfile WHERE rja_riskrating__c = 'High']);
    }

    @IsTest
    static void needsRatingRules() {
        PartyProfile before = RJA_TestDataFactory.buildProfile(null, 'Low', 'Rare');
        before.rja_riskrating__c = 'Low';
        PartyProfile impactOnly = before.clone();
        impactOnly.rja_riskimpact__c = 'High';
        PartyProfile impactAndRating = impactOnly.clone();
        impactAndRating.rja_riskrating__c = 'Medium';
        PartyProfile blankInsert = new PartyProfile(Name = 'x');

        Assert.isTrue(RJA_PartyProfileTriggerHandler.needsRating(blankInsert, null));
        Assert.isFalse(RJA_PartyProfileTriggerHandler.needsRating(before, null), 'Rating supplied on insert');
        Assert.isTrue(RJA_PartyProfileTriggerHandler.needsRating(impactOnly, before));
        Assert.isFalse(RJA_PartyProfileTriggerHandler.needsRating(impactAndRating, before));
        Assert.isFalse(RJA_PartyProfileTriggerHandler.needsRating(before.clone(), before));
    }

    @IsTest
    static void inputsChangedDetectsEachField() {
        PartyProfile before = RJA_TestDataFactory.buildProfile(null, 'Low', 'Rare');
        PartyProfile impactChanged = RJA_TestDataFactory.buildProfile(null, 'High', 'Rare');
        PartyProfile likelihoodChanged = RJA_TestDataFactory.buildProfile(null, 'Low', 'Likely');
        Assert.isTrue(RJA_PartyProfileTriggerHandler.inputsChanged(impactChanged, before));
        Assert.isTrue(RJA_PartyProfileTriggerHandler.inputsChanged(likelihoodChanged, before));
        Assert.isFalse(RJA_PartyProfileTriggerHandler.inputsChanged(before.clone(), before));
    }
}
