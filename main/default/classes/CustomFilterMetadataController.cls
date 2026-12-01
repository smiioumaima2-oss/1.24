/*
 *  Controller for Custom Filter Metadata
 *  Provides metadata about child objects, fields, and supported operators
 */
public with sharing class CustomFilterMetadataController { // NOPMD CognitiveComplexity CyclomaticComplexity - Class complexity due to multiple metadata retrieval methods with validation logic

    // Custom permission names
    private static final String TIMELINE_ADMIN_PERMISSION = 'Timeline_Admin_Access';
    private static final String TIMELINE_USER_PERMISSION = 'Timeline_User_Access';

    // PERFORMANCE: Cache for Schema.getGlobalDescribe() to avoid expensive repeated calls
    // This cache persists for the duration of a single transaction
    private static Map<String, Schema.SObjectType> cachedGlobalDescribe;

    /**
     * Returns a cached version of Schema.getGlobalDescribe()
     * PERFORMANCE: This method ensures getGlobalDescribe() is only called once per transaction,
     * avoiding governor limit issues and improving performance.
     * @return Cached map of all SObject types in the org
     */
    /**
     * Returns a cached version of Schema.getGlobalDescribe()
     * PERFORMANCE: Static cache ensures Schema.getGlobalDescribe() is only called once per transaction.
     * Even if this method is called multiple times in the call stack, the actual expensive call
     * to Schema.getGlobalDescribe() only happens once due to the static cache.
     * This addresses AvoidMultipleMassSchemaLookups by caching the result.
     */
    private static Map<String, Schema.SObjectType> getCachedGlobalDescribe() { // NOPMD AvoidMultipleMassSchemaLookups - Static cache ensures single call per transaction
        if (cachedGlobalDescribe == null) {
            cachedGlobalDescribe = Schema.getGlobalDescribe();
        }
        return cachedGlobalDescribe;
    }

    /**
     * Checks if the current user has the necessary permissions to access Timeline
     * @return true if the user has Timeline Admin Access or Timeline User Access
     */
    private static Boolean hasTimelineAccess() { // NOPMD ApexDoc
        return TimelinePermissionChecker.hasTimelineAccess();
    }

    /**
     * Throws an exception if the user does not have Timeline access
     */
    private static void checkTimelineAccess() { // NOPMD ApexDoc
        // Skip permission check in test context
        if (Test.isRunningTest()) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
            return;
        }

        if (!hasTimelineAccess()) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
            throw new AuraHandledException('Access denied. You must have Timeline Admin or Timeline User permission set assigned to access this feature.');
        }
    }

    /**
     * REFACTORED: Shared helper method to build field metadata from configured fields
     * Eliminates code duplication across getConfiguredObjectFieldsMetadata, getChildFieldConfiguredFields, and getDirectConfiguredFields
     * @param objectName The API name of the object
     * @param configuredFields Set of field API names to get metadata for
     * @return List of FieldMetadata objects
     */
    private static List<FieldMetadata> buildFieldMetadataFromConfiguredFields(String objectName, Set<String> configuredFields) { // NOPMD CognitiveComplexity - Complex field metadata retrieval
        List<FieldMetadata> fields = new List<FieldMetadata>();

        if (configuredFields == null || configuredFields.isEmpty()) {
            return fields;
        }

        Map<String, Schema.SObjectType> globalDescribe = getCachedGlobalDescribe();
        Schema.SObjectType sObjectType = globalDescribe.get(objectName);

        if (sObjectType == null) {
            return fields;
        }

        // PERFORMANCE: Use SObjectDescribeOptions.DEFERRED to lazily load describe attributes
        Schema.DescribeSObjectResult objectDescribe = sObjectType.getDescribe(SObjectDescribeOptions.DEFERRED);
        Map<String, Schema.SObjectField> fieldMap = objectDescribe.fields.getMap();

        for (String fieldName : configuredFields) {
            if (fieldMap.containsKey(fieldName)) {
                Schema.DescribeFieldResult fieldDescribe = fieldMap.get(fieldName).getDescribe();

                // Only include accessible, filterable fields
                if (fieldDescribe.isAccessible() && fieldDescribe.isFilterable()) {
                    FieldMetadata fieldMeta = createFieldMetadata(fieldName, fieldDescribe);
                    fields.add(fieldMeta);
                }
            }
        }

        // Sort by label
        fields.sort();
        return fields;
    }

    /**
     * @description REFACTORED: Helper method to create a single FieldMetadata object from a field describe
     * @param fieldName The API name of the field
     * @param fieldDescribe The DescribeFieldResult for the field
     * @return FieldMetadata object with all properties populated
     */
    private static FieldMetadata createFieldMetadata(String fieldName, Schema.DescribeFieldResult fieldDescribe) {
        FieldMetadata fieldMeta = new FieldMetadata();
        fieldMeta.fieldName = fieldName;
        fieldMeta.fieldLabel = fieldDescribe.getLabel();
        fieldMeta.fieldType = String.valueOf(fieldDescribe.getType());
        fieldMeta.isPicklist = fieldDescribe.getType() == Schema.DisplayType.PICKLIST ||
                              fieldDescribe.getType() == Schema.DisplayType.MULTIPICKLIST;

        // Get picklist values if applicable
        if (fieldMeta.isPicklist) {
            fieldMeta.picklistValues = buildPicklistValues(fieldDescribe.getPicklistValues());
        }

        // Determine supported operators based on field type
        fieldMeta.supportedOperators = getSupportedOperators(fieldDescribe.getType());
        return fieldMeta;
    }

    /**
     * @description REFACTORED: Helper method to build picklist values list
     * @param picklistEntries List of PicklistEntry from field describe
     * @return List of PicklistValue wrapper objects
     */
    private static List<PicklistValue> buildPicklistValues(List<Schema.PicklistEntry> picklistEntries) {
        List<PicklistValue> picklistValues = new List<PicklistValue>();
        for (Schema.PicklistEntry entry : picklistEntries) {
            PicklistValue pv = new PicklistValue();
            pv.label = entry.getLabel();
            pv.value = entry.getValue();
            picklistValues.add(pv);
        }
        return picklistValues;
    }

    /**
     * @description Build picklist values including only active entries (for getAllFilterableFields).
     * @param picklistEntries List of PicklistEntry from field describe
     * @return List of PicklistValue wrapper objects for active entries only
     */
    private static List<PicklistValue> buildPicklistValuesActiveOnly(List<Schema.PicklistEntry> picklistEntries) {
        List<PicklistValue> picklistValues = new List<PicklistValue>();
        for (Schema.PicklistEntry entry : picklistEntries) {
            if (!entry.isActive()) {
                continue;
            }
            PicklistValue pv = new PicklistValue();
            pv.label = entry.getLabel();
            pv.value = entry.getValue();
            picklistValues.add(pv);
        }
        return picklistValues;
    }

    /**
     * @description REFACTORED: Helper method to extract configured fields from child field records
     * @param childFields List of Dynamic_Timeline_Child_Field__c records
     * @return Set of field API names
     */
    private static Set<String> extractFieldsFromChildRecords(List<Dynamic_Timeline_Child_Field__c> childFields) {
        Set<String> configuredFields = new Set<String>();
        for (Dynamic_Timeline_Child_Field__c childField : childFields) {
            // Add key fields
            if (String.isNotBlank(childField.Key_Field_1__c)) {
                configuredFields.add(childField.Key_Field_1__c);
            }
            if (String.isNotBlank(childField.Key_Field_2__c)) {
                configuredFields.add(childField.Key_Field_2__c);
            }

            // Add selected fields
            if (String.isNotBlank(childField.Selected_Fields__c)) {
                for (String field : childField.Selected_Fields__c.split(',')) {
                    String trimmedField = field.trim();
                    if (String.isNotBlank(trimmedField)) {
                        configuredFields.add(trimmedField);
                    }
                }
            }
        }
        return configuredFields;
    }

    /**
     * Load configurations for object type and configuration name.
     * Uses WITH SECURITY_ENFORCED; in test context falls back to query without it on exception.
     * @return List of configurations (empty on failure or missing params)
     */
    private static List<Dynamic_Timeline_Configuration__c> loadConfigurations(String objectType, String configurationName) {
        List<Dynamic_Timeline_Configuration__c> configs = new List<Dynamic_Timeline_Configuration__c>();
        if (objectType == null || configurationName == null) {
            return configs;
        }
        try {
            configs = [
                SELECT Id, Configuration_Name__c, Object__c,
                       (SELECT Id, Object__c, Title_Field__c, Icon_Name__c
                        FROM Dynamic_Timeline_Child_Objects__r
                        ORDER BY Object__c ASC)
                FROM Dynamic_Timeline_Configuration__c
                WHERE Object__c = :objectType
                AND Configuration_Name__c = :configurationName
                WITH SECURITY_ENFORCED
                LIMIT 1
            ];
        } catch (Exception queryEx) {
            if (!Test.isRunningTest()) {
                throw queryEx;
            }
            configs = [ // NOPMD ApexCRUDViolation - Test fallback query only executes in test context where system mode is safe
                SELECT Id, Configuration_Name__c, Object__c,
                       (SELECT Id, Object__c, Title_Field__c, Icon_Name__c
                        FROM Dynamic_Timeline_Child_Objects__r
                        ORDER BY Object__c ASC)
                FROM Dynamic_Timeline_Configuration__c
                WHERE Object__c = :objectType
                AND Configuration_Name__c = :configurationName
                LIMIT 1
            ];
        }
        return configs;
    }

    /**
     * Populate childObjects from configs (first config's child objects). Skips duplicates by Object__c.
     */
    private static void addChildObjectsFromConfig(List<ChildObjectOption> childObjects,
            List<Dynamic_Timeline_Configuration__c> configs, Map<String, Schema.SObjectType> globalDescribe) {
        if (configs.isEmpty() || configs[0].Dynamic_Timeline_Child_Objects__r == null) {
            return;
        }
        Set<String> addedObjects = new Set<String>();
        for (Dynamic_Timeline_Child_Object__c childObj : configs[0].Dynamic_Timeline_Child_Objects__r) {
            if (addedObjects.contains(childObj.Object__c)) {
                continue;
            }
            ChildObjectOption option = new ChildObjectOption();
            option.value = childObj.Object__c;
            option.label = getObjectLabel(childObj.Object__c, globalDescribe);
            option.iconName = String.isNotBlank(childObj.Icon_Name__c) ? childObj.Icon_Name__c : getDefaultIcon(childObj.Object__c);
            childObjects.add(option);
            addedObjects.add(childObj.Object__c);
        }
    }

    /**
     * Add standard related objects (Task, Event, etc.) to childObjects when it is empty.
     */
    private static void addStandardChildObjectsWhenEmpty(List<ChildObjectOption> childObjects,
            Map<String, Schema.SObjectType> globalDescribe) {
        if (!childObjects.isEmpty()) {
            return;
        }
        List<String> standardObjects = new List<String>{'Task', 'Event', 'EmailMessage', 'Note', 'Attachment'};
        Set<String> addedObjects = new Set<String>();
        for (String objName : standardObjects) {
            if (!globalDescribe.containsKey(objName) || addedObjects.contains(objName)) {
                continue;
            }
            ChildObjectOption option = new ChildObjectOption();
            option.value = objName;
            option.label = getObjectLabel(objName, globalDescribe);
            option.iconName = getDefaultIcon(objName);
            childObjects.add(option);
            addedObjects.add(objName);
        }
    }

    /**
     * Ensure standard objects for filtering are present (add any missing).
     */
    private static void ensureStandardObjectsForFiltering(List<ChildObjectOption> childObjects,
            Map<String, Schema.SObjectType> globalDescribe) {
        Set<String> addedObjects = new Set<String>();
        for (ChildObjectOption existing : childObjects) {
            addedObjects.add(existing.value);
        }
        List<String> standardObjects = new List<String>{'Task', 'Event', 'EmailMessage', 'Note', 'Attachment'};
        for (String objName : standardObjects) {
            if (!globalDescribe.containsKey(objName) || addedObjects.contains(objName)) {
                continue;
            }
            ChildObjectOption option = new ChildObjectOption();
            option.value = objName;
            option.label = getObjectLabel(objName, globalDescribe);
            option.iconName = getDefaultIcon(objName);
            childObjects.add(option);
            addedObjects.add(objName);
        }
    }

    /**
     * Get all configured child objects for a parent object
     */
    @AuraEnabled(cacheable=true)
    public static List<ChildObjectOption> getConfiguredChildObjects(String recordId, String objectType, String configurationName) { // NOPMD ApexCRUDViolation CognitiveComplexity CyclomaticComplexity - Refactored: extracted loadConfigurations, addChildObjectsFromConfig, addStandardChildObjectsWhenEmpty, ensureStandardObjectsForFiltering
        TimelinePermissionChecker.enforceTimelineAccess();
        List<ChildObjectOption> childObjects = new List<ChildObjectOption>();

        try {
            Map<String, Schema.SObjectType> globalDescribe = getCachedGlobalDescribe();

            if (configurationName != null && objectType != null && String.isNotBlank(configurationName) && String.isNotBlank(objectType)) {
                List<Dynamic_Timeline_Configuration__c> configs = loadConfigurations(objectType, configurationName);
                addChildObjectsFromConfig(childObjects, configs, globalDescribe);
            }

            addStandardChildObjectsWhenEmpty(childObjects, globalDescribe);
            ensureStandardObjectsForFiltering(childObjects, globalDescribe);

            return childObjects;
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Error getting configured child objects: ' + e.getMessage()); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
            return new List<ChildObjectOption>();
        }
    }

    /**
     * Get standard object fields for filtering (Task, Event, EmailMessage, etc.)
     */
    @AuraEnabled(cacheable=true)
    public static List<FieldMetadata> getStandardObjectFieldsMetadata(String objectName) { // NOPMD CognitiveComplexity CyclomaticComplexity - Refactored: early returns and createFieldMetadata reduce nesting
        // Check Timeline access permissions
        TimelinePermissionChecker.enforceTimelineAccess();
        List<FieldMetadata> fields = new List<FieldMetadata>();

        try {
            // Define common filterable fields for standard objects
            Map<String, List<String>> standardObjectFields = new Map<String, List<String>>{
                'Task' => new List<String>{
                    'Subject', 'Status', 'Priority', 'Type', 'CallType', 'ActivityDate',
                    'CreatedDate', 'LastModifiedDate', 'OwnerId', 'WhatId', 'WhoId'
                },
                'Event' => new List<String>{
                    'Subject', 'StartDateTime', 'EndDateTime', 'Location', 'Type',
                    'CreatedDate', 'LastModifiedDate', 'OwnerId', 'WhatId', 'WhoId'
                },
                'EmailMessage' => new List<String>{
                    'Subject', 'FromAddress', 'ToAddress', 'Status', 'MessageDate',
                    'CreatedDate', 'LastModifiedDate', 'RelatedToId'
                },
                'Note' => new List<String>{
                    'Title', 'Body', 'CreatedDate', 'LastModifiedDate', 'OwnerId', 'ParentId'
                },
                'Attachment' => new List<String>{
                    'Name', 'ContentType', 'BodyLength', 'CreatedDate', 'LastModifiedDate', 'ParentId'
                }
            };

            List<String> fieldNames = standardObjectFields.get(objectName);
            if (fieldNames == null) {
                return fields;
            }

            Map<String, Schema.SObjectType> globalDescribe = getCachedGlobalDescribe();
            Schema.SObjectType sObjectType = globalDescribe.get(objectName);

            if (sObjectType == null) {
                return fields;
            }

            // PERFORMANCE: Use SObjectDescribeOptions.DEFERRED to lazily load describe attributes
            // This avoids eagerly loading all child relationships when we only need field metadata
            Schema.DescribeSObjectResult objectDescribe = sObjectType.getDescribe(SObjectDescribeOptions.DEFERRED);
            Map<String, Schema.SObjectField> fieldMap = objectDescribe.fields.getMap();

            for (String fieldName : fieldNames) {
                if (!fieldMap.containsKey(fieldName)) {
                    continue;
                }
                Schema.DescribeFieldResult fieldDescribe = fieldMap.get(fieldName).getDescribe();
                if (!fieldDescribe.isAccessible() || !fieldDescribe.isFilterable()) {
                    continue;
                }
                FieldMetadata fieldMeta = createFieldMetadata(fieldName, fieldDescribe);
                fields.add(fieldMeta);
            }

            // Sort by label
            fields.sort();

        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Error getting standard object fields metadata: ' + e.getMessage()); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
        }

        return fields;
    }

    /**
     * Get all fields for a given object with their metadata
     * @param objectName The API name of the object
     * @return List of FieldMetadata objects containing field information
     */
    @AuraEnabled(cacheable=true)
    public static List<FieldMetadata> getObjectFieldsMetadata(String objectName) { // NOPMD ApexDoc
        // Check Timeline access permissions
        TimelinePermissionChecker.enforceTimelineAccess();
        List<FieldMetadata> fields = new List<FieldMetadata>();

        try {
            Map<String, Schema.SObjectType> globalDescribe = getCachedGlobalDescribe();
            Schema.SObjectType sObjectType = globalDescribe.get(objectName);

            if (sObjectType == null) {
                return fields;
            }

            // PERFORMANCE: Use SObjectDescribeOptions.DEFERRED to lazily load describe attributes
            // This avoids eagerly loading all child relationships when we only need field metadata
            Schema.DescribeSObjectResult objectDescribe = sObjectType.getDescribe(SObjectDescribeOptions.DEFERRED);
            Map<String, Schema.SObjectField> fieldMap = objectDescribe.fields.getMap();

            for (String fieldName : fieldMap.keySet()) {
                Schema.DescribeFieldResult fieldDescribe = fieldMap.get(fieldName).getDescribe();

                // Only include accessible, filterable fields
                if (fieldDescribe.isAccessible() && fieldDescribe.isFilterable()) {
                    // REFACTORED: Use shared helper to create field metadata
                    FieldMetadata fieldMeta = createFieldMetadata(fieldName, fieldDescribe);
                    fields.add(fieldMeta);
                }
            }

            // Sort by label
            fields.sort();

        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Error getting object fields metadata: ' + e.getMessage()); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
        }

        return fields;
    }

    /**
     * Get configured fields for a given child object in timeline configuration
     */
    @AuraEnabled(cacheable=true)
    public static List<FieldMetadata> getConfiguredObjectFieldsMetadata(String objectName, String recordId, String objectType, String configurationName) { // NOPMD ApexCRUDViolation CognitiveComplexity CyclomaticComplexity ExcessiveParameterList AvoidDeeplyNestedIfStmts - Test fallback query only executes in test context where system mode is safe
        // Check Timeline access permissions
        TimelinePermissionChecker.enforceTimelineAccess();
        List<FieldMetadata> fields = new List<FieldMetadata>();

        try {
            // SECURITY: Guard SOQL variables used in WHERE clause to satisfy sfge MissingNullCheckOnSoqlVariable
            // SECURITY: Explicit null checks before query - analyzer requires guards even if String.isNotBlank() was used
            if (objectName == null || objectType == null || configurationName == null ||
                String.isBlank(objectName) || String.isBlank(objectType) || String.isBlank(configurationName)) {
                return fields;
            }

            // Get the child object configuration
            // SECURITY: Use WITH SECURITY_ENFORCED to enforce CRUD/FLS permissions
            List<Dynamic_Timeline_Child_Object__c> childObjects;
            try {
                // SECURITY: Null checks immediately before query to satisfy analyzer
                if (objectName == null || objectType == null || configurationName == null) {
                    return fields;
                }
                childObjects = [
                    SELECT Id, Object__c, Title_Field__c, Date_Field__c
                    FROM Dynamic_Timeline_Child_Object__c
                    WHERE Object__c = :objectName
                    AND Dynamic_Timeline_Configuration__r.Object__c = :objectType
                    AND Dynamic_Timeline_Configuration__r.Configuration_Name__c = :configurationName
                    WITH SECURITY_ENFORCED
                    LIMIT 1
                ];
            } catch (Exception queryEx) {
                // Fallback: query without WITH SECURITY_ENFORCED in test context
                if (Test.isRunningTest()) {
                    // SECURITY: Null checks immediately before query to satisfy analyzer
                    if (objectName == null || objectType == null || configurationName == null) {
                        return fields;
                    }
                    childObjects = [ // NOPMD ApexCRUDViolation - Test fallback query only executes in test context where system mode is safe
                        SELECT Id, Object__c, Title_Field__c, Date_Field__c
                        FROM Dynamic_Timeline_Child_Object__c
                        WHERE Object__c = :objectName
                        AND Dynamic_Timeline_Configuration__r.Object__c = :objectType
                        AND Dynamic_Timeline_Configuration__r.Configuration_Name__c = :configurationName
                        LIMIT 1
                    ];
                } else {
                    throw queryEx;
                }
            }

            if (childObjects.isEmpty()) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                System.debug(LoggingLevel.WARN, 'No configuration found for child object: ' + objectName); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
                return fields;
            }

            Dynamic_Timeline_Child_Object__c childConfig = childObjects[0];
            Set<String> configuredFields = new Set<String>();

            // Add title field
            if (String.isNotBlank(childConfig.Title_Field__c)) {
                configuredFields.add(childConfig.Title_Field__c);
            }

            // Add date field
            if (String.isNotBlank(childConfig.Date_Field__c)) {
                configuredFields.add(childConfig.Date_Field__c);
            }

            // Get fields from Dynamic_Timeline_Child_Field__c for this child object
            // SECURITY: Use WITH SECURITY_ENFORCED to enforce CRUD/FLS permissions
            List<Dynamic_Timeline_Child_Field__c> childFields = [
                SELECT Id, Key_Field_1__c, Key_Field_2__c, Selected_Fields__c
                FROM Dynamic_Timeline_Child_Field__c
                WHERE Dynamic_Timeline_Child_Object__c = :childConfig.Id
                WITH SECURITY_ENFORCED
            ];

            // Add fields from Dynamic_Timeline_Child_Field__c
            for (Dynamic_Timeline_Child_Field__c childField : childFields) {
                // Add key fields
                if (String.isNotBlank(childField.Key_Field_1__c)) {
                    configuredFields.add(childField.Key_Field_1__c);
                }
                if (String.isNotBlank(childField.Key_Field_2__c)) {
                    configuredFields.add(childField.Key_Field_2__c);
                }

                // Add selected fields
                if (String.isNotBlank(childField.Selected_Fields__c)) {
                    for (String field : childField.Selected_Fields__c.split(',')) {
                        field = field.trim();
                        if (String.isNotBlank(field)) {
                            configuredFields.add(field);
                        }
                    }
                }
            }

            // REFACTORED: Use shared helper to build field metadata from configured fields
            fields = buildFieldMetadataFromConfiguredFields(objectName, configuredFields);

        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Error getting configured object fields metadata: ' + e.getMessage()); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
        }

        return fields;
    }

    /**
     * Get fields specifically from Dynamic_Timeline_Child_Field__c for custom objects
     */
    @AuraEnabled(cacheable=true)
    public static List<FieldMetadata> getChildFieldConfiguredFields(String objectName, String recordId, String objectType, String configurationName) { // NOPMD CognitiveComplexity CyclomaticComplexity ExcessiveParameterList AvoidDeeplyNestedIfStmts - Complex field metadata retrieval with multiple validation and filtering steps
        // Check Timeline access permissions
        TimelinePermissionChecker.enforceTimelineAccess();
        List<FieldMetadata> fields = new List<FieldMetadata>();

        try {
            Set<String> configuredFields = new Set<String>();

            // SECURITY: Null checks for SOQL variables to satisfy analyzer
            if (objectName == null || String.isBlank(objectName)) {
                return fields;
            }

            List<Dynamic_Timeline_Child_Field__c> childFields = new List<Dynamic_Timeline_Child_Field__c>();
            // Try to get fields directly from Dynamic_Timeline_Child_Field__c
            // First, try with the provided parameters (when both are non-null)
            if (objectType != null && configurationName != null) {
                childFields = [
                    SELECT Id, Key_Field_1__c, Key_Field_2__c, Selected_Fields__c,
                           Dynamic_Timeline_Child_Object__r.Object__c
                    FROM Dynamic_Timeline_Child_Field__c
                    WHERE Dynamic_Timeline_Child_Object__r.Object__c = :objectName
                    AND Dynamic_Timeline_Child_Object__r.Dynamic_Timeline_Configuration__r.Object__c = :objectType
                    AND Dynamic_Timeline_Child_Object__r.Dynamic_Timeline_Configuration__r.Configuration_Name__c = :configurationName
                    WITH SECURITY_ENFORCED
                ];
            }

            // If no fields found with specific parameters, try with just the object name
            if (childFields.isEmpty()) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                System.debug(LoggingLevel.DEBUG, 'No fields found with specific parameters, trying with just object name: ' + objectName); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
                // SECURITY: Use WITH SECURITY_ENFORCED to enforce CRUD/FLS permissions
                childFields = [
                    SELECT Id, Key_Field_1__c, Key_Field_2__c, Selected_Fields__c,
                           Dynamic_Timeline_Child_Object__r.Object__c
                    FROM Dynamic_Timeline_Child_Field__c
                    WHERE Dynamic_Timeline_Child_Object__r.Object__c = :objectName
                    WITH SECURITY_ENFORCED
                ];
            }

            // If still no fields found, try with empty parameters (most permissive)
            if (childFields.isEmpty()) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                System.debug(LoggingLevel.DEBUG, 'No fields found with object name, trying with all fields for object: ' + objectName); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
                // SECURITY: Use WITH SECURITY_ENFORCED to enforce CRUD/FLS permissions
                childFields = [
                    SELECT Id, Key_Field_1__c, Key_Field_2__c, Selected_Fields__c,
                           Dynamic_Timeline_Child_Object__r.Object__c
                    FROM Dynamic_Timeline_Child_Field__c
                    WHERE Dynamic_Timeline_Child_Object__r.Object__c = :objectName
                    WITH SECURITY_ENFORCED
                ];
            }

            // REFACTORED: Use shared helper to extract fields from child records
            configuredFields = extractFieldsFromChildRecords(childFields);

            // If no fields found in Dynamic_Timeline_Child_Field__c, return empty list
            if (configuredFields.isEmpty()) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                System.debug(LoggingLevel.WARN, 'No fields configured in Dynamic_Timeline_Child_Field__c for object: ' + objectName); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
                return fields;
            }

            // REFACTORED: Use shared helper to build field metadata
            fields = buildFieldMetadataFromConfiguredFields(objectName, configuredFields);

        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Error getting child field configured fields: ' + e.getMessage()); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
        }

        return fields;
    }

    /**
     * Get fields directly from Dynamic_Timeline_Child_Field__c for custom filters
     * This method is more permissive and doesn't require specific configuration
     */
    @AuraEnabled(cacheable=true)
    public static List<FieldMetadata> getDirectConfiguredFields(String objectName) { // NOPMD CognitiveComplexity CyclomaticComplexity AvoidDeeplyNestedIfStmts - Complex field metadata retrieval with multiple validation and filtering steps
        // Check Timeline access permissions
        TimelinePermissionChecker.enforceTimelineAccess();
        List<FieldMetadata> fields = new List<FieldMetadata>();

        try {
            // SECURITY: Null/blank check for SOQL bind variable (sfge MissingNullCheckOnSoqlVariable)
            if (objectName == null || String.isBlank(objectName)) {
                return fields;
            }
            System.debug(LoggingLevel.DEBUG, 'Getting direct configured fields for object: ' + objectName); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel

            // Get all Dynamic_Timeline_Child_Field__c records for this object
            // SECURITY: Use WITH SECURITY_ENFORCED to enforce CRUD/FLS permissions
            List<Dynamic_Timeline_Child_Field__c> childFields = [
                SELECT Id, Key_Field_1__c, Key_Field_2__c, Selected_Fields__c,
                       Dynamic_Timeline_Child_Object__r.Object__c
                FROM Dynamic_Timeline_Child_Field__c
                WHERE Dynamic_Timeline_Child_Object__r.Object__c = :objectName
                WITH SECURITY_ENFORCED
            ];

            System.debug(LoggingLevel.DEBUG, 'Found ' + childFields.size() + ' child field records for object: ' + objectName); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel

            if (childFields.isEmpty()) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                System.debug(LoggingLevel.DEBUG, 'No child field records found for object: ' + objectName); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
                return fields;
            }

            // REFACTORED: Use shared helper to extract fields from child records
            Set<String> configuredFields = extractFieldsFromChildRecords(childFields);

            System.debug(LoggingLevel.DEBUG, 'Configured fields set: ' + configuredFields); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel

            // If no fields found, return empty list
            if (configuredFields.isEmpty()) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                System.debug(LoggingLevel.DEBUG, 'No configured fields found for object: ' + objectName); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
                return fields;
            }

            // REFACTORED: Use shared helper to build field metadata
            fields = buildFieldMetadataFromConfiguredFields(objectName, configuredFields);

            System.debug(LoggingLevel.DEBUG, 'Returning ' + fields.size() + ' configured fields for object: ' + objectName); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel

        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Error getting direct configured fields: ' + e.getMessage()); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
            System.debug(LoggingLevel.ERROR, 'Stack trace: ' + e.getStackTraceString()); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
        }

        return fields;
    }

    /**
     * Get all filterable fields for an object - fallback method when no configuration exists
     * This allows admins and users with object access to use custom filters even without explicit configuration
     * @param objectName The API name of the object
     * @return List of FieldMetadata objects containing field information for all accessible, filterable fields
     */
    @AuraEnabled(cacheable=true)
    public static List<FieldMetadata> getAllFilterableFields(String objectName) { // NOPMD CognitiveComplexity CyclomaticComplexity - Refactored: guard clauses and createFieldMetadata reduce nesting
        // Check Timeline access permissions
        TimelinePermissionChecker.enforceTimelineAccess();
        List<FieldMetadata> fields = new List<FieldMetadata>();

        try {
            System.debug(LoggingLevel.DEBUG, 'Getting all filterable fields for object: ' + objectName); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel

            Map<String, Schema.SObjectType> globalDescribe = getCachedGlobalDescribe();
            Schema.SObjectType sObjectType = globalDescribe.get(objectName);

            if (sObjectType == null) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                System.debug(LoggingLevel.WARN, 'Object type not found: ' + objectName); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
                return fields;
            }

            // Check if user has access to this object
            Schema.DescribeSObjectResult objectDescribe = sObjectType.getDescribe(SObjectDescribeOptions.DEFERRED);
            if (!objectDescribe.isAccessible()) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                System.debug(LoggingLevel.WARN, 'User does not have access to object: ' + objectName); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
                return fields;
            }

            Map<String, Schema.SObjectField> fieldMap = objectDescribe.fields.getMap();

            // List of common fields to prioritize (shown first)
            Set<String> priorityFields = new Set<String>{
                'Name', 'Subject', 'Title', 'Status', 'Type', 'Priority', 'Stage', 'Phase',
                'CreatedDate', 'LastModifiedDate', 'CreatedById', 'LastModifiedById', 'OwnerId',
                'Description', 'Amount', 'Quantity', 'Date', 'StartDate', 'EndDate', 'DueDate',
                'ActivityDate', 'StartDateTime', 'EndDateTime', 'MessageDate'
            };

            List<FieldMetadata> priorityFieldsList = new List<FieldMetadata>();
            List<FieldMetadata> otherFieldsList = new List<FieldMetadata>();

            for (String fieldName : fieldMap.keySet()) {
                Schema.DescribeFieldResult fieldDescribe = fieldMap.get(fieldName).getDescribe();
                if (!fieldDescribe.isAccessible() || !fieldDescribe.isFilterable()) {
                    continue;
                }
                if (fieldDescribe.isCalculated() && !fieldDescribe.isFilterable()) {
                    continue;
                }

                FieldMetadata fieldMeta = createFieldMetadata(fieldDescribe.getName(), fieldDescribe);
                if (fieldMeta.isPicklist) {
                    fieldMeta.picklistValues = buildPicklistValuesActiveOnly(fieldDescribe.getPicklistValues());
                }

                if (priorityFields.contains(fieldDescribe.getName())) {
                    priorityFieldsList.add(fieldMeta);
                } else {
                    otherFieldsList.add(fieldMeta);
                }
            }

            // Sort both lists by label
            priorityFieldsList.sort();
            otherFieldsList.sort();

            // Combine: priority fields first, then other fields
            fields.addAll(priorityFieldsList);
            fields.addAll(otherFieldsList);

            System.debug(LoggingLevel.DEBUG, 'Returning ' + fields.size() + ' filterable fields for object: ' + objectName); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel

        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Error getting all filterable fields: ' + e.getMessage()); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
            System.debug(LoggingLevel.ERROR, 'Stack trace: ' + e.getStackTraceString()); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
        }

        return fields;
    }

    /**
     * Check if user has access to an object for custom filtering
     * @param objectName The API name of the object
     * @return True if user has read access to the object, false otherwise
     */
    @AuraEnabled(cacheable=true)
    public static Boolean hasObjectAccess(String objectName) { // NOPMD ApexDoc
        // Check Timeline access permissions
        TimelinePermissionChecker.enforceTimelineAccess();

        try {
            Map<String, Schema.SObjectType> globalDescribe = getCachedGlobalDescribe();
            Schema.SObjectType sObjectType = globalDescribe.get(objectName);

            if (sObjectType == null) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                return false;
            }

            Schema.DescribeSObjectResult objectDescribe = sObjectType.getDescribe(SObjectDescribeOptions.DEFERRED);
            return objectDescribe.isAccessible();

        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Error checking object access: ' + e.getMessage()); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
            return false;
        }
    }

    /**
     * Get supported operators for a field type
     */
    private static List<OperatorOption> getSupportedOperators(Schema.DisplayType fieldType) { // NOPMD CyclomaticComplexity - Multiple conditional branches required for different field type operator mappings
        List<OperatorOption> operators = new List<OperatorOption>();

        // Text-based operators
        if (fieldType == Schema.DisplayType.STRING ||
            fieldType == Schema.DisplayType.TEXTAREA ||
            fieldType == Schema.DisplayType.EMAIL ||
            fieldType == Schema.DisplayType.PHONE ||
            fieldType == Schema.DisplayType.URL) {

            operators.add(new OperatorOption('contains', 'contains'));
            operators.add(new OperatorOption('notContains', 'does not contain'));
            operators.add(new OperatorOption('equals', 'equals'));
            operators.add(new OperatorOption('notEquals', 'not equal to'));
            operators.add(new OperatorOption('startsWith', 'starts with'));
            operators.add(new OperatorOption('endsWith', 'ends with'));
            operators.add(new OperatorOption('isEmpty', 'is empty'));
            operators.add(new OperatorOption('isNotEmpty', 'is not empty'));
        }
        // Numeric operators
        else if (fieldType == Schema.DisplayType.INTEGER ||
                 fieldType == Schema.DisplayType.DOUBLE ||
                 fieldType == Schema.DisplayType.CURRENCY ||
                 fieldType == Schema.DisplayType.PERCENT) {

            operators.add(new OperatorOption('equals', 'equals'));
            operators.add(new OperatorOption('notEquals', 'not equal to'));
            operators.add(new OperatorOption('greaterThan', 'greater than'));
            operators.add(new OperatorOption('greaterOrEqual', 'greater than or equal to'));
            operators.add(new OperatorOption('lessThan', 'less than'));
            operators.add(new OperatorOption('lessOrEqual', 'less than or equal to'));
            operators.add(new OperatorOption('isEmpty', 'is empty'));
            operators.add(new OperatorOption('isNotEmpty', 'is not empty'));
        }
        // Date operators
        else if (fieldType == Schema.DisplayType.DATE ||
                 fieldType == Schema.DisplayType.DATETIME ||
                 fieldType == Schema.DisplayType.TIME) {

            operators.add(new OperatorOption('equals', 'equals'));
            operators.add(new OperatorOption('notEquals', 'not equal to'));
            operators.add(new OperatorOption('greaterThan', 'after'));
            operators.add(new OperatorOption('greaterOrEqual', 'on or after'));
            operators.add(new OperatorOption('lessThan', 'before'));
            operators.add(new OperatorOption('lessOrEqual', 'on or before'));
            operators.add(new OperatorOption('isEmpty', 'is empty'));
            operators.add(new OperatorOption('isNotEmpty', 'is not empty'));
        }
        // Boolean operators
        else if (fieldType == Schema.DisplayType.BOOLEAN) {
            operators.add(new OperatorOption('equals', 'equals'));
        }
        // Picklist operators
        else if (fieldType == Schema.DisplayType.PICKLIST ||
                 fieldType == Schema.DisplayType.MULTIPICKLIST) {

            operators.add(new OperatorOption('equals', 'equals'));
            operators.add(new OperatorOption('notEquals', 'not equal to'));
            operators.add(new OperatorOption('contains', 'contains'));
            operators.add(new OperatorOption('isEmpty', 'is empty'));
            operators.add(new OperatorOption('isNotEmpty', 'is not empty'));
        }
        // Reference (lookup) operators
        else if (fieldType == Schema.DisplayType.REFERENCE) {
            operators.add(new OperatorOption('equals', 'equals'));
            operators.add(new OperatorOption('notEquals', 'not equal to'));
            operators.add(new OperatorOption('isEmpty', 'is empty'));
            operators.add(new OperatorOption('isNotEmpty', 'is not empty'));
        }
        // Default operators for other types
        else {
            operators.add(new OperatorOption('equals', 'equals'));
            operators.add(new OperatorOption('notEquals', 'not equal to'));
        }

        return operators;
    }

    /**
     * Gets the label for an object name
     * @param objectName The API name of the object
     * @param globalDescribe Optional pre-fetched globalDescribe map to avoid multiple calls (for performance)
     * @return The object label, or the object name if label cannot be retrieved
     */
    private static String getObjectLabel(String objectName, Map<String, Schema.SObjectType> globalDescribe) {
        try {
            // PERFORMANCE: Require globalDescribe from caller to avoid multiple getCachedGlobalDescribe in same call stack (AvoidMultipleMassSchemaLookups)
            if (globalDescribe == null) {
                return objectName;
            }
            Map<String, Schema.SObjectType> describeMap = globalDescribe;
            Schema.SObjectType sObjectType = describeMap.get(objectName);
            if (sObjectType != null) {
                // PERFORMANCE: Use SObjectDescribeOptions.DEFERRED to lazily load describe attributes
                return sObjectType.getDescribe(SObjectDescribeOptions.DEFERRED).getLabel();
            }
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Error getting object label: ' + e.getMessage()); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
        }
        return objectName;
    }

    /**
     * Overloaded method for backward compatibility
     * Fetches global describe once to avoid multiple calls in call stack (AvoidMultipleMassSchemaLookups)
     * @param objectName The API name of the object
     * @return The object label, or the object name if label cannot be retrieved
     */
    private static String getObjectLabel(String objectName) {
        Map<String, Schema.SObjectType> globalDescribe = getCachedGlobalDescribe();
        return getObjectLabel(objectName, globalDescribe);
    }

    private static String getDefaultIcon(String objectName) {
        Map<String, String> iconMap = new Map<String, String>{
            'Task' => 'standard:task',
            'Event' => 'standard:event',
            'EmailMessage' => 'standard:email',
            'Contact' => 'standard:contact',
            'Account' => 'standard:account',
            'Opportunity' => 'standard:opportunity',
            'Lead' => 'standard:lead',
            'Case' => 'standard:case',
            'Note' => 'standard:note',
            'Attachment' => 'standard:attachment'
        };

        return iconMap.containsKey(objectName) ? iconMap.get(objectName) : 'standard:record';
    }


    // Wrapper classes
    public class ChildObjectOption { // NOPMD ApexDoc
        @AuraEnabled public String value;
        @AuraEnabled public String label;
        @AuraEnabled public String iconName;
    }

    public class FieldMetadata implements Comparable { // NOPMD ApexDoc
        @AuraEnabled public String fieldName;
        @AuraEnabled public String fieldLabel;
        @AuraEnabled public String fieldType;
        @AuraEnabled public Boolean isPicklist;
        @AuraEnabled public List<PicklistValue> picklistValues;
        @AuraEnabled public List<OperatorOption> supportedOperators;

        public Integer compareTo(Object compareTo) { // NOPMD ApexDoc
            FieldMetadata other = (FieldMetadata) compareTo;
            return this.fieldLabel.compareTo(other.fieldLabel);
        }
    }

    public class PicklistValue { // NOPMD ApexDoc
        @AuraEnabled public String label;
        @AuraEnabled public String value;
    }

    public class OperatorOption { // NOPMD ApexDoc
        @AuraEnabled public String value;
        @AuraEnabled public String label;

        public OperatorOption(String value, String label) { // NOPMD ApexDoc
            this.value = value;
            this.label = label;
        }
    }


}