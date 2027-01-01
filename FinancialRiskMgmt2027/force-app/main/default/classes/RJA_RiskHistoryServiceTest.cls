/**
 * Tests for RJA_RiskHistoryService. Field history rows are not written in unit tests,
 * so they are built in memory by RJA_TestDataFactory.buildHistoryRow.
 */
@IsTest
private class RJA_RiskHistoryServiceTest {

    @IsTest
    static void noHistoryGivesNull() {
        Account acct = RJA_TestDataFactory.createAccount();
        PartyProfile profile = RJA_TestDataFactory.buildProfile(acct.Id, 'Low', 'Rare');
        insert profile;
        // Unit tests never produce history rows, so this runs the real query and finds nothing.
        Assert.isNull(RJA_RiskHistoryService.getLastChange(profile.Id));
    }

    @IsTest
    static void originalIsTheFirstValueAndCurrentIsTheLatest() {
        Id userId = UserInfo.getUserId();
        Datetime day1 = Datetime.now().addDays(-3);
        Datetime day2 = Datetime.now().addDays(-2);
        Datetime day3 = Datetime.now().addDays(-1);
        // Oldest first. Likelihood: Rare -> Possible -> Likely. Impact: Low -> Medium -> Low (back to start).
        RJA_RiskHistoryService.mockHistory = new List<Map<String, Object>>{
            RJA_TestDataFactory.buildHistoryRow('rja_risklikelihood__c', 'Rare', 'Possible', day1, userId, 'Alex First'),
            RJA_TestDataFactory.buildHistoryRow('rja_riskimpact__c', 'Low', 'Medium', day1, userId, 'Alex First'),
            RJA_TestDataFactory.buildHistoryRow('rja_riskrating__c', '-', 'Med/High', day1, userId, 'Alex First'),
            RJA_TestDataFactory.buildHistoryRow('rja_riskimpact__c', 'Medium', 'Low', day2, userId, 'Pat Second'),
            RJA_TestDataFactory.buildHistoryRow('rja_risklikelihood__c', 'Possible', 'Likely', day3, userId, 'Pat Latest')
        };

        RJA_RiskHistoryService.ChangeSet change = RJA_RiskHistoryService.getLastChange(null);

        // Impact ended where it started, so only likelihood and rating are reported.
        Assert.areEqual(2, change.items.size());
        Assert.areEqual('Risk Likelihood', change.items[0].label);
        Assert.areEqual('Rare', change.items[0].oldValue, 'First original value, not the one before the last change');
        Assert.areEqual('Likely', change.items[0].newValue);
        Assert.areEqual('Risk Rating', change.items[1].label);
        Assert.areEqual('-', change.items[1].oldValue);
        Assert.areEqual('Med/High', change.items[1].newValue);
        // Who and when come from the most recent of the changed fields (likelihood, day 3).
        Assert.areEqual('Pat Latest', change.changedBy);
        Assert.areEqual(day3, change.changedAt);
    }

    @IsTest
    static void creationTimeRowsAndUnrelatedFieldsAreIgnored() {
        Id userId = UserInfo.getUserId();
        Datetime created = Datetime.now().addDays(-5);
        Datetime later = Datetime.now().addDays(-1);
        RJA_RiskHistoryService.mockHistory = new List<Map<String, Object>>{
            RJA_TestDataFactory.buildHistoryRow('created', null, null, created, userId, 'Pat'),
            // The trigger's first rating calculation, in the same transaction as the insert.
            RJA_TestDataFactory.buildHistoryRow('rja_riskrating__c', '-', 'Low/Med', created, userId, 'Pat'),
            RJA_TestDataFactory.buildHistoryRow('Name', 'Old name', 'New name', later, userId, 'Pat'),
            RJA_TestDataFactory.buildHistoryRow('rja_riskrating__c', 'Low/Med', 'Med/High', later, userId, 'Pat')
        };

        RJA_RiskHistoryService.ChangeSet change = RJA_RiskHistoryService.getLastChange(null);
        Assert.areEqual(1, change.items.size());
        Assert.areEqual('Low/Med', change.items[0].oldValue, 'Original is the first value a user saw, not the default dash');
        Assert.areEqual('Med/High', change.items[0].newValue);
    }

    @IsTest
    static void changeSetIsNullWhenEverythingIsBackToOriginal() {
        Id userId = UserInfo.getUserId();
        RJA_RiskHistoryService.mockHistory = new List<Map<String, Object>>{
            RJA_TestDataFactory.buildHistoryRow('rja_risklikelihood__c', 'Rare', 'Likely', Datetime.now().addDays(-2), userId, 'Pat'),
            RJA_TestDataFactory.buildHistoryRow('rja_risklikelihood__c', 'Likely', 'Rare', Datetime.now().addDays(-1), userId, 'Pat'),
            // An empty value and "-" are the same thing.
            RJA_TestDataFactory.buildHistoryRow('rja_riskimpact__c', null, 'Low', Datetime.now().addDays(-2), userId, 'Pat'),
            RJA_TestDataFactory.buildHistoryRow('rja_riskimpact__c', 'Low', '-', Datetime.now().addDays(-1), userId, 'Pat')
        };
        Assert.isNull(RJA_RiskHistoryService.getLastChange(null));
    }

    @IsTest
    static void missingUserNameIsTolerated() {
        Map<String, Object> row = RJA_TestDataFactory.buildHistoryRow('rja_riskrating__c', 'Low', 'High', Datetime.now(), UserInfo.getUserId(), 'x');
        row.remove('CreatedBy');
        RJA_RiskHistoryService.mockHistory = new List<Map<String, Object>>{ row };
        Assert.isNull(RJA_RiskHistoryService.getLastChange(null).changedBy);
    }

    @IsTest
    static void applyOldValuesRestoresFieldsAndDefaultsBlankToDash() {
        RJA_RiskHistoryService.ChangeSet change = new RJA_RiskHistoryService.ChangeSet();
        RJA_RiskHistoryService.ChangeItem restored = new RJA_RiskHistoryService.ChangeItem();
        restored.field = 'rja_riskimpact__c';
        restored.oldValue = 'Medium';
        RJA_RiskHistoryService.ChangeItem wasEmpty = new RJA_RiskHistoryService.ChangeItem();
        wasEmpty.field = 'rja_risklikelihood__c';
        wasEmpty.oldValue = null;
        change.items.add(restored);
        change.items.add(wasEmpty);

        PartyProfile profile = RJA_TestDataFactory.buildProfile(null, 'High', 'Frequent');
        RJA_RiskHistoryService.applyOldValues(profile, change);

        Assert.areEqual('Medium', profile.rja_riskimpact__c);
        Assert.areEqual('-', profile.rja_risklikelihood__c);
    }
}
