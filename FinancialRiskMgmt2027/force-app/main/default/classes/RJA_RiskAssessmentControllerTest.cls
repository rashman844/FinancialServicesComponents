/**
 * Tests for RJA_RiskAssessmentController, run as a user who only has the
 * LabRJARiskRating permission set so field security is exercised too.
 */
@IsTest
private class RJA_RiskAssessmentControllerTest {

    private class FixedRunner implements RJA_AiSummaryService.PromptRunner {
        private final String text;
        FixedRunner(String text) {
            this.text = text;
        }
        public String run(String templateApiName, Id accountId) {
            return text;
        }
    }

    @TestSetup
    static void setup() {
        RJA_TestDataFactory.createAccount();
        RJA_TestDataFactory.createRatingUser(true);
    }

    private static User ratingUser() {
        return [SELECT Id FROM User WHERE LastName = 'RiskTester' LIMIT 1];
    }

    private static Id accountId() {
        return [SELECT Id FROM Account LIMIT 1].Id;
    }

    @IsTest
    static void noProfileReturnsNeutralValues() {
        Id acctId = accountId();
        System.runAs(ratingUser()) {
            RJA_RiskAssessmentController.Assessment result = RJA_RiskAssessmentController.getAssessment(acctId, true);
            Assert.isNull(result.partyProfileId);
            Assert.areEqual('-', result.impact);
            Assert.areEqual('-', result.likelihood);
            Assert.areEqual('-', result.rating);
        }
    }

    @IsTest
    static void saveCreatesProfileAndReturnsTriggerRating() {
        Id acctId = accountId();
        System.runAs(ratingUser()) {
            RJA_RiskAssessmentController.Assessment result = RJA_RiskAssessmentController.saveAssessment(acctId, 'Likely', 'Med/High');
            Assert.isNotNull(result.partyProfileId);
            Assert.areEqual('Likely', result.likelihood);
            Assert.areEqual('Med/High', result.impact);
            Assert.areEqual('High', result.rating);

            // Profile is named after the account.
            Assert.areEqual('Risk Test Account', [SELECT Name FROM PartyProfile WHERE Id = :result.partyProfileId].Name);
        }
    }

    @IsTest
    static void saveUpdatesExistingProfile() {
        Id acctId = accountId();
        System.runAs(ratingUser()) {
            Id firstId = RJA_RiskAssessmentController.saveAssessment(acctId, 'Rare', 'Low').partyProfileId;
            RJA_RiskAssessmentController.Assessment second = RJA_RiskAssessmentController.saveAssessment(acctId, 'Frequent', 'High');
            Assert.areEqual(firstId, second.partyProfileId, 'Same profile reused');
            Assert.areEqual('High', second.rating);
            Assert.areEqual(1, [SELECT COUNT() FROM PartyProfile WHERE AccountId = :acctId]);
            Assert.areEqual('High', RJA_RiskAssessmentController.getAssessment(acctId, true).rating);
        }
    }

    @IsTest
    static void aiSummaryIsReturned() {
        Id acctId = accountId();
        System.runAs(ratingUser()) {
            Id profileId = RJA_RiskAssessmentController.saveAssessment(acctId, 'Rare', 'Low').partyProfileId;
            update new PartyProfile(Id = profileId, rja_airisksummary__c = 'Summary text');
            Assert.areEqual('Summary text', RJA_RiskAssessmentController.getAssessment(acctId, true).aiSummary);
        }
    }

    @IsTest
    static void aiSummaryIsHiddenUnlessRequested() {
        Id acctId = accountId();
        System.runAs(ratingUser()) {
            Id profileId = RJA_RiskAssessmentController.saveAssessment(acctId, 'Rare', 'Low').partyProfileId;
            update new PartyProfile(Id = profileId, rja_airisksummary__c = 'Summary text');
            Assert.isNull(RJA_RiskAssessmentController.getAssessment(acctId, false).aiSummary);
            Assert.isNull(RJA_RiskAssessmentController.getAssessment(acctId, null).aiSummary);
        }
    }

