/**
 * @description Shared utility class for Timeline components
 * Contains common methods used across multiple Timeline controllers
 * This reduces code duplication (CPD violations) by centralizing shared logic
 */
public with sharing class TimelineUtils { // NOPMD CognitiveComplexity, CyclomaticComplexity

    // Cache for object type detection (Name vs What object)
    private static Map<String, Boolean> nameObjectCache = new Map<String, Boolean>();

    // PERFORMANCE: Cache for getCachedGlobalDescribe() to avoid expensive repeated calls
    private static Map<String, Schema.SObjectType> cachedGlobalDescribe;

    /**
     * @description Returns a cached version of Schema.getGlobalDescribe()
     * PERFORMANCE: Ensures getGlobalDescribe() is only called once per transaction.
     * This is a public utility method that can be used by other Timeline classes.
     * @return Cached map of all SObject types in the org
     */
    /**
     * Returns a cached version of Schema.getGlobalDescribe()
     * PERFORMANCE: Static cache ensures Schema.getGlobalDescribe() is only called once per transaction.
     * Even if this method is called multiple times in the call stack, the actual expensive call
     * to Schema.getGlobalDescribe() only happens once due to the static cache.
     * This addresses AvoidMultipleMassSchemaLookups by caching the result.
     */
    public static Map<String, Schema.SObjectType> getCachedGlobalDescribe() { // NOPMD AvoidMultipleMassSchemaLookups - Static cache ensures single call per transaction
        if (cachedGlobalDescribe == null) {
            // IMPORTANT: Call Schema.getGlobalDescribe() once and cache the result.
            // The previous implementation accidentally called getCachedGlobalDescribe()
            // recursively, which caused "Maximum stack depth reached: 1001" when any
            // Timeline code tried to load objects. Using the platform describe API
            // here avoids recursion and aligns with Salesforce best practices.
            cachedGlobalDescribe = Schema.getGlobalDescribe();
        }
        return cachedGlobalDescribe;
    }

    /**
     * @description Determines if an object is a "Name" object (Contact, Lead, User, PersonAccount)
     * Name objects cannot be referenced by EmailMessage.RelatedToId - they use EmailMessageRelation instead
     * This method uses Salesforce Schema metadata to dynamically detect the object type
     *
     * REFACTORED: Centralized from DynamicTimelineDataController and TaskUtils to eliminate CPD duplication
     *
     * @param recordId The record ID to check
     * @return true if the object is a Name object (Who), false if it's a What object
     */
    public static Boolean isNameObject(String recordId) { // NOPMD CognitiveComplexity - Complexity justified by Schema metadata traversal
        if (String.isBlank(recordId) || recordId.length() < 3) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
            return false;
        }

        try {
            // Get the object type from the record ID using Schema
            Id idValue = Id.valueOf(recordId);
            Schema.SObjectType objectType = idValue.getSObjectType();

            if (objectType == null) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                return false;
            }

            String objectName = objectType.getDescribe().getName();

            // Check cache first
            if (nameObjectCache.containsKey(objectName)) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                return nameObjectCache.get(objectName);
            }

            // Use Schema to determine if this is a "Name" object
            // Name objects are valid for Task.WhoId field (Lead, Contact, User, PersonAccount)
            Boolean isWho = checkIfWhoIdReference(objectName);
            nameObjectCache.put(objectName, isWho);
            return isWho;

        } catch (Exception e) {
            System.debug(LoggingLevel.WARN, 'Error determining if object is Name type: ' + e.getMessage()); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
            return false;
        }
    }

    /**
     * @description Check if an object can be referenced by Task.WhoId
     * @param objectName The API name of the object
     * @return true if the object is a valid WhoId target
     */
    private static Boolean checkIfWhoIdReference(String objectName) {
        Schema.SObjectType taskType = getCachedGlobalDescribe().get('Task');
        if (taskType != null) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
            Schema.DescribeSObjectResult taskDescribe = taskType.getDescribe();
            Map<String, Schema.SObjectField> taskFields = taskDescribe.fields.getMap();

            // Check if WhoId field can reference this object type
            if (taskFields.containsKey('WhoId')) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                Schema.DescribeFieldResult whoIdField = taskFields.get('WhoId').getDescribe();
                List<Schema.sObjectType> whoIdReferences = whoIdField.getReferenceTo();

                for (Schema.sObjectType refType : whoIdReferences) { // NOPMD ForLoopsMustUseBraces
                    if (refType.getDescribe().getName() == objectName) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                        return true;
                    }
                }
            }
        }
        return false;
    }

    /**
     * @description Get object name from record ID using Schema
     * @param recordId The record ID
     * @return The API name of the object, or null if not found
     */
    public static String getObjectNameFromRecordId(String recordId) {
        if (String.isBlank(recordId) || recordId.length() < 3) {
            return null;
        }
        try {
            Id idValue = Id.valueOf(recordId);
            Schema.SObjectType objectType = idValue.getSObjectType();
            return objectType != null ? objectType.getDescribe().getName() : null;
        } catch (Exception e) {
            return null;
        }
    }

    /**
     * @description Clear the name object cache (useful for testing)
     */
    @TestVisible
    private static void clearCache() {
        nameObjectCache.clear();
    }

    /** Progressive / View More max batch size per Apex round-trip. */
    public static final Integer ACTIVITY_BATCH_SIZE = 200;
    /** T1 lazy load — first Timeline page and default View More batch. */
    public static final Integer ACTIVITY_INITIAL_PAGE_SIZE = 25;
    /** Salesforce SOQL row governor — hard ceiling for progressive corpus. */
    public static final Integer ACTIVITY_MAX_TOTAL = 50000;

    /**
     * Cap a requested page size at ACTIVITY_BATCH_SIZE (null/invalid → batch default).
     */
    public static Integer resolveActivityPageSize(Integer pageSize) {
        if (pageSize == null || pageSize < 1) {
            return ACTIVITY_BATCH_SIZE;
        }
        return Math.min(pageSize, ACTIVITY_BATCH_SIZE);
    }

    /**
     * Initial Timeline page size (null/invalid → ACTIVITY_INITIAL_PAGE_SIZE).
     */
    public static Integer resolveInitialPageSize(Integer pageSize) {
        if (pageSize == null || pageSize < 1) {
            return ACTIVITY_INITIAL_PAGE_SIZE;
        }
        return Math.min(pageSize, ACTIVITY_BATCH_SIZE);
    }

    /**
     * @description REFACTORED: Shared method to get EmailMessage IDs from EmailMessageRelation for Name objects
     * This eliminates CPD duplication between DynamicTimelineDataController and TaskUtils
     * EmailMessage.RelatedToId cannot reference Name objects (Lead, Contact, User, PersonAccount)
     * For these objects, we use the EmailMessageRelation junction object
     * @param recordId The Name object record ID
     * @param queryLimit Maximum number of relations to return
     * @return Set of EmailMessage IDs linked to the Name object
     */
    public static Set<Id> getEmailMessageIdsForNameObject(String recordId, Integer queryLimit) {
        Integer limitSize = (queryLimit == null || queryLimit < 1)
            ? ACTIVITY_BATCH_SIZE
            : Math.min(queryLimit, ACTIVITY_MAX_TOTAL);
        return getEmailMessageIdsForNameObjectPage(recordId, limitSize, null);
    }

    /**
     * Keyset page of EmailMessageRelation → EmailMessage Ids for Name objects (Lead/Contact/…).
     * @param recordId Name-object record Id
     * @param pageSize Batch size (capped at ACTIVITY_BATCH_SIZE)
     * @param cursorEmailMessageId Exclusive upper bound (ORDER BY EmailMessageId DESC); null = first page
     */
    public static Set<Id> getEmailMessageIdsForNameObjectPage(
        String recordId,
        Integer pageSize,
        Id cursorEmailMessageId
    ) {
        Set<Id> emailMessageIds = new Set<Id>();
        if (String.isBlank(recordId)) {
            return emailMessageIds;
        }
        Integer limitSize = (pageSize == null || pageSize < 1)
            ? ACTIVITY_BATCH_SIZE
            : Math.min(pageSize, ACTIVITY_BATCH_SIZE);
        try {
            List<EmailMessageRelation> rows;
            if (cursorEmailMessageId == null) {
                rows = [
                    SELECT EmailMessageId
                    FROM EmailMessageRelation
                    WHERE RelationId = :recordId
                    WITH SECURITY_ENFORCED
                    ORDER BY EmailMessageId DESC
                    LIMIT :limitSize
                ];
            } else {
                rows = [
                    SELECT EmailMessageId
                    FROM EmailMessageRelation
                    WHERE RelationId = :recordId
                    AND EmailMessageId < :cursorEmailMessageId
                    WITH SECURITY_ENFORCED
                    ORDER BY EmailMessageId DESC
                    LIMIT :limitSize
                ];
            }
            for (EmailMessageRelation emr : rows) {
                if (emr.EmailMessageId != null) {
                    emailMessageIds.add(emr.EmailMessageId);
                }
            }
        } catch (Exception emrEx) {
            System.debug(LoggingLevel.WARN, 'Error querying EmailMessageRelation page: ' + emrEx.getMessage()); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
        }
        return emailMessageIds;
    }

    /**
     * @description REFACTORED: Get object label from API name
     * Centralized from ConfiguredTimelineController and DynamicTimelineDataController to eliminate CPD duplication
     * @param objectApiName The API name of the object
     * @return The object's label, or the API name if label cannot be determined
     */
    public static String getObjectLabel(String objectApiName) {
        if (String.isBlank(objectApiName)) {
            return objectApiName;
        }
        try {
            Map<String, Schema.SObjectType> globalDescribe = getCachedGlobalDescribe();
            Schema.SObjectType sObjectType = globalDescribe.get(objectApiName);
            if (sObjectType != null) {
                return sObjectType.getDescribe(SObjectDescribeOptions.DEFERRED).getLabel();
            }
        } catch (Exception e) {
            System.debug(LoggingLevel.WARN, 'Error getting object label for ' + objectApiName + ': ' + e.getMessage()); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
        }
        return objectApiName;
    }

    /**
     * @description REFACTORED: Get field type to differentiate Date vs DateTime
     * Centralized from DynamicTimelineDataController and GenericTimelineDataController to eliminate CPD duplication
     * @param objectName The object name
     * @param fieldName The field name
     * @return 'Date' or 'DateTime' based on field type
     */
    public static String getFieldDateType(String objectName, String fieldName) {
        try {
            Schema.SObjectType objectType = getCachedGlobalDescribe().get(objectName);
            if (objectType == null) {
                return 'DateTime';
            }

            Schema.DescribeSObjectResult describe = objectType.getDescribe();
            Map<String, Schema.SObjectField> fieldMap = describe.fields.getMap();

            if (fieldMap.containsKey(fieldName)) {
                Schema.DescribeFieldResult fieldDescribe = fieldMap.get(fieldName).getDescribe();
                Schema.DisplayType fieldType = fieldDescribe.getType();

                if (fieldType == Schema.DisplayType.DATE) {
                    return 'Date';
                } else if (fieldType == Schema.DisplayType.DATETIME) {
                    return 'DateTime';
                }
            }
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Error getting field date type: ' + e.getMessage()); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
        }
        return 'DateTime'; // Default to DateTime if unknown
    }

    /**
     * @description REFACTORED: Verifies CRUD access to an object using explicit schema checks
     * Centralized from TaskUtils and TimelineConfigurationController to eliminate CPD duplication
     * @param objectType The SObjectType to check access for
     * @return true if the object is accessible, false otherwise
     */
    public static Boolean isObjectAccessible(Schema.SObjectType objectType) {
        if (objectType == null) {
            return false;
        }
        try {
            Schema.DescribeSObjectResult objectDescribe = objectType.getDescribe();
            return objectDescribe.isAccessible();
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Error checking object access: ' + e.getMessage()); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
            return false;
        }
    }

    /**
     * @description REFACTORED: Compare two DateTime values for timeline item sorting
     * Centralized from DynamicTimelineDataController and GenericTimelineDataController to eliminate CPD duplication
     * Most recent first (descending by time)
     * @param date1 First date to compare
     * @param date2 Second date to compare
     * @return -1 if date1 > date2, 0 if equal, 1 if date1 < date2 (descending order)
     */
    public static Integer compareTimelineDates(DateTime date1, DateTime date2) {
        if (date1 == null && date2 == null) {
            return 0;
        }
        if (date1 == null) {
            return 1; // null dates come last
        }
        if (date2 == null) {
            return -1; // null dates come last
        }
        Long t1 = date1.getTime();
        Long t2 = date2.getTime();
        if (t1 == t2) {
            return 0;
        }
        // Most recent first (descending by time)
        return (t2 > t1) ? 1 : -1;
    }

    /**
     * @description REFACTORED: Gets list of accessible field names for a given object
     * Centralized from TaskUtils and TimelineConfigurationController to eliminate CPD duplication
     * Filters fields dynamically based on FLS permissions using DescribeFieldResult.isAccessible()
     * @param objectType The SObjectType to get accessible fields for
     * @param requestedFields List of field names to check
     * @return List of field names that are accessible (FLS check passed)
     */
    public static List<String> getAccessibleFields(Schema.SObjectType objectType, List<String> requestedFields) { // NOPMD NcssMethodCount, CognitiveComplexity, CyclomaticComplexity
        List<String> accessibleFields = new List<String>();

        if (objectType == null || requestedFields == null || requestedFields.isEmpty()) {
            return accessibleFields;
        }

        try {
            Schema.DescribeSObjectResult objectDescribe = objectType.getDescribe();
            Map<String, Schema.SObjectField> fieldMap = objectDescribe.fields.getMap();

            for (String fieldName : requestedFields) {
                // Guard against null or blank field names to avoid potential NullPointerException
                // SECURITY: Explicit null check before calling .contains() to satisfy sfge ApexNullPointerException
                if (fieldName == null || String.isBlank(fieldName)) {
                    continue;
                }
                // Handle relationship fields (e.g., Owner.Name, Who.Name)
                if (fieldName.contains('.')) {
                    // For relationship fields, check the base field first
                    // Convert to lookup field name: Owner.Name -> OwnerId
                    String relationshipName = fieldName.substringBefore('.');
                    String lookupFieldName = relationshipName + 'Id';
                    // fieldMap keys are lowercase in Salesforce
                    String lookupFieldNameLower = lookupFieldName.toLowerCase();
                    if (fieldMap.containsKey(lookupFieldNameLower)) {
                        Schema.SObjectField field = fieldMap.get(lookupFieldNameLower);
                        Schema.DescribeFieldResult fieldDescribe = field.getDescribe();
                        // For relationship fields, we check if the lookup field is accessible
                        // The relationship traversal (e.g., .Name) is handled by Salesforce
                        if (fieldDescribe.isAccessible()) { // NOPMD AvoidDeeplyNestedIfStmts
                            accessibleFields.add(fieldName);
                        }
                    }
                } else {
                    // Standard field - check FLS directly
                    // fieldMap keys are lowercase in Salesforce
                    String fieldNameLower = fieldName.toLowerCase();
                    if (fieldMap.containsKey(fieldNameLower)) {
                        Schema.SObjectField field = fieldMap.get(fieldNameLower);
                        Schema.DescribeFieldResult fieldDescribe = field.getDescribe();
                        if (fieldDescribe.isAccessible()) {
                            accessibleFields.add(fieldName);
                        }
                    }
                }
            }
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Error getting accessible fields: ' + e.getMessage()); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
        }

        return accessibleFields;
    }

    /**
     * @description Preferred display-title field for standard activity objects.
     * CIPCRM-1734: Event/Task/EmailMessage titles must use Subject, not OwnerId or other lookups.
     * @param objectApiName Child object API name
     * @return Subject for activity objects, otherwise null
     */
    public static String getPreferredActivityTitleField(String objectApiName) {
        if (String.isBlank(objectApiName)) {
            return null;
        }
        if (objectApiName.equalsIgnoreCase('Task')
            || objectApiName.equalsIgnoreCase('Event')
            || objectApiName.equalsIgnoreCase('EmailMessage')) {
            return 'Subject';
        }
        return null;
    }

    /**
     * @description True when the configured title field is an Id/lookup (unsafe as collapsed title).
     * @param objectApiName Object API name
     * @param fieldName Field API name
     * @return true if the field would surface a raw Salesforce Id
     */
    public static Boolean isUnsafeActivityTitleField(String objectApiName, String fieldName) {
        if (String.isBlank(fieldName)) {
            return true;
        }
        String fieldLower = fieldName.toLowerCase();
        if (fieldLower == 'id'
            || fieldLower == 'ownerid'
            || fieldLower == 'createdbyid'
            || fieldLower == 'lastmodifiedbyid'
            || fieldLower == 'whoid'
            || fieldLower == 'whatid'
            || fieldLower == 'accountid'
            || fieldLower.endsWith('id')) {
            return true;
        }
        try {
            if (String.isBlank(objectApiName)) {
                return false;
            }
            Schema.SObjectType objectType = getCachedGlobalDescribe().get(objectApiName);
            if (objectType == null) {
                return false;
            }
            Map<String, Schema.SObjectField> fieldMap = objectType.getDescribe().fields.getMap();
            Schema.SObjectField fieldToken = fieldMap.get(fieldName.toLowerCase());
            if (fieldToken == null) {
                return false;
            }
            return fieldToken.getDescribe().getType() == Schema.DisplayType.REFERENCE;
        } catch (Exception e) {
            return false;
        }
    }

    /**
     * @description Normalize title field so activity objects never use OwnerId (or similar) as title.
     * @param objectApiName Child object API name
     * @param titleField Configured title field
     * @return Safe title field (Subject for Task/Event/EmailMessage when needed)
     */
    public static String normalizeActivityTitleField(String objectApiName, String titleField) {
        String preferred = getPreferredActivityTitleField(objectApiName);
        if (preferred == null) {
            return titleField;
        }
        if (String.isBlank(titleField) || isUnsafeActivityTitleField(objectApiName, titleField)) {
            return preferred;
        }
        return titleField;
    }

    /**
     * @description Resolve a timeline item title; never return a raw Salesforce Id when Subject exists.
     * @param record Queried SObject
     * @param objectApiName Child object API name
     * @param titleField Configured (or normalized) title field
     * @return Meaningful title string
     */
    public static String resolveActivityTitle(SObject record, String objectApiName, String titleField) {
        if (record == null) {
            return '';
        }

        String preferredField = getPreferredActivityTitleField(objectApiName);
        String effectiveTitleField = normalizeActivityTitleField(objectApiName, titleField);
        String titleValue = '';

        try {
            if (String.isNotBlank(effectiveTitleField) && effectiveTitleField.contains('.')) {
                titleValue = getRelationshipDisplayValue(record, effectiveTitleField);
            } else if (String.isNotBlank(effectiveTitleField)) {
                Object raw = record.get(effectiveTitleField);
                titleValue = raw == null ? '' : String.valueOf(raw);
            }
        } catch (Exception e) {
            titleValue = '';
        }

        // If title looks like a Salesforce Id, prefer Subject (CIPCRM-1734)
        if (looksLikeSalesforceId(titleValue) && String.isNotBlank(preferredField)) {
            try {
                Object subjectVal = record.get(preferredField);
                if (subjectVal != null && String.isNotBlank(String.valueOf(subjectVal))) {
                    return String.valueOf(subjectVal);
                }
            } catch (Exception e) {
                // keep fallback below
            }
            return preferredField.equals('Subject') ? 'No Subject' : '';
        }

        if (String.isBlank(titleValue) && String.isNotBlank(preferredField)) {
            try {
                Object subjectVal = record.get(preferredField);
                if (subjectVal != null && String.isNotBlank(String.valueOf(subjectVal))) {
                    return String.valueOf(subjectVal);
                }
            } catch (Exception e) {
                // ignore
            }
            return 'No Subject';
        }

        return titleValue;
    }

    /**
     * @description Detect 15/18-character Salesforce Ids used incorrectly as titles.
     * @param value Candidate display value
     * @return true when value matches Salesforce Id pattern
     */
    public static Boolean looksLikeSalesforceId(String value) {
        if (String.isBlank(value)) {
            return false;
        }
        String trimmed = value.trim();
        Integer len = trimmed.length();
        if (len != 15 && len != 18) {
            return false;
        }
        return Pattern.matches('^[a-zA-Z0-9]+$', trimmed);
    }

    private static String getRelationshipDisplayValue(SObject record, String fieldPath) {
        List<String> parts = fieldPath.split('[.]');
        SObject current = record;
        for (Integer i = 0; i < parts.size(); i++) {
            Object v = current.get(parts[i]);
            if (v == null) {
                return '';
            }
            if (i == parts.size() - 1) {
                return String.valueOf(v);
            }
            if (v instanceof SObject) {
                current = (SObject) v;
            } else {
                return String.valueOf(v);
            }
        }
        return '';
    }
}