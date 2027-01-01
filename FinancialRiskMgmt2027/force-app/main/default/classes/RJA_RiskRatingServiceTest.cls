/**
 * Tests for RJA_RiskRatingService: default table, decision matrix lookup and fall back.
 */
@IsTest
private class RJA_RiskRatingServiceTest {

    // Impact rows x Likelihood columns (Rare..Frequent), as agreed with the risk team.
    private static final Map<String, List<String>> EXPECTED = new Map<String, List<String>>{
        'Low'      => new List<String>{ 'Low', 'Low', 'Low/Med', 'Low/Med', 'Med/High' },
        'Low/Med'  => new List<String>{ 'Low', 'Low', 'Low/Med', 'Med/High', 'Med/High' },
        'Medium'   => new List<String>{ 'Low', 'Low/Med', 'Med/High', 'Med/High', 'High' },
        'Med/High' => new List<String>{ 'Low/Med', 'Low/Med', 'Med/High', 'High', 'High' },
        'High'     => new List<String>{ 'Low/Med', 'Med/High', 'High', 'High', 'High' }
    };

    @IsTest
    static void defaultTableMatchesAgreedMatrix() {
        // No matrix exists in the test context, so this exercises the built-in table.
        for (String impact : RJA_RiskRatingService.IMPACTS) {
            for (Integer i = 0; i < RJA_RiskRatingService.LIKELIHOODS.size(); i++) {
                String likelihood = RJA_RiskRatingService.LIKELIHOODS[i];
                Assert.areEqual(EXPECTED.get(impact)[i], RJA_RiskRatingService.getRating(impact, likelihood),
                    impact + ' / ' + likelihood);
            }
        }
    }

    @IsTest
    static void unsetOrPartialValuesGiveDash() {
        Assert.areEqual('-', RJA_RiskRatingService.getRating('-', '-'));
        Assert.areEqual('-', RJA_RiskRatingService.getRating(null, null));
        Assert.areEqual('-', RJA_RiskRatingService.getRating('High', '-'));
        Assert.areEqual('-', RJA_RiskRatingService.getRating('Unknown', 'Rare'));
    }

    @IsTest
    static void matrixEntriesCoverEveryCombination() {
        List<RJA_RiskRatingService.MatrixEntry> entries = RJA_RiskRatingService.getMatrixEntries();
        Assert.areEqual(25, entries.size());
        Assert.areEqual('High', entries[24].rating, 'High impact / Frequent');
    }

    @IsTest
    static void applyRatingsUpdatesInMemoryRecords() {
        List<PartyProfile> profiles = new List<PartyProfile>{
            RJA_TestDataFactory.buildProfile(null, 'Medium', 'Frequent'),
            RJA_TestDataFactory.buildProfile(null, null, null)
        };
        RJA_RiskRatingService.applyRatings(profiles);
        Assert.areEqual('High', profiles[0].rja_riskrating__c);
        Assert.areEqual('-', profiles[1].rja_riskrating__c);
    }

    @IsTest
    static void decisionMatrixTakesPrecedenceOverDefaults() {
        if (!RJA_TestDataFactory.matrixObjectsAvailable()) {
            return; // Business Rules Engine not available in this org.
        }
        // Deliberately unusual rating so we know the value came from the engine.
        RJA_RiskRatingService.mockMatrixRows = new List<SObject>{
            RJA_TestDataFactory.buildMatrixRow('Low|Rare|High'),
            RJA_TestDataFactory.buildMatrixRow('-|-|-')
        };
        Assert.areEqual('High', RJA_RiskRatingService.getRating('Low', 'Rare'));
        // Not in the matrix, so no rating (the defaults are not mixed in).
        Assert.areEqual('-', RJA_RiskRatingService.getRating('Low', 'Likely'));
    }

    @IsTest
    static void badMatrixDataFallsBackToDefaults() {
        if (!RJA_TestDataFactory.matrixObjectsAvailable()) {
            return;
        }
        // Two-part rule => output is not valid JSON, so the whole matrix is ignored.
        RJA_RiskRatingService.mockMatrixRows = new List<SObject>{ RJA_TestDataFactory.buildMatrixRow('Low|Rare') };
        Assert.areEqual('Low', RJA_RiskRatingService.getRating('Low', 'Rare'));
        Assert.areEqual('High', RJA_RiskRatingService.getRating('High', 'Likely'));
    }

    @IsTest
    static void emptyMatrixFallsBackToDefaults() {
        RJA_RiskRatingService.mockMatrixRows = new List<SObject>();
        Assert.areEqual('High', RJA_RiskRatingService.getRating('High', 'Likely'));
    }

    @IsTest
    static void matrixIsCachedForTheTransaction() {
        String first = RJA_RiskRatingService.getRating('Low', 'Rare');
        Integer queriesBefore = Limits.getQueries();
        String second = RJA_RiskRatingService.getRating('High', 'Frequent');
        Assert.areEqual(queriesBefore, Limits.getQueries(), 'No further queries once cached');
        Assert.areEqual('Low', first);
        Assert.areEqual('High', second);
    }
}
