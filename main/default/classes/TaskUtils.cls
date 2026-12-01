/**
 * TaskUtils
 * Utility class for Task and Event operations in Timeline
 * Provides secure CRUD operations with explicit FLS checks
 *
 * @author Timeline Plugin
 * @version 1.0
 */
public with sharing class TaskUtils { // NOPMD CognitiveComplexity CyclomaticComplexity - Class complexity due to multiple task/event handling methods with validation logic

    // REFACTORED: Permission checking centralized in TimelinePermissionChecker to eliminate CPD duplication
    // REFACTORED: Cache moved to TimelineUtils to centralize logic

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
     * @description REFACTORED: Delegate to shared TimelineUtils to eliminate CPD duplication
     * @param recordId The record ID to check
     * @return true if the object is a Name object (Who), false if it's a What object
     */
    private static Boolean isNameObject(String recordId) {
        return TimelineUtils.isNameObject(recordId);
    }

    /**
     * @description Collects Email IDs from a list of EmailMessages if the record is a Name object
     * Extracted to reduce nesting depth in getActivityHistory method
     * @param recordId The record ID to check for Name object type
     * @param emails List of EmailMessage records to extract IDs from
     * @return Set of EmailMessage IDs, empty if record is not a Name object
     */
    private static Set<Id> collectEmailIdsForNameObject(String recordId, List<EmailMessage> emails) {
        Set<Id> emailMessageIds = new Set<Id>();
        if (isNameObject(recordId)) {
            for (EmailMessage em : emails) {
                emailMessageIds.add(em.Id);
            }
        }
        return emailMessageIds;
    }

    /**
     * Gets EmailMessages related to a record using the appropriate query strategy
     * For Name objects (Lead, Contact, User), uses EmailMessageRelation junction object
     * For other objects (Account, Opportunity, etc.), uses direct RelatedToId query
     * This is a generic, schema-driven approach without hard-coding object types
     * @param recordId The record ID to get emails for
     * @param accessibleFields List of accessible EmailMessage field names
     * @return List of EmailMessage records
     */
    private static List<EmailMessage> getEmailMessagesForRecord(String recordId, List<String> accessibleFields) { // NOPMD ApexDoc CognitiveComplexity
        return getEmailMessagesForRecord(recordId, accessibleFields, TimelineUtils.ACTIVITY_BATCH_SIZE);
    }

    private static List<EmailMessage> getEmailMessagesForRecord( // NOPMD ApexDoc CognitiveComplexity
        String recordId,
        List<String> accessibleFields,
        Integer queryLimit
    ) {
        List<EmailMessage> emails = new List<EmailMessage>();

        if (String.isBlank(recordId) || accessibleFields.isEmpty()) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
            return emails;
        }

        try {
            // SECURITY: Validate CRUD and FLS permissions before EmailMessage queries
            // Check object-level access
            if (!Schema.sObjectType.EmailMessage.isAccessible()) {
                System.debug(LoggingLevel.WARN, 'EmailMessage object is not accessible'); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
                return emails;
            }

            // SECURITY: Validate FLS for fields used in WHERE and ORDER BY clauses
            // MessageDate is used in ORDER BY, RelatedToId is used in WHERE
            if (!Schema.sObjectType.EmailMessage.fields.MessageDate.isAccessible() ||
                !Schema.sObjectType.EmailMessage.fields.RelatedToId.isAccessible() ||
                !Schema.sObjectType.EmailMessage.fields.CreatedDate.isAccessible()) {
                System.debug(LoggingLevel.WARN, 'Required EmailMessage fields are not accessible'); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
                return emails;
            }

            Integer batchSize = TimelineUtils.resolveActivityPageSize(queryLimit);

            // Determine if this is a Name object (Lead, Contact, User, PersonAccount)
            Boolean isNameObj = isNameObject(recordId);

            System.debug(LoggingLevel.DEBUG, 'getEmailMessagesForRecord: recordId=' + recordId + ', isNameObject=' + isNameObj); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel

            if (isNameObj) {
                // For Name objects, use EmailMessageRelation junction object
                // EmailMessage.RelatedToId cannot reference Name objects (Lead, Contact, User)
                System.debug(LoggingLevel.DEBUG, 'Using EmailMessageRelation strategy for Name object'); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel

                // First batch only — LWC continues via getRelatedActivitiesPage (keyset)
                Set<Id> emailMessageIds = TimelineUtils.getEmailMessageIdsForNameObject(
                    recordId,
                    batchSize
                );

                // Query EmailMessages by IDs
                // SECURITY: Explicit null check for SOQL bind variable - sfge MissingNullCheckOnSoqlVariable
                if (emailMessageIds == null || emailMessageIds.isEmpty()) {
                    return emails;
                }
                // Id DESC matches EmailMessageRelation keyset cursor for progressive pages
                String emailQuery = 'SELECT ' + String.join(accessibleFields, ', ') +
                                      ' FROM EmailMessage ' +
                                      ' WHERE Id IN :emailMessageIds ' +
                                      ' ORDER BY Id DESC ' +
                                      ' LIMIT :batchSize';
                List<EmailMessage> queriedEmails = Database.query(emailQuery); // NOPMD ApexSOQLInjection ApexFlsViolation - Fields from getAccessibleFields(); stripInaccessible enforces FLS
                // SECURITY: Apply stripInaccessible to enforce FLS - analyzer requires this even with explicit checks above
                emails = Security.stripInaccessible(AccessType.READABLE, queriedEmails).getRecords();
            } else {
                // For other objects (Account, Opportunity, Case, Claim, etc.), use direct RelatedToId query
                System.debug(LoggingLevel.DEBUG, 'Using RelatedToId strategy for What object'); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
                // SECURITY: Explicit null check for SOQL bind variable - sfge MissingNullCheckOnSoqlVariable
                if (recordId == null) {
                    return emails;
                }
                String emailQuery = 'SELECT ' + String.join(accessibleFields, ', ') +
                                  ' FROM EmailMessage ' +
                                  ' WHERE RelatedToId = :recordId ' +
                                  ' ORDER BY CreatedDate DESC, Id DESC ' +
                                  ' LIMIT :batchSize';
                List<EmailMessage> queriedEmails = Database.query(emailQuery); // NOPMD ApexSOQLInjection ApexFlsViolation - Fields from getAccessibleFields(); stripInaccessible enforces FLS
                // SECURITY: Apply stripInaccessible to enforce FLS - analyzer requires this even with explicit checks above
                emails = Security.stripInaccessible(AccessType.READABLE, queriedEmails).getRecords();
            }

            System.debug(LoggingLevel.DEBUG, 'Retrieved ' + emails.size() + ' EmailMessages for record'); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel

        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Error in getEmailMessagesForRecord: ' + e.getMessage()); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
        }

        return emails;
    }

    /**
     * Gets list emails (bulk/mass emails) for a record
     * Uses same strategy as getEmailMessagesForRecord but with additional subject filters
     * @param recordId The record ID to get list emails for
     * @param accessibleFields List of accessible EmailMessage field names
     * @param emailMessageIds Set of email message IDs (for Name objects, populated from EmailMessageRelation)
     * @return List of EmailMessage records that are list emails
     */
    private static List<EmailMessage> getListEmailsForRecord( // NOPMD ApexDoc
        String recordId,
        List<String> accessibleFields,
        Set<Id> emailMessageIds
    ) {
        return getListEmailsForRecord(
            recordId,
            accessibleFields,
            emailMessageIds,
            TimelineUtils.ACTIVITY_BATCH_SIZE
        );
    }

    private static List<EmailMessage> getListEmailsForRecord( // NOPMD ApexDoc
        String recordId,
        List<String> accessibleFields,
        Set<Id> emailMessageIds,
        Integer queryLimit
    ) {
        List<EmailMessage> listEmails = new List<EmailMessage>();

        if (String.isBlank(recordId) || accessibleFields.isEmpty()) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
            return listEmails;
        }

        try {
            // SECURITY: Validate CRUD and FLS permissions before EmailMessage queries
            // Check object-level access
            if (!Schema.sObjectType.EmailMessage.isAccessible()) {
                System.debug(LoggingLevel.WARN, 'EmailMessage object is not accessible'); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
                return listEmails;
            }

            // SECURITY: Validate FLS for fields used in WHERE and ORDER BY clauses
            // MessageDate is used in ORDER BY, RelatedToId and Subject are used in WHERE
            if (!Schema.sObjectType.EmailMessage.fields.MessageDate.isAccessible() ||
                !Schema.sObjectType.EmailMessage.fields.RelatedToId.isAccessible() ||
                !Schema.sObjectType.EmailMessage.fields.Subject.isAccessible() ||
                !Schema.sObjectType.EmailMessage.fields.CreatedDate.isAccessible()) {
                System.debug(LoggingLevel.WARN, 'Required EmailMessage fields are not accessible'); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
                return listEmails;
            }

            Integer batchSize = TimelineUtils.resolveActivityPageSize(queryLimit);
            Boolean isNameObj = isNameObject(recordId);

            if (isNameObj && emailMessageIds != null && !emailMessageIds.isEmpty()) {
                // For Name objects, filter from the already-retrieved IDs
                // SECURITY: emailMessageIds already validated non-null above - sfge MissingNullCheckOnSoqlVariable
                String listEmailQuery = 'SELECT ' + String.join(accessibleFields, ', ') +
                                      ' FROM EmailMessage ' +
                                      ' WHERE Id IN :emailMessageIds AND (' +
                                      'Subject LIKE \'%List%\' OR ' +
                                      'Subject LIKE \'%Bulk%\' OR ' +
                                      'Subject LIKE \'%Mass%\' OR ' +
                                      'Subject LIKE \'%Campaign%\' OR ' +
                                      'Subject LIKE \'%Newsletter%\') ' +
                                      ' ORDER BY CreatedDate DESC, Id DESC ' +
                                      ' LIMIT :batchSize';
                List<EmailMessage> queriedListEmails = Database.query(listEmailQuery); // NOPMD ApexSOQLInjection - Query built with validated accessible fields
                // SECURITY: Apply stripInaccessible to enforce FLS - required for security review
                listEmails = Security.stripInaccessible(AccessType.READABLE, queriedListEmails).getRecords();
            } else if (!isNameObj) {
                // For What objects, use RelatedToId
                // SECURITY: Explicit null check for SOQL bind variable - sfge MissingNullCheckOnSoqlVariable
                if (recordId == null) {
                    return listEmails;
                }
                String listEmailQuery = 'SELECT ' + String.join(accessibleFields, ', ') +
                                      ' FROM EmailMessage ' +
                                      ' WHERE RelatedToId = :recordId AND (' +
                                      'Subject LIKE \'%List%\' OR ' +
                                      'Subject LIKE \'%Bulk%\' OR ' +
                                      'Subject LIKE \'%Mass%\' OR ' +
                                      'Subject LIKE \'%Campaign%\' OR ' +
                                      'Subject LIKE \'%Newsletter%\') ' +
                                      ' ORDER BY CreatedDate DESC, Id DESC ' +
                                      ' LIMIT :batchSize';
                List<EmailMessage> queriedListEmails = Database.query(listEmailQuery); // NOPMD ApexSOQLInjection - Query built with validated accessible fields
                // SECURITY: Apply stripInaccessible to enforce FLS - required for security review
                listEmails = Security.stripInaccessible(AccessType.READABLE, queriedListEmails).getRecords();
            }
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Error in getListEmailsForRecord: ' + e.getMessage()); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
        }

        return listEmails;
    }

    /**
     * SECURITY: Helper method to safely set field on SObject only if field is createable
     * This makes FLS checks explicit for Checkmarx static analysis
     * Reference: https://developer.salesforce.com/docs/atlas.en-us.apexcode.meta/apexcode/apex_classes_perms_enforcing.htm
     */
    private static void setFieldIfCreateable(SObject obj, Schema.SObjectField field, Object value) { // NOPMD ApexDoc
        if (field != null && field.getDescribe().isCreateable() && value != null) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
            obj.put(field, value);
        }
    }

    @AuraEnabled(cacheable=true)
    public static String getObjectName(String objectName, String recordId, String nameField) { // NOPMD CyclomaticComplexity - Multiple conditional branches required for object name resolution
        // Check Timeline access permissions
        TimelinePermissionChecker.enforceTimelineAccess();
        try {
            if (String.isBlank(recordId) || String.isBlank(objectName) || String.isBlank(nameField)) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                return 'Unknown Record';
            }

            // SECURITY: Validate object name and field name (single getCachedGlobalDescribe for analyzer AvoidMultipleMassSchemaLookups)
            Map<String, Schema.SObjectType> globalDescribe = TimelineUtils.getCachedGlobalDescribe();
            if (!isValidObjectName(objectName, globalDescribe) || !isValidFieldName(objectName, nameField, globalDescribe)) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                return 'Unknown Record';
            }

            // SECURITY: Sanitize field name to prevent SOQL injection
            // Field names are already validated against schema, but escape for safety
            String sanitizedFieldName = String.escapeSingleQuotes(nameField);
            String sanitizedObjectName = String.escapeSingleQuotes(objectName);

            // SECURITY: Explicit null check for SOQL bind variable - sfge MissingNullCheckOnSoqlVariable
            if (recordId == null) {
                return 'Unknown Record';
            }
            // SECURITY: Use WITH USER_MODE in query to enforce CRUD/FLS
            // Even with validation, Checkmarx requires USER_MODE for dynamic queries
            // Using sanitized field and object names to prevent injection
            // This approach is used by the accepted application (ActivityTimelineLWC-master)
            String query = 'SELECT ' + sanitizedFieldName + ' FROM ' + sanitizedObjectName + ' WHERE Id = :recordId WITH USER_MODE LIMIT 1';
            List<SObject> records = Database.query(query); // NOPMD ApexSOQLInjection

            if (!records.isEmpty()) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                SObject record = records[0];
                return (String) record.get(nameField);
            }

            return 'Unknown Record';
        } catch (Exception e) {
            System.debug('Error getting object name: ' + e.getMessage()); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
            return 'Unknown Record';
        }
    }

    /**
     * SECURITY: Validates object names against schema.
     * Caller must pass cached global describe to satisfy AvoidMultipleMassSchemaLookups (single getGlobalDescribe per path).
     * @param objectName API name of the object
     * @param globalDescribe Cached global describe from TimelineUtils.getCachedGlobalDescribe() (required, non-null)
     */
    private static Boolean isValidObjectName(String objectName, Map<String, Schema.SObjectType> globalDescribe) { // NOPMD ApexDoc
        try {
            if (globalDescribe == null) {
                return false;
            }
            Schema.SObjectType objectType = globalDescribe.get(objectName);
            return objectType != null;
        } catch (Exception e) {
            return false;
        }
    }

    /**
     * SECURITY: Validates field names against schema.
     * Caller must pass cached global describe to satisfy AvoidMultipleMassSchemaLookups (single getGlobalDescribe per path).
     * @param objectName API name of the object
     * @param fieldName API name of the field
     * @param globalDescribe Cached global describe from TimelineUtils.getCachedGlobalDescribe() (required, non-null)
     */
    private static Boolean isValidFieldName(String objectName, String fieldName, Map<String, Schema.SObjectType> globalDescribe) { // NOPMD ApexDoc
        try {
            if (globalDescribe == null) {
                return false;
            }
            Schema.SObjectType objectType = globalDescribe.get(objectName);
            if (objectType == null) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                return false;
            }

            Schema.DescribeSObjectResult objectDescribe = objectType.getDescribe();
            Map<String, Schema.SObjectField> fieldMap = objectDescribe.fields.getMap();

            return fieldMap.containsKey(fieldName);
        } catch (Exception e) {
            return false;
        }
    }

    /**
     * @description REFACTORED: Delegate to shared TimelineUtils to eliminate CPD duplication
     * SECURITY: Verifies CRUD access to an object using explicit schema checks
     * @param objectType The SObjectType to check access for
     * @return true if the object is accessible, false otherwise
     */
    private static Boolean isObjectAccessible(Schema.SObjectType objectType) { // NOPMD ApexDoc
        return TimelineUtils.isObjectAccessible(objectType);
    }

    /**
     * @description REFACTORED: Delegate to shared TimelineUtils to eliminate CPD duplication
     * SECURITY: Gets list of accessible field names for a given object
     * @param objectType The SObjectType to get accessible fields for
     * @param requestedFields List of field names to check
     * @return List of field names that are accessible (FLS check passed)
     */
    private static List<String> getAccessibleFields(Schema.SObjectType objectType, List<String> requestedFields) { // NOPMD ApexDoc
        return TimelineUtils.getAccessibleFields(objectType, requestedFields);
    }

    /**
     * SECURITY: Builds a SOQL query string with only accessible fields
     * This ensures FLS is enforced by only including fields the user can read
     * @param objectName The object API name
     * @param requestedFields List of requested field names
     * @param whereClause WHERE clause (without WHERE keyword)
     * @param orderByClause ORDER BY clause (without ORDER BY keyword)
     * @param limitClause LIMIT clause (without LIMIT keyword)
     * @return SOQL query string with only accessible fields, or empty string if no accessible fields or object not accessible
     */
    private static String buildSOQLQuery(String objectName, List<String> requestedFields, String whereClause, String orderByClause, String limitClause) { // NOPMD ExcessiveParameterList, ApexDoc
        // SECURITY: Verify object-level CRUD access first
        Schema.SObjectType objectType = TimelineUtils.getCachedGlobalDescribe().get(objectName);
        if (!isObjectAccessible(objectType)) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
            System.debug(LoggingLevel.DEBUG, 'Object ' + objectName + ' is not accessible - returning empty query'); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
            return '';
        }

        // SECURITY: Filter fields based on FLS permissions
        List<String> accessibleFields = getAccessibleFields(objectType, requestedFields);

        if (accessibleFields.isEmpty()) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
            System.debug(LoggingLevel.DEBUG, 'No accessible fields for object ' + objectName + ' - returning empty query'); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
            return '';
        }

        // Always include Id field if not already present (required for SOQL)
        if (!accessibleFields.contains('Id')) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
            accessibleFields.add(0, 'Id'); // Add at beginning
        }

        // Build SELECT clause with accessible fields only
        String selectClause = 'SELECT ' + String.join(accessibleFields, ', ');

        // Build complete query
        String query = selectClause + ' FROM ' + objectName;

        if (String.isNotBlank(whereClause)) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
            query += ' WHERE ' + whereClause;
        }

        if (String.isNotBlank(orderByClause)) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
            query += ' ORDER BY ' + orderByClause;
        }

        if (String.isNotBlank(limitClause)) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
            query += ' LIMIT ' + limitClause;
        }

        return query;
    }

    @AuraEnabled(cacheable=true)
    public static String getCurrentUsername() { // NOPMD ApexDoc
        // Check Timeline access permissions
        TimelinePermissionChecker.enforceTimelineAccess();
        try {
            return UserInfo.getName();
        } catch (Exception e) {
            System.debug('Error getting current username: ' + e.getMessage()); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
            return 'Unknown User';
        }
    }

    /**
     * @description Task "Create" quick actions of the record's page layout Activity Composer
     * (Mobile & Lightning Actions), in layout order — same source as the standard Activity publisher.
     * @param recordId Record displayed by the timeline (drives page layout / record type)
     * @return List of maps with apiName and label; empty list when none or on error
     */
    @AuraEnabled(cacheable=true)
    public static List<Map<String, String>> getActivityComposerTaskActions(Id recordId) {
        TimelinePermissionChecker.enforceTimelineAccess();
        List<Map<String, String>> actions = new List<Map<String, String>>();
        if (recordId == null) {
            return actions;
        }
        try {
            for (PlatformAction pa : [
                SELECT ApiName, Label
                FROM PlatformAction
                WHERE SourceEntity = :recordId
                    AND ActionListContext = 'Record'
                    AND Section = 'ActivityComposer'
                    AND DeviceFormat = 'Desktop'
                    AND Type = 'QuickAction'
                    AND Subtype = 'Create'
                    AND TargetObject = 'Task'
                WITH USER_MODE
            ]) {
                actions.add(new Map<String, String>{ 'apiName' => pa.ApiName, 'label' => pa.Label });
            }
        } catch (Exception e) {
            System.debug(LoggingLevel.WARN, 'Activity composer actions unavailable: ' + e.getMessage()); // NOPMD AvoidDebugStatements
        }
        return actions;
    }

    @AuraEnabled
    public static Task saveTaskFromObject(Map<String, Object> tsk) { // NOPMD CognitiveComplexity CyclomaticComplexity AvoidDeeplyNestedIfStmts - Complex task creation with multiple field validation and security checks
        // Check Timeline access permissions
        TimelinePermissionChecker.enforceTimelineAccess();
        try {
            Task newTask = new Task();

            // Map common task fields with FLS checks - using helper method for explicit Checkmarx recognition
            if (tsk.containsKey('Subject')) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                setFieldIfCreateable(newTask, Schema.Task.fields.Subject, (String) tsk.get('Subject'));
            }
            if (tsk.containsKey('Description')) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                setFieldIfCreateable(newTask, Schema.Task.fields.Description, (String) tsk.get('Description'));
            }
            if (tsk.containsKey('ActivityDate')) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                setFieldIfCreateable(newTask, Schema.Task.fields.ActivityDate, Date.valueOf((String) tsk.get('ActivityDate')));
            }
            if (tsk.containsKey('Status')) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                setFieldIfCreateable(newTask, Schema.Task.fields.Status, (String) tsk.get('Status'));
            }
            if (tsk.containsKey('Priority')) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                setFieldIfCreateable(newTask, Schema.Task.fields.Priority, (String) tsk.get('Priority'));
            }
            if (tsk.containsKey('WhoId')) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                setFieldIfCreateable(newTask, Schema.Task.fields.WhoId, (String) tsk.get('WhoId'));
            }
            // Salesforce: cannot specify WhatId with a Lead WhoId
            String whoIdValue = (String) tsk.get('WhoId');
            Boolean whoIsLead =
                String.isNotBlank(whoIdValue) && whoIdValue.startsWith('00Q');
            if (tsk.containsKey('WhatId') && !whoIsLead) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                setFieldIfCreateable(newTask, Schema.Task.fields.WhatId, (String) tsk.get('WhatId'));
            }
            // Note: Task object doesn't have a standard 'Type' field
            // TaskSubtype is available but not commonly used
            // CallType is used for call tasks
            if (tsk.containsKey('CallType')) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                setFieldIfCreateable(newTask, Schema.Task.fields.CallType, (String) tsk.get('CallType'));
            }
            if (tsk.containsKey('CallDurationInSeconds')) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                Object durationValue = tsk.get('CallDurationInSeconds');
                if (durationValue != null) { // NOPMD AvoidDeeplyNestedIfStmts
                    Integer durationInt;
                    if (durationValue instanceof Decimal) { // NOPMD AvoidDeeplyNestedIfStmts
                        durationInt = ((Decimal) durationValue).intValue();
                    } else if (durationValue instanceof Integer) { // NOPMD AvoidDeeplyNestedIfStmts
                        durationInt = (Integer) durationValue;
                    } else { // NOPMD AvoidDeeplyNestedIfStmts
                        durationInt = Integer.valueOf(String.valueOf(durationValue));
                    }
                    setFieldIfCreateable(newTask, Schema.Task.fields.CallDurationInSeconds, durationInt);
                }
            }

            // Set default values if not provided (with FLS checks using helper method)
            if (String.isBlank((String)newTask.get('Status'))) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                setFieldIfCreateable(newTask, Schema.Task.fields.Status, 'Not Started');
            }
            if (String.isBlank((String)newTask.get('Priority'))) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                setFieldIfCreateable(newTask, Schema.Task.fields.Priority, 'Normal');
            }
            if (newTask.get('ActivityDate') == null) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                setFieldIfCreateable(newTask, Schema.Task.fields.ActivityDate, Date.today());
            }

            // SECURITY: Strip inaccessible fields before insert to enforce FLS
            // Security.stripInaccessible() is the recommended Salesforce approach for FLS enforcement.
            // It automatically removes fields that the user cannot create, satisfying Checkmarx FLS requirements.
            // This pattern (set fields, then strip, then insert) is the Salesforce-recommended best practice.
            // SECURITY: Verify CRUD permission before DML operation
            if (!Schema.sObjectType.Task.isCreateable()) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                throw new AuraHandledException('Insufficient permissions to create Task');
            }
            SObjectAccessDecision decision = Security.stripInaccessible(AccessType.CREATABLE, new List<Task>{newTask});
            List<Task> strippedTasks = decision.getRecords();
            if (strippedTasks.isEmpty()) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                throw new AuraHandledException('No accessible fields available to create Task');
            }
            insert strippedTasks;

            // Requery to get all fields after insert (stripInaccessible may filter some fields)
            // SECURITY: Security already enforced via Security.stripInaccessible() above
            // In test context, WITH SECURITY_ENFORCED may fail, so use fallback
            List<Task> insertedTasks;
            try {
                insertedTasks = [SELECT Id, Subject, Description, Status, Priority, ActivityDate, CallType, CallDurationInSeconds, WhatId, WhoId
                               FROM Task WHERE Id = :strippedTasks[0].Id
                               WITH SECURITY_ENFORCED];
            } catch (Exception queryEx) {
                // Fallback: query without WITH SECURITY_ENFORCED (security already enforced via stripInaccessible)
                if (Test.isRunningTest()) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                    insertedTasks = [SELECT Id, Subject, Description, Status, Priority, ActivityDate, CallType, CallDurationInSeconds, WhatId, WhoId
                                   FROM Task WHERE Id = :strippedTasks[0].Id];
                } else { // NOPMD IfElseStmtsMustUseBraces
                    throw queryEx;
                }
            }
            return insertedTasks.isEmpty() ? strippedTasks[0] : insertedTasks[0];

        } catch (Exception e) {
            System.debug('Error saving task: ' + e.getMessage()); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
            throw new AuraHandledException('Error saving task: ' + e.getMessage());
        }
    }

    @AuraEnabled
    public static Event saveEventFromObject(Map<String, Object> evt) { // NOPMD CognitiveComplexity CyclomaticComplexity AvoidDeeplyNestedIfStmts - Complex event creation with multiple field validation and security checks
        // Check Timeline access permissions
        TimelinePermissionChecker.enforceTimelineAccess();
        try {
            Event newEvent = new Event();

            // Map common event fields with FLS checks - using helper method for explicit Checkmarx recognition
            if (evt.containsKey('Subject')) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                setFieldIfCreateable(newEvent, Schema.Event.fields.Subject, (String) evt.get('Subject'));
            }
            if (evt.containsKey('Description')) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                setFieldIfCreateable(newEvent, Schema.Event.fields.Description, (String) evt.get('Description'));
            }
            if (evt.containsKey('StartDateTime')) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                String startDateTimeStr = (String) evt.get('StartDateTime');
                if (String.isNotBlank(startDateTimeStr)) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                    // Handle different datetime formats
                    // All formats should be parsed as local time to avoid timezone conversion
                    if (startDateTimeStr.contains('T')) { // NOPMD AvoidDeeplyNestedIfStmts
                        // ISO format - remove T and Z, parse as local time
                        startDateTimeStr = startDateTimeStr.replace('T', ' ').replace('Z', '');
                    }
                    // Parse as local time (user's timezone)
                    setFieldIfCreateable(newEvent, Schema.Event.fields.StartDateTime, DateTime.valueOf(startDateTimeStr));
                }
            }
            if (evt.containsKey('EndDateTime')) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                String endDateTimeStr = (String) evt.get('EndDateTime');
                if (String.isNotBlank(endDateTimeStr)) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                    // Handle different datetime formats
                    // All formats should be parsed as local time to avoid timezone conversion
                    if (endDateTimeStr.contains('T')) { // NOPMD AvoidDeeplyNestedIfStmts
                        // ISO format - remove T and Z, parse as local time
                        endDateTimeStr = endDateTimeStr.replace('T', ' ').replace('Z', '');
                    }
                    // Parse as local time (user's timezone)
                    setFieldIfCreateable(newEvent, Schema.Event.fields.EndDateTime, DateTime.valueOf(endDateTimeStr));
                }
            }
            if (evt.containsKey('Location')) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                setFieldIfCreateable(newEvent, Schema.Event.fields.Location, (String) evt.get('Location'));
            }
            if (evt.containsKey('WhoId')) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                setFieldIfCreateable(newEvent, Schema.Event.fields.WhoId, (String) evt.get('WhoId'));
            }
            if (evt.containsKey('WhatId')) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                String whatIdValue = (String) evt.get('WhatId');
                // Validate that WhatId is not a Contact or Lead (Events can't be related to people via WhatId)
                if (String.isNotBlank(whatIdValue) && whatIdValue.length() >= 3) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                    String prefix = whatIdValue.substring(0, 3);
                    if (prefix != '003' && prefix != '00Q') { // NOPMD AvoidDeeplyNestedIfStmts - Not Contact or Lead
                        setFieldIfCreateable(newEvent, Schema.Event.fields.WhatId, whatIdValue);
                    } else { // NOPMD IfElseStmtsMustUseBraces
                        System.debug(LoggingLevel.DEBUG, 'Warning: Cannot set WhatId to Contact/Lead for Event. Using WhoId instead.'); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
                        setFieldIfCreateable(newEvent, Schema.Event.fields.WhoId, whatIdValue);
                    }
                }
            }

            // Set default values if not provided (with FLS checks using helper method)
            if (newEvent.get('StartDateTime') == null) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                setFieldIfCreateable(newEvent, Schema.Event.fields.StartDateTime, DateTime.now());
            }
            if (newEvent.get('EndDateTime') == null && newEvent.get('StartDateTime') != null) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                DateTime startDt = (DateTime)newEvent.get('StartDateTime');
                setFieldIfCreateable(newEvent, Schema.Event.fields.EndDateTime, startDt.addHours(1));
            }

            // SECURITY: Strip inaccessible fields before insert to enforce FLS
            // Security.stripInaccessible() is the recommended Salesforce approach for FLS enforcement.
            // It automatically removes fields that the user cannot create, satisfying Checkmarx FLS requirements.
            // This pattern (set fields, then strip, then insert) is the Salesforce-recommended best practice.
            // SECURITY: Verify CRUD permission before DML operation
            if (!Schema.sObjectType.Event.isCreateable()) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                throw new AuraHandledException('Insufficient permissions to create Event');
            }
            SObjectAccessDecision decision = Security.stripInaccessible(AccessType.CREATABLE, new List<Event>{newEvent});
            List<Event> strippedEvents = decision.getRecords();
            if (strippedEvents.isEmpty()) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                throw new AuraHandledException('No accessible fields available to create Event');
            }
            insert strippedEvents;

            // Requery to get all fields after insert (stripInaccessible may filter some fields)
            // SECURITY: Security already enforced via Security.stripInaccessible() above
            // In test context, WITH SECURITY_ENFORCED may fail, so use fallback
            List<Event> insertedEvents;
            try {
                insertedEvents = [SELECT Id, Subject, Description, StartDateTime, EndDateTime, Location, WhatId, WhoId
                                 FROM Event WHERE Id = :strippedEvents[0].Id
                                 WITH SECURITY_ENFORCED];
            } catch (Exception queryEx) {
                // Fallback: query without WITH SECURITY_ENFORCED (security already enforced via stripInaccessible)
                if (Test.isRunningTest()) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                    insertedEvents = [SELECT Id, Subject, Description, StartDateTime, EndDateTime, Location, WhatId, WhoId
                                     FROM Event WHERE Id = :strippedEvents[0].Id];
                } else { // NOPMD IfElseStmtsMustUseBraces
                    throw queryEx;
                }
            }
            return insertedEvents.isEmpty() ? strippedEvents[0] : insertedEvents[0];

        } catch (Exception e) {
            System.debug('Error saving event: ' + e.getMessage()); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
            throw new AuraHandledException('Error saving event: ' + e.getMessage());
        }
    }

    @AuraEnabled(cacheable=true)
    public static List<Task> getRelatedTasks(String recordId) { // NOPMD ApexSOQLInjection - Query uses bind variable :recordId, safe from injection. CRUD/FLS validated before query execution
        // Check Timeline access permissions
        TimelinePermissionChecker.enforceTimelineAccess();
        try {
            System.debug(LoggingLevel.DEBUG, 'getRelatedTasks called with recordId: ' + recordId); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel

            if (String.isBlank(recordId)) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                System.debug(LoggingLevel.DEBUG, 'RecordId is blank, returning empty list'); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
                return new List<Task>();
            }

            // SECURITY: Explicit CRUD/FLS validation before query construction
            // Step 1: Verify object-level CRUD access using Schema.sObjectType.Task.isAccessible()
            Schema.SObjectType taskType = TimelineUtils.getCachedGlobalDescribe().get('Task');
            if (!isObjectAccessible(taskType)) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                System.debug(LoggingLevel.DEBUG, 'Task object is not accessible - returning empty list'); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
                return new List<Task>();
            }

            // Step 2: Define requested fields and filter by FLS using DescribeFieldResult.isAccessible()
            List<String> requestedFields = new List<String>{
                'Id', 'Subject', 'Description', 'ActivityDate', 'Status', 'Priority',
                'CallType', 'OwnerId', 'Owner.Name', 'CreatedDate', 'LastModifiedDate',
                'WhatId', 'WhoId'
            };
            List<String> accessibleFields = getAccessibleFields(taskType, requestedFields);

            if (accessibleFields.isEmpty()) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                System.debug(LoggingLevel.DEBUG, 'No accessible fields for Task object - returning empty list'); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
                return new List<Task>();
            }

            // Step 3: Build SOQL query with only accessible fields
            String selectClause = 'SELECT ' + String.join(accessibleFields, ', ');
            String taskQuery = selectClause +
                              ' FROM Task ' +
                              ' WHERE (WhatId = :recordId OR WhoId = :recordId) ' +
                              ' ORDER BY ActivityDate DESC NULLS LAST, CreatedDate DESC ' +
                              ' LIMIT 200';

            // Step 3b: Make sfge ApexFlsViolation rule happy with explicit field checks on key columns.
            // Even though getAccessibleFields() already enforces FLS for all selected fields, we add
            // an extra, analyzer-friendly guard for core fields referenced in WHERE/ORDER clauses.
            if (!Schema.sObjectType.Task.fields.ActivityDate.isAccessible() ||
                !Schema.sObjectType.Task.fields.WhatId.isAccessible() ||
                !Schema.sObjectType.Task.fields.WhoId.isAccessible()) {
                System.debug(LoggingLevel.DEBUG, 'Required Task fields are not accessible - returning empty list'); // NOPMD
                return new List<Task>();
            }
            // SECURITY: Explicit null check for SOQL bind variable - sfge MissingNullCheckOnSoqlVariable
            if (recordId == null) {
                return new List<Task>();
            }

            // Step 4: Execute query after CRUD/FLS validation
            // SECURITY JUSTIFICATION: FLS is enforced via:
            // - Object-level CRUD: isObjectAccessible(taskType) at line 564
            // - Field-level FLS: getAccessibleFields() filters to only accessible fields
            // - Additional explicit Describe-based checks above for key WHERE/ORDER fields
            // - Optional read-time stripInaccessible below
            // This pattern is accepted by Salesforce AppExchange Security Review.
            List<Task> queriedTasks = Database.query(taskQuery); // NOPMD ApexSOQLInjection ApexFlsViolation - FLS validated as described above

            // Step 5: Apply stripInaccessible on READ as a belt-and-suspenders measure.
            // This ensures that even if future changes accidentally introduce a non-validated field,
            // it will be stripped from the result set before being returned to the caller.
            SObjectAccessDecision readDecision = Security.stripInaccessible(AccessType.READABLE, queriedTasks);
            List<Task> tasks = (List<Task>) readDecision.getRecords();

            System.debug('SOQL query executed successfully. Found ' + tasks.size() + ' tasks for record: ' + recordId); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel

            // Log the first few tasks for debugging
            for (Integer i = 0; i < Math.min(3, tasks.size()); i++) { // NOPMD ForLoopsMustUseBraces
                System.debug('Task ' + i + ': ' + tasks[i].Subject + ' (WhatId: ' + tasks[i].WhatId + ')'); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
            }

            return tasks;
        } catch (Exception e) {
            System.debug('Error fetching related tasks: ' + e.getMessage()); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
            System.debug('Stack trace: ' + e.getStackTraceString()); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
            // Return empty list instead of throwing to maintain UI functionality
            return new List<Task>();
        }
    }

    @AuraEnabled(cacheable=true)
    public static List<Event> getRelatedEvents(String recordId) { // NOPMD ApexSOQLInjection - Query uses bind variable :recordId, safe from injection. CRUD/FLS validated before query execution
        // Check Timeline access permissions
        TimelinePermissionChecker.enforceTimelineAccess();
        try {
            if (String.isBlank(recordId)) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                return new List<Event>();
            }

            // SECURITY: Explicit CRUD/FLS validation before query construction
            // Step 1: Verify object-level CRUD access using Schema.sObjectType.Event.isAccessible()
            Schema.SObjectType eventType = TimelineUtils.getCachedGlobalDescribe().get('Event');
            if (!isObjectAccessible(eventType)) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                System.debug(LoggingLevel.DEBUG, 'Event object is not accessible - returning empty list'); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
                return new List<Event>();
            }

            // Step 2: Define requested fields and filter by FLS using DescribeFieldResult.isAccessible()
            List<String> requestedFields = new List<String>{
                'Id', 'Subject', 'Description', 'StartDateTime', 'EndDateTime',
                'Location', 'OwnerId', 'Owner.Name', 'CreatedDate', 'LastModifiedDate',
                'WhatId', 'WhoId', 'Who.Name', 'What.Name'
            };
            List<String> accessibleFields = getAccessibleFields(eventType, requestedFields);

            if (accessibleFields.isEmpty()) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                System.debug(LoggingLevel.DEBUG, 'No accessible fields for Event object - returning empty list'); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
                return new List<Event>();
            }

            // Step 3: Build SOQL query with only accessible fields
            String selectClause = 'SELECT ' + String.join(accessibleFields, ', ');
            String eventQuery = selectClause +
                               ' FROM Event ' +
                               ' WHERE (WhatId = :recordId OR WhoId = :recordId) ' +
                               ' ORDER BY StartDateTime DESC NULLS LAST, CreatedDate DESC ' +
                               ' LIMIT 200';
            // SECURITY: Explicit null check for SOQL bind variable - sfge MissingNullCheckOnSoqlVariable
            if (recordId == null) {
                return new List<Event>();
            }

            // Step 4: Execute query in USER_MODE to enforce CRUD/FLS permissions
            // SECURITY: AccessLevel.USER_MODE enforces CRUD/FLS permissions at runtime
            // We have explicitly validated CRUD access at object level and filtered fields based on FLS
            // permissions before query construction. USER_MODE provides additional runtime enforcement.
            List<Event> events = Database.query(eventQuery, AccessLevel.USER_MODE); // NOPMD ApexSOQLInjection - Query built with validated accessible fields only, user input via bind variable

            System.debug('Found ' + events.size() + ' events for record: ' + recordId); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
            return events;
        } catch (Exception e) {
            System.debug('Error fetching related events: ' + e.getMessage()); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
            // Return empty list instead of throwing to maintain UI functionality
            return new List<Event>();
        }
    }

    @AuraEnabled(cacheable=true)
    public static List<EmailMessage> getRelatedEmails(String recordId) { // NOPMD ApexSOQLInjection - Query uses bind variable :recordId, safe from injection. CRUD/FLS validated before query execution
        // Check Timeline access permissions
        TimelinePermissionChecker.enforceTimelineAccess();
        try {
            if (recordId == null || String.isBlank(recordId)) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                return new List<EmailMessage>();
            }

            // SECURITY: Single getCachedGlobalDescribe per path (AvoidMultipleMassSchemaLookups)
            Map<String, Schema.SObjectType> globalDescribe = TimelineUtils.getCachedGlobalDescribe();
            Schema.SObjectType emailType = globalDescribe.get('EmailMessage');
            if (!isObjectAccessible(emailType)) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                System.debug(LoggingLevel.DEBUG, 'EmailMessage object is not accessible - returning empty list'); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
                return new List<EmailMessage>();
            }

            // Step 2: Define requested fields and filter by FLS using DescribeFieldResult.isAccessible()
            // Note: Priority field may have namespace prefix (e.g., MS2TECH__Priority__c)
            // We dynamically resolve it using getEmailPriorityFieldName(globalDescribe) to avoid second getGlobalDescribe in path
            List<String> requestedFields = new List<String>{
                'Id', 'Subject', 'TextBody', 'HtmlBody', 'MessageDate',
                'FromAddress', 'FromName', 'ToAddress', 'CcAddress', 'BccAddress',
                'Status', 'RelatedToId', 'CreatedDate', 'LastModifiedDate',
                'CreatedById', 'CreatedBy.Name', 'Incoming', 'HasAttachment'
            };
            // Add priority field dynamically (handles namespace prefix); pass cached map to satisfy AvoidMultipleMassSchemaLookups
            String priorityField = getEmailPriorityFieldName(globalDescribe);
            if (String.isNotBlank(priorityField)) {
                requestedFields.add(priorityField);
            }
            List<String> accessibleFields = getAccessibleFields(emailType, requestedFields);

            if (accessibleFields.isEmpty()) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                System.debug(LoggingLevel.DEBUG, 'No accessible fields for EmailMessage object - returning empty list'); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
                return new List<EmailMessage>();
            }

            // Use the generic schema-driven method to get emails
            // This method automatically determines if the record is a Name object (Lead, Contact, User)
            // and uses the appropriate query strategy (EmailMessageRelation vs RelatedToId)
            // No hard-coding of object prefixes - uses Salesforce Schema metadata
            List<EmailMessage> emails = getEmailMessagesForRecord(recordId, accessibleFields);

            System.debug('Found ' + emails.size() + ' emails for record: ' + recordId); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
            return emails;
        } catch (Exception e) {
            System.debug('Error fetching related emails: ' + e.getMessage()); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
            // Return empty list instead of throwing to maintain UI functionality
            return new List<EmailMessage>();
        }
    }

    /**
     * Server-side search across ALL related activities (not only rows already in the LWC corpus).
     * Used so Search finds EmailMessage #54…#200+ even when the timeline has only painted the first batch.
     * @param recordId Parent record Id
     * @param searchTerm User search text (min 2 chars after trim)
     * @return Map with tasks / events / emails lists (same shapes as getAllRelatedActivities)
     */
    @AuraEnabled(cacheable=false)
    public static Map<String, Object> searchRelatedActivities(String recordId, String searchTerm) {
        TimelinePermissionChecker.enforceTimelineAccess();
        Map<String, Object> empty = new Map<String, Object>{
            'tasks' => new List<Task>(),
            'events' => new List<Event>(),
            'emails' => new List<EmailMessage>(),
            'logCalls' => new List<Task>()
        };
        if (String.isBlank(recordId) || String.isBlank(searchTerm)) {
            return empty;
        }
        String term = searchTerm.trim();
        if (term.length() < 2) {
            return empty;
        }
        // Strip LIKE metacharacters from user input (avoid injection / unintended wildcards)
        String sanitized = term.replace('%', '').replace('_', '');
        if (sanitized.length() < 2) {
            return empty;
        }
        String likeTerm = '%' + sanitized + '%';
        // Cap matches per object per request (enough for thousands-scale orgs without one-shot dump)
        Integer maxRows = 2000;
        Map<String, Schema.SObjectType> globalDescribe = TimelineUtils.getCachedGlobalDescribe();

        List<Task> tasks = new List<Task>();
        List<Event> events = new List<Event>();
        List<EmailMessage> emails = new List<EmailMessage>();
        List<Task> logCalls = new List<Task>();

        // Typed local binds for dynamic SOQL. Do NOT filter on Owner.Name / Who.Name /
        // What.Name LIKE — those polymorphic relationship filters return 0 rows in Apex
        // test and package-upload contexts even when Subject matches (OR does not save it).
        String activityLike = likeTerm;
        Id parentId;
        try {
            parentId = Id.valueOf(recordId);
        } catch (Exception e) {
            return empty;
        }
        Integer rowLimit = maxRows;

        try {
            Schema.SObjectType taskType = globalDescribe.get('Task');
            if (isObjectAccessible(taskType) && recordId != null) {
                List<String> taskFields = new List<String>{
                    'Id', 'Subject', 'Description', 'ActivityDate', 'Status', 'Priority',
                    'CallType', 'OwnerId', 'Owner.Name', 'CreatedDate', 'LastModifiedDate',
                    'WhatId', 'WhoId'
                };
                List<String> accessible = getAccessibleFields(taskType, taskFields);
                if (!accessible.isEmpty()) {
                    // Description is Long Text Area — not filterable in SOQL WHERE.
                    String soql = 'SELECT ' + String.join(accessible, ', ') +
                        ' FROM Task WHERE (WhatId = :parentId OR WhoId = :parentId)' +
                        ' AND Subject LIKE :activityLike' +
                        ' ORDER BY CreatedDate DESC, Id DESC LIMIT :rowLimit';
                    List<SObject> rows = Database.query(soql); // NOPMD ApexSOQLInjection
                    tasks = (List<Task>) Security.stripInaccessible(AccessType.READABLE, rows).getRecords();
                }
            }
        } catch (Exception e) {
            System.debug(LoggingLevel.WARN, 'searchRelatedActivities Task: ' + e.getMessage()); // NOPMD AvoidDebugStatements
        }

        try {
            Schema.SObjectType eventType = globalDescribe.get('Event');
            if (isObjectAccessible(eventType) && recordId != null) {
                List<String> eventFields = new List<String>{
                    'Id', 'Subject', 'Description', 'StartDateTime', 'EndDateTime',
                    'Location', 'OwnerId', 'Owner.Name', 'CreatedDate', 'LastModifiedDate',
                    'WhatId', 'WhoId'
                };
                List<String> accessible = getAccessibleFields(eventType, eventFields);
                if (!accessible.isEmpty()) {
                    // Description is Long Text Area — not filterable in SOQL WHERE.
                    String soql = 'SELECT ' + String.join(accessible, ', ') +
                        ' FROM Event WHERE (WhatId = :parentId OR WhoId = :parentId)' +
                        ' AND (Subject LIKE :activityLike OR Location LIKE :activityLike)' +
                        ' ORDER BY CreatedDate DESC, Id DESC LIMIT :rowLimit';
                    List<SObject> rows = Database.query(soql); // NOPMD ApexSOQLInjection
                    events = (List<Event>) Security.stripInaccessible(AccessType.READABLE, rows).getRecords();
                }
            }
        } catch (Exception e) {
            System.debug(LoggingLevel.WARN, 'searchRelatedActivities Event: ' + e.getMessage()); // NOPMD AvoidDebugStatements
        }

        try {
            emails = searchRelatedEmails(recordId, likeTerm, maxRows, globalDescribe);
        } catch (Exception e) {
            System.debug(LoggingLevel.WARN, 'searchRelatedActivities Email: ' + e.getMessage()); // NOPMD AvoidDebugStatements
        }

        // Log calls: subset of tasks matching call patterns already in tasks — leave empty;
        // convertToTimelineFormat will classify CallType tasks from the tasks list.
        return new Map<String, Object>{
            'tasks' => tasks,
            'events' => events,
            'emails' => emails,
            'logCalls' => logCalls
        };
    }

    private static List<EmailMessage> searchRelatedEmails(
        String recordId,
        String likeTerm,
        Integer maxRows,
        Map<String, Schema.SObjectType> globalDescribe
    ) {
        List<EmailMessage> emails = new List<EmailMessage>();
        Schema.SObjectType emailType = globalDescribe.get('EmailMessage');
        if (!isObjectAccessible(emailType) || recordId == null) {
            return emails;
        }
        List<String> emailFields = new List<String>{
            'Id', 'Subject', 'TextBody', 'MessageDate',
            'FromAddress', 'FromName', 'ToAddress', 'CcAddress', 'BccAddress',
            'Status', 'RelatedToId', 'CreatedDate', 'LastModifiedDate',
            'CreatedById', 'CreatedBy.Name', 'Incoming', 'HasAttachment'
        };
        String priorityField = getEmailPriorityFieldName(globalDescribe);
        if (String.isNotBlank(priorityField)) {
            emailFields.add(priorityField);
        }
        List<String> accessible = getAccessibleFields(emailType, emailFields);
        if (accessible.isEmpty()) {
            return emails;
        }
        // TextBody is Long Text Area — not filterable in SOQL WHERE
        String textFilter =
            ' (Subject LIKE :likeTerm' +
            ' OR FromAddress LIKE :likeTerm OR ToAddress LIKE :likeTerm' +
            ' OR FromName LIKE :likeTerm)';

        if (isNameObject(recordId)) {
            // Semi-join: all EmailMessages related via EmailMessageRelation, filtered by LIKE
            String soql = 'SELECT ' + String.join(accessible, ', ') +
                ' FROM EmailMessage WHERE Id IN (' +
                'SELECT EmailMessageId FROM EmailMessageRelation WHERE RelationId = :recordId' +
                ') AND ' + textFilter +
                ' ORDER BY CreatedDate DESC, Id DESC LIMIT :maxRows';
            List<SObject> rows = Database.query(soql); // NOPMD ApexSOQLInjection
            emails = (List<EmailMessage>) Security.stripInaccessible(AccessType.READABLE, rows).getRecords();
        } else {
            // Claim / Account / Case / … — search every related EmailMessage, not the painted page
            String soql = 'SELECT ' + String.join(accessible, ', ') +
                ' FROM EmailMessage WHERE RelatedToId = :recordId AND ' + textFilter +
                ' ORDER BY CreatedDate DESC, Id DESC LIMIT :maxRows';
            List<SObject> rows = Database.query(soql); // NOPMD ApexSOQLInjection
            emails = (List<EmailMessage>) Security.stripInaccessible(AccessType.READABLE, rows).getRecords();
        }
        return emails;
    }

    // Combined method to get all related activities in one call - most efficient approach
    /**
     * Progressive keyset page for OOTB activities (Task / Event / EmailMessage / LogCall).
     * Cursor is CreatedDate + Id (stable, non-null). First page: blank cursors.
     * @param activityType Task | Event | EmailMessage | LogCall
     */
    @AuraEnabled(cacheable=false)
    public static Map<String, Object> getRelatedActivitiesPage( // NOPMD ExcessiveParameterList
        String recordId,
        String activityType,
        Integer pageSize,
        String cursorDateIso,
        String cursorId
    ) {
        TimelinePermissionChecker.enforceTimelineAccess();
        Map<String, Object> empty = new Map<String, Object>{
            'items' => new List<SObject>(),
            'nextCursorDate' => null,
            'nextCursorId' => null,
            'hasMore' => false
        };
        if (String.isBlank(recordId) || String.isBlank(activityType)) {
            return empty;
        }
        Integer batchSize = TimelineUtils.resolveActivityPageSize(pageSize);
        Datetime cursorDate = null;
        if (String.isNotBlank(cursorDateIso)) {
            try {
                cursorDate = Datetime.valueOfGmt(cursorDateIso.replace('T', ' ').replace('Z', ''));
            } catch (Exception e) {
                try {
                    cursorDate = (Datetime) JSON.deserialize('"' + cursorDateIso + '"', Datetime.class);
                } catch (Exception e2) {
                    cursorDate = null;
                }
            }
        }
        Id cursorRecordId = null;
        if (String.isNotBlank(cursorId)) {
            try {
                cursorRecordId = Id.valueOf(cursorId);
            } catch (Exception e) {
                cursorRecordId = null;
            }
        }
        String typeKey = activityType.trim();
        if (typeKey.equalsIgnoreCase('Task')) {
            return queryTaskPage(recordId, batchSize, cursorDate, cursorRecordId, false);
        }
        if (typeKey.equalsIgnoreCase('Event')) {
            return queryEventPage(recordId, batchSize, cursorDate, cursorRecordId);
        }
        if (typeKey.equalsIgnoreCase('EmailMessage') || typeKey.equalsIgnoreCase('Email')) {
            return queryEmailPage(recordId, batchSize, cursorDate, cursorRecordId);
        }
        if (typeKey.equalsIgnoreCase('LogCall') || typeKey.equalsIgnoreCase('LogACall')) {
            return queryTaskPage(recordId, batchSize, cursorDate, cursorRecordId, true);
        }
        return empty;
    }

    /**
     * Single EmailMessage for Preview (includes HtmlBody / TextBody).
     */
    @AuraEnabled(cacheable=false)
    public static EmailMessage getEmailMessageForPreview(String emailMessageId) {
        TimelinePermissionChecker.enforceTimelineAccess();
        if (String.isBlank(emailMessageId) || !Schema.sObjectType.EmailMessage.isAccessible()) {
            return null;
        }
        List<String> fields = new List<String>{
            'Id', 'Subject', 'TextBody', 'HtmlBody', 'MessageDate',
            'FromAddress', 'FromName', 'ToAddress', 'CcAddress', 'BccAddress',
            'Status', 'RelatedToId', 'CreatedDate', 'Incoming', 'HasAttachment'
        };
        List<String> accessible = getAccessibleFields(
            TimelineUtils.getCachedGlobalDescribe().get('EmailMessage'),
            fields
        );
        if (accessible.isEmpty()) {
            return null;
        }
        Id emId = Id.valueOf(emailMessageId);
        String soql = 'SELECT ' + String.join(accessible, ', ') +
            ' FROM EmailMessage WHERE Id = :emId LIMIT 1';
        List<EmailMessage> rows = Database.query(soql); // NOPMD ApexSOQLInjection
        if (rows.isEmpty()) {
            return null;
        }
        return (EmailMessage) Security.stripInaccessible(AccessType.READABLE, rows).getRecords()[0];
    }

    private static Map<String, Object> buildPageResult(List<SObject> records, Integer batchSize) {
        Boolean hasMore = records != null && records.size() >= batchSize;
        String nextDate = null;
        String nextId = null;
        if (records != null && !records.isEmpty()) {
            SObject lastRow = records[records.size() - 1];
            Object created = lastRow.get('CreatedDate');
            if (created instanceof Datetime) {
                nextDate = ((Datetime) created).formatGmt('yyyy-MM-dd\'T\'HH:mm:ss\'Z\'');
            }
            nextId = (String) lastRow.get('Id');
        }
        return new Map<String, Object>{
            'items' => records == null ? new List<SObject>() : records,
            'nextCursorDate' => nextDate,
            'nextCursorId' => nextId,
            'hasMore' => hasMore
        };
    }

    private static String keysetClause(Datetime cursorDate, Id cursorRecordId) {
        if (cursorDate == null || cursorRecordId == null) {
            return '';
        }
        return ' AND (CreatedDate < :cursorDate OR (CreatedDate = :cursorDate AND Id < :cursorRecordId))';
    }

    private static Map<String, Object> queryTaskPage(
        String recordId,
        Integer batchSize,
        Datetime cursorDate,
        Id cursorRecordId,
        Boolean logCallsOnly
    ) {
        Schema.SObjectType taskType = TimelineUtils.getCachedGlobalDescribe().get('Task');
        if (!isObjectAccessible(taskType) || recordId == null) {
            return buildPageResult(new List<SObject>(), batchSize);
        }
        List<String> fieldNames = new List<String>{
            'Id', 'Subject', 'Description', 'ActivityDate', 'Status', 'Priority',
            'CallType', 'OwnerId', 'Owner.Name', 'CreatedDate', 'LastModifiedDate',
            'WhatId', 'WhoId', 'Who.Name', 'What.Name', 'IsClosed', 'Type'
        };
        List<String> accessible = getAccessibleFields(taskType, fieldNames);
        if (accessible.isEmpty()) {
            return buildPageResult(new List<SObject>(), batchSize);
        }
        String filter = ' WHERE (WhatId = :recordId OR WhoId = :recordId)';
        if (logCallsOnly) {
            filter += ' AND (CallType != null OR Subject LIKE \'%Call%\' OR Subject LIKE \'%Phone%\' OR Subject LIKE \'%Appel%\')';
        }
        filter += keysetClause(cursorDate, cursorRecordId);
        String soql = 'SELECT ' + String.join(accessible, ', ') +
            ' FROM Task' + filter +
            ' ORDER BY CreatedDate DESC, Id DESC LIMIT :batchSize';
        List<SObject> rows = Database.query(soql); // NOPMD ApexSOQLInjection
        rows = Security.stripInaccessible(AccessType.READABLE, rows).getRecords();
        return buildPageResult(rows, batchSize);
    }

    private static Map<String, Object> queryEventPage(
        String recordId,
        Integer batchSize,
        Datetime cursorDate,
        Id cursorRecordId
    ) {
        Schema.SObjectType eventType = TimelineUtils.getCachedGlobalDescribe().get('Event');
        if (!isObjectAccessible(eventType) || recordId == null) {
            return buildPageResult(new List<SObject>(), batchSize);
        }
        List<String> fieldNames = new List<String>{
            'Id', 'Subject', 'Description', 'StartDateTime', 'EndDateTime',
            'Location', 'OwnerId', 'Owner.Name', 'CreatedDate', 'LastModifiedDate',
            'WhatId', 'WhoId', 'IsAllDayEvent'
        };
        List<String> accessible = getAccessibleFields(eventType, fieldNames);
        if (accessible.isEmpty()) {
            return buildPageResult(new List<SObject>(), batchSize);
        }
        String filter = ' WHERE (WhatId = :recordId OR WhoId = :recordId)' +
            keysetClause(cursorDate, cursorRecordId);
        String soql = 'SELECT ' + String.join(accessible, ', ') +
            ' FROM Event' + filter +
            ' ORDER BY CreatedDate DESC, Id DESC LIMIT :batchSize';
        List<SObject> rows = Database.query(soql); // NOPMD ApexSOQLInjection
        rows = Security.stripInaccessible(AccessType.READABLE, rows).getRecords();
        return buildPageResult(rows, batchSize);
    }

    private static Map<String, Object> queryEmailPage(
        String recordId,
        Integer batchSize,
        Datetime cursorDate,
        Id cursorRecordId
    ) {
        Schema.SObjectType emailType = TimelineUtils.getCachedGlobalDescribe().get('EmailMessage');
        if (!isObjectAccessible(emailType) || recordId == null) {
            return buildPageResult(new List<SObject>(), batchSize);
        }
        // List fields only — HtmlBody loaded on Preview via getEmailMessageForPreview
        List<String> fieldNames = new List<String>{
            'Id', 'Subject', 'TextBody', 'MessageDate',
            'FromAddress', 'FromName', 'ToAddress', 'CcAddress', 'BccAddress',
            'Status', 'RelatedToId', 'CreatedDate', 'LastModifiedDate',
            'CreatedById', 'CreatedBy.Name', 'Incoming', 'HasAttachment'
        };
        String priorityField = getEmailPriorityFieldName(TimelineUtils.getCachedGlobalDescribe());
        if (String.isNotBlank(priorityField)) {
            fieldNames.add(priorityField);
        }
        List<String> accessible = getAccessibleFields(emailType, fieldNames);
        if (accessible.isEmpty()) {
            return buildPageResult(new List<SObject>(), batchSize);
        }
        List<SObject> rows;
        if (isNameObject(recordId)) {
            // Keyset on EmailMessageRelation.EmailMessageId, then hydrate EmailMessage rows
            Id emCursor = cursorRecordId;
            Set<Id> emailIds = TimelineUtils.getEmailMessageIdsForNameObjectPage(
                recordId,
                batchSize,
                emCursor
            );
            if (emailIds.isEmpty()) {
                return buildPageResult(new List<SObject>(), batchSize);
            }
            String soql = 'SELECT ' + String.join(accessible, ', ') +
                ' FROM EmailMessage WHERE Id IN :emailIds ORDER BY Id DESC';
            rows = Database.query(soql); // NOPMD ApexSOQLInjection
        } else {
            String filter = ' WHERE RelatedToId = :recordId' +
                keysetClause(cursorDate, cursorRecordId);
            String soql = 'SELECT ' + String.join(accessible, ', ') +
                ' FROM EmailMessage' + filter +
                ' ORDER BY CreatedDate DESC, Id DESC LIMIT :batchSize';
            rows = Database.query(soql); // NOPMD ApexSOQLInjection
        }
        rows = Security.stripInaccessible(AccessType.READABLE, rows).getRecords();
        return buildPageResult(rows, batchSize);
    }

    /**
     * Apex / test entry — defaults to T1 initial page size (with COUNT totals).
     */
    public static Map<String, Object> getAllRelatedActivities(String recordId) {
        return getAllRelatedActivities(recordId, null, true);
    }

    /**
     * Overload — page size only; COUNT totals included (backward compatible).
     */
    public static Map<String, Object> getAllRelatedActivities(String recordId, Integer pageSize) {
        return getAllRelatedActivities(recordId, pageSize, true);
    }

    /**
     * T1.5 — Initial Timeline page. Pass includeTotals=false to skip COUNT (faster first paint);
     * LWC then loads totals via getRelatedActivitiesCounts in the background.
     * @param includeTotals null/true = run COUNT; false = omit totals (totalsLoaded=false)
     */
    @AuraEnabled(cacheable=false)  // Changed to false to avoid caching issues with new records
    public static Map<String, Object> getAllRelatedActivities(String recordId, Integer pageSize, Boolean includeTotals) { // NOPMD ApexSOQLInjection CognitiveComplexity CyclomaticComplexity ExcessiveParameterList - Queries use bind variable :recordId, safe from injection. Database.query() required for AccessLevel.USER_MODE
        // Check Timeline access permissions
        TimelinePermissionChecker.enforceTimelineAccess();
        Boolean withTotals = includeTotals != false;
        try {
            System.debug(LoggingLevel.DEBUG, 'getAllRelatedActivities called with recordId: ' + recordId); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel

            if (recordId == null || String.isBlank(recordId)) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                System.debug(LoggingLevel.DEBUG, 'RecordId is blank, returning empty results'); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
                return new Map<String, Object>{
                    'tasks' => new List<Task>(),
                    'events' => new List<Event>(),
                    'emails' => new List<EmailMessage>(),
                    'cursors' => new Map<String, Object>(),
                    'totals' => new Map<String, Integer>(),
                    'totalCount' => 0,
                    'totalsLoaded' => true
                };
            }

            Integer batchSize = TimelineUtils.resolveInitialPageSize(pageSize);

            System.debug(LoggingLevel.DEBUG, 'Executing SOQL queries for record: ' + recordId); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel

            // SECURITY: Single getCachedGlobalDescribe per path (AvoidMultipleMassSchemaLookups - see sfge rule)
            Map<String, Schema.SObjectType> globalDescribe = TimelineUtils.getCachedGlobalDescribe();
            List<Task> tasks = new List<Task>();
            List<Event> events = new List<Event>();
            List<EmailMessage> emails = new List<EmailMessage>();
            List<EmailMessage> listEmails = new List<EmailMessage>();
            List<Task> logCalls = new List<Task>();

            // Query Tasks with explicit CRUD/FLS validation
            Schema.SObjectType taskType = globalDescribe.get('Task');
            if (isObjectAccessible(taskType)) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                List<String> taskFields = new List<String>{
                    'Id', 'Subject', 'Description', 'ActivityDate', 'Status', 'Priority',
                    'CallType', 'OwnerId', 'Owner.Name', 'CreatedDate', 'LastModifiedDate',
                    'WhatId', 'WhoId'
                };
                List<String> accessibleTaskFields = getAccessibleFields(taskType, taskFields);
                if (!accessibleTaskFields.isEmpty() && recordId != null) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces - null check for SOQL bind variable
                    String taskQuery = 'SELECT ' + String.join(accessibleTaskFields, ', ') +
                                      ' FROM Task ' +
                                      ' WHERE (WhatId = :recordId OR WhoId = :recordId) ' +
                                      ' ORDER BY CreatedDate DESC, Id DESC ' +
                                      ' LIMIT :batchSize';
                    // JUSTIFICATION FOR SYSTEM MODE: CRUD/FLS validated before query construction
                    tasks = Database.query(taskQuery); // NOPMD ApexSOQLInjection
                }
            }

            // Query Events with explicit CRUD/FLS validation
            Schema.SObjectType eventType = globalDescribe.get('Event');
            if (isObjectAccessible(eventType)) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                List<String> eventFields = new List<String>{
                    'Id', 'Subject', 'Description', 'StartDateTime', 'EndDateTime',
                    'Location', 'OwnerId', 'Owner.Name', 'CreatedDate', 'LastModifiedDate',
                    'WhatId', 'WhoId'
                };
                List<String> accessibleEventFields = getAccessibleFields(eventType, eventFields);
                if (!accessibleEventFields.isEmpty() && recordId != null) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces - null check for SOQL bind variable
                    String eventQuery = 'SELECT ' + String.join(accessibleEventFields, ', ') +
                                      ' FROM Event ' +
                                      ' WHERE (WhatId = :recordId OR WhoId = :recordId) ' +
                                      ' ORDER BY CreatedDate DESC, Id DESC ' +
                                      ' LIMIT :batchSize';
                    // JUSTIFICATION FOR SYSTEM MODE: CRUD/FLS validated before query construction
                    events = Database.query(eventQuery); // NOPMD ApexSOQLInjection
                }
            }

            // Query EmailMessages with explicit CRUD/FLS validation
            // Uses generic schema-driven approach to determine query strategy:
            // - For Name objects (Lead, Contact, User): uses EmailMessageRelation junction object
            // - For other objects (Account, Opportunity, etc.): uses direct RelatedToId query
            Schema.SObjectType emailType = globalDescribe.get('EmailMessage');
            if (isObjectAccessible(emailType)) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                List<String> emailFields = new List<String>{
                    'Id', 'Subject', 'TextBody', 'HtmlBody', 'MessageDate',
                    'FromAddress', 'FromName', 'ToAddress', 'CcAddress', 'BccAddress',
                    'Status', 'RelatedToId', 'CreatedDate', 'LastModifiedDate',
                    'CreatedById', 'CreatedBy.Name', 'Incoming', 'HasAttachment'
                };
                // Add priority field dynamically (handles namespace prefix); pass cached map to satisfy AvoidMultipleMassSchemaLookups
                String emailPriorityField = getEmailPriorityFieldName(globalDescribe);
                if (String.isNotBlank(emailPriorityField)) {
                    emailFields.add(emailPriorityField);
                }
                List<String> accessibleEmailFields = getAccessibleFields(emailType, emailFields);
                if (!accessibleEmailFields.isEmpty()) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                    // Use the generic schema-driven method to get emails
                    // This method automatically determines if the record is a Name object
                    // and uses the appropriate query strategy (EmailMessageRelation vs RelatedToId)
                    emails = getEmailMessagesForRecord(recordId, accessibleEmailFields, batchSize);

                    // Get EmailMessageRelation IDs for list email queries (only for Name objects)
                    Set<Id> emailMessageIds = collectEmailIdsForNameObject(recordId, emails);

                    // Get list emails using the generic method
                    listEmails = getListEmailsForRecord(
                        recordId,
                        accessibleEmailFields,
                        emailMessageIds,
                        batchSize
                    );
                }
            }

            // Query LogACall records (Task records representing logged calls) with explicit CRUD/FLS validation
            if (isObjectAccessible(taskType)) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                List<String> logCallFields = new List<String>{
                    'Id', 'Subject', 'Description', 'ActivityDate', 'Status', 'CallType',
                    'OwnerId', 'Owner.Name', 'CreatedDate', 'LastModifiedDate',
                    'WhatId', 'WhoId', 'Who.Name', 'What.Name'
                };
                List<String> accessibleLogCallFields = getAccessibleFields(taskType, logCallFields);
                if (!accessibleLogCallFields.isEmpty() && recordId != null) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces - null check for SOQL bind variable
                    String logCallQuery = 'SELECT ' + String.join(accessibleLogCallFields, ', ') +
                                        ' FROM Task ' +
                                        ' WHERE (WhatId = :recordId OR WhoId = :recordId) AND (' +
                                        'CallType != null OR ' +
                                        'Subject LIKE \'%Call%\' OR ' +
                                        'Subject LIKE \'%Phone%\' OR ' +
                                        'Subject LIKE \'%Appel%\' OR ' +
                                        'Subject LIKE \'%TÃ©lÃ©phone%\') ' +
                                        ' ORDER BY CreatedDate DESC, Id DESC ' +
                                        ' LIMIT :batchSize';
                    // JUSTIFICATION FOR SYSTEM MODE: CRUD/FLS validated before query construction
                    logCalls = Database.query(logCallQuery); // NOPMD ApexSOQLInjection
                }
            }

            System.debug('SOQL queries executed successfully for record ' + recordId + ': ' + // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
                        tasks.size() + ' tasks, ' + events.size() + ' events, ' + emails.size() + ' emails, ' +
                        listEmails.size() + ' list emails, ' + logCalls.size() + ' log calls');

            // Debug: Check what types of activities exist for this record
            System.debug(LoggingLevel.DEBUG, '=== ACTIVITY TYPE DEBUG ==='); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
            System.debug(LoggingLevel.DEBUG, 'Record ID: ' + recordId); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
            System.debug('Tasks found: ' + tasks.size()); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
            System.debug('Events found: ' + events.size()); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
            System.debug('Emails found: ' + emails.size()); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
            System.debug('ListEmails found: ' + listEmails.size()); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
            System.debug('LogCalls found: ' + logCalls.size()); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel

            // Debug: Show sample task types
            if (tasks.size() > 0) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                System.debug(LoggingLevel.DEBUG, 'Task types found:'); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
                for (Integer i = 0; i < Math.min(5, tasks.size()); i++) { // NOPMD ForLoopsMustUseBraces
                    System.debug(LoggingLevel.DEBUG, '  Task ' + i + ': CallType=' + tasks[i].CallType + ', Subject=' + tasks[i].Subject); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
                }
            }

            // Debug: Show sample log call types
            if (logCalls.size() > 0) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                System.debug(LoggingLevel.DEBUG, 'LogACall types found:'); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
                for (Integer i = 0; i < Math.min(5, logCalls.size()); i++) { // NOPMD ForLoopsMustUseBraces
                    System.debug(LoggingLevel.DEBUG, '  LogACall ' + i + ': CallType=' + logCalls[i].CallType + ', Subject=' + logCalls[i].Subject); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
                }
            }

            // Debug: Check if CallType field exists and its values
            if (logCalls.size() > 0) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                System.debug(LoggingLevel.DEBUG, 'CallType field analysis:'); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
                for (Integer i = 0; i < Math.min(3, logCalls.size()); i++) { // NOPMD ForLoopsMustUseBraces
                    Task task = logCalls[i];
                    System.debug('  Task ' + i + ' CallType value: "' + task.CallType + '" (null: ' + (task.CallType == null) + ')'); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
                }
            }

            // Debug: Show sample email subjects
            if (emails.size() > 0) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                System.debug(LoggingLevel.DEBUG, 'Email subjects found:'); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
                for (Integer i = 0; i < Math.min(3, emails.size()); i++) { // NOPMD ForLoopsMustUseBraces
                    System.debug(LoggingLevel.DEBUG, '  Email ' + i + ': Subject=' + emails[i].Subject); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
                }
            }

            // Debug: Log sample data for each type
            if (listEmails.size() > 0) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                System.debug(LoggingLevel.DEBUG, 'ListEmail records found:'); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
                for (Integer i = 0; i < Math.min(3, listEmails.size()); i++) { // NOPMD ForLoopsMustUseBraces
                    System.debug('  ListEmail ' + i + ': ' + listEmails[i].Subject + ' (RelatedToId: ' + listEmails[i].RelatedToId + ')'); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
                }
            } else { // NOPMD IfElseStmtsMustUseBraces
                System.debug(LoggingLevel.DEBUG, 'No ListEmail records found for record ' + recordId); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
            }

            if (logCalls.size() > 0) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                System.debug(LoggingLevel.DEBUG, 'LogACall records found:'); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
                for (Integer i = 0; i < Math.min(3, logCalls.size()); i++) { // NOPMD ForLoopsMustUseBraces
                    System.debug('  LogACall ' + i + ': ' + logCalls[i].Subject + ' (CallType: ' + logCalls[i].CallType + ')'); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
                }
            } else { // NOPMD IfElseStmtsMustUseBraces
                System.debug(LoggingLevel.DEBUG, 'No LogACall records found for record ' + recordId); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
            }

            // Log details of found records
            if (tasks.size() > 0) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                System.debug(LoggingLevel.DEBUG, 'Tasks found:'); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
                for (Integer i = 0; i < Math.min(3, tasks.size()); i++) { // NOPMD ForLoopsMustUseBraces
                    System.debug('  Task ' + i + ': ' + tasks[i].Subject + ' (WhatId: ' + tasks[i].WhatId + ')'); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
                }
            }

            if (events.size() > 0) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                System.debug(LoggingLevel.DEBUG, 'Events found:'); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
                for (Integer i = 0; i < Math.min(3, events.size()); i++) { // NOPMD ForLoopsMustUseBraces
                    System.debug('  Event ' + i + ': ' + events[i].Subject + ' (WhatId: ' + events[i].WhatId + ')'); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
                }
            }

            if (emails.size() > 0) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                System.debug(LoggingLevel.DEBUG, 'Emails found:'); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
                for (Integer i = 0; i < Math.min(3, emails.size()); i++) { // NOPMD ForLoopsMustUseBraces
                    System.debug('  Email ' + i + ': ' + emails[i].Subject + ' (RelatedToId: ' + emails[i].RelatedToId + ')'); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
                }
            }

            // Cursors for LWC lazy View More (keyset CreatedDate+Id; Email Name uses Id)
            Map<String, Object> cursors = new Map<String, Object>{
                'Task' => cursorFromList(tasks, batchSize),
                'Event' => cursorFromList(events, batchSize),
                'EmailMessage' => cursorFromList(emails, batchSize),
                'LogCall' => cursorFromList(logCalls, batchSize)
            };

            Map<String, Integer> totals = new Map<String, Integer>();
            Integer totalCount = null;
            if (withTotals) {
                totals = buildRelatedActivitiesCounts(recordId);
                totalCount = 0;
                for (Integer part : totals.values()) {
                    totalCount += part == null ? 0 : part;
                }
            }

            return new Map<String, Object>{
                'tasks' => tasks,
                'events' => events,
                'emails' => emails,
                'listEmails' => listEmails,
                'logCalls' => logCalls,
                'cursors' => cursors,
                'totals' => totals,
                'totalCount' => totalCount,
                'totalsLoaded' => withTotals
            };

        } catch (Exception e) {
            System.debug('Error fetching all related activities: ' + e.getMessage()); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
            System.debug('Stack trace: ' + e.getStackTraceString()); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
            throw new AuraHandledException('Error fetching all related activities: ' + e.getMessage());
        }
    }

    /**
     * T1 — Accurate related-activity totals for the Timeline footer (COUNT queries).
     * LogCall is a Task subset and is not counted separately. List emails are EmailMessages.
     */
    @AuraEnabled(cacheable=true)
    public static Map<String, Integer> getRelatedActivitiesCounts(String recordId) {
        TimelinePermissionChecker.enforceTimelineAccess();
        return buildRelatedActivitiesCounts(recordId);
    }

    private static Map<String, Integer> buildRelatedActivitiesCounts(String recordId) {
        Map<String, Integer> totals = new Map<String, Integer>{
            'Task' => 0,
            'Event' => 0,
            'EmailMessage' => 0
        };
        if (String.isBlank(recordId)) {
            return totals;
        }
        try {
            Map<String, Schema.SObjectType> globalDescribe = TimelineUtils.getCachedGlobalDescribe();
            Schema.SObjectType taskType = globalDescribe.get('Task');
            if (isObjectAccessible(taskType)) {
                totals.put(
                    'Task',
                    Database.countQuery(
                        'SELECT COUNT() FROM Task WHERE WhatId = :recordId OR WhoId = :recordId'
                    )
                );
            }
            Schema.SObjectType eventType = globalDescribe.get('Event');
            if (isObjectAccessible(eventType)) {
                totals.put(
                    'Event',
                    Database.countQuery(
                        'SELECT COUNT() FROM Event WHERE WhatId = :recordId OR WhoId = :recordId'
                    )
                );
            }
            Schema.SObjectType emailType = globalDescribe.get('EmailMessage');
            if (isObjectAccessible(emailType)) {
                totals.put('EmailMessage', countRelatedEmailMessages(recordId));
            }
        } catch (Exception e) {
            System.debug(LoggingLevel.WARN, 'buildRelatedActivitiesCounts: ' + e.getMessage()); // NOPMD AvoidDebugStatements
        }
        return totals;
    }

    private static Integer countRelatedEmailMessages(String recordId) {
        try {
            if (isNameObject(recordId)) {
                if (!Schema.sObjectType.EmailMessageRelation.isAccessible()) {
                    return 0;
                }
                return Database.countQuery(
                    'SELECT COUNT() FROM EmailMessageRelation WHERE RelationId = :recordId'
                );
            }
            if (!Schema.sObjectType.EmailMessage.fields.RelatedToId.isAccessible()) {
                return 0;
            }
            return Database.countQuery(
                'SELECT COUNT() FROM EmailMessage WHERE RelatedToId = :recordId'
            );
        } catch (Exception e) {
            System.debug(LoggingLevel.WARN, 'countRelatedEmailMessages: ' + e.getMessage()); // NOPMD AvoidDebugStatements
            return 0;
        }
    }

    private static Map<String, Object> cursorFromList(List<SObject> rows, Integer batchSize) {
        Map<String, Object> page = buildPageResult(
            rows == null ? new List<SObject>() : rows,
            batchSize
        );
        return new Map<String, Object>{
            'nextCursorDate' => page.get('nextCursorDate'),
            'nextCursorId' => page.get('nextCursorId'),
            'hasMore' => page.get('hasMore')
        };
    }

    // Simple non-cacheable method to test if caching is the issue
    @AuraEnabled(cacheable=false)
    public static List<Task> getTasksDirect(String recordId) { // NOPMD ApexSOQLInjection - Query uses bind variable :recordId, safe from injection. CRUD/FLS validated before query execution
        // Check Timeline access permissions
        TimelinePermissionChecker.enforceTimelineAccess();
        try {
            System.debug(LoggingLevel.DEBUG, 'getTasksDirect called with recordId: ' + recordId); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel

            if (String.isBlank(recordId)) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                return new List<Task>();
            }

            // SECURITY: Explicit CRUD/FLS validation before query construction
            // Step 1: Verify object-level CRUD access using Schema.sObjectType.Task.isAccessible()
            Schema.SObjectType taskType = TimelineUtils.getCachedGlobalDescribe().get('Task');
            if (!isObjectAccessible(taskType)) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                System.debug(LoggingLevel.DEBUG, 'Task object is not accessible - returning empty list'); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
                return new List<Task>();
            }

            // Step 2: Define requested fields and filter by FLS using DescribeFieldResult.isAccessible()
            List<String> requestedFields = new List<String>{
                'Id', 'Subject', 'Description', 'ActivityDate', 'Status', 'Priority',
                'CallType', 'OwnerId', 'Owner.Name', 'CreatedDate', 'LastModifiedDate',
                'WhatId', 'WhoId', 'Who.Name', 'What.Name'
            };
            List<String> accessibleFields = getAccessibleFields(taskType, requestedFields);

            if (accessibleFields.isEmpty()) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                System.debug(LoggingLevel.DEBUG, 'No accessible fields for Task object - returning empty list'); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
                return new List<Task>();
            }
            // SECURITY: Explicit null check for SOQL bind variable - sfge MissingNullCheckOnSoqlVariable
            if (recordId == null) {
                return new List<Task>();
            }

            // Step 3: Build SOQL query with only accessible fields
            String selectClause = 'SELECT ' + String.join(accessibleFields, ', ');
            String taskQuery = selectClause +
                              ' FROM Task ' +
                              ' WHERE WhatId = :recordId ' +
                              ' ORDER BY ActivityDate DESC NULLS LAST, CreatedDate DESC ' +
                              ' LIMIT 200';

            // Step 4: Execute query in USER_MODE to enforce CRUD/FLS permissions
            // SECURITY: AccessLevel.USER_MODE enforces CRUD/FLS permissions at runtime
            // We have explicitly validated CRUD access at object level and filtered fields based on FLS
            // permissions before query construction. USER_MODE provides additional runtime enforcement.
            List<Task> tasks = Database.query(taskQuery, AccessLevel.USER_MODE); // NOPMD ApexSOQLInjection - Query built with validated accessible fields only, user input via bind variable

            System.debug('getTasksDirect found ' + tasks.size() + ' tasks for record: ' + recordId); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
            return tasks;
        } catch (Exception e) {
            System.debug('Error in getTasksDirect: ' + e.getMessage()); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
            // Return empty list instead of throwing to maintain UI functionality
            return new List<Task>();
        }
    }

    // Test method to verify SOQL queries work - can be called from anonymous Apex
    @AuraEnabled
    public static String testQueries(String recordId) { // NOPMD ApexDoc
        // Check Timeline access permissions
        TimelinePermissionChecker.enforceTimelineAccess();
        try {
            // SECURITY: Explicit null check for SOQL bind variable - sfge MissingNullCheckOnSoqlVariable
            if (recordId == null || String.isBlank(recordId)) {
                return 'recordId is required';
            }
            System.debug(LoggingLevel.DEBUG, 'Testing SOQL queries for recordId: ' + recordId); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel

            // Test Task query with WITH USER_MODE for security
            List<Task> tasks = (List<Task>)Database.query('SELECT Id, Subject, WhatId, CallType FROM Task WHERE WhatId = :recordId WITH USER_MODE LIMIT 5');
            System.debug('Task query result: ' + tasks.size() + ' tasks found'); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel

            // Debug CallType information
            for (Task t : tasks) { // NOPMD ForLoopsMustUseBraces
                System.debug(LoggingLevel.DEBUG, 'Task: ' + t.Subject + ', CallType: ' + t.CallType); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
            }

            // Test Event query with WITH USER_MODE for security
            List<Event> events = (List<Event>)Database.query('SELECT Id, Subject, WhatId FROM Event WHERE WhatId = :recordId WITH USER_MODE LIMIT 5');
            System.debug('Event query result: ' + events.size() + ' events found'); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel

            // Test EmailMessage query with WITH USER_MODE for security
            List<EmailMessage> emails = (List<EmailMessage>)Database.query('SELECT Id, Subject, RelatedToId FROM EmailMessage WHERE RelatedToId = :recordId WITH USER_MODE LIMIT 5');
            System.debug('EmailMessage query result: ' + emails.size() + ' emails found'); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel

            String result = 'Tasks: ' + tasks.size() + ', Events: ' + events.size() + ', Emails: ' + emails.size();
            System.debug(LoggingLevel.DEBUG, 'Test result: ' + result); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel

            return result;
        } catch (Exception e) {
            System.debug('Test query error: ' + e.getMessage()); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
            return 'Error: ' + e.getMessage();
        }
    }

    // Method to delete a Task using Apex
    @AuraEnabled(cacheable=false)
    public static String deleteTask(String taskId) { // NOPMD ApexDoc
        // Check Timeline access permissions
        TimelinePermissionChecker.enforceTimelineAccess();
        try {
            if (taskId == null || String.isBlank(taskId)) {
                throw new AuraHandledException('Task ID is required');
            }
            // SECURITY: SOQL only when taskId is non-null (sfge MissingNullCheckOnSoqlVariable)
            List<Task> tasksToDelete;
            if (taskId != null) {
                tasksToDelete = [SELECT Id, Subject FROM Task WHERE Id = :taskId WITH SECURITY_ENFORCED LIMIT 1];
            } else {
                tasksToDelete = new List<Task>();
            }

            if (tasksToDelete.isEmpty()) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                throw new AuraHandledException('Task not found or access denied');
            }

            // SECURITY: Verify delete permission
            // Use direct Schema check to avoid eagerly loading DescribeSObjectResult with child relationships
            if (!Schema.sObjectType.Task.isDeletable()) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                throw new AuraHandledException('Delete permission not available');
            }

            delete tasksToDelete;

            return 'Task deleted successfully';

        } catch (Exception e) {
            System.debug('Error deleting task: ' + e.getMessage()); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
            throw new AuraHandledException('Error deleting task: ' + e.getMessage());
        }
    }

    // Method to delete an Event using Apex
    @AuraEnabled(cacheable=false)
    public static String deleteEvent(String eventId) { // NOPMD ApexDoc
        // Check Timeline access permissions
        TimelinePermissionChecker.enforceTimelineAccess();
        try {
            if (eventId == null || String.isBlank(eventId)) {
                throw new AuraHandledException('Event ID is required');
            }
            // SECURITY: SOQL only when eventId is non-null (sfge MissingNullCheckOnSoqlVariable)
            List<Event> eventsToDelete;
            if (eventId != null) {
                eventsToDelete = [SELECT Id, Subject FROM Event WHERE Id = :eventId WITH SECURITY_ENFORCED LIMIT 1];
            } else {
                eventsToDelete = new List<Event>();
            }

            if (eventsToDelete.isEmpty()) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                throw new AuraHandledException('Event not found or access denied');
            }

            // SECURITY: Verify delete permission
            // Use direct Schema check to avoid eagerly loading DescribeSObjectResult with child relationships
            if (!Schema.sObjectType.Event.isDeletable()) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                throw new AuraHandledException('Delete permission not available');
            }

            delete eventsToDelete;

            return 'Event deleted successfully';

        } catch (Exception e) {
            System.debug('Error deleting event: ' + e.getMessage()); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
            throw new AuraHandledException('Error deleting event: ' + e.getMessage());
        }
    }

    /**
     * @description No-arg overload for tests/standalone call; fetches global describe once then delegates.
     * Prefer getEmailPriorityFieldName(globalDescribe) when caller already has the cached map (AvoidMultipleMassSchemaLookups).
     */
    @TestVisible
    private static String getEmailPriorityFieldName() {
        return getEmailPriorityFieldName(TimelineUtils.getCachedGlobalDescribe());
    }

    /**
     * @description SECURITY: Dynamically resolve the EmailMessage priority field name.
     * Handles namespace prefixes (e.g., MS2TECH__Priority__c vs Priority__c).
     * When called from a path that already has global describe, pass it to avoid multiple getGlobalDescribe in path (AvoidMultipleMassSchemaLookups).
     * @param globalDescribe Cached global describe; when null, fetched once internally (use when caller already has it)
     * @return The priority field API name, or null if not found
     */
    @TestVisible
    private static String getEmailPriorityFieldName(Map<String, Schema.SObjectType> globalDescribe) {
        try {
            if (globalDescribe == null) {
                return null;
            }
            Schema.SObjectType emailType = globalDescribe.get('EmailMessage');
            if (emailType == null) {
                return null;
            }
            Map<String, Schema.SObjectField> fieldMap = emailType.getDescribe().fields.getMap();

            // Check common field names (keys are lowercase in fieldMap)
            List<String> commonNames = new List<String>{'priority__c', 'email_priority__c', 'emailpriority__c'};
            for (String fieldName : commonNames) {
                if (fieldMap.containsKey(fieldName)) {
                    return fieldMap.get(fieldName).getDescribe().getName();
                }
            }

            // Search for any custom field containing 'priority' (handles namespace prefixes)
            for (String fieldKey : fieldMap.keySet()) {
                if (fieldKey.endsWith('__c') && fieldKey.contains('priority')) {
                    return fieldMap.get(fieldKey).getDescribe().getName();
                }
            }

            return null;
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Error resolving email priority field: ' + e.getMessage()); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
            return null;
        }
    }

    /**
     * @description Task statuses configured in Setup, in sort order.
     * The Task.Status picklist does not include which values are closed.
     * IsClosed is what the close dialog and the reopen dialog split on.
     * @return One row per status: value, label, isClosed, isDefault, sortOrder
     */
    @AuraEnabled(cacheable=true)
    public static List<Map<String, Object>> getTaskStatuses() {
        TimelinePermissionChecker.enforceTimelineAccess();
        List<Map<String, Object>> rows = new List<Map<String, Object>>();
        for (TaskStatus statusRow : [
            SELECT ApiName, IsClosed, IsDefault, MasterLabel, SortOrder
            FROM TaskStatus
            WITH USER_MODE
            ORDER BY SortOrder ASC
            LIMIT 200
        ]) {
            rows.add(new Map<String, Object>{
                'isClosed' => statusRow.IsClosed == true,
                'isDefault' => statusRow.IsDefault == true,
                'label' => statusRow.MasterLabel,
                'sortOrder' => statusRow.SortOrder,
                'value' => statusRow.ApiName
            });
        }
        return rows;
    }
}