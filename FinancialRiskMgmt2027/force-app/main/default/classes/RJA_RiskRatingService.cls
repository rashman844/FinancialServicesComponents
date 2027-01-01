/**
 * Resolves a Risk Rating from a Risk Impact and a Risk Likelihood.
 *
 * The source of truth is the Business Rules Engine decision matrix
 * "Financial Risk Rating Matrix" (rja_finriskratingmatrix) so a risk team can
 * change ratings in Setup without a deployment. The matrix is read once per
 * transaction and cached in a static map.
 *
 * Fall back: if the matrix is missing, disabled or the Business Rules Engine
 * objects are not available in the org, the built-in table below (which mirrors
 * the matrix as shipped) is used so records are never saved with a blank rating.
 *
 * The matrix objects are queried with dynamic SOQL on purpose: it keeps this
 * class compiling in orgs that do not have the Business Rules Engine switched on.
 */
public with sharing class RJA_RiskRatingService {

    public static final String MATRIX_API_NAME = 'rja_finriskratingmatrix';
    public static final String NONE = '-';

    /** Picklist values, in display order. Used by the LWC and the tests. */
    public static final List<String> IMPACTS = new List<String>{ 'Low', 'Low/Med', 'Medium', 'Med/High', 'High' };
    public static final List<String> LIKELIHOODS = new List<String>{ 'Rare', 'Unlikely', 'Possible', 'Likely', 'Frequent' };

    // Cached for the life of the transaction.
    @TestVisible
    private static Map<String, String> matrixCache;

    // True when the decision matrix could not be read and the built-in table is in use.
    private static Boolean usingDefaults = false;

    // Tests cannot create decision matrices (the platform blocks it), so they inject rows here instead.
    @TestVisible
    private static List<SObject> mockMatrixRows;

    /** One cell of the matrix, shaped for the LWC heat map. */
    public class MatrixEntry {
        @AuraEnabled public String impact;
        @AuraEnabled public String likelihood;
        @AuraEnabled public String rating;

        public MatrixEntry(String impact, String likelihood, String rating) {
            this.impact = impact;
            this.likelihood = likelihood;
            this.rating = rating;
        }
    }

    /**
     * Sets rja_riskrating__c on each record from its impact and likelihood.
     * Works on the in-memory records, so call it from a before trigger or before your own DML.
     */
    public static void applyRatings(List<PartyProfile> profiles) {
        Map<String, String> matrix = getMatrix();
        for (PartyProfile profile : profiles) {
            profile.rja_riskrating__c = lookup(matrix, profile.rja_riskimpact__c, profile.rja_risklikelihood__c);
        }
    }

    /** True when ratings are coming from the built-in table instead of the decision matrix. */
    public static Boolean isUsingDefaults() {
        getMatrix();
        return usingDefaults;
    }

    /** Convenience single lookup, e.g. for the LWC. */
    public static String getRating(String impact, String likelihood) {
        return lookup(getMatrix(), impact, likelihood);
    }

    /** Every impact/likelihood combination with its rating, for rendering the heat map. */
    public static List<MatrixEntry> getMatrixEntries() {
        Map<String, String> matrix = getMatrix();
        List<MatrixEntry> entries = new List<MatrixEntry>();
        for (String impact : IMPACTS) {
            for (String likelihood : LIKELIHOODS) {
                entries.add(new MatrixEntry(impact, likelihood, lookup(matrix, impact, likelihood)));
            }
        }
        return entries;
    }

    // ---------------------------------------------------------------------
    // Matrix loading
    // ---------------------------------------------------------------------

    private static String lookup(Map<String, String> matrix, String impact, String likelihood) {
        String rating = matrix.get(key(impact, likelihood));
        return String.isBlank(rating) ? NONE : rating;
    }

    private static String key(String impact, String likelihood) {
        return (String.isBlank(impact) ? NONE : impact) + '|' + (String.isBlank(likelihood) ? NONE : likelihood);
    }

    @TestVisible
    private static Map<String, String> getMatrix() {
        if (matrixCache == null) {
            Map<String, String> fromEngine = loadFromRulesEngine();
            usingDefaults = fromEngine.isEmpty();
            matrixCache = usingDefaults ? defaultMatrix() : fromEngine;
            if (usingDefaults) {
                // Visible in debug logs and surfaced to users by the LWC so a broken matrix is noticed.
                System.debug(LoggingLevel.WARN, 'RJA_RiskRatingService: using the built-in default matrix.');
            }
        }
        return matrixCache;
    }

    /**
     * Reads the enabled rows of the decision matrix in a single query.
     * Each row stores its columns as JSON, e.g. {"Impact":"Low"} / {"Rating":"Low"}.
     * Returns an empty map when the matrix is not available.
     */
    private static Map<String, String> loadFromRulesEngine() {
        Map<String, String> result = new Map<String, String>();
        try {
            List<SObject> rows = mockMatrixRows != null ? mockMatrixRows : queryMatrixRows();
            for (SObject row : rows) {
                Map<String, Object> input = (Map<String, Object>) JSON.deserializeUntyped((String) row.get('InputData'));
                Map<String, Object> output = (Map<String, Object>) JSON.deserializeUntyped((String) row.get('OutputData'));
                result.put(key((String) input.get('Impact'), (String) input.get('Likelihood')), (String) output.get('Rating'));
            }
        } catch (Exception e) {
            // Object not available, bad JSON, etc. - log it and let the caller use the default table.
            System.debug(LoggingLevel.WARN, 'RJA_RiskRatingService: decision matrix unavailable, using defaults. ' + e.getMessage());
            result.clear();
        }
        return result;
    }

    /**
     * One query for every enabled row of the matrix. System mode: the matrix is
     * configuration, so users should not need access to the Business Rules Engine objects.
     */
    private static List<SObject> queryMatrixRows() {
        return Database.queryWithBinds(
            'SELECT InputData, OutputData FROM CalculationMatrixRow '
                + 'WHERE CalculationMatrixVersion.CalculationMatrix.UniqueName = :matrixName '
                + 'AND CalculationMatrixVersion.IsEnabled = true',
            new Map<String, Object>{ 'matrixName' => MATRIX_API_NAME },
            AccessLevel.SYSTEM_MODE
        );
    }

    /**
     * Built-in copy of the matrix. Rows follow IMPACTS order, columns follow LIKELIHOODS (Rare to Frequent).
     */
    @TestVisible
    private static Map<String, String> defaultMatrix() {
        List<List<String>> grid = new List<List<String>>{
            new List<String>{ 'Low',     'Low',     'Low/Med',  'Low/Med',  'Med/High' },
            new List<String>{ 'Low',     'Low',     'Low/Med',  'Med/High', 'Med/High' },
            new List<String>{ 'Low',     'Low/Med', 'Med/High', 'Med/High', 'High' },
            new List<String>{ 'Low/Med', 'Low/Med', 'Med/High', 'High',     'High' },
            new List<String>{ 'Low/Med', 'Med/High', 'High',    'High',     'High' }
        };
        Map<String, String> matrix = new Map<String, String>{ key(NONE, NONE) => NONE };
        for (Integer i = 0; i < IMPACTS.size(); i++) {
            for (Integer j = 0; j < LIKELIHOODS.size(); j++) {
                matrix.put(key(IMPACTS[i], LIKELIHOODS[j]), grid[i][j]);
            }
        }
        return matrix;
    }
}
