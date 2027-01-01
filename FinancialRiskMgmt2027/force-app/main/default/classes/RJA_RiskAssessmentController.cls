/**
 * Apex controller for the rjaRiskAssessment Lightning web component.
 *
 * The component lives on an Account. The risk data lives on the Account's
 * PartyProfile, so this class finds (or creates) that profile and saves
 * changes to it. The Risk Rating itself is never set here - saving the profile
 * fires RJA_PartyProfileTrigger, which looks the rating up in the decision
 * matrix. We simply re-read the record afterwards.
 *
 * If an Account somehow has more than one profile, the oldest is used (the
 * Set Risk Rating flow sorts the same way).
 */
public with sharing class RJA_RiskAssessmentController {

    // Lets a unit test force the DML error path, which is hard to trigger with valid data.
    @TestVisible
    private static Boolean simulateSaveFailure = false;

    /** Payload returned to the LWC. */
    public class Assessment {
        @AuraEnabled public Id partyProfileId;
        @AuraEnabled public String impact;
        @AuraEnabled public String likelihood;
        @AuraEnabled public String rating;
        @AuraEnabled public String aiSummary;
        /** The most recent change to likelihood / impact / rating, for the notification banner. */
        @AuraEnabled public RJA_RiskHistoryService.ChangeSet lastChange;
        /** True when the decision matrix could not be read and default ratings are in use. */
        @AuraEnabled public Boolean usingDefaultMatrix;
    }

    /**
     * Current assessment for the account. Cacheable so the component can use @wire and refreshApex.
     *
     * @param includeAiSummary the component's "Show AI summary" setting; the summary is only
     *        sent to the browser when it is on. (This keeps the payload lean; field-level
     *        security on rja_airisksummary__c is what actually restricts access.)
     */
    @AuraEnabled(cacheable=true)
    public static Assessment getAssessment(Id accountId, Boolean includeAiSummary) {
        return toAssessment(findProfile(accountId), includeAiSummary == true);
    }

    /** Heat map data (from the decision matrix). */
    @AuraEnabled(cacheable=true)
    public static List<RJA_RiskRatingService.MatrixEntry> getRatingMatrix() {
        return RJA_RiskRatingService.getMatrixEntries();
    }

    /**
     * Saves likelihood and impact to the account's PartyProfile, creating it if needed,
     * and returns the refreshed assessment including the rating set by the trigger.
     */
    @AuraEnabled
    public static Assessment saveAssessment(Id accountId, String likelihood, String impact) {
        validate(likelihood, RJA_RiskRatingService.LIKELIHOODS);
        validate(impact, RJA_RiskRatingService.IMPACTS);

        PartyProfile profile = findOrBuildProfile(accountId);
        profile.rja_risklikelihood__c = likelihood;
        profile.rja_riskimpact__c = impact;
        save(profile);

        // Re-read: the trigger has populated the rating.
        return toAssessment(findProfile(accountId), false);
    }

    /**
     * Puts likelihood, impact and rating back to what they were before the last change.
     * The values come from field history on the server, never from the browser.
     */
    @AuraEnabled
    public static Assessment revertLastChange(Id accountId) {
        PartyProfile profile = findProfile(accountId);
        RJA_RiskHistoryService.ChangeSet change = profile == null ? null : RJA_RiskHistoryService.getLastChange(profile.Id);
        if (change == null) {
            throw auraError('There is no change to revert.');
        }
        // The trigger leaves the rating alone when it is changed in the same save.
        RJA_RiskHistoryService.applyOldValues(profile, change);
        save(profile);
        return toAssessment(findProfile(accountId), false);
    }

    /**
     * Runs the AI summary prompt for the account and stores the result on the Party Profile.
     */
    @AuraEnabled
    public static Assessment generateAiSummary(Id accountId) {
        PartyProfile profile = findOrBuildProfile(accountId);
        profile.rja_airisksummary__c = RJA_AiSummaryService.generate(accountId);
        save(profile);
        return toAssessment(findProfile(accountId), true);
    }

    // ---------------------------------------------------------------------
    // Helpers
    // ---------------------------------------------------------------------

    private static void save(PartyProfile profile) {
        try {
            if (simulateSaveFailure) {
                throw new DmlException('Simulated save failure');
            }
            // User mode so object and field security are enforced for the running user.
            Database.upsert(profile, AccessLevel.USER_MODE);
        } catch (DmlException e) {
            throw auraError(e.getMessage());
        }
    }

    /** AuraHandledException only shows its text to the client (and in tests) if the message is set explicitly. */
    private static AuraHandledException auraError(String message) {
        AuraHandledException error = new AuraHandledException(message);
        error.setMessage(message);
        return error;
    }

    private static PartyProfile findOrBuildProfile(Id accountId) {
        PartyProfile profile = findProfile(accountId);
        return profile != null ? profile : new PartyProfile(AccountId = accountId, Name = accountName(accountId));
    }

    private static PartyProfile findProfile(Id accountId) {
        List<PartyProfile> profiles = [
            SELECT Id, rja_riskimpact__c, rja_risklikelihood__c, rja_riskrating__c, rja_airisksummary__c
            FROM PartyProfile
            WHERE AccountId = :accountId
            WITH USER_MODE
            ORDER BY CreatedDate ASC, Id ASC
            LIMIT 1
        ];
        return profiles.isEmpty() ? null : profiles[0];
    }

    private static String accountName(Id accountId) {
        List<Account> accounts = [SELECT Name FROM Account WHERE Id = :accountId WITH USER_MODE LIMIT 1];
        if (accounts.isEmpty()) {
            throw auraError('Account not found or you do not have access to it.');
        }
        return accounts[0].Name;
    }

    /** Only accept values that exist in the matrix (a blank/"-" means "not yet assessed"). */
    private static void validate(String value, List<String> allowed) {
        if (String.isBlank(value) || value == RJA_RiskRatingService.NONE) {
            return;
        }
        if (!allowed.contains(value)) {
            throw auraError('Invalid value: ' + value);
        }
    }

    private static Assessment toAssessment(PartyProfile profile, Boolean includeAiSummary) {
        Assessment result = new Assessment();
        // No profile yet: report the neutral defaults so the LWC can render.
        result.impact = profile == null ? RJA_RiskRatingService.NONE : profile.rja_riskimpact__c;
        result.likelihood = profile == null ? RJA_RiskRatingService.NONE : profile.rja_risklikelihood__c;
        result.rating = profile == null ? RJA_RiskRatingService.NONE : profile.rja_riskrating__c;
        result.usingDefaultMatrix = RJA_RiskRatingService.isUsingDefaults();
        if (profile != null) {
            result.partyProfileId = profile.Id;
            result.lastChange = RJA_RiskHistoryService.getLastChange(profile.Id);
            if (includeAiSummary) {
                result.aiSummary = profile.rja_airisksummary__c;
            }
        }
        return result;
    }
}
