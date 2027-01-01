/**
 * Reads Party Profile field history for the risk fields so the LWC can show
 * what has changed since the beginning and offer to put the original values back.
 *
 * "Original" is the value before the FIRST recorded change to that field (the old value of
 * its earliest history row); "current" is the value after the LAST change. A field whose
 * value ended up back where it started counts as unchanged. Who/when describes the most
 * recent change among the fields that did change.
 */
public with sharing class RJA_RiskHistoryService {

    /** Tracked fields we report on, in display order. */
    private static final List<String> FIELDS = new List<String>{
        'rja_risklikelihood__c', 'rja_riskimpact__c', 'rja_riskrating__c'
    };
    /** Field name history uses for the row logged when the record is created. */
    private static final String CREATED = 'created';
    private static final Map<String, String> LABELS = new Map<String, String>{
        'rja_risklikelihood__c' => 'Risk Likelihood',
        'rja_riskimpact__c' => 'Risk Impact',
        'rja_riskrating__c' => 'Risk Rating'
    };

    private static final List<String> QUERY_FIELDS = new List<String>{
        'rja_risklikelihood__c', 'rja_riskimpact__c', 'rja_riskrating__c', 'created'
    };

    // History rows cannot be written by tests, so they inject them here. Rows are plain maps
    // (the same shape as JSON-serialised PartyProfileHistory records).
    @TestVisible
    private static List<Map<String, Object>> mockHistory;

    public class ChangeItem {
        @AuraEnabled public String field;
        @AuraEnabled public String label;
        @AuraEnabled public String oldValue;
        @AuraEnabled public String newValue;
    }

    public class ChangeSet {
        @AuraEnabled public String changedBy;
        @AuraEnabled public Datetime changedAt;
        @AuraEnabled public List<ChangeItem> items = new List<ChangeItem>();
    }

    /**
     * The net change to likelihood, impact and rating since their first recorded change,
     * or null if none of them differs from its original value.
     */
    public static ChangeSet getLastChange(Id partyProfileId) {
        List<Map<String, Object>> rows = mockHistory != null ? mockHistory : queryHistory(partyProfileId);

        // The insert itself is logged as a "created" row, and the trigger's first rating calculation
        // shows up as a change in that same transaction. That is setup, not a user change, so
        // anything stamped with the creation time is ignored.
        Set<Object> creationTimes = new Set<Object>();
        for (Map<String, Object> row : rows) {
            if (row.get('Field') == CREATED) {
                creationTimes.add(row.get('CreatedDate'));
            }
        }

        // Rows are oldest first. Keep the first old value and the last new value for each field,
        // and remember where the last row for each field sat so we can tell which was most recent.
        Map<String, ChangeItem> byField = new Map<String, ChangeItem>();
        Map<String, Integer> lastRowIndex = new Map<String, Integer>();
        for (Integer i = 0; i < rows.size(); i++) {
            String field = (String) rows[i].get('Field');
            if (!FIELDS.contains(field) || creationTimes.contains(rows[i].get('CreatedDate'))) {
                continue;
            }
            ChangeItem item = byField.get(field);
            if (item == null) {
                item = new ChangeItem();
                item.field = field;
                item.label = LABELS.get(field);
                item.oldValue = valueOf(rows[i].get('OldValue'));
                byField.put(field, item);
            }
            item.newValue = valueOf(rows[i].get('NewValue'));
            lastRowIndex.put(field, i);
        }

        ChangeSet result = new ChangeSet();
        Integer newestIndex = -1;
        for (String field : FIELDS) {
            ChangeItem item = byField.get(field);
            if (item != null && normalise(item.oldValue) != normalise(item.newValue)) {
                result.items.add(item);
                newestIndex = Math.max(newestIndex, lastRowIndex.get(field));
            }
        }
        if (result.items.isEmpty()) {
            return null;
        }

        Map<String, Object> newest = rows[newestIndex];
        result.changedAt = (Datetime) JSON.deserialize('"' + newest.get('CreatedDate') + '"', Datetime.class);
        Map<String, Object> createdBy = (Map<String, Object>) newest.get('CreatedBy');
        result.changedBy = createdBy == null ? null : (String) createdBy.get('Name');
        return result;
    }

    /**
     * Puts the old values from a change back onto the profile (in memory; the caller saves).
     * Empty old values become "-", the picklist default.
     */
    public static void applyOldValues(PartyProfile profile, ChangeSet change) {
        for (ChangeItem item : change.items) {
            profile.put(item.field, String.isBlank(item.oldValue) ? RJA_RiskRatingService.NONE : item.oldValue);
        }
    }

    /**
     * Oldest first. The records are converted to maps so real and test data share one code path.
     */
    private static List<Map<String, Object>> queryHistory(Id partyProfileId) {
        List<PartyProfileHistory> rows = [
            SELECT Field, OldValue, NewValue, CreatedDate, CreatedById, CreatedBy.Name
            FROM PartyProfileHistory
            WHERE PartyProfileId = :partyProfileId AND Field IN :QUERY_FIELDS
            WITH USER_MODE
            ORDER BY CreatedDate ASC, Id ASC
            LIMIT 2000
        ];
        List<Map<String, Object>> result = new List<Map<String, Object>>();
        for (Object raw : (List<Object>) JSON.deserializeUntyped(JSON.serialize(rows))) {
            result.add((Map<String, Object>) raw);
        }
        return result;
    }

    /** Empty and "-" mean the same thing: not set. */
    private static String normalise(String value) {
        return String.isBlank(value) ? RJA_RiskRatingService.NONE : value;
    }

    private static String valueOf(Object value) {
        return value == null ? null : String.valueOf(value);
    }
}