    @IsTest
    static void defaultMatrixFlagIsReported() {
        Id acctId = accountId();
        System.runAs(ratingUser()) {
            // No decision matrix exists in the test context, so the built-in table is in use.
            Assert.isTrue(RJA_RiskAssessmentController.getAssessment(acctId, false).usingDefaultMatrix);
        }
    }

    @IsTest
    static void lastChangeIsReturnedWithTheAssessment() {
        Id acctId = accountId();
        System.runAs(ratingUser()) {
            Id profileId = RJA_RiskAssessmentController.saveAssessment(acctId, 'Rare', 'Low').partyProfileId;
            RJA_RiskHistoryService.mockHistory = new List<Map<String, Object>>{
                RJA_TestDataFactory.buildHistoryRow('rja_riskrating__c', 'Medium', 'Low', Datetime.now(), UserInfo.getUserId(), 'Pat Analyst')
            };
            RJA_RiskHistoryService.ChangeSet change = RJA_RiskAssessmentController.getAssessment(acctId, false).lastChange;
            Assert.areEqual('Pat Analyst', change.changedBy);
            Assert.areEqual(profileId, [SELECT Id FROM PartyProfile WHERE AccountId = :acctId].Id);
        }
    }

    @IsTest
    static void revertPutsOldValuesBack() {
        Id acctId = accountId();
        System.runAs(ratingUser()) {
            RJA_RiskAssessmentController.saveAssessment(acctId, 'Rare', 'Low');
            Datetime changedAt = Datetime.now();
            // Pretend likelihood has gone Frequent -> Possible -> Rare and the rating High -> Low since the start.
            RJA_RiskHistoryService.mockHistory = new List<Map<String, Object>>{
                RJA_TestDataFactory.buildHistoryRow('rja_risklikelihood__c', 'Frequent', 'Possible', changedAt.addDays(-1), UserInfo.getUserId(), 'Pat'),
                RJA_TestDataFactory.buildHistoryRow('rja_risklikelihood__c', 'Possible', 'Rare', changedAt, UserInfo.getUserId(), 'Pat'),
                RJA_TestDataFactory.buildHistoryRow('rja_riskrating__c', 'High', 'Low', changedAt, UserInfo.getUserId(), 'Pat')
            };

            RJA_RiskAssessmentController.Assessment result = RJA_RiskAssessmentController.revertLastChange(acctId);

            Assert.areEqual('Frequent', result.likelihood);
            Assert.areEqual('Low', result.impact, 'Untouched field is unchanged');
            // The rating was restored explicitly; the matrix would have said Med/High.
            Assert.areEqual('High', result.rating);
        }
    }

    @IsTest
    static void revertWithoutHistoryIsRejected() {
        Id acctId = accountId();
        System.runAs(ratingUser()) {
            // No profile at all.
            try {
                RJA_RiskAssessmentController.revertLastChange(acctId);
                Assert.fail('Expected an AuraHandledException');
            } catch (AuraHandledException e) {
                Assert.isTrue(e.getMessage().contains('no change to revert'));
            }
            // Profile exists but has no history rows.
            RJA_RiskAssessmentController.saveAssessment(acctId, 'Rare', 'Low');
            try {
                RJA_RiskAssessmentController.revertLastChange(acctId);
                Assert.fail('Expected an AuraHandledException');
            } catch (AuraHandledException e) {
                Assert.isTrue(e.getMessage().contains('no change to revert'));
            }
        }
    }

