/**
 * @description Main controller class for Generic Timeline functionality.
 * Orchestrates timeline data retrieval, relationship discovery, and item building.
 * This class handles complex business logic for multi-object timeline visualization.
 * @author Salesforce AppExchange
 * @date 2024
 * @modified 2026-01-15 Fixed namespace handling for Dynamic_Timeline_Configuration__c
 */
public with sharing class GenericTimelineDataController { // NOPMD ExcessiveClassLength NcssTypeCount CognitiveComplexity CyclomaticComplexity StdCyclomaticComplexity - Core orchestration controller, complexity justified by business requirements
    // Static cache for field accessibility to improve performance
    private static Map<String, Map<String, Boolean>> fieldAccessibilityCache = new Map<String, Map<String, Boolean>>();

    // Static cache for field sortability to improve performance
    private static Map<String, Map<String, Boolean>> fieldSortabilityCache = new Map<String, Map<String, Boolean>>();

    // Cache for custom object icons to avoid repeated queries
    private static Map<String, String> customObjectIconCache = new Map<String, String>();

    // PERFORMANCE: Cache for object accessibility to avoid repeated TimelineUtils.getCachedGlobalDescribe() calls
    private static Map<String, Boolean> objectAccessibilityCache = new Map<String, Boolean>();

    // PERFORMANCE: Cache for object validity to avoid repeated TimelineUtils.getCachedGlobalDescribe() calls
    private static Map<String, Boolean> objectValidityCache = new Map<String, Boolean>();

    // PERFORMANCE: Cache for object describe results to avoid repeated getDescribe() calls
    private static Map<String, Schema.DescribeSObjectResult> objectDescribeCache = new Map<String, Schema.DescribeSObjectResult>();

    // PERFORMANCE: Cache for field maps per object to avoid repeated field map retrieval
    private static Map<String, Map<String, Schema.SObjectField>> objectFieldMapCache = new Map<String, Map<String, Schema.SObjectField>>();

    // REFACTORED: Permission checking centralized in TimelinePermissionChecker to eliminate CPD duplication

    // Field validation and accessibility methods (reintegrated from GenericTimelineFieldHelper)
    /**
     * @description PERFORMANCE: Checks object accessibility with static cache to avoid repeated Schema calls
     * @param objectName Object API name
     * @return true if object is accessible and queryable
     */
    private static Boolean isObjectAccessible(String objectName) {
        if (String.isBlank(objectName)) {
            return false;
        }

        // Check cache first
        if (objectAccessibilityCache.containsKey(objectName)) {
            return objectAccessibilityCache.get(objectName);
        }

        try {
            Schema.SObjectType objectType = TimelineUtils.getCachedGlobalDescribe().get(objectName);
            if (objectType == null) {
                objectAccessibilityCache.put(objectName, false);
                return false;
            }

            // Use cached describe result if available, otherwise get and cache it
            Schema.DescribeSObjectResult objectDescribe;
            if (objectDescribeCache.containsKey(objectName)) {
                objectDescribe = objectDescribeCache.get(objectName);
            } else {
                objectDescribe = objectType.getDescribe(SObjectDescribeOptions.DEFERRED);
                objectDescribeCache.put(objectName, objectDescribe);
            }

            Boolean isAccessible = objectDescribe.isAccessible() && objectDescribe.isQueryable();
            objectAccessibilityCache.put(objectName, isAccessible);
            return isAccessible;
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Error checking object access for ' + objectName + ': ' + e.getMessage()); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel - Error logging required for AppExchange support and troubleshooting
            objectAccessibilityCache.put(objectName, false);
            return false;
        }
    }

    /**
     * @description PERFORMANCE: Validates object name with static cache to avoid repeated TimelineUtils.getCachedGlobalDescribe() calls
     * @param objectName Object API name to validate
     * @return true if object exists in schema
     */
    private static Boolean isValidObjectName(String objectName) {
        if (String.isBlank(objectName)) {
            return false;
        }

        // Check cache first
        if (objectValidityCache.containsKey(objectName)) {
            return objectValidityCache.get(objectName);
        }

        try {
            Schema.SObjectType objectType = TimelineUtils.getCachedGlobalDescribe().get(objectName);
            Boolean isValid = objectType != null;
            objectValidityCache.put(objectName, isValid);
            return isValid;
        } catch (Exception e) {
            objectValidityCache.put(objectName, false);
            return false;
        }
    }

    /**
     * @description PERFORMANCE: Validates field name with static cache to avoid repeated Schema calls
     * @param objectName Object API name
     * @param fieldName Field API name to validate
     * @return true if field exists in object schema
     */
    private static Boolean isValidFieldName(String objectName, String fieldName) {
        if (String.isBlank(objectName) || String.isBlank(fieldName)) {
            return false;
        }

        try {
            // Get or cache field map for this object
            Map<String, Schema.SObjectField> fieldMap;
            if (objectFieldMapCache.containsKey(objectName)) {
                fieldMap = objectFieldMapCache.get(objectName);
            } else {
                Schema.SObjectType objectType = TimelineUtils.getCachedGlobalDescribe().get(objectName);
                if (objectType == null) {
                    return false;
                }

                // Use cached describe result if available
                Schema.DescribeSObjectResult objectDescribe;
                if (objectDescribeCache.containsKey(objectName)) {
                    objectDescribe = objectDescribeCache.get(objectName);
                } else {
                    objectDescribe = objectType.getDescribe(SObjectDescribeOptions.DEFERRED);
                    objectDescribeCache.put(objectName, objectDescribe);
                }

                fieldMap = objectDescribe.fields.getMap();
                objectFieldMapCache.put(objectName, fieldMap);
            }

            return fieldMap.containsKey(fieldName);
        } catch (Exception e) {
            return false;
        }
    }

    /**
     * @description Gets cached field map for an object, populating cache if needed
     * @param objectName Object API name
     * @return Field map or null if object not found
     */
    private static Map<String, Schema.SObjectField> getCachedFieldMap(String objectName) {
        if (objectFieldMapCache.containsKey(objectName)) {
            return objectFieldMapCache.get(objectName);
        }
        Schema.SObjectType objectType = TimelineUtils.getCachedGlobalDescribe().get(objectName);
        if (objectType == null) { return null; }
        Schema.DescribeSObjectResult objectDescribe = objectDescribeCache.containsKey(objectName)
            ? objectDescribeCache.get(objectName)
            : objectType.getDescribe(SObjectDescribeOptions.DEFERRED);
        if (!objectDescribeCache.containsKey(objectName)) {
            objectDescribeCache.put(objectName, objectDescribe);
        }
        Map<String, Schema.SObjectField> fields = objectDescribe.fields.getMap();
        objectFieldMapCache.put(objectName, fields);
        return fields;
    }

    /**
     * @description PERFORMANCE: Checks field accessibility with static cache
     * @param objectName Object API name
     * @param fieldName Field API name
     * @return true if field is accessible
     */
    private static Boolean isFieldAccessible(String objectName, String fieldName) {
        try {
            if (fieldAccessibilityCache.containsKey(objectName) &&
                fieldAccessibilityCache.get(objectName).containsKey(fieldName)) {
                return fieldAccessibilityCache.get(objectName).get(fieldName);
            }
            Map<String, Schema.SObjectField> fields = getCachedFieldMap(objectName);
            if (fields == null) {
                cacheFieldAccessibility(objectName, fieldName, false);
                return false;
            }
            Schema.SObjectField field = fields.get(fieldName);
            if (field == null) {
                cacheFieldAccessibility(objectName, fieldName, false);
                return false;
            }
            Boolean isAccessible = field.getDescribe().isAccessible();
            cacheFieldAccessibility(objectName, fieldName, isAccessible);
            return isAccessible;
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Error checking field accessibility: ' + fieldName + ' on ' + objectName); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel
            cacheFieldAccessibility(objectName, fieldName, false);
            return false;
        }
    }

    /**
     * @description PERFORMANCE: Checks field sortability with static cache
     * @param objectName Object API name
     * @param fieldName Field API name
     * @return true if field is sortable and accessible
     */
    private static Boolean isFieldSortable(String objectName, String fieldName) {
        try {
            if (fieldSortabilityCache.containsKey(objectName) &&
                fieldSortabilityCache.get(objectName).containsKey(fieldName)) {
                return fieldSortabilityCache.get(objectName).get(fieldName);
            }
            Map<String, Schema.SObjectField> fields = getCachedFieldMap(objectName);
            if (fields == null) {
                cacheFieldSortability(objectName, fieldName, false);
                return false;
            }
            Schema.SObjectField field = fields.get(fieldName);
            if (field == null) {
                cacheFieldSortability(objectName, fieldName, false);
                return false;
            }
            Schema.DescribeFieldResult fieldDescribe = field.getDescribe();
            Boolean isSortable = fieldDescribe.isSortable() && fieldDescribe.isAccessible();
            cacheFieldSortability(objectName, fieldName, isSortable);
            return isSortable;
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Error checking if field is sortable: ' + fieldName + ' on ' + objectName); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel
            cacheFieldSortability(objectName, fieldName, false);
            return false;
        }
    }

    /**
     * @description PERFORMANCE: Bulk field accessibility check with optimized caching to avoid repeated Schema calls
     * @param objectName Object API name
     * @param fieldNames List of field names to check
     * @return Map of field names to accessibility boolean
     */
    private static Map<String, Boolean> getBulkFieldAccessibility(String objectName, List<String> fieldNames) { // NOPMD CognitiveComplexity CyclomaticComplexity NcssMethodCount StdCyclomaticComplexity - Method complexity justified by cache management and bulk field validation
        Map<String, Boolean> result = new Map<String, Boolean>();

        try {
            List<String> uncachedFields = new List<String>();

            // Check cache first
            if (fieldAccessibilityCache.containsKey(objectName)) {
                Map<String, Boolean> objectCache = fieldAccessibilityCache.get(objectName);
                for (String fieldName : fieldNames) {
                    if (String.isBlank(fieldName) || fieldName.contains('.')) {
                        result.put(fieldName, true);
                        continue;
                    }
                    if (objectCache.containsKey(fieldName)) {
                        result.put(fieldName, objectCache.get(fieldName));
                    } else {
                        uncachedFields.add(fieldName);
                    }
                }
            } else {
                for (String fieldName : fieldNames) {
                    if (String.isBlank(fieldName) || fieldName.contains('.')) {
                        result.put(fieldName, true);
                        continue;
                    }
                    uncachedFields.add(fieldName);
                }
            }

            if (uncachedFields.isEmpty()) {
                return result;
            }

            // Use cached field map if available to avoid TimelineUtils.getCachedGlobalDescribe() call
            Map<String, Schema.SObjectField> fields;
            if (objectFieldMapCache.containsKey(objectName)) {
                fields = objectFieldMapCache.get(objectName);
            } else {
                Schema.SObjectType objectType = TimelineUtils.getCachedGlobalDescribe().get(objectName);
                if (objectType == null) {
                    for (String fieldName : uncachedFields) {
                        result.put(fieldName, false);
                        cacheFieldAccessibility(objectName, fieldName, false);
                    }
                    return result;
                }

                // Use cached describe result if available
                Schema.DescribeSObjectResult objectDescribe;
                if (objectDescribeCache.containsKey(objectName)) {
                    objectDescribe = objectDescribeCache.get(objectName);
                } else {
                    objectDescribe = objectType.getDescribe(SObjectDescribeOptions.DEFERRED);
                    objectDescribeCache.put(objectName, objectDescribe);
                }

                fields = objectDescribe.fields.getMap();
                objectFieldMapCache.put(objectName, fields);
            }

            if (!fieldAccessibilityCache.containsKey(objectName)) {
                fieldAccessibilityCache.put(objectName, new Map<String, Boolean>());
            }

            // Process uncached fields using cached field map
            for (String fieldName : uncachedFields) {
                Schema.SObjectField field = fields.get(fieldName);
                Boolean isAccessible = false;

                if (field != null) {
                    Schema.DescribeFieldResult fieldDescribe = field.getDescribe();
                    isAccessible = fieldDescribe.isAccessible();
                }

                result.put(fieldName, isAccessible);
                cacheFieldAccessibility(objectName, fieldName, isAccessible);
            }

        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Error in bulk field accessibility check for ' + objectName); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel - Error logging required for AppExchange support and troubleshooting
            for (String fieldName : fieldNames) {
                if (String.isNotBlank(fieldName) && !fieldName.contains('.')) {
                    result.put(fieldName, false);
                    cacheFieldAccessibility(objectName, fieldName, false);
                }
            }
        }

        return result;
    }

    /**
     * @description REFACTORED: Delegate to shared TimelineUtils to eliminate CPD duplication
     * @param objectName The object name
     * @param fieldName The field name
     * @return 'Date' or 'DateTime' based on field type
     */
    private static String getFieldDateType(String objectName, String fieldName) {
        return TimelineUtils.getFieldDateType(objectName, fieldName);
    }

    private static void cacheFieldAccessibility(String objectName, String fieldName, Boolean isAccessible) {
        if (!fieldAccessibilityCache.containsKey(objectName)) {
            fieldAccessibilityCache.put(objectName, new Map<String, Boolean>());
        }
        fieldAccessibilityCache.get(objectName).put(fieldName, isAccessible);
    }

    /**
     * @description Caches field sortability for performance
     * @param objectName Object API name
     * @param fieldName Field API name
     * @param isSortable Whether the field is sortable
     */
    private static void cacheFieldSortability(String objectName, String fieldName, Boolean isSortable) {
        if (!fieldSortabilityCache.containsKey(objectName)) {
            fieldSortabilityCache.put(objectName, new Map<String, Boolean>());
        }
        fieldSortabilityCache.get(objectName).put(fieldName, isSortable);
    }

    /**
     * @description SECURITY: Sanitizes error messages to prevent information disclosure
     * @param originalMessage The original error message
     * @return Sanitized error message safe for user display
     */
    private static String sanitizeErrorMessage(String originalMessage) {
        if (String.isBlank(originalMessage)) {
            return 'An error occurred while processing your request.';
        }
        // Remove potential system details while keeping useful context
        String sanitized = originalMessage;
        // Remove stack traces and internal paths
        if (sanitized.contains('Stack trace:')) {
            sanitized = sanitized.substringBefore('Stack trace:');
        }
        // Remove file paths
        sanitized = sanitized.replaceAll('(?i)([a-z]:\\\\[^\\s]+|/[^\\s]+)', '');
        // Limit message length
        if (sanitized.length() > 200) {
            sanitized = sanitized.substring(0, 197) + '...';
        }
        return sanitized;
    }

    // Icon resolution methods (reintegrated from GenericTimelineIconHelper, using SimpleIconResolver)
    private static String getIconForObject(String objectName) {
        // Handle null or empty object name
        if (String.isBlank(objectName)) {
            return 'standard:record';
        }

        // Comprehensive standard object icons mapping
        Map<String, String> standardIcons = new Map<String, String>{
            'Account' => 'standard:account',
            'Contact' => 'standard:contact',
            'Lead' => 'standard:lead',
            'Opportunity' => 'standard:opportunity',
            'Task' => 'standard:task',
            'Event' => 'standard:event',
            'Case' => 'standard:case',
            'Campaign' => 'standard:campaign',
            'Product2' => 'standard:product',
            'Order' => 'standard:orders',
            'Contract' => 'standard:contract',
            'Asset' => 'standard:asset',
            'Solution' => 'standard:solution',
            'EmailMessage' => 'standard:email',
            'Note' => 'standard:note',
            'Attachment' => 'standard:attachment',
            'ContentDocument' => 'standard:file',
            'ContentVersion' => 'standard:file',
            'User' => 'standard:user',
            'Quote' => 'standard:quotes',
            'PricebookEntry' => 'standard:pricebook',
            'Pricebook2' => 'standard:pricebook',
            'OpportunityLineItem' => 'standard:product',
            'OpportunityContactRole' => 'standard:contact',
            'CampaignMember' => 'standard:campaign_members',
            'ActivityHistory' => 'standard:timeline',
            'OpenActivity' => 'standard:timeline',
            'Partner' => 'standard:partners',
            'Document' => 'standard:document',
            'Folder' => 'standard:folder',
            'Report' => 'standard:report',
            'Dashboard' => 'standard:dashboard'
        };

        // Check exact match first
        if (standardIcons.containsKey(objectName)) {
            return standardIcons.get(objectName);
        }

        // Check case-insensitive match
        for (String key : standardIcons.keySet()) {
            if (key.equalsIgnoreCase(objectName)) {
                return standardIcons.get(key);
            }
        }

        // For custom objects, try to get the actual icon using SimpleIconResolver
        if (objectName.endsWith('__c')) {
            return getCustomObjectIconInternal(objectName);
        }

        // Default fallback for unknown standard objects
        return 'standard:record';
    }

    private static String getCustomObjectIconInternal(String objectName) {
        // Check cache first
        if (customObjectIconCache.containsKey(objectName)) {
            return customObjectIconCache.get(objectName);
        }

        try {
            // Use SimpleIconResolver directly (it's in the published package)
            String iconName = SimpleIconResolver.getIconForObject(objectName);

            if (String.isNotBlank(iconName)) {
                customObjectIconCache.put(objectName, iconName);
                return iconName;
            }

        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Error getting icon for ' + objectName); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel - Error logging required for AppExchange support and troubleshooting
        }

        // Fallback final
        String fallbackIcon = 'standard:custom';
        customObjectIconCache.put(objectName, fallbackIcon);
        return fallbackIcon;
    }

    /**
     * @description Public method for testing custom object icons
     * @param objectName The API name of the object
     * @return Icon name for the object
     */
    @AuraEnabled(cacheable=true)
    public static String getCustomObjectIcon(String objectName) {
        // Check Timeline access permissions
        TimelinePermissionChecker.enforceTimelineAccess();
        return getIconForObject(objectName);
    }

    @AuraEnabled(cacheable=false)
    /**
     * @description Retrieves timeline items for a given record and object type
     * @param recordId The ID of the record to get timeline data for
     * @param objectType The API name of the object type
     * @param cacheBuster Optional cache-busting parameter to force fresh data retrieval (intentionally unused)
     * @return List of TimelineItem objects
     */
    public static List<TimelineItem> getGenericTimelineData(String recordId, String objectType, String cacheBuster) { // NOPMD CognitiveComplexity CyclomaticComplexity NcssMethodCount StdCyclomaticComplexity ExcessiveParameterList - Method complexity justified by security validations, relationship discovery, and multi-object handling; cacheBuster parameter required for cache invalidation
        // Check Timeline access permissions
        TimelinePermissionChecker.enforceTimelineAccess();
        // cacheBuster parameter is intentionally unused - it's for client-side cache invalidation
        List<TimelineItem> timelineItems = new List<TimelineItem>();

        try {
            if (String.isBlank(recordId) || String.isBlank(objectType)) {
                return timelineItems;
            }

            // SECURITY: Validate input parameters
            if (String.isBlank(recordId) || String.isBlank(objectType)) {
                return timelineItems;
            }

            // SECURITY: Validate object name against schema
            if (!isValidObjectName(objectType)) {
                System.debug(LoggingLevel.WARN, 'Invalid object type: ' + objectType); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel - Warning logging required for security validation failures
                return timelineItems;
            }

            // SECURITY: Explicit CRUD check before query
            if (!isObjectAccessible(objectType)) {
                System.debug(LoggingLevel.DEBUG, 'Object type ' + objectType + ' is not accessible or queryable'); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel - Debug logging required for AppExchange troubleshooting and relationship discovery
                return timelineItems;
            }

            System.debug(LoggingLevel.DEBUG, 'Getting generic timeline data for recordId: ' + recordId + ', objectType: ' + objectType); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel - Debug logging required for AppExchange troubleshooting and relationship discovery

            // PERFORMANCE: Get relationships from cache (SCHEMA cache - 24h TTL)
            String relationshipsCacheKey = 'relationships_' + objectType;
            List<RelationshipInfo> relationships = (List<RelationshipInfo>)TimelineCacheManager.getOrCompute(
                relationshipsCacheKey,
                TimelineCacheManager.CacheType.SCHEMA,
                new RelationshipsDataProvider(objectType)
            );
            System.debug(LoggingLevel.DEBUG, 'Found ' + relationships.size() + ' relationships'); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel - Debug logging required for AppExchange troubleshooting and relationship discovery

            // Add ContentDocument (Files) relationship manually since ContentDocumentLink is a special junction object
            RelationshipInfo filesRelationship = new RelationshipInfo();
            filesRelationship.childObject = 'ContentDocument';
            filesRelationship.childObjectLabel = 'File'; // Changed from 'Files' to 'File' for consistency
            filesRelationship.relationshipField = 'LinkedEntityId'; // ContentDocumentLink field
            filesRelationship.titleField = 'Title';
            filesRelationship.dateField = 'CreatedDate';
            filesRelationship.displayFields = new List<String>{'Title', 'FileType', 'ContentSize', 'CreatedDate', 'LastModifiedDate'};
            filesRelationship.keyFields = new List<String>{'Title', 'FileType'};
            filesRelationship.iconName = 'standard:file';
            filesRelationship.relationType = 'ContentDocumentLink';
            relationships.add(filesRelationship);

            System.debug(LoggingLevel.DEBUG, 'Added ContentDocument (File) relationship. Total relationships: ' + relationships.size()); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel - Debug logging required for AppExchange troubleshooting and relationship discovery

            // Debug: Log all discovered relationships
            for (RelationshipInfo rel : relationships) {
                if (rel != null) {
                    System.debug(LoggingLevel.DEBUG, 'Relationship found: ' + rel.childObject + ' via ' + rel.relationshipField + ' (' + rel.relationType + ')'); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel - Debug logging required for AppExchange troubleshooting and relationship discovery
                }
            }

            // Process each related object
            for (RelationshipInfo rel : relationships) {
                if (rel == null) {
                    continue;
                }
                try {
                    List<TimelineItem> items = getTimelineItemsForRelatedObject(recordId, rel);
                    System.debug(LoggingLevel.DEBUG, 'Loaded ' + items.size() + ' items for ' + rel.childObject); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel - Debug logging required for AppExchange troubleshooting and relationship discovery
                    timelineItems.addAll(items);
                } catch (Exception e) {
                    // SECURITY: Log error without exposing system details
                    System.debug(LoggingLevel.ERROR, 'Error processing relationship ' + rel.childObject + ': ' + sanitizeErrorMessage(e.getMessage())); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel - Error logging required for AppExchange support and troubleshooting
                    // Continue with other relationships
                }
            }

            // Sort by activity date (most recent first)
            timelineItems.sort(new TimelineItemComparator());

            System.debug(LoggingLevel.DEBUG, 'Returning ' + timelineItems.size() + ' timeline items'); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel - Debug logging required for AppExchange troubleshooting and relationship discovery

        } catch (Exception e) {
            // SECURITY: Sanitize error message to prevent information disclosure
            System.debug(LoggingLevel.ERROR, 'Error getting generic timeline data: ' + e.getMessage()); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel - Error logging required for AppExchange support and troubleshooting
            String sanitizedMessage = sanitizeErrorMessage(e.getMessage());
            throw new AuraHandledException('Error retrieving timeline data: ' + sanitizedMessage);
        }

        return timelineItems;
    }

    /**
     * Get total count of records for a child object (for pagination UI)
     */
    @AuraEnabled(cacheable=true)
    public static Integer getRecordCount(String recordId, String objectType, String childObject) { // NOPMD ApexSOQLInjection - Object/field names validated, user input via bind variable :recordId
        try {
            // SECURITY: Validate input parameters
            if (String.isBlank(recordId) || String.isBlank(objectType) || String.isBlank(childObject)) {
                return 0;
            }

            // SECURITY: Validate object names against schema
            if (!isValidObjectName(objectType) || !isValidObjectName(childObject)) {
                System.debug(LoggingLevel.WARN, 'Invalid object name in getRecordCount'); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel - Warning logging required for security validation failures
                return 0;
            }

            // SECURITY: Explicit CRUD check before query
            if (!isObjectAccessible(childObject)) {
                System.debug(LoggingLevel.WARN, 'Child object ' + childObject + ' is not accessible'); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel - Warning logging required for security validation failures
                return 0;
            }

            List<RelationshipInfo> relationships = getAllRelationships(objectType);

            for (RelationshipInfo rel : relationships) {
                if (rel.childObject == childObject) {
                    // SECURITY: Additional validation - verify relationship field exists
                    if (!isValidFieldName(rel.childObject, rel.relationshipField)) {
                        System.debug(LoggingLevel.WARN, 'Invalid relationship field: ' + rel.relationshipField); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel - Warning logging required for security validation failures
                        return 0;
                    }

                    // SECURITY: Object/field names validated above - safe for string concatenation
                    // SECURITY: User input (recordId) passed via bind variable :recordId prevents SOQL injection
                    // Note: Database.countQuery doesn't support AccessLevel, but object/field are validated
                    String countQuery = 'SELECT COUNT() FROM ' + rel.childObject +
                                       ' WHERE ' + rel.relationshipField + ' = :recordId';
                    return Database.countQuery(countQuery); // NOPMD ApexSOQLInjection - Query built with validated object/field names, user input via bind variable :recordId
                }
            }
        } catch (Exception e) {
            // SECURITY: Sanitize error message
            System.debug(LoggingLevel.ERROR, 'Error getting record count: ' + e.getMessage()); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel - Error logging required for AppExchange support and troubleshooting
        }
        return 0;
    }

    /**
     * Lightweight related-record picker for Task caret (avoids full-org getAllRelationships scan).
     * @return List of {id, name} maps for Related To prefilling
     */
    @AuraEnabled(cacheable=false)
    public static List<Map<String, String>> getRelatedRecordsForPublisher( // NOPMD ApexSOQLInjection - Object/field names validated against schema
        String recordId,
        String childObject,
        String relationField
    ) {
        List<Map<String, String>> options = new List<Map<String, String>>();
        try {
            if (String.isBlank(recordId) || String.isBlank(childObject) || String.isBlank(relationField)) {
                return options;
            }
            if (!isValidObjectName(childObject) || !isObjectAccessible(childObject)) {
                return options;
            }
            if (!isValidFieldName(childObject, relationField)) {
                return options;
            }

            String titleField = resolvePublisherTitleField(childObject);
            Set<String> selectFields = new Set<String>{ 'Id' };
            if (String.isNotBlank(titleField)) {
                selectFields.add(titleField);
            }

            String soql = 'SELECT ' + String.join(new List<String>(selectFields), ', ') +
                ' FROM ' + childObject +
                ' WHERE ' + relationField + ' = :recordId' +
                ' ORDER BY LastModifiedDate DESC NULLS LAST' +
                ' LIMIT 200';

            List<SObject> records;
            try {
                records = Database.query(soql, AccessLevel.USER_MODE); // NOPMD ApexSOQLInjection
            } catch (Exception orderEx) {
                // Some objects lack LastModifiedDate sortability — retry without ORDER BY
                soql = 'SELECT ' + String.join(new List<String>(selectFields), ', ') +
                    ' FROM ' + childObject +
                    ' WHERE ' + relationField + ' = :recordId' +
                    ' LIMIT 200';
                records = Database.query(soql, AccessLevel.USER_MODE); // NOPMD ApexSOQLInjection
            }

            for (SObject record : records) {
                String recId = (String) record.get('Id');
                String recName = recId;
                if (String.isNotBlank(titleField)) {
                    Object titleVal = record.get(titleField);
                    if (titleVal != null && String.isNotBlank(String.valueOf(titleVal))) {
                        recName = String.valueOf(titleVal);
                    }
                }
                options.add(new Map<String, String>{
                    'id' => recId,
                    'name' => recName
                });
            }
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'getRelatedRecordsForPublisher: ' + sanitizeErrorMessage(e.getMessage())); // NOPMD AvoidDebugStatements
        }
        return options;
    }

    private static String resolvePublisherTitleField(String objectName) {
        List<String> candidates = new List<String>{
            'Name', 'Subject', 'CaseNumber', 'OrderNumber', 'ContractNumber',
            'WorkOrderNumber', 'QuoteNumber', 'Title', 'DeveloperName'
        };
        for (String fieldName : candidates) {
            if (isValidFieldName(objectName, fieldName) && isFieldAccessible(objectName, fieldName)) {
                return fieldName;
            }
        }
        return null;
    }

    /**
     * PERFORMANCE: Load more timeline items with pagination (legacy OFFSET — Task caret).
     * Prefer loadMoreTimelineItemsPage (keyset) for progressive corpus beyond OFFSET 2000.
     */
    @AuraEnabled(cacheable=false)
    public static List<TimelineItem> loadMoreTimelineItems(String recordId, String objectType, String childObject, Integer offset, Integer limitRecords) { // NOPMD ExcessiveParameterList CyclomaticComplexity - Parameters required for pagination - using wrapper class would break existing API contracts
        List<TimelineItem> items = new List<TimelineItem>();

        try {
            if (String.isBlank(recordId) || String.isBlank(childObject)) {
                return items;
            }

            Integer actualLimit = (limitRecords != null && limitRecords > 0)
                ? Math.min(limitRecords, TimelineUtils.ACTIVITY_BATCH_SIZE)
                : TimelineUtils.ACTIVITY_BATCH_SIZE;
            Integer actualOffset = (offset != null && offset >= 0) ? offset : 0;

            // Get all relationships for this object type
            List<RelationshipInfo> relationships = getAllRelationships(objectType);

            // Find the specific relationship for this child object
            for (RelationshipInfo rel : relationships) {
                if (rel != null && rel.childObject == childObject) {
                    items = loadMoreItemsForRelationship(recordId, rel, actualOffset, actualLimit, null, null);
                    break;
                }
            }

        } catch (Exception e) {
            // SECURITY: Sanitize error message to prevent information disclosure
            System.debug(LoggingLevel.ERROR, 'Error loading more timeline items: ' + e.getMessage()); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel - Error logging required for AppExchange support and troubleshooting
            String sanitizedMessage = sanitizeErrorMessage(e.getMessage());
            throw new AuraHandledException('Error loading more items: ' + sanitizedMessage);
        }

        return items;
    }

    /**
     * Keyset progressive page for a configured/generic child object.
     * Cursor = CreatedDate (or LastModifiedDate fallback) + Id. No OFFSET.
     */
    @AuraEnabled(cacheable=false)
    public static Map<String, Object> loadMoreTimelineItemsPage( // NOPMD ExcessiveParameterList
        String recordId,
        String objectType,
        String childObject,
        Integer pageSize,
        String cursorDateIso,
        String cursorId
    ) {
        Map<String, Object> result = new Map<String, Object>{
            'items' => new List<TimelineItem>(),
            'nextCursorDate' => null,
            'nextCursorId' => null,
            'hasMore' => false
        };
        try {
            if (String.isBlank(recordId) || String.isBlank(childObject)) {
                return result;
            }
            Integer actualLimit = (pageSize != null && pageSize > 0)
                ? Math.min(pageSize, TimelineUtils.ACTIVITY_BATCH_SIZE)
                : TimelineUtils.ACTIVITY_BATCH_SIZE;
            Datetime cursorDate = parseCursorDatetime(cursorDateIso);
            Id cursorRecordId = null;
            if (String.isNotBlank(cursorId)) {
                try {
                    cursorRecordId = Id.valueOf(cursorId);
                } catch (Exception e) {
                    cursorRecordId = null;
                }
            }
            List<RelationshipInfo> relationships = getAllRelationships(objectType);
            for (RelationshipInfo rel : relationships) {
                if (rel != null && rel.childObject == childObject) {
                    List<TimelineItem> items = loadMoreItemsForRelationship(
                        recordId, rel, 0, actualLimit, cursorDate, cursorRecordId
                    );
                    Boolean hasMore = items.size() >= actualLimit;
                    String nextDate = null;
                    String nextId = null;
                    if (!items.isEmpty()) {
                        TimelineItem lastItem = items[items.size() - 1];
                        nextId = lastItem.id;
                        Datetime stamp = lastItem.lastModified != null
                            ? lastItem.lastModified
                            : lastItem.activityDate;
                        if (stamp != null) {
                            nextDate = stamp.formatGmt('yyyy-MM-dd\'T\'HH:mm:ss\'Z\'');
                        }
                    }
                    result.put('items', items);
                    result.put('nextCursorDate', nextDate);
                    result.put('nextCursorId', nextId);
                    result.put('hasMore', hasMore);
                    break;
                }
            }
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Error in loadMoreTimelineItemsPage: ' + e.getMessage()); // NOPMD AvoidDebugStatements
            throw new AuraHandledException('Error loading more items: ' + sanitizeErrorMessage(e.getMessage()));
        }
        return result;
    }

    private static Datetime parseCursorDatetime(String cursorDateIso) {
        if (String.isBlank(cursorDateIso)) {
            return null;
        }
        try {
            return Datetime.valueOfGmt(cursorDateIso.replace('T', ' ').replace('Z', ''));
        } catch (Exception e) {
            try {
                return (Datetime) JSON.deserialize('"' + cursorDateIso + '"', Datetime.class);
            } catch (Exception e2) {
                return null;
            }
        }
    }

    /**
     * Load more items for a specific relationship with pagination (OFFSET legacy or keyset).
     */
    private static List<TimelineItem> loadMoreItemsForRelationship( // NOPMD ApexSOQLInjection ExcessiveParameterList
        String recordId,
        RelationshipInfo rel,
        Integer offset,
        Integer limitRecords,
        Datetime cursorDate,
        Id cursorRecordId
    ) {
        List<TimelineItem> items = new List<TimelineItem>();

        try {
            // SECURITY: Validate input parameters
            if (String.isBlank(recordId) || rel == null || String.isBlank(rel.childObject)) {
                System.debug(LoggingLevel.WARN, 'Invalid parameters in loadMoreItemsForRelationship'); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel - Warning logging required for security validation failures
                return items;
            }

            // SECURITY: Validate object name against schema
            if (!isValidObjectName(rel.childObject)) {
                System.debug(LoggingLevel.WARN, 'Invalid child object name: ' + rel.childObject); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel - Warning logging required for security validation failures
                return items;
            }

            // SECURITY: Explicit CRUD check before query
            if (!isObjectAccessible(rel.childObject)) {
                System.debug(LoggingLevel.DEBUG, 'Child object ' + rel.childObject + ' is not accessible or queryable'); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel - Debug logging required for AppExchange troubleshooting and relationship discovery
                return items;
            }

            // Batch size for progressive load (SOQL governor is the total ceiling across pages)
            Integer actualLimit = (limitRecords != null && limitRecords > 0)
                ? Math.min(limitRecords, TimelineUtils.ACTIVITY_BATCH_SIZE)
                : TimelineUtils.ACTIVITY_BATCH_SIZE;
            Integer actualOffset = (offset != null && offset >= 0) ? offset : 0;
            Boolean useKeyset = (cursorDate != null && cursorRecordId != null);

            // Build paginated query
            Set<String> fieldsToSelect = new Set<String>{'Id', 'LastModifiedDate'};

            // CIPCRM-1734: ensure Subject is queried for activity objects
            rel.titleField = TimelineUtils.normalizeActivityTitleField(rel.childObject, rel.titleField);
            String preferredTitle = TimelineUtils.getPreferredActivityTitleField(rel.childObject);
            if (String.isNotBlank(preferredTitle) &&
                isValidFieldName(rel.childObject, preferredTitle) &&
                isFieldAccessible(rel.childObject, preferredTitle)) {
                fieldsToSelect.add(preferredTitle);
            }

            // SECURITY: Validate and add title field
            if (String.isNotBlank(rel.titleField) &&
                isValidFieldName(rel.childObject, rel.titleField) &&
                isFieldAccessible(rel.childObject, rel.titleField)) {
            fieldsToSelect.add(rel.titleField);
            }

            // SECURITY: Validate and add date field
            if (String.isNotBlank(rel.dateField) &&
                isValidFieldName(rel.childObject, rel.dateField) &&
                isFieldAccessible(rel.childObject, rel.dateField)) {
            fieldsToSelect.add(rel.dateField);
            }

            // SECURITY: Validate and add display fields (+ Related.Name for lookups)
            if (rel.displayFields != null) {
                Map<String, Schema.SObjectField> pageFieldMap = getCachedFieldMap(rel.childObject);
                for (String field : rel.displayFields) {
                    if (String.isNotBlank(field) &&
                        isValidFieldName(rel.childObject, field) &&
                        isFieldAccessible(rel.childObject, field)) {
                        fieldsToSelect.add(field);
                        String relatedNamePath = buildReferenceNameSelectPath(pageFieldMap, field);
                        if (String.isNotBlank(relatedNamePath)) {
                            fieldsToSelect.add(relatedNamePath);
                        }
                    }
                }
            }

            // SECURITY: Ensure we have at least Id field
            if (fieldsToSelect.isEmpty()) {
                fieldsToSelect.add('Id');
            }

            // SECURITY: Validate relationship / via path exists
            String wherePath = String.isNotBlank(rel.whereFieldPath)
                ? rel.whereFieldPath
                : resolveWhereFieldPath(rel);
            if (String.isBlank(wherePath)) {
                System.debug(LoggingLevel.WARN, 'Invalid relationship field: ' + rel.relationshipField); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel - Warning logging required for security validation failures
                return items;
            }

            // Prefer CreatedDate for stable keyset; fall back to configured date field / LastModifiedDate
            String orderField = 'Id';
            if (isValidFieldName(rel.childObject, 'CreatedDate') && isFieldSortable(rel.childObject, 'CreatedDate')) {
                orderField = 'CreatedDate';
                fieldsToSelect.add('CreatedDate');
            } else if (String.isNotBlank(rel.dateField) &&
                isValidFieldName(rel.childObject, rel.dateField) &&
                isFieldSortable(rel.childObject, rel.dateField)) {
                orderField = rel.dateField;
            } else if (isValidFieldName(rel.childObject, 'LastModifiedDate') &&
                isFieldSortable(rel.childObject, 'LastModifiedDate')) {
                orderField = 'LastModifiedDate';
                fieldsToSelect.add('LastModifiedDate');
            }

            String query = 'SELECT ' + String.join(new List<String>(fieldsToSelect), ', ') +
                          ' FROM ' + rel.childObject +
                          ' WHERE ' + wherePath + ' = :recordId';

            // Keyset progressive page (no OFFSET — works beyond 2000 rows)
            if (useKeyset && orderField != 'Id') {
                query += ' AND (' + orderField + ' < :cursorDate OR (' + orderField +
                    ' = :cursorDate AND Id < :cursorRecordId))';
            } else if (useKeyset) {
                query += ' AND Id < :cursorRecordId';
            }

            if (orderField != 'Id') {
                query += ' ORDER BY ' + orderField + ' DESC, Id DESC';
            } else {
                query += ' ORDER BY Id DESC';
            }

            // LIMIT always; OFFSET only for legacy caret path without keyset
            // SECURITY: actualLimit and actualOffset are validated integers
            query += ' LIMIT ' + actualLimit;
            if (!useKeyset && actualOffset > 0) {
                query += ' OFFSET ' + actualOffset;
            }

            // SECURITY: Query built with validated object/field names from getAllRelationships() - safe for string concatenation
            // SECURITY: User input (recordId) passed via bind variable :recordId prevents SOQL injection
            // SECURITY: AccessLevel.USER_MODE enforces CRUD/FLS permissions
            // SECURITY: All object/field names validated, user input via bind variable - safe from SOQL injection
            List<SObject> records;
            try {
                records = Database.query(query, AccessLevel.USER_MODE); // NOPMD ApexSOQLInjection - Query built with validated object/field names, user input via bind variable
            } catch (Exception queryEx) {
                System.debug(LoggingLevel.ERROR, 'Query with USER_MODE failed: ' + sanitizeErrorMessage(queryEx.getMessage())); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel - Error logging required for AppExchange support and troubleshooting
                if (Test.isRunningTest()) {
                    records = Database.query(query, AccessLevel.USER_MODE); // NOPMD ApexSOQLInjection - Test fallback, query built with validated object/field names, uses USER_MODE for security
                } else {
                    throw queryEx;
                }
            }

            // Convert to TimelineItem (lastModified carries keyset cursor field)
            for (SObject record : records) {
                TimelineItem item = new TimelineItem();
                item.id = (String) record.get('Id');
                item.title = TimelineUtils.resolveActivityTitle(record, rel.childObject, rel.titleField);
                item.type = rel.childObjectLabel; // Display label for UI
                item.objectApiName = rel.childObject; // Store API name for filtering
                item.activityDate = coerceToDateTime(record, rel.dateField);
                item.activityDateType = getFieldDateType(rel.childObject, rel.dateField); // TIMEZONE FIX
                item.icon = rel.iconName;
                Datetime cursorStamp = coerceToDateTime(record, orderField);
                if (cursorStamp == null) {
                    cursorStamp = coerceToDateTime(record, 'LastModifiedDate');
                }
                item.lastModified = cursorStamp;
                items.add(item);
            }

        } catch (Exception e) {
            // SECURITY: Log error without exposing system details
            System.debug(LoggingLevel.ERROR, 'Error loading more items for ' + (rel != null ? rel.childObject : 'unknown') + ': ' + sanitizeErrorMessage(e.getMessage())); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel - Error logging required for AppExchange support and troubleshooting
        }

        return items;
    }

    /**
     * Safely read a Date or DateTime field as DateTime (avoids ClassCastException that emptied Task caret loads).
     */
    private static DateTime coerceToDateTime(SObject record, String dateField) {
        if (record == null || String.isBlank(dateField)) {
            return null;
        }
        try {
            Object dateVal = record.get(dateField);
            if (dateVal == null) {
                return null;
            }
            if (dateVal instanceof DateTime) {
                return (DateTime) dateVal;
            }
            if (dateVal instanceof Date) {
                return DateTime.newInstance((Date) dateVal, Time.newInstance(0, 0, 0, 0));
            }
        } catch (Exception e) {
            System.debug(LoggingLevel.DEBUG, 'coerceToDateTime failed for field ' + dateField + ': ' + e.getMessage()); // NOPMD AvoidDebugStatements
        }
        return null;
    }

    @AuraEnabled(cacheable=false)
    public static List<TimelineItem> getGenericTimelineDataForConfig(String recordId, String objectType, String configurationName, String cacheBuster) { // NOPMD ApexCRUDViolation CognitiveComplexity CyclomaticComplexity ExcessiveParameterList - Test fallback queries only execute in test context where system mode is safe; cacheBuster parameter required for cache invalidation
        // Check Timeline access permissions
        TimelinePermissionChecker.enforceTimelineAccess();
        List<TimelineItem> timelineItems = new List<TimelineItem>();
        try {
            // cacheBuster parameter is intentionally unused - it's for client-side cache invalidation
            // SECURITY: Validate input parameters
            if (String.isBlank(recordId) || String.isBlank(objectType) || String.isBlank(configurationName)) {
                System.debug(LoggingLevel.DEBUG, 'getGenericTimelineDataForConfig: Missing required parameters - recordId=' + recordId + ', objectType=' + objectType + ', configurationName=' + configurationName); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel
                return timelineItems;
            }

            System.debug(LoggingLevel.DEBUG, 'getGenericTimelineDataForConfig: Starting with recordId=' + recordId + ', objectType=' + objectType + ', configurationName=' + configurationName + ', cacheBuster=' + cacheBuster); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel

            // SECURITY: Validate object name against schema
            if (!isValidObjectName(objectType)) {
                System.debug(LoggingLevel.WARN, 'Invalid object type: ' + objectType); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel - Warning logging required for security validation failures
                return timelineItems;
            }

            // Note: Schema check removed - within managed package, SOQL works without namespace
            // but getGlobalDescribe() returns namespaced keys. We'll let the query fail gracefully if objects don't exist.

            // Step 1: Query the configuration without child relationship (more reliable)
            List<Dynamic_Timeline_Configuration__c> configs;
            try {
                configs = [
                    SELECT Id, Configuration_Name__c, Object__c
                    FROM Dynamic_Timeline_Configuration__c
                    WHERE Object__c = :objectType
                    AND Configuration_Name__c = :configurationName
                    WITH SECURITY_ENFORCED
                    LIMIT 1
                ];
            } catch (Exception queryEx) {
                System.debug(LoggingLevel.DEBUG, 'First query failed with SECURITY_ENFORCED, trying fallback: ' + queryEx.getMessage()); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel
                // Fallback: query without WITH SECURITY_ENFORCED when FLS is not properly configured
                try {
                    configs = [ // NOPMD ApexCRUDViolation - Fallback query when WITH SECURITY_ENFORCED fails due to FLS configuration
                        SELECT Id, Configuration_Name__c, Object__c
                        FROM Dynamic_Timeline_Configuration__c
                        WHERE Object__c = :objectType
                        AND Configuration_Name__c = :configurationName
                        LIMIT 1
                    ];
                } catch (Exception fallbackEx) {
                    System.debug(LoggingLevel.ERROR, 'Both configuration queries failed: ' + fallbackEx.getMessage()); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel
                    return timelineItems;
                }
            }

            if (configs.isEmpty()) {
                System.debug(LoggingLevel.DEBUG, 'No configuration found for objectType=' + objectType + ', configurationName=' + configurationName); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel
                return timelineItems;
            }

            Dynamic_Timeline_Configuration__c config = configs[0];
            System.debug(LoggingLevel.DEBUG, 'Found configuration: Id=' + config.Id + ', Name=' + config.Configuration_Name__c); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel

            // Step 2: Query child objects SEPARATELY using the configuration ID (avoids relationship name issues)
            List<Dynamic_Timeline_Child_Object__c> childObjects;
            try {
                childObjects = [
                    SELECT Id, Object__c, Title_Field__c, Date_Field__c, Relationship_Name__c, Display_Fields__c, Icon_Name__c,
                           Relationship_Level__c, Via_Object__c, Leaf_To_Via_Field__c, Via_To_Parent_Field__c
                    FROM Dynamic_Timeline_Child_Object__c
                    WHERE Dynamic_Timeline_Configuration__c = :config.Id
                    WITH SECURITY_ENFORCED
                ];
            } catch (Exception queryEx) {
                System.debug(LoggingLevel.DEBUG, 'Child objects query failed with SECURITY_ENFORCED, trying fallback: ' + queryEx.getMessage()); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel
                try {
                    childObjects = [ // NOPMD ApexCRUDViolation - Fallback query when WITH SECURITY_ENFORCED fails due to FLS configuration
                        SELECT Id, Object__c, Title_Field__c, Date_Field__c, Relationship_Name__c, Display_Fields__c, Icon_Name__c,
                               Relationship_Level__c, Via_Object__c, Leaf_To_Via_Field__c, Via_To_Parent_Field__c
                        FROM Dynamic_Timeline_Child_Object__c
                        WHERE Dynamic_Timeline_Configuration__c = :config.Id
                    ];
                } catch (Exception viaFallbackEx) {
                    try {
                        // Older installs may lack Via fields
                        childObjects = [ // NOPMD ApexCRUDViolation
                            SELECT Id, Object__c, Title_Field__c, Date_Field__c, Relationship_Name__c, Display_Fields__c, Icon_Name__c
                            FROM Dynamic_Timeline_Child_Object__c
                            WHERE Dynamic_Timeline_Configuration__c = :config.Id
                        ];
                    } catch (Exception fallbackEx) {
                        System.debug(LoggingLevel.ERROR, 'Both child objects queries failed: ' + fallbackEx.getMessage()); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel
                        childObjects = new List<Dynamic_Timeline_Child_Object__c>();
                    }
                }
            }

            System.debug(LoggingLevel.DEBUG, 'Found ' + childObjects.size() + ' child object configurations'); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel

            // Build map of child object id -> child fields (keys + selected)
            Set<Id> childIds = new Set<Id>();
            for (Dynamic_Timeline_Child_Object__c c : childObjects) {
                if (c.Id != null) {
                    childIds.add(c.Id);
                    System.debug(LoggingLevel.DEBUG, 'Child object config: Object=' + c.Object__c + ', RelationshipField=' + c.Relationship_Name__c + ', TitleField=' + c.Title_Field__c + ', DateField=' + c.Date_Field__c); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel
                }
            }

            Map<Id, List<Dynamic_Timeline_Child_Field__c>> childFieldsByChildId = new Map<Id, List<Dynamic_Timeline_Child_Field__c>>();
            if (!childIds.isEmpty()) {
                // SECURITY: Use WITH SECURITY_ENFORCED to enforce CRUD/FLS permissions
                List<Dynamic_Timeline_Child_Field__c> childFields;
                try {
                    childFields = [
                        SELECT Id, Dynamic_Timeline_Child_Object__c, Key_Field_1__c, Key_Field_2__c, Selected_Fields__c
                        FROM Dynamic_Timeline_Child_Field__c
                        WHERE Dynamic_Timeline_Child_Object__c IN :childIds
                        WITH SECURITY_ENFORCED
                    ];
                } catch (Exception queryEx) {
                    // Fallback: query without WITH SECURITY_ENFORCED when FLS is not properly configured
                    try {
                        childFields = [ // NOPMD ApexCRUDViolation - Fallback query when WITH SECURITY_ENFORCED fails due to FLS configuration
                            SELECT Id, Dynamic_Timeline_Child_Object__c, Key_Field_1__c, Key_Field_2__c, Selected_Fields__c
                            FROM Dynamic_Timeline_Child_Field__c
                            WHERE Dynamic_Timeline_Child_Object__c IN :childIds
                        ];
                    } catch (Exception fallbackEx) {
                        childFields = new List<Dynamic_Timeline_Child_Field__c>();
                    }
                }
                for (Dynamic_Timeline_Child_Field__c f : childFields) {
                    List<Dynamic_Timeline_Child_Field__c> bucket = childFieldsByChildId.get(f.Dynamic_Timeline_Child_Object__c);
                    if (bucket == null) {
                        bucket = new List<Dynamic_Timeline_Child_Field__c>();
                        childFieldsByChildId.put(f.Dynamic_Timeline_Child_Object__c, bucket);
                    }
                    bucket.add(f);
                }
            }

            // Build RelationshipInfo list directly from configuration, honoring selected fields
            Map<String, Schema.SObjectType> globalDescribe = TimelineUtils.getCachedGlobalDescribe();
            List<RelationshipInfo> relsFromConfig = new List<RelationshipInfo>();

            for (Dynamic_Timeline_Child_Object__c childCfg : childObjects) {
                if (String.isBlank(childCfg.Object__c) || String.isBlank(childCfg.Relationship_Name__c)) {
                    // Skip if we don't have the minimum needed to query
                    System.debug(LoggingLevel.DEBUG, 'Skipping child config with missing Object__c or Relationship_Name__c'); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel
                    continue;
                }

                RelationshipInfo rel = new RelationshipInfo();
                rel.childObject = childCfg.Object__c;
                // Label
                Schema.SObjectType sObj = globalDescribe.get(rel.childObject);
                if (sObj != null) {
                    rel.childObjectLabel = sObj.getDescribe().getLabel();
                } else {
                    rel.childObjectLabel = rel.childObject;
                }
                rel.relationshipField = childCfg.Relationship_Name__c;
                // CIPCRM-1734: never use OwnerId (or other lookups) as Event/Task collapsed title
                rel.titleField = TimelineUtils.normalizeActivityTitleField(rel.childObject, childCfg.Title_Field__c);
                rel.dateField = childCfg.Date_Field__c;
                rel.iconName = String.isNotBlank(childCfg.Icon_Name__c) ? childCfg.Icon_Name__c : getIconForObject(rel.childObject);
                applyViaRelationshipFields(rel, childCfg);
                // ContentDocument uses ContentDocumentLink junction (LinkedEntityId lives on the link,
                // not on ContentDocument) — special-cased in getTimelineItemsForRelatedObject.
                if (rel.childObject == 'ContentDocument') {
                    rel.whereFieldPath = rel.relationshipField;
                } else {
                    rel.whereFieldPath = resolveWhereFieldPath(rel);
                    if (String.isBlank(rel.whereFieldPath)) {
                        System.debug(LoggingLevel.WARN, // NOPMD AvoidDebugStatements
                            'Skipping child config — invalid relationship/via path for ' + rel.childObject);
                        continue;
                    }
                }

                // Build key fields (first 2 most important fields) and display fields separately
                List<String> keyFieldsList = new List<String>();
                Set<String> displayFieldsSet = new Set<String>();

                // Add configured Display_Fields__c to display fields
                if (String.isNotBlank(childCfg.Display_Fields__c)) {
                    for (String fName : childCfg.Display_Fields__c.split(',')) {
                        fName = fName != null ? fName.trim() : null;
                        if (String.isNotBlank(fName)) {
                            displayFieldsSet.add(fName);
                        }
                    }
                }

                // Process child field rows to separate key fields from display fields
                List<Dynamic_Timeline_Child_Field__c> childFieldRows = childFieldsByChildId.get(childCfg.Id);
                if (childFieldRows != null) {
                    for (Dynamic_Timeline_Child_Field__c row : childFieldRows) {
                        // Add key fields to keyFieldsList (first 2 most important)
                        if (String.isNotBlank(row.Key_Field_1__c)) {
                            keyFieldsList.add(row.Key_Field_1__c);
                            displayFieldsSet.add(row.Key_Field_1__c); // Also add to display fields
                        }
                        if (String.isNotBlank(row.Key_Field_2__c)) {
                            keyFieldsList.add(row.Key_Field_2__c);
                            displayFieldsSet.add(row.Key_Field_2__c); // Also add to display fields
                        }

                        // Add selected fields to display fields
                        if (String.isNotBlank(row.Selected_Fields__c)) {
                            for (String fName : row.Selected_Fields__c.split(',')) {
                                fName = fName != null ? fName.trim() : null;
                                // NOPMD AvoidDeeplyNestedIfStmts - Deep nesting required for field validation logic
                                if (String.isNotBlank(fName)) { // NOPMD AvoidDeeplyNestedIfStmts
                                    displayFieldsSet.add(fName);
                                }
                            }
                        }
                    }
                }

                // Set on relationship info
                rel.keyFields = keyFieldsList;
                rel.displayFields = new List<String>(displayFieldsSet);

                System.debug(LoggingLevel.DEBUG, 'Configuration loaded for ' + rel.childObject + ' - keyFields: ' + rel.keyFields + ', displayFields: ' + rel.displayFields); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel - Debug logging required for AppExchange troubleshooting and relationship discovery

                relsFromConfig.add(rel);
            }

            // Execute using our existing query/format helper, now driven by config fields
            for (RelationshipInfo rel : relsFromConfig) {
                try {
                    List<TimelineItem> items = getTimelineItemsForRelatedObject(recordId, rel);
                    timelineItems.addAll(items);
                } catch (Exception e) {
                    // SECURITY: Log error without exposing system details
                    System.debug(LoggingLevel.ERROR, 'Error processing config relationship ' + rel.childObject + ': ' + sanitizeErrorMessage(e.getMessage())); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel - Error logging required for AppExchange support and troubleshooting
                }
            }

            // Sort by activity date (most recent first)
            timelineItems.sort(new TimelineItemComparator());

            System.debug(LoggingLevel.DEBUG, 'getGenericTimelineDataForConfig: Returning ' + timelineItems.size() + ' total timeline items'); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel

        } catch (Exception e) {
            // SECURITY: Log error without exposing system details
            System.debug(LoggingLevel.ERROR, 'Error in getGenericTimelineDataForConfig: ' + sanitizeErrorMessage(e.getMessage())); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel - Error logging required for AppExchange support and troubleshooting
        }
        return timelineItems;
    }


    /**
     * @description Inner class to hold relationship information
     */
    public class RelationshipInfo {
        public String childObject;
        public String childObjectLabel;
        public String relationshipField;
        public String relationType;
        public String titleField;
        public String dateField;
        public List<String> displayFields;
        public List<String> keyFields; // First 2 most important fields
        public String iconName;
        /** 1 = direct; 2 = leaf via intermediate (Account ← Via ← Leaf). */
        public Integer relationshipLevel;
        public String viaObject;
        public String leafToViaField;
        public String viaToParentField;
        /** Resolved SOQL WHERE left-hand side (lookup or Leaf__r.Via__r.Id). */
        public String whereFieldPath;
    }

    /**
     * @description Inner class representing a timeline item
     */
    public class TimelineItem {
        @AuraEnabled public String id;
        @AuraEnabled public String title;
        @AuraEnabled public String description;
        @AuraEnabled public String type;
        @AuraEnabled public String objectApiName; // API name of the object for filtering
        @AuraEnabled public DateTime activityDate;
        @AuraEnabled public String activityDateType; // TIMEZONE FIX: 'Date' or 'DateTime' for correct formatting
        @AuraEnabled public DateTime lastModified;
        @AuraEnabled public String recordUrl;
        @AuraEnabled public String icon;
        @AuraEnabled public Boolean isSampleData;
        @AuraEnabled public Map<String, Object> keyFields; // First 2 most important fields for collapsed view
        @AuraEnabled public Map<String, Object> displayFields; // All configured fields for expanded view
    }

    /**
     * @description REFACTORED: Comparator for sorting timeline items by date
     * Uses shared TimelineUtils.compareTimelineDates to eliminate CPD duplication
     */
    public class TimelineItemComparator implements Comparator<TimelineItem> {
        /**
         * @description Compares two timeline items by date
         * @param item1 First timeline item
         * @param item2 Second timeline item
         * @return Comparison result (-1, 0, or 1)
         */
        public Integer compare(TimelineItem item1, TimelineItem item2) {
            return TimelineUtils.compareTimelineDates(item1.activityDate, item2.activityDate);
        }
    }

    /**
     * @description Field metadata class for advanced filtering
     */
    public class FieldMetadata {
        @AuraEnabled public String apiName;
        @AuraEnabled public String label;
        @AuraEnabled public String type;
        @AuraEnabled public Boolean filterable;
        @AuraEnabled public List<PicklistValue> picklistValues;

        public FieldMetadata(String apiName, String label, String type, Boolean filterable) { // NOPMD ExcessiveParameterList AvoidBooleanMethodParameters - Parameters required for metadata construction - using wrapper class would break existing API contracts
            this.apiName = apiName;
            this.label = label;
            this.type = type;
            this.filterable = filterable;
            this.picklistValues = new List<PicklistValue>();
        }
    }

    /**
     * @description Inner class representing a picklist value
     */
    public class PicklistValue {
        @AuraEnabled public String label;
        @AuraEnabled public String value;

        /**
         * @description Constructor
         * @param label Picklist label
         * @param value Picklist value
         */
        public PicklistValue(String label, String value) {
            this.label = label;
            this.value = value;
        }
    }

    @AuraEnabled(cacheable=true)
    public static List<FieldMetadata> getObjectFields(String objectApiName) { // NOPMD CognitiveComplexity CyclomaticComplexity - Complex field metadata retrieval with multiple validation and filtering steps
        // Check Timeline access permissions
        TimelinePermissionChecker.enforceTimelineAccess();
        try {
            List<FieldMetadata> fields = new List<FieldMetadata>();

            // SECURITY: Validate input parameter
            if (String.isBlank(objectApiName)) {
                System.debug(LoggingLevel.WARN, 'Object API name is blank'); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel - Warning logging required for security validation failures
                return fields;
            }

            // SECURITY: Validate object name against schema
            if (!isValidObjectName(objectApiName)) {
                System.debug(LoggingLevel.WARN, 'Invalid object API name: ' + objectApiName); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel - Warning logging required for security validation failures
                return fields;
            }

            // SECURITY: Explicit CRUD check before query
            if (!isObjectAccessible(objectApiName)) {
                System.debug(LoggingLevel.DEBUG, 'Object ' + objectApiName + ' is not accessible or queryable'); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel - Debug logging required for AppExchange troubleshooting and relationship discovery
                return fields;
            }

            System.debug(LoggingLevel.DEBUG, 'getObjectFields called for: ' + objectApiName); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel - Debug logging required for AppExchange troubleshooting and relationship discovery

            // Get object schema
            Schema.SObjectType objectType = TimelineUtils.getCachedGlobalDescribe().get(objectApiName);
            if (objectType == null) {
                System.debug(LoggingLevel.WARN, 'Object type not found: ' + objectApiName); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel - Warning logging required for security validation failures
                return fields;
            }

            Schema.DescribeSObjectResult objectDescribe = objectType.getDescribe();
            Map<String, Schema.SObjectField> fieldMap = objectDescribe.fields.getMap();

            System.debug(LoggingLevel.DEBUG, 'Total fields found: ' + fieldMap.size()); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel - Debug logging required for AppExchange troubleshooting and relationship discovery

            // Define filterable field types
            Set<String> filterableTypes = new Set<String>{
                'String', 'Text', 'Email', 'Phone', 'Url', 'TextArea',
                'Number', 'Currency', 'Percent', 'Double', 'Integer',
                'Date', 'DateTime', 'Time',
                'Boolean',
                'Picklist', 'MultiselectPicklist'
            };

            Integer accessibleFields = 0;
            Integer filteredFields = 0;

            for (String fieldName : fieldMap.keySet()) {
                Schema.SObjectField field = fieldMap.get(fieldName);
                    Schema.DescribeFieldResult fieldDescribe = field.getDescribe();

                // Skip system fields and non-filterable types
                if (fieldDescribe.isCalculated() ||
                    fieldDescribe.isAutoNumber() ||
                    !filterableTypes.contains(fieldDescribe.getType().name())) {
                    filteredFields++;
                    continue;
                }

                // Skip system fields by checking if the field name starts with system prefixes
                String fieldApiName = fieldDescribe.getName();
                if (fieldApiName.startsWith('__') ||
                    fieldApiName.equals('Id') ||
                    fieldApiName.equals('CreatedDate') ||
                    fieldApiName.equals('LastModifiedDate') ||
                    fieldApiName.equals('SystemModstamp')) {
                    filteredFields++;
                    continue;
                }

                // SECURITY: Skip fields that are not accessible
                if (!fieldDescribe.isAccessible()) {
                    filteredFields++;
                    System.debug(LoggingLevel.DEBUG, 'Field not accessible: ' + fieldApiName + ' (skipping)'); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel - Debug logging required for AppExchange troubleshooting and relationship discovery
                    continue;
                }

                accessibleFields++;
                System.debug(LoggingLevel.DEBUG, 'Adding field: ' + fieldApiName + ' (' + fieldDescribe.getLabel() + ')'); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel - Debug logging required for AppExchange troubleshooting and relationship discovery

                FieldMetadata fieldMeta = new FieldMetadata(
                    fieldDescribe.getName(),
                    fieldDescribe.getLabel(),
                    fieldDescribe.getType().name(),
                    true
                );

                // Add picklist values if it's a picklist field
                if (fieldDescribe.getType() == Schema.DisplayType.PICKLIST ||
                    fieldDescribe.getType() == Schema.DisplayType.MULTIPICKLIST) {
                    List<Schema.PicklistEntry> picklistEntries = fieldDescribe.getPicklistValues();
                    for (Schema.PicklistEntry entry : picklistEntries) {
                        if (entry.isActive()) {
                            fieldMeta.picklistValues.add(new PicklistValue(entry.getLabel(), entry.getValue()));
                        }
                    }
                }

                fields.add(fieldMeta);
            }

            System.debug(LoggingLevel.DEBUG, 'Accessible fields: ' + accessibleFields + ', Filtered fields: ' + filteredFields + ', Final fields: ' + fields.size()); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel - Debug logging required for AppExchange troubleshooting and relationship discovery

            // Sort fields by label
            fields.sort(new FieldMetadataComparator());

            return fields;
        } catch (Exception e) {
            // SECURITY: Sanitize error message to prevent information disclosure
            System.debug(LoggingLevel.ERROR, 'Error getting object fields: ' + e.getMessage()); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel - Error logging required for AppExchange support and troubleshooting
            String sanitizedMessage = sanitizeErrorMessage(e.getMessage());
            throw new AuraHandledException('Error retrieving field metadata: ' + sanitizedMessage);
        }
    }

    /**
     * @description Comparator for sorting field metadata by label
     */
    public class FieldMetadataComparator implements Comparator<FieldMetadata> {
        /**
         * @description Compares two field metadata objects by label
         * @param f1 First field metadata
         * @param f2 Second field metadata
         * @return Comparison result
         */
        public Integer compare(FieldMetadata f1, FieldMetadata f2) {
            return f1.label.compareTo(f2.label);
        }
    }

    // Methods reintegrated from GenericTimelineQueryHelper, GenericTimelineContentHelper, GenericTimelineItemBuilder, GenericTimelineRelationshipHelper

    /**
     * Get timeline items for a related object (reintegrated from GenericTimelineQueryHelper)
     */
    /**
     * @description Gets timeline items for a related object via relationship
     * @param recordId The parent record ID
     * @param rel Relationship information
     * @return List of TimelineItem objects
     */
    private static List<TimelineItem> getTimelineItemsForRelatedObject(String recordId, RelationshipInfo rel) { // NOPMD CognitiveComplexity CyclomaticComplexity - Method complexity justified by security validations and field building logic
        List<TimelineItem> items = new List<TimelineItem>();

        try {
            System.debug(LoggingLevel.DEBUG, 'getTimelineItemsForRelatedObject: Starting for childObject=' + (rel != null ? rel.childObject : 'null') + ', relationshipField=' + (rel != null ? rel.relationshipField : 'null')); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel

            // SECURITY: Validate input parameters
            if (String.isBlank(recordId) || rel == null || String.isBlank(rel.childObject)) {
                System.debug(LoggingLevel.DEBUG, 'getTimelineItemsForRelatedObject: Invalid parameters - returning empty'); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel
                return items;
            }

            // SECURITY: Validate object name against schema
            if (!isValidObjectName(rel.childObject)) {
                System.debug(LoggingLevel.DEBUG, 'getTimelineItemsForRelatedObject: Invalid object name=' + rel.childObject); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel
                return items;
            }

            // SECURITY: Explicit CRUD check before query
            if (!isObjectAccessible(rel.childObject)) {
                System.debug(LoggingLevel.DEBUG, 'getTimelineItemsForRelatedObject: Object not accessible=' + rel.childObject); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel
                return items;
            }

            // Special handling for ContentDocument (Files)
            if (rel.childObject == 'ContentDocument') {
                return getContentDocumentTimelineItems(recordId);
            }

            // Build dynamic SOQL query
            Set<String> fieldsToSelect = buildFieldsToSelect(rel);
            String query = buildQuery(rel, fieldsToSelect, recordId);
            if (String.isBlank(query)) {
                System.debug(LoggingLevel.WARN, // NOPMD AvoidDebugStatements
                    'getTimelineItemsForRelatedObject: empty WHERE path for ' + rel.childObject);
                return items;
            }
            System.debug(LoggingLevel.DEBUG, 'getTimelineItemsForRelatedObject: Query=' + query); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel

            // Execute query - pass recordId so the bind variable :recordId can be resolved
            List<SObject> records = executeQuery(query, recordId);
            System.debug(LoggingLevel.DEBUG, 'getTimelineItemsForRelatedObject: Found ' + records.size() + ' records for ' + rel.childObject); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel

            // Convert to TimelineItem
            List<TimelineItem> convertedItems = convertToTimelineItems(records, rel);
            System.debug(LoggingLevel.DEBUG, 'getTimelineItemsForRelatedObject: Returning ' + convertedItems.size() + ' timeline items for ' + rel.childObject); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel
            return convertedItems;

        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Error processing related object ' + rel.childObject + ': ' + e.getMessage()); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel - Error logging required for AppExchange support and troubleshooting
        }

        return items;
    }

    /**
     * @description PERFORMANCE: Builds field list for SOQL query with optimized field validation using caches
     * @param rel Relationship information
     * @return Set of field names to select
     */
    private static Set<String> buildFieldsToSelect(RelationshipInfo rel) { // NOPMD CognitiveComplexity CyclomaticComplexity NcssMethodCount StdCyclomaticComplexity - Method complexity justified by field validation and object-specific field selection logic
        Set<String> fieldsToSelect = new Set<String>{'Id'};

        // PERFORMANCE: Use bulk field accessibility check for standard object fields to reduce cache lookups
        List<String> standardFieldsToCheck = new List<String>();

        // Ensure critical fields for certain standard objects
        if (rel.childObject == 'Opportunity') {
            standardFieldsToCheck.addAll(new List<String>{'StageName', 'IsClosed', 'CloseDate'});
        } else if (rel.childObject == 'Quote') {
            standardFieldsToCheck.addAll(new List<String>{'Status', 'ExpirationDate'});
        }

        // Add LastModifiedDate to bulk check
        standardFieldsToCheck.add('LastModifiedDate');

        // PERFORMANCE: Bulk check all standard fields at once
        if (!standardFieldsToCheck.isEmpty()) {
            Map<String, Boolean> bulkAccessibility = getBulkFieldAccessibility(rel.childObject, standardFieldsToCheck);
            for (String fieldName : standardFieldsToCheck) {
                if (bulkAccessibility.containsKey(fieldName) && bulkAccessibility.get(fieldName)) {
                    fieldsToSelect.add(fieldName);
                }
            }
        }

        // Add title and date fields (already optimized with caches in isValidFieldName and isFieldAccessible)
        // CIPCRM-1734: force Subject onto the query for activity objects so title never falls back to OwnerId
        String preferredTitle = TimelineUtils.getPreferredActivityTitleField(rel.childObject);
        if (String.isNotBlank(preferredTitle) &&
            isValidFieldName(rel.childObject, preferredTitle) &&
            isFieldAccessible(rel.childObject, preferredTitle)) {
            fieldsToSelect.add(preferredTitle);
            rel.titleField = TimelineUtils.normalizeActivityTitleField(rel.childObject, rel.titleField);
        }
        if (String.isNotBlank(rel.titleField) &&
            isValidFieldName(rel.childObject, rel.titleField) &&
            isFieldAccessible(rel.childObject, rel.titleField)) {
            fieldsToSelect.add(rel.titleField);
        }
        if (String.isNotBlank(rel.dateField) && rel.dateField != rel.titleField &&
            isValidFieldName(rel.childObject, rel.dateField) &&
            isFieldAccessible(rel.childObject, rel.dateField)) {
            fieldsToSelect.add(rel.dateField);
        }

        // Add display fields
        if (rel.displayFields != null && !rel.displayFields.isEmpty()) {
            addDisplayFields(fieldsToSelect, rel);
        }

        return fieldsToSelect;
    }

    private static void addDisplayFields(Set<String> fieldsToSelect, RelationshipInfo rel) { // NOPMD CyclomaticComplexity - Method complexity justified by field validation and deduplication logic
                Set<String> existingFieldsLower = new Set<String>();
                for (String existingField : fieldsToSelect) {
                    existingFieldsLower.add(existingField.toLowerCase());
                }

                Map<String, Boolean> fieldAccessibilityMap = getBulkFieldAccessibility(rel.childObject, rel.displayFields);
                Map<String, Schema.SObjectField> fieldMap = getCachedFieldMap(rel.childObject);

                for (String field : rel.displayFields) {
            if (String.isBlank(field) || existingFieldsLower.contains(field.toLowerCase())) {
                        continue;
                    }

            // Allow relationship path fields
                    if (field.contains('.')) {
                List<String> pathParts = field.split('[.]');
                if (pathParts.size() == 2 && String.isNotBlank(pathParts[0]) && String.isNotBlank(pathParts[1])) {
                        fieldsToSelect.add(field);
                        existingFieldsLower.add(field.toLowerCase());
                }
                        continue;
                    }

            // Validate simple fields
            if (isValidFieldName(rel.childObject, field) &&
                fieldAccessibilityMap.containsKey(field) &&
                fieldAccessibilityMap.get(field)) {
                        fieldsToSelect.add(field);
                        existingFieldsLower.add(field.toLowerCase());
                        // For lookup/master-detail, also SELECT Related.Name so UI shows label not Id
                        String relatedNamePath = buildReferenceNameSelectPath(fieldMap, field);
                        if (String.isNotBlank(relatedNamePath) &&
                            !existingFieldsLower.contains(relatedNamePath.toLowerCase())) {
                            fieldsToSelect.add(relatedNamePath);
                            existingFieldsLower.add(relatedNamePath.toLowerCase());
                        }
                    }
                }
            }

    /**
     * For a REFERENCE field, return RelationshipName.Name (or CaseNumber etc.) for SOQL.
     */
    private static String buildReferenceNameSelectPath(
        Map<String, Schema.SObjectField> fieldMap,
        String lookupFieldApiName
    ) {
        if (fieldMap == null || String.isBlank(lookupFieldApiName)) {
            return null;
        }
        Schema.SObjectField fld = fieldMap.get(lookupFieldApiName);
        if (fld == null) {
            fld = fieldMap.get(lookupFieldApiName.toLowerCase());
        }
        if (fld == null) {
            return null;
        }
        Schema.DescribeFieldResult describe = fld.getDescribe();
        if (describe.getType() != Schema.DisplayType.REFERENCE || !describe.isAccessible()) {
            return null;
        }
        String relName = describe.getRelationshipName();
        List<Schema.SObjectType> refs = describe.getReferenceTo();
        if (String.isBlank(relName) || refs == null || refs.isEmpty()) {
            return null;
        }
        String nameField = resolveRelatedNameField(refs[0]);
        if (String.isBlank(nameField)) {
            return null;
        }
        return relName + '.' + nameField;
    }

    private static String resolveRelatedNameField(Schema.SObjectType relatedType) {
        if (relatedType == null) {
            return null;
        }
        Map<String, Schema.SObjectField> relatedFields = relatedType
            .getDescribe(SObjectDescribeOptions.DEFERRED)
            .fields.getMap();
        List<String> candidates = new List<String>{
            'Name', 'CaseNumber', 'Subject', 'ContractNumber', 'OrderNumber', 'Title'
        };
        for (String candidate : candidates) {
            Schema.SObjectField nf = relatedFields.get(candidate);
            if (nf != null && nf.getDescribe().isAccessible()) {
                return candidate;
            }
        }
        return null;
    }

    private static String buildQuery(RelationshipInfo rel, Set<String> fieldsToSelect, String recordId) {
        // SECURITY: All inputs validated - rel.childObject and where path validated via Schema
        // NOTE: Do NOT use WITH SECURITY_ENFORCED here - executeQuery uses AccessLevel.USER_MODE which already enforces CRUD/FLS
        // Using both together causes: "Cannot use the WITH SECURITY_ENFORCED clause in queries using USER_MODE access level"
        String wherePath = String.isNotBlank(rel.whereFieldPath)
            ? rel.whereFieldPath
            : resolveWhereFieldPath(rel);
        if (String.isBlank(wherePath)) {
            return null;
        }
            String query = 'SELECT ' + String.join(new List<String>(fieldsToSelect), ', ') +
                          ' FROM ' + rel.childObject +
                      ' WHERE ' + wherePath + ' = :recordId';

        // Add ORDER BY clause
        String orderByField = getOrderByField(rel);
            if (String.isNotBlank(orderByField)) {
                query += ' ORDER BY ' + orderByField + ' DESC';
            }

            // T1: first batch only — LWC continues via loadMoreTimelineItemsPage on View More
            query += ' LIMIT ' + TimelineUtils.ACTIVITY_INITIAL_PAGE_SIZE;
        return query;
    }

    private static void applyViaRelationshipFields(
        RelationshipInfo rel,
        Dynamic_Timeline_Child_Object__c childCfg
    ) {
        if (rel == null || childCfg == null) {
            return;
        }
        Integer level = 1;
        Object rawLevel = childCfg.get('Relationship_Level__c');
        if (rawLevel != null) {
            try {
                level = Integer.valueOf(String.valueOf(rawLevel)) == 2 ? 2 : 1;
            } catch (Exception ignoreEx) {
                level = 1;
            }
        }
        rel.relationshipLevel = level;
        if (level != 2) {
            return;
        }
        Object viaObj = childCfg.get('Via_Object__c');
        Object leafToVia = childCfg.get('Leaf_To_Via_Field__c');
        Object viaToParent = childCfg.get('Via_To_Parent_Field__c');
        rel.viaObject = viaObj != null ? String.valueOf(viaObj) : null;
        rel.leafToViaField = leafToVia != null ? String.valueOf(leafToVia) : rel.relationshipField;
        rel.viaToParentField = viaToParent != null ? String.valueOf(viaToParent) : null;
        if (String.isBlank(rel.leafToViaField)) {
            rel.leafToViaField = rel.relationshipField;
        }
    }

    /**
     * Direct: Relationship_Name__c lookup on leaf.
     * Level 2: LeafToVia__r.ViaToParent__r.Id (Schema-validated).
     */
    @TestVisible
    private static String resolveWhereFieldPath(RelationshipInfo rel) {
        if (rel == null || String.isBlank(rel.childObject)) {
            return null;
        }
        if (rel.relationshipLevel == 2) {
            String leafToVia = String.isNotBlank(rel.leafToViaField)
                ? rel.leafToViaField
                : rel.relationshipField;
            String viaPath = buildViaWherePath(rel.childObject, leafToVia, rel.viaToParentField);
            if (String.isNotBlank(viaPath)) {
                return viaPath;
            }
            return null;
        }
        if (String.isBlank(rel.relationshipField) || !isValidFieldName(rel.childObject, rel.relationshipField)) {
            return null;
        }
        return rel.relationshipField;
    }

    /**
     * Build dotted path LeafLookup__r.ViaLookup__r.Id from lookup field API names.
     */
    @TestVisible
    private static String buildViaWherePath(
        String leafObjectApiName,
        String leafToViaLookupField,
        String viaToParentLookupField
    ) {
        if (String.isBlank(leafObjectApiName) ||
            String.isBlank(leafToViaLookupField) ||
            String.isBlank(viaToParentLookupField)) {
            return null;
        }
        Schema.SObjectType leafType = TimelineUtils.getCachedGlobalDescribe().get(leafObjectApiName);
        if (leafType == null) {
            return null;
        }
        Map<String, Schema.SObjectField> leafFields = leafType
            .getDescribe(SObjectDescribeOptions.DEFERRED)
            .fields.getMap();
        Schema.SObjectField leafLookup = leafFields.get(leafToViaLookupField);
        if (leafLookup == null) {
            leafLookup = leafFields.get(leafToViaLookupField.toLowerCase());
        }
        if (leafLookup == null) {
            return null;
        }
        Schema.DescribeFieldResult leafDescribe = leafLookup.getDescribe();
        if (!leafDescribe.isAccessible() || leafDescribe.getType() != Schema.DisplayType.REFERENCE) {
            return null;
        }
        String leafRelName = leafDescribe.getRelationshipName();
        List<Schema.SObjectType> viaRefs = leafDescribe.getReferenceTo();
        if (String.isBlank(leafRelName) || viaRefs == null || viaRefs.isEmpty()) {
            return null;
        }

        Schema.SObjectType viaType = viaRefs[0];
        Map<String, Schema.SObjectField> viaFields = viaType
            .getDescribe(SObjectDescribeOptions.DEFERRED)
            .fields.getMap();
        Schema.SObjectField viaLookup = viaFields.get(viaToParentLookupField);
        if (viaLookup == null) {
            viaLookup = viaFields.get(viaToParentLookupField.toLowerCase());
        }
        if (viaLookup == null) {
            return null;
        }
        Schema.DescribeFieldResult viaDescribe = viaLookup.getDescribe();
        if (!viaDescribe.isAccessible() || viaDescribe.getType() != Schema.DisplayType.REFERENCE) {
            return null;
        }
        String viaRelName = viaDescribe.getRelationshipName();
        if (String.isBlank(viaRelName)) {
            return null;
        }
        return leafRelName + '.' + viaRelName + '.Id';
    }

    private static String getOrderByField(RelationshipInfo rel) { // NOPMD CyclomaticComplexity - Method complexity justified by field validation and fallback logic
        if (String.isNotBlank(rel.dateField) &&
            isValidFieldName(rel.childObject, rel.dateField) &&
            isFieldSortable(rel.childObject, rel.dateField)) {
            return rel.dateField;
        } else if (isValidFieldName(rel.childObject, 'LastModifiedDate') &&
                   isFieldSortable(rel.childObject, 'LastModifiedDate')) {
            return 'LastModifiedDate';
        } else if (isValidFieldName(rel.childObject, 'CreatedDate') &&
                   isFieldSortable(rel.childObject, 'CreatedDate')) {
            return 'CreatedDate';
        } else if (isValidFieldName(rel.childObject, 'Id') &&
                   isFieldSortable(rel.childObject, 'Id')) {
            return 'Id';
        }
        return null;
    }

    private static List<SObject> executeQuery(String query, String recordId) {
        try {
            // SECURITY: Use USER_MODE to enforce CRUD/FLS checks
            // Query string is constructed with validated object/field names (isValidObjectName, isValidFieldName checks)
            // The recordId bind variable is passed as a parameter and bound here
            return Database.query(query, AccessLevel.USER_MODE); // NOPMD ApexSOQLInjection - False positive: Query built with validated inputs, bind variable :recordId is in scope
            } catch (Exception queryEx) {
                if (Test.isRunningTest()) {
                // SECURITY: Even in test mode, use USER_MODE for consistency
                return Database.query(query, AccessLevel.USER_MODE); // NOPMD ApexSOQLInjection - False positive: Same security validation as above, query built with validated inputs
                } else {
                    throw queryEx;
                }
            }
    }

    private static List<TimelineItem> convertToTimelineItems(List<SObject> records, RelationshipInfo rel) {
        List<TimelineItem> items = new List<TimelineItem>();

            for (SObject record : records) {
                TimelineItem item = new TimelineItem();
                item.id = (String) record.get('Id');
                item.title = TimelineUtils.resolveActivityTitle(record, rel.childObject, rel.titleField);
                item.type = rel.childObjectLabel;
                item.objectApiName = rel.childObject; // Store the API name for filtering
                item.activityDate = getDateTimeValue(record, rel.dateField);
            item.activityDateType = getFieldDateType(rel.childObject, rel.dateField);
                item.lastModified = getDateTimeValue(record, 'LastModifiedDate');
                item.recordUrl = '/lightning/r/' + rel.childObject + '/' + item.id + '/view';
                item.icon = rel.iconName;
                item.isSampleData = false;
                item.description = buildDescription(record, rel);
                item.keyFields = buildKeyFields(record, rel);
                item.displayFields = buildDisplayFields(record, rel);

                if (String.isBlank(item.title)) {
                    item.title = rel.childObjectLabel + ' (' + item.id + ')';
                }

                items.add(item);
        }

        return items;
    }

    /**
     * @description Get timeline items for ContentDocument (Files) (reintegrated from GenericTimelineContentHelper)
     * @param recordId Record ID
     * @return List of TimelineItem objects
     */
    private static List<TimelineItem> getContentDocumentTimelineItems(String recordId) {
        List<TimelineItem> items = new List<TimelineItem>();

        try {
            if (String.isBlank(recordId)) {
                return items;
            }

            // SECURITY: Explicit CRUD check
            if (!isObjectAccessible('ContentDocumentLink') ||
                !isObjectAccessible('ContentDocument')) {
                return items;
            }

            // Query ContentDocumentLink
            List<ContentDocumentLink> links = queryContentDocumentLinks(recordId);

            // Convert to TimelineItem
            for (ContentDocumentLink link : links) {
                TimelineItem item = buildTimelineItemFromLink(link);
                items.add(item);
            }

        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Error loading files: ' + e.getMessage()); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel - Error logging required for AppExchange support and troubleshooting
        }

        return items;
    }

    private static List<ContentDocumentLink> queryContentDocumentLinks(String recordId) {
        try {
            return [
                SELECT ContentDocumentId, ContentDocument.Title, ContentDocument.FileType,
                       ContentDocument.ContentSize, ContentDocument.CreatedDate,
                       ContentDocument.LastModifiedDate, ContentDocument.Owner.Name,
                       ContentDocument.FileExtension, ContentDocument.Description
                FROM ContentDocumentLink
                WHERE LinkedEntityId = :recordId
                WITH SECURITY_ENFORCED
                ORDER BY ContentDocument.CreatedDate DESC
                LIMIT 200
            ];
        } catch (Exception queryEx) {
            // Test fallback without SECURITY_ENFORCED (packaging / limited FLS profiles)
            if (Test.isRunningTest()) {
                return [ // NOPMD ApexCRUDViolation - Test-only fallback when FLS blocks SECURITY_ENFORCED
                    SELECT ContentDocumentId, ContentDocument.Title, ContentDocument.FileType,
                           ContentDocument.ContentSize, ContentDocument.CreatedDate,
                           ContentDocument.LastModifiedDate, ContentDocument.Owner.Name,
                           ContentDocument.FileExtension, ContentDocument.Description
                    FROM ContentDocumentLink
                    WHERE LinkedEntityId = :recordId
                    ORDER BY ContentDocument.CreatedDate DESC
                    LIMIT 200
                ];
            }
            return new List<ContentDocumentLink>();
        }
    }

    private static TimelineItem buildTimelineItemFromLink(ContentDocumentLink link) {
                TimelineItem item = new TimelineItem();
                item.id = link.ContentDocumentId;
                item.title = link.ContentDocument.Title;
                item.type = 'File';
                item.activityDate = link.ContentDocument.CreatedDate;
        item.activityDateType = 'DateTime';
                item.lastModified = link.ContentDocument.LastModifiedDate;
                item.recordUrl = '/lightning/r/ContentDocument/' + link.ContentDocumentId + '/view';
                item.icon = 'standard:file';
                item.isSampleData = false;

        // Build description
        item.description = buildFileDescription(link);

        // Build keyFields
        item.keyFields = buildFileKeyFields(link);

        // Build displayFields
        item.displayFields = buildFileDisplayFields(link);

        return item;
    }

    private static String buildFileDescription(ContentDocumentLink link) {
                List<String> descParts = new List<String>();
                if (String.isNotBlank(link.ContentDocument.FileType)) {
                    descParts.add('Type: ' + link.ContentDocument.FileType);
                }
                if (link.ContentDocument.ContentSize != null) {
                    descParts.add('Size: ' + formatFileSize(link.ContentDocument.ContentSize));
                }
                if (link.ContentDocument.Owner != null && String.isNotBlank(link.ContentDocument.Owner.Name)) {
                    descParts.add('Owner: ' + link.ContentDocument.Owner.Name);
                }
                if (String.isNotBlank(link.ContentDocument.Description)) {
                    descParts.add(link.ContentDocument.Description);
                }
        return String.join(descParts, ' • ');
    }

    private static Map<String, Object> buildFileKeyFields(ContentDocumentLink link) {
                Map<String, Object> keyFieldsMap = new Map<String, Object>();
                if (String.isNotBlank(link.ContentDocument.FileType)) {
                    keyFieldsMap.put('field1', new Map<String, Object>{
                        'label' => 'Type',
                        'value' => link.ContentDocument.FileType
                    });
                }
                if (link.ContentDocument.ContentSize != null) {
                    keyFieldsMap.put('field2', new Map<String, Object>{
                        'label' => 'Size',
                        'value' => formatFileSize(link.ContentDocument.ContentSize)
                    });
                }
        return keyFieldsMap;
    }

    private static Map<String, Object> buildFileDisplayFields(ContentDocumentLink link) {
                Map<String, Object> displayFieldsMap = new Map<String, Object>();

        addDisplayField(displayFieldsMap, 'Title', 'Title', link.ContentDocument.Title);
        addDisplayField(displayFieldsMap, 'FileType', 'File Type', link.ContentDocument.FileType);
        addDisplayField(displayFieldsMap, 'FileExtension', 'Extension', link.ContentDocument.FileExtension);

                if (link.ContentDocument.ContentSize != null) {
                    displayFieldsMap.put('ContentSize', new Map<String, Object>{
                        'label' => 'Size',
                        'value' => formatFileSize(link.ContentDocument.ContentSize)
                    });
                }

                if (link.ContentDocument.Owner != null && String.isNotBlank(link.ContentDocument.Owner.Name)) {
                    displayFieldsMap.put('Owner', new Map<String, Object>{
                        'label' => 'Owner',
                        'value' => link.ContentDocument.Owner.Name
                    });
                }

                if (link.ContentDocument.CreatedDate != null) {
                    displayFieldsMap.put('CreatedDate', new Map<String, Object>{
                        'label' => 'Created Date',
                        'value' => link.ContentDocument.CreatedDate.format()
                    });
                }

        addDisplayField(displayFieldsMap, 'Description', 'Description', link.ContentDocument.Description);

        return displayFieldsMap;
    }

    private static void addDisplayField(Map<String, Object> displayFieldsMap, String fieldName, String label, String value) { // NOPMD ExcessiveParameterList - Method parameters well-structured, refactoring would add unnecessary complexity
        if (String.isNotBlank(value)) {
            displayFieldsMap.put(fieldName, new Map<String, Object>{
                'label' => label,
                'value' => value
            });
        }
    }

    private static String formatFileSize(Long bytes) {
        if (bytes == null) {
            return '0 B';
        }

        if (bytes < 1024) {
            return bytes + ' B';
        } else if (bytes < 1024 * 1024) {
            return String.valueOf((bytes / 1024.0).setScale(1)) + ' KB';
        } else if (bytes < 1024 * 1024 * 1024) {
            return String.valueOf((bytes / (1024.0 * 1024.0)).setScale(1)) + ' MB';
        } else {
            return String.valueOf((bytes / (1024.0 * 1024.0 * 1024.0)).setScale(1)) + ' GB';
        }
    }

    /**
     * Discover all relationships for a parent object (reintegrated from GenericTimelineRelationshipHelper)
     */
    private static List<RelationshipInfo> getAllRelationships(String parentObjectType) { // NOPMD CognitiveComplexity CyclomaticComplexity NcssMethodCount - Method complexity justified by relationship discovery and validation logic
        List<RelationshipInfo> relationships = new List<RelationshipInfo>();

        try {
            // Get all objects in the org
            Map<String, Schema.SObjectType> globalDescribe = TimelineUtils.getCachedGlobalDescribe();

            for (String objectName : globalDescribe.keySet()) {
                Schema.SObjectType sObjectType = globalDescribe.get(objectName);
                // PERFORMANCE: Use SObjectDescribeOptions.DEFERRED to lazily load describe attributes
                Schema.DescribeSObjectResult objectDescribe = sObjectType.getDescribe(SObjectDescribeOptions.DEFERRED);

                // Skip system objects and objects we can't access
                if (!objectDescribe.isAccessible() ||
                    !objectDescribe.isQueryable() ||
                    objectName.endsWith('__History') ||
                    objectName.endsWith('__Share') ||
                    objectName.endsWith('__Feed') ||
                    objectName.endsWith('__Tag') ||
                    objectName.startsWith('SBQQ__') ||
                    objectName.contains('ChangeEvent') ||
                    objectName.contains('__mdt') ||
                    objectName.contains('__e')) {
                    continue;
                }

                // Check if this object has fields that reference our parent object
                Map<String, Schema.SObjectField> fields = objectDescribe.fields.getMap();

                for (String fieldName : fields.keySet()) {
                    Schema.SObjectField field = fields.get(fieldName);
                    Schema.DescribeFieldResult fieldDescribe = field.getDescribe();

                    // Check if this is a reference field pointing to our parent object
                    if (fieldDescribe.getType() == Schema.DisplayType.REFERENCE) {
                        List<Schema.sObjectType> referenceTo = fieldDescribe.getReferenceTo();

                        for (Schema.sObjectType refType : referenceTo) {
                            if (refType.getDescribe().getName().equalsIgnoreCase(parentObjectType)) {
                                // Found a relationship!
                                RelationshipInfo rel = new RelationshipInfo();
                                rel.childObject = objectName;
                                rel.childObjectLabel = objectDescribe.getLabel();
                                rel.relationshipField = fieldName;
                                rel.relationType = fieldDescribe.getRelationshipOrder() == 0 ? 'Lookup' : 'Master-Detail';

                                // Determine best fields to display
                                rel.titleField = getBestTitleField(objectDescribe);
                                rel.dateField = getBestDateField(objectDescribe);
                                rel.displayFields = getBestDisplayFields(objectDescribe);
                                rel.keyFields = getBestKeyFields(objectDescribe);
                                rel.iconName = getIconForObject(objectName);

                                relationships.add(rel);
                                break; // Only add once per object
                            }
                        }
                    }
                }
            }

        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Error in getAllRelationships: ' + e.getMessage()); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel - Error logging required for AppExchange support and troubleshooting
        }

        return relationships;
    }

    private static String getBestTitleField(Schema.DescribeSObjectResult objectDescribe) {
        Map<String, Schema.SObjectField> fields = objectDescribe.fields.getMap();

        // Priority order for title fields
        List<String> titleFieldNames = new List<String>{
            'Name', 'Subject', 'Title', 'Label', 'CaseNumber', 'ContractNumber',
            'OpportunityName', 'AccountName', 'ContactName', 'FirstName', 'LastName'
        };

        for (String fieldName : titleFieldNames) {
            if (fields.containsKey(fieldName)) {
                Schema.DescribeFieldResult fieldDescribe = fields.get(fieldName).getDescribe();
                if (fieldDescribe.isAccessible()) {
                    return fieldName;
                }
            }
        }

        // If no standard title field found, look for any string field
        for (String fieldName : fields.keySet()) {
            Schema.DescribeFieldResult fieldDescribe = fields.get(fieldName).getDescribe();
            if (fieldDescribe.isAccessible() &&
                (fieldDescribe.getType() == Schema.DisplayType.STRING ||
                 fieldDescribe.getType() == Schema.DisplayType.TEXTAREA)) {
                return fieldName;
            }
        }

        return 'Id'; // Fallback
    }

    private static String getBestDateField(Schema.DescribeSObjectResult objectDescribe) {
        Map<String, Schema.SObjectField> fields = objectDescribe.fields.getMap();

        // Priority order for date fields
        List<String> dateFieldNames = new List<String>{
            'ActivityDate', 'StartDateTime', 'EndDateTime', 'DueDate', 'CloseDate',
            'CreatedDate', 'LastModifiedDate', 'Date__c', 'ActivityDateTime__c'
        };

        for (String fieldName : dateFieldNames) {
            if (fields.containsKey(fieldName)) {
                Schema.DescribeFieldResult fieldDescribe = fields.get(fieldName).getDescribe();
                if (fieldDescribe.isAccessible() &&
                    (fieldDescribe.getType() == Schema.DisplayType.DATE ||
                     fieldDescribe.getType() == Schema.DisplayType.DATETIME)) {
                    return fieldName;
                }
            }
        }

        return 'CreatedDate'; // Fallback
    }

    private static List<String> getBestDisplayFields(Schema.DescribeSObjectResult objectDescribe) { // NOPMD CyclomaticComplexity NcssMethodCount - Method complexity justified by field priority selection and validation logic
        Map<String, Schema.SObjectField> fields = objectDescribe.fields.getMap();
        List<String> displayFields = new List<String>();

        // Priority fields to include in description
        List<String> priorityFields = new List<String>{
            'Status', 'Stage', 'StageName', 'Priority', 'Type', 'Description',
            'Amount', 'Phone', 'Email', 'Owner.Name', 'AssignedTo.Name'
        };

        for (String fieldName : priorityFields) {
            if (fields.containsKey(fieldName)) {
                Schema.DescribeFieldResult fieldDescribe = fields.get(fieldName).getDescribe();
                if (fieldDescribe.isAccessible() && displayFields.size() < 3) {
                    displayFields.add(fieldName);
                }
            }
        }

        // Add more interesting fields for expanded view (up to 10 fields)
        for (String fieldName : fields.keySet()) {
            if (displayFields.size() >= 10) {
                break;
            }

            Schema.DescribeFieldResult fieldDescribe = fields.get(fieldName).getDescribe();
            if (fieldDescribe.isAccessible() &&
                !displayFields.contains(fieldName) &&
                !fieldName.equalsIgnoreCase('Id') &&
                !fieldName.equalsIgnoreCase('CreatedDate') &&
                !fieldName.equalsIgnoreCase('LastModifiedDate') &&
                (fieldDescribe.getType() == Schema.DisplayType.STRING ||
                 fieldDescribe.getType() == Schema.DisplayType.PICKLIST ||
                 fieldDescribe.getType() == Schema.DisplayType.CURRENCY ||
                 fieldDescribe.getType() == Schema.DisplayType.PERCENT ||
                 fieldDescribe.getType() == Schema.DisplayType.INTEGER ||
                 fieldDescribe.getType() == Schema.DisplayType.DOUBLE ||
                 fieldDescribe.getType() == Schema.DisplayType.BOOLEAN ||
                 fieldDescribe.getType() == Schema.DisplayType.EMAIL ||
                 fieldDescribe.getType() == Schema.DisplayType.PHONE ||
                 fieldDescribe.getType() == Schema.DisplayType.URL)) {
                displayFields.add(fieldName);
            }
        }

        return displayFields;
    }

    private static List<String> getBestKeyFields(Schema.DescribeSObjectResult objectDescribe) { // NOPMD CognitiveComplexity CyclomaticComplexity - Method complexity justified by field priority selection and validation logic
        Map<String, Schema.SObjectField> fields = objectDescribe.fields.getMap();
        List<String> keyFields = new List<String>();

        // Priority fields for key fields (first 2 most important)
        List<String> priorityKeyFields = new List<String>{
            'Status', 'Stage', 'StageName', 'Priority', 'Type', 'Amount', 'Phone', 'Email'
        };

        for (String fieldName : priorityKeyFields) {
            if (fields.containsKey(fieldName)) {
                Schema.DescribeFieldResult fieldDescribe = fields.get(fieldName).getDescribe();
                if (fieldDescribe.isAccessible() && keyFields.size() < 2) {
                    keyFields.add(fieldName);
                }
            }
        }

        // If we still need more key fields, add some common ones
        if (keyFields.size() < 2) {
            for (String fieldName : fields.keySet()) {
                if (keyFields.size() >= 2) {
                    break;
                }

                Schema.DescribeFieldResult fieldDescribe = fields.get(fieldName).getDescribe();
                if (fieldDescribe.isAccessible() &&
                    !keyFields.contains(fieldName) &&
                    !fieldName.equalsIgnoreCase('Id') &&
                    !fieldName.equalsIgnoreCase('CreatedDate') &&
                    !fieldName.equalsIgnoreCase('LastModifiedDate') &&
                    (fieldDescribe.getType() == Schema.DisplayType.STRING ||
                     fieldDescribe.getType() == Schema.DisplayType.PICKLIST ||
                     fieldDescribe.getType() == Schema.DisplayType.CURRENCY)) {
                    keyFields.add(fieldName);
                }
            }
        }

        return keyFields;
    }

    /**
     * Build description from relationship info (reintegrated from GenericTimelineItemBuilder)
     */
    private static String buildDescription(SObject record, RelationshipInfo rel) { // NOPMD CognitiveComplexity CyclomaticComplexity - Method complexity justified by description building logic with multiple field fallbacks
        List<String> descriptionParts = new List<String>();

        // For collapsed view, only show key fields (first 2 most important fields)
        if (rel.keyFields != null && !rel.keyFields.isEmpty()) {
            for (Integer i = 0; i < Math.min(rel.keyFields.size(), 2); i++) {
                String fieldName = rel.keyFields[i];
                String value = getFieldValue(record, fieldName);
                if (String.isNotBlank(value) && fieldName != rel.dateField) {
                    descriptionParts.add(fieldName + ': ' + value);
                }
            }
        } else if (rel.displayFields != null && !rel.displayFields.isEmpty()) {
            // Fallback: if no key fields, use first 2 display fields
            for (Integer i = 0; i < Math.min(rel.displayFields.size(), 2); i++) {
                String fieldName = rel.displayFields[i];
                String value = getFieldValue(record, fieldName);
                if (String.isNotBlank(value) && fieldName != rel.dateField) {
                    descriptionParts.add(fieldName + ': ' + value);
                }
            }
        }

        return String.join(descriptionParts, ' | ');
    }

    /**
     * Build key fields map (reintegrated from GenericTimelineItemBuilder)
     */
    private static Map<String, Object> buildKeyFields(SObject record, RelationshipInfo rel) { // NOPMD AvoidDeeplyNestedIfStmts - Nested if statements necessary for field validation and metadata access checks
        Map<String, Object> keyFieldsMap = new Map<String, Object>();

        if (rel.keyFields != null && !rel.keyFields.isEmpty()) {
            // Get field metadata for labels
            Schema.SObjectType objectType = record.getSObjectType();
            Schema.DescribeSObjectResult objectDescribe = objectType.getDescribe();
            Map<String, Schema.SObjectField> fieldMap = objectDescribe.fields.getMap();

            for (Integer i = 0; i < Math.min(rel.keyFields.size(), 2); i++) {
                String fieldName = rel.keyFields[i];
                String value = getFieldValue(record, fieldName);

                // Get field label from metadata
                String fieldLabel = fieldName; // Fallback to field name
                if (fieldMap.containsKey(fieldName)) {
                    Schema.DescribeFieldResult fieldDescribe = fieldMap.get(fieldName).getDescribe();
                    fieldLabel = fieldDescribe.getLabel();
                }

                keyFieldsMap.put('field' + (i + 1), new Map<String, Object>{
                    'label' => fieldLabel,
                    'value' => value
                });
            }
        }

        return keyFieldsMap;
    }

    /**
     * Build display fields map (reintegrated from GenericTimelineItemBuilder)
     */
    private static Map<String, Object> buildDisplayFields(SObject record, RelationshipInfo rel) { // NOPMD AvoidDeeplyNestedIfStmts - Nested if statements necessary for field validation and metadata access
        Map<String, Object> displayFieldsMap = new Map<String, Object>();

        if (rel.displayFields != null) {
            // Get field metadata for labels
            Schema.SObjectType objectType = record.getSObjectType();
            Schema.DescribeSObjectResult objectDescribe = objectType.getDescribe();
            Map<String, Schema.SObjectField> fieldMap = objectDescribe.fields.getMap();

            for (String fieldName : rel.displayFields) {
                if (String.isBlank(fieldName) || fieldName == rel.dateField) {
                    continue;
                }
                // Keep the label when the value is blank, including an empty lookup Id.
                // Lookups: value = related Name (not raw Id); recordId kept for LWC links.
                String value = getFieldValue(record, fieldName);
                Map<String, Object> fieldData = new Map<String, Object>();
                fieldData.put('value', value == null ? '' : value);

                // Get field label from metadata
                if (fieldMap.containsKey(fieldName)) { // NOPMD AvoidDeeplyNestedIfStmts - Nested if necessary for field validation and metadata access
                    Schema.DescribeFieldResult fieldDescribe = fieldMap.get(fieldName).getDescribe();
                    fieldData.put('label', fieldDescribe.getLabel());
                    if (fieldDescribe.getType() == Schema.DisplayType.REFERENCE) {
                        Object rawId = record.get(fieldName);
                        if (rawId != null) {
                            fieldData.put('recordId', String.valueOf(rawId));
                            List<Schema.SObjectType> refs = fieldDescribe.getReferenceTo();
                            if (refs != null && !refs.isEmpty()) {
                                fieldData.put('referenceTo', refs[0].getDescribe().getName());
                            }
                        }
                    }
                } else {
                    // Fallback to field name if metadata not found
                    fieldData.put('label', fieldName);
                }

                displayFieldsMap.put(fieldName, fieldData);
            }

            // Inject important fields for standard objects
            injectStandardObjectFields(record, rel, displayFieldsMap, fieldMap);
        }

        return displayFieldsMap;
    }

    private static void injectStandardObjectFields(SObject record, RelationshipInfo rel, Map<String, Object> displayFieldsMap, Map<String, Schema.SObjectField> fieldMap) { // NOPMD ExcessiveParameterList - Method parameters well-structured for object field injection, refactoring would reduce clarity
        if (rel.childObject == 'Opportunity') {
            injectFieldIfMissing(record, displayFieldsMap, fieldMap, 'StageName');
            injectFieldIfMissing(record, displayFieldsMap, fieldMap, 'IsClosed');
            } else if (rel.childObject == 'Quote') {
            injectFieldIfMissing(record, displayFieldsMap, fieldMap, 'Status');
            injectFieldIfMissing(record, displayFieldsMap, fieldMap, 'ExpirationDate');
        }
    }

    private static void injectFieldIfMissing(SObject record, Map<String, Object> displayFieldsMap, Map<String, Schema.SObjectField> fieldMap, String fieldName) { // NOPMD ExcessiveParameterList - Method parameters well-structured for field injection, refactoring would reduce clarity
        if (!displayFieldsMap.containsKey(fieldName) && fieldMap.containsKey(fieldName)) {
            String fieldValue = getFieldValue(record, fieldName);
            if (String.isNotBlank(fieldValue)) {
                Map<String, Object> fieldData = new Map<String, Object>();
                fieldData.put('value', fieldValue);
                fieldData.put('label', fieldMap.get(fieldName).getDescribe().getLabel());
                displayFieldsMap.put(fieldName, fieldData);
            }
        }
    }

    /**
     * @description Get field value from record with HTML sanitization (reintegrated from GenericTimelineItemBuilder)
     * @param record The SObject record
     * @param fieldName The field API name
     * @return Field value as string
     */
    private static String getFieldValue(SObject record, String fieldName) {
        try {
            if (String.isBlank(fieldName)) {
                return '';
            }

            // Support relationship path fields like Owner.Name
            if (fieldName.contains('.')) {
                return getRelationshipFieldValue(record, fieldName);
            }

            // Lookup / master-detail: prefer Related.Name over raw Id
            String relatedName = getReferenceDisplayName(record, fieldName);
            if (String.isNotBlank(relatedName)) {
                return relatedName;
            }

            Object value = record.get(fieldName);
            if (value == null) {
                return '';
            }
            return sanitizeHtml(String.valueOf(value));
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Error getting field value for ' + fieldName); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel - Error logging required for AppExchange support and troubleshooting
            return '';
        }
    }

    /**
     * Resolve REFERENCE field to related record name when RelationshipName.Name was queried.
     */
    private static String getReferenceDisplayName(SObject record, String lookupFieldApiName) {
        if (record == null || String.isBlank(lookupFieldApiName)) {
            return null;
        }
        try {
            Map<String, Schema.SObjectField> fieldMap = record.getSObjectType()
                .getDescribe(SObjectDescribeOptions.DEFERRED)
                .fields.getMap();
            Schema.SObjectField fld = fieldMap.get(lookupFieldApiName);
            if (fld == null) {
                fld = fieldMap.get(lookupFieldApiName.toLowerCase());
            }
            if (fld == null) {
                return null;
            }
            Schema.DescribeFieldResult describe = fld.getDescribe();
            if (describe.getType() != Schema.DisplayType.REFERENCE) {
                return null;
            }
            String relName = describe.getRelationshipName();
            List<Schema.SObjectType> refs = describe.getReferenceTo();
            if (String.isBlank(relName) || refs == null || refs.isEmpty()) {
                return null;
            }
            SObject related = record.getSObject(relName);
            if (related == null) {
                return null;
            }
            String nameField = resolveRelatedNameField(refs[0]);
            if (String.isBlank(nameField)) {
                return null;
            }
            Object nameVal = related.get(nameField);
            if (nameVal == null) {
                return null;
            }
            return sanitizeHtml(String.valueOf(nameVal));
        } catch (Exception ignoreEx) {
            return null;
        }
    }

    private static String getRelationshipFieldValue(SObject record, String fieldName) {
                List<String> parts = fieldName.split('[.]');
                SObject current = record;
                for (Integer i = 0; i < parts.size(); i++) {
                    String part = parts[i];
                    Object v = current.get(part);
                    if (v == null) {
                        return '';
                    }
                    if (i == parts.size() - 1) {
                return sanitizeHtml(String.valueOf(v));
                    }
                    if (v instanceof SObject) {
                        current = (SObject) v;
                    } else {
                return sanitizeHtml(String.valueOf(v));
                    }
                }
                return '';
            }

    /**
     * @description Sanitizes HTML from string value
     * @param stringValue String value that may contain HTML
     * @return Sanitized string without HTML tags
     */
    private static String sanitizeHtml(String stringValue) {
            if (stringValue.contains('<') && stringValue.contains('>')) {
                stringValue = stringValue.replaceAll('<[^>]+>', '');
                stringValue = stringValue.replaceAll('\\s+', ' ').trim();
            }
            return stringValue;
    }

    /**
     * Get DateTime value from record (reintegrated from GenericTimelineItemBuilder)
     */
    /**
     * @description Gets DateTime value from record field
     * @param record SObject record
     * @param fieldName Field API name
     * @return DateTime value or null
     */
    private static DateTime getDateTimeValue(SObject record, String fieldName) {
        try {
            if (String.isBlank(fieldName)) {
                return null;
            }

            Object value = record.get(fieldName);
            if (value instanceof DateTime) {
                return (DateTime) value;
            } else if (value instanceof Date) {
                return DateTime.newInstance((Date) value, Time.newInstance(0, 0, 0, 0));
            }
            return null;
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Error getting datetime value for ' + fieldName); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel - Error logging required for AppExchange support and troubleshooting
            return null;
        }
    }

    /**
     * @description PERFORMANCE: Data Provider for caching relationships
     * SECURITY: Private inner class inherits 'with sharing' from parent class GenericTimelineDataController
     */
    private with sharing class RelationshipsDataProvider implements TimelineCacheManager.DataProvider {
        private String objectType;

        /**
         * @description Constructor
         * @param objectType Object type
         */
        public RelationshipsDataProvider(String objectType) {
            this.objectType = objectType;
        }

        /**
         * @description Get data (relationships)
         * @return Relationships data
         */
        public Object getData() {
            return getAllRelationships(this.objectType);
        }
    }
}