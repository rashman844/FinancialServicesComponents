/**
 * Shared test data for the RJA risk rating tests.
 */
@IsTest
public class RJA_TestDataFactory {

    /**
     * Creates an active user with the LabRJARiskRating permission set.
     * Runs the setup DML as the current user to avoid MIXED_DML_OPERATION.
     */
    public static User createRatingUser(Boolean assignPermissionSet) {
        // Party Profile needs a Financial Services style licence, so the rating user is an admin
        // whose access to the new fields comes only from the permission set under test.
        String profileName = assignPermissionSet ? 'System Administrator' : 'Standard User';
        Profile profile = [SELECT Id FROM Profile WHERE Name = :profileName LIMIT 1];
        String uniqueKey = String.valueOf(Crypto.getRandomInteger()).replace('-', 'n');
        User testUser = new User(
            Alias = 'rja' + uniqueKey.left(5),
            Email = 'rja.' + uniqueKey + '@example.com',
            Username = 'rja.' + uniqueKey + '@example.com',
            LastName = 'RiskTester',
            ProfileId = profile.Id,
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US',
            TimeZoneSidKey = 'America/New_York'
        );
        System.runAs(new User(Id = UserInfo.getUserId())) {
            insert testUser;
            if (assignPermissionSet) {
                PermissionSet riskPermissions = [SELECT Id FROM PermissionSet WHERE Name = 'rja_labrjariskrating' LIMIT 1];
                insert new PermissionSetAssignment(AssigneeId = testUser.Id, PermissionSetId = riskPermissions.Id);
            }
        }
        return testUser;
    }

    public static Account createAccount() {
        Account acct = new Account(Name = 'Risk Test Account');
        insert acct;
        return acct;
    }

    public static PartyProfile buildProfile(Id accountId, String impact, String likelihood) {
        return new PartyProfile(
            Name = 'Risk Test Profile',
            AccountId = accountId,
            rja_riskimpact__c = impact,
            rja_risklikelihood__c = likelihood
        );
    }

    /**
     * Builds a field history row in the shape RJA_RiskHistoryService reads. History is not
     * written in unit tests and cannot be inserted, so tests supply rows like this.
     */
    public static Map<String, Object> buildHistoryRow(String field, String oldValue, String newValue, Datetime changedAt, Id userId, String userName) {
        return new Map<String, Object>{
            'Field' => field,
            'OldValue' => oldValue,
            'NewValue' => newValue,
            'CreatedDate' => JSON.serialize(changedAt).remove('"'),
            'CreatedById' => userId,
            'CreatedBy' => new Map<String, Object>{ 'Name' => userName }
        };
    }

    /**
     * Builds an unsaved decision matrix row from "Impact|Likelihood|Rating". A rule with
     * only two parts produces invalid output JSON, to test the fall back.
     * Dynamic SObject so the tests compile where the Business Rules Engine is absent.
     */
    public static SObject buildMatrixRow(String rule) {
        List<String> parts = rule.split('\\|');
        SObject row = Schema.getGlobalDescribe().get('CalculationMatrixRow').newSObject();
        row.put('InputData', JSON.serialize(new Map<String, String>{ 'Impact' => parts[0], 'Likelihood' => parts[1] }));
        row.put('OutputData', parts.size() > 2 ? JSON.serialize(new Map<String, String>{ 'Rating' => parts[2] }) : 'not json');
        return row;
    }

    public static Boolean matrixObjectsAvailable() {
        return Schema.getGlobalDescribe().containsKey('CalculationMatrixRow');
    }
}