    @IsTest
    static void generateAiSummaryCreatesProfileAndStoresText() {
        Id acctId = accountId();
        RJA_AiSummaryService.runner = new FixedRunner('Generated summary');
        System.runAs(ratingUser()) {
            RJA_RiskAssessmentController.Assessment result = RJA_RiskAssessmentController.generateAiSummary(acctId);
            Assert.areEqual('Generated summary', result.aiSummary);
            Assert.areEqual('Generated summary', [SELECT rja_airisksummary__c FROM PartyProfile WHERE AccountId = :acctId].rja_airisksummary__c);
            // Generating a second time reuses the same profile.
            RJA_AiSummaryService.runner = new FixedRunner('Second summary');
            RJA_RiskAssessmentController.generateAiSummary(acctId);
            Assert.areEqual(1, [SELECT COUNT() FROM PartyProfile WHERE AccountId = :acctId]);
        }
    }

    @IsTest
    static void blankOrDashValuesAreAccepted() {
        Id acctId = accountId();
        System.runAs(ratingUser()) {
            RJA_RiskAssessmentController.Assessment result = RJA_RiskAssessmentController.saveAssessment(acctId, '-', null);
            Assert.areEqual('-', result.rating);
        }
    }

    @IsTest
    static void invalidValuesAreRejected() {
        Id acctId = accountId();
        System.runAs(ratingUser()) {
            try {
                RJA_RiskAssessmentController.saveAssessment(acctId, 'Sometimes', 'Low');
                Assert.fail('Expected an AuraHandledException');
            } catch (AuraHandledException e) {
                Assert.isTrue(e.getMessage().contains('Invalid value'));
            }
        }
    }

    @IsTest
    static void missingAccountIsRejected() {
        // A well-formed Account Id that does not exist.
        Id missing = Id.valueOf(Account.SObjectType.getDescribe().getKeyPrefix() + '000000000000');
        System.runAs(ratingUser()) {
            try {
                RJA_RiskAssessmentController.saveAssessment(missing, 'Rare', 'Low');
                Assert.fail('Expected an AuraHandledException');
            } catch (AuraHandledException e) {
                Assert.isTrue(e.getMessage().contains('Account not found'));
            }
        }
    }

    @IsTest
    static void userWithoutPermissionSetCannotSave() {
        User noAccess = RJA_TestDataFactory.createRatingUser(false);
        Id acctId = accountId();
        Boolean blocked = false;
        System.runAs(noAccess) {
            try {
                RJA_RiskAssessmentController.saveAssessment(acctId, 'Rare', 'Low');
            } catch (Exception e) {
                blocked = true;
            }
        }
        Assert.isTrue(blocked, 'Field/object security must be enforced');
    }

    @IsTest
    static void saveFailureIsReportedAsAuraError() {
        Id acctId = accountId();
        System.runAs(ratingUser()) {
            RJA_RiskAssessmentController.simulateSaveFailure = true;
            try {
                RJA_RiskAssessmentController.saveAssessment(acctId, 'Rare', 'Low');
                Assert.fail('Expected an AuraHandledException');
            } catch (AuraHandledException e) {
                Assert.isTrue(e.getMessage().contains('Simulated save failure'));
            }
        }
    }

    @IsTest
    static void permissionSetAloneGrantsFieldAccessIncludingManualRatingEdits() {
        // The rating user is an admin profile, which has object access but no access to the new
        // fields, so everything below depends on the LabRJARiskRating permission set.
        // (A truly minimal profile cannot be used: Party Profile access comes from licences
        // that cannot be assigned in a unit test.)
        Id acctId = accountId();
        System.runAs(ratingUser()) {
            RJA_RiskAssessmentController.Assessment saved = RJA_RiskAssessmentController.saveAssessment(acctId, 'Likely', 'Medium');
            Assert.areEqual('Med/High', saved.rating);
            // Users may edit the rating by hand; nothing in the permission set blocks it.
            update new PartyProfile(Id = saved.partyProfileId, rja_riskrating__c = 'Low');
            Assert.areEqual('Low', RJA_RiskAssessmentController.getAssessment(acctId, false).rating);
        }
    }

    @IsTest
    static void ratingMatrixHas25Entries() {
        System.runAs(ratingUser()) {
            Assert.areEqual(25, RJA_RiskAssessmentController.getRatingMatrix().size());
        }
    }
}
