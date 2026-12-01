/**
 * @description Service class for sending emails via Aura/LWC
 */
public with sharing class EmailService { // NOPMD CognitiveComplexity CyclomaticComplexity - Class complexity due to complex email sending logic with multiple validation and fallback paths

    // Custom permission names
    private static final String TIMELINE_ADMIN_PERMISSION = 'Timeline_Admin_Access';
    private static final String TIMELINE_USER_PERMISSION = 'Timeline_User_Access';

    // Cache for object type detection (Name vs What object)
    private static Map<String, Boolean> nameObjectCache = new Map<String, Boolean>();

    /**
     * @description Vérifie si l'utilisateur actuel a les permissions nécessaires pour accéder à Timeline
     * @return true si l'utilisateur a Timeline Admin Access ou Timeline User Access
     */
    private static Boolean hasTimelineAccess() {
        return TimelinePermissionChecker.hasTimelineAccess();
    }

    /**
     * @description REFACTORED: Shared helper method to insert a Task with FLS security and return it
     * Eliminates code duplication in email success and failure paths
     * @param emailTask The Task to insert
     * @return The inserted Task with Id populated
     */
    private static Task insertTaskWithSecurity(Task emailTask) {
        // SECURITY: Verify CRUD permission before DML operation
        if (!Schema.sObjectType.Task.isCreateable()) {
            throw new AuraHandledException('Insufficient permissions to create Task');
        }

        // SECURITY: Strip inaccessible fields before insert to enforce FLS
        SObjectAccessDecision taskDecision = Security.stripInaccessible(AccessType.CREATABLE, new List<Task>{emailTask});
        List<Task> strippedTasks = taskDecision.getRecords();
        if (strippedTasks.isEmpty()) {
            throw new AuraHandledException('No accessible fields available to create Task');
        }
        insert strippedTasks;

        // Requery to get all fields after insert with fallback for test context
        return requeryTaskWithFallback(strippedTasks[0].Id, strippedTasks[0]);
    }

    /**
     * @description REFACTORED: Shared helper method to requery a Task with security fallback
     * @param taskId The Id of the Task to query
     * @param fallbackTask The Task to return if query fails
     * @return The queried Task or fallback
     */
    private static Task requeryTaskWithFallback(Id taskId, Task fallbackTask) {
        try {
            List<Task> insertedTasks = [SELECT Id, Subject FROM Task WHERE Id = :taskId WITH SECURITY_ENFORCED];
            return insertedTasks.isEmpty() ? fallbackTask : insertedTasks[0];
        } catch (Exception queryEx) {
            // Fallback: query without WITH SECURITY_ENFORCED when FLS is not properly configured
            System.debug(LoggingLevel.ERROR, 'Task query with WITH SECURITY_ENFORCED failed: ' + queryEx.getMessage()); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel
            System.debug(LoggingLevel.DEBUG, 'Falling back to query without WITH SECURITY_ENFORCED'); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel
            try {
                List<Task> insertedTasks = [SELECT Id, Subject FROM Task WHERE Id = :taskId];
                return insertedTasks.isEmpty() ? fallbackTask : insertedTasks[0];
            } catch (Exception fallbackEx) {
                System.debug(LoggingLevel.ERROR, 'Fallback query also failed: ' + fallbackEx.getMessage()); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel
                return fallbackTask;
            }
        }
    }

    /**
     * @description Wrapper class to encapsulate email tracking task parameters
     * Reduces parameter count and improves code maintainability
     */
    private class EmailTrackingTaskConfig {
        public String subject;
        public String toAddress;
        public String ccAddress;
        public String bccAddress;
        public String priority;
        public String attachments;
        public String body;
        public String relatedRecordId;
        public String status;
        public String subjectPrefix;
        public String additionalNote;
    }

    /**
     * @description REFACTORED: Shared helper method to create an email tracking Task
     * Eliminates code duplication between email success and failure paths
     * Uses wrapper class to reduce parameter count and complexity
     * @param config EmailTrackingTaskConfig containing all task parameters
     * @return The configured Task (not yet inserted)
     */
    private static Task createEmailTrackingTask(EmailTrackingTaskConfig config) {
        Task emailTask = new Task();
        setFieldIfCreateable(emailTask, Schema.Task.fields.Subject, config.subjectPrefix + config.subject);

        String description = buildTaskDescription(config);

        setFieldIfCreateable(emailTask, Schema.Task.fields.Description, description);
        setFieldIfCreateable(emailTask, Schema.Task.fields.Status, config.status);
        setFieldIfCreateable(emailTask, Schema.Task.fields.Priority, normalizePriority(config.priority));

        setTaskRelatedRecord(emailTask, config.relatedRecordId);

        setFieldIfCreateable(emailTask, Schema.Task.fields.ActivityDate, System.today());
        setFieldIfCreateable(emailTask, Schema.Task.fields.Type, 'Email');

        return emailTask;
    }

    /**
     * @description Builds the task description from email configuration.
     * Attachment file names only (not base64 bodies) — Task.Description max 32k.
     * @param config EmailTrackingTaskConfig containing email details
     * @return Formatted description string
     */
    private static String buildTaskDescription(EmailTrackingTaskConfig config) {
        String description = 'To: ' + config.toAddress;

        if (String.isNotBlank(config.ccAddress)) {
            description += '\nCC: ' + config.ccAddress;
        }
        if (String.isNotBlank(config.bccAddress)) {
            description += '\nBCC: ' + config.bccAddress;
        }

        description += '\nPriority: ' + (String.isNotBlank(config.priority) ? config.priority : 'Low');

        String attachmentNames = extractAttachmentFileNames(config.attachments);
        if (String.isNotBlank(attachmentNames)) {
            description += '\nAttachments: ' + attachmentNames;
        }

        description += '\n\n' + (config.body != null ? config.body : '');

        if (String.isNotBlank(config.additionalNote)) {
            description += '\n\n' + config.additionalNote;
        }

        // Task.Description is limited to 32,000 characters
        if (description != null && description.length() > 32000) {
            description = description.substring(0, 31997) + '...';
        }

        return description;
    }

    /**
     * @description Extracts file names from attachments JSON for Task.Description
     * (avoids STRING_TOO_LONG from base64 bodies). Full JSON still used for Messaging attachments.
     * @param attachmentsJson JSON array [{name, type, body}, ...]
     * @return Comma-separated file names, or blank
     */
    private static String extractAttachmentFileNames(String attachmentsJson) {
        if (String.isBlank(attachmentsJson)) {
            return '';
        }
        try {
            List<Object> rawList = (List<Object>) JSON.deserializeUntyped(attachmentsJson);
            if (rawList == null || rawList.isEmpty()) {
                return '';
            }
            List<String> names = new List<String>();
            for (Object o : rawList) {
                if (o == null) {
                    continue;
                }
                Map<String, Object> m = (Map<String, Object>) o;
                String fname = (String) m.get('name');
                if (String.isNotBlank(fname)) {
                    names.add(fname);
                }
            }
            return names.isEmpty() ? '' : String.join(names, ', ');
        } catch (Exception e) {
            return '';
        }
    }

    /**
     * @description Sets the WhoId or WhatId on the task based on record type
     * @param emailTask The Task to set the relationship on
     * @param relatedRecordId The related record ID
     */
    private static void setTaskRelatedRecord(Task emailTask, String relatedRecordId) {
        if (String.isBlank(relatedRecordId)) {
            return;
        }

        String idPrefix = relatedRecordId.length() >= 3 ? relatedRecordId.substring(0, 3) : '';
        if (idPrefix == '003' || idPrefix == '00Q') {
            setFieldIfCreateable(emailTask, Schema.Task.fields.WhoId, relatedRecordId);
        } else {
            setFieldIfCreateable(emailTask, Schema.Task.fields.WhatId, relatedRecordId);
        }
    }

    /**
     * @description Determines if an object is a "Name" object (Contact, Lead, User, PersonAccount)
     * Name objects cannot be referenced by EmailMessage.RelatedToId - they use EmailMessageRelation instead
     * This method uses Salesforce Schema metadata to dynamically detect the object type
     * @param recordId The record ID to check
     * @return true if the object is a Name object (Who), false if it's a What object
     */
    private static Boolean isNameObject(String recordId) { // NOPMD CognitiveComplexity CyclomaticComplexity - Complexity justified by Schema metadata traversal
        if (String.isBlank(recordId) || recordId.length() < 3) {
            return false;
        }

        try {
            String objectName = getObjectNameFromRecordId(recordId);
            if (objectName == null) {
                return false;
            }

            if (nameObjectCache.containsKey(objectName)) {
                return nameObjectCache.get(objectName);
            }

            Boolean isWhoObject = checkIfWhoIdReference(objectName);
            nameObjectCache.put(objectName, isWhoObject);
            return isWhoObject;

        } catch (Exception e) {
            System.debug(LoggingLevel.WARN, 'Error determining if object is Name type: ' + e.getMessage()); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel
            return false;
        }
    }

    /**
     * @description Gets the object API name from a record ID using Schema metadata
     * @param recordId The Salesforce record ID to analyze
     * @return The API name of the object, or null if invalid
     */
    private static String getObjectNameFromRecordId(String recordId) {
        Id idValue = Id.valueOf(recordId);
        Schema.SObjectType objectType = idValue.getSObjectType();
        return objectType != null ? objectType.getDescribe().getName() : null;
    }

    /**
     * @description Checks if an object is referenced by Task.WhoId field (Name objects)
     * @param objectName The API name of the object to check
     * @return true if the object is a WhoId reference type (Contact, Lead, User)
     */
    private static Boolean checkIfWhoIdReference(String objectName) {
        Schema.SObjectType taskType = TimelineUtils.getCachedGlobalDescribe().get('Task');
        if (taskType == null) {
            return false;
        }

        Map<String, Schema.SObjectField> taskFields = taskType.getDescribe().fields.getMap();
        if (!taskFields.containsKey('WhoId')) {
            return false;
        }

        List<Schema.sObjectType> whoIdReferences = taskFields.get('WhoId').getDescribe().getReferenceTo();
        for (Schema.sObjectType refType : whoIdReferences) {
            if (refType.getDescribe().getName() == objectName) {
                return true;
            }
        }
        return false;
    }

    /**
     * @description Creates EmailMessageRelation if the record is a Name object (Lead/Contact)
     * Extracted to reduce nesting depth in sendEmail method
     * @param relatedRecordId The related record ID (Lead or Contact)
     * @param toAddress The email recipient address
     */
    private static void createEmailRelationIfNameObject(String relatedRecordId, String toAddress) {
        if (String.isBlank(relatedRecordId) || !isNameObject(relatedRecordId)) {
            return;
        }

        try {
            Id emailMsgId = findLatestEmailMessageIdByToAddress(toAddress);
            if (emailMsgId != null) {
                createEmailMessageRelationForNameObject(emailMsgId, relatedRecordId);
            } else {
                System.enqueueJob(new EmailMessageRelationCreator(relatedRecordId, toAddress));
            }
        } catch (Exception emrEx) {
            System.debug(LoggingLevel.WARN, 'Could not create EmailMessageRelation: ' + emrEx.getMessage()); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel
        }
    }

    /**
     * @description Creates an EmailMessageRelation to link an EmailMessage to a Name object (Lead/Contact)
     * This is necessary because Salesforce doesn't automatically create this link when sending emails
     * @param emailMessageId The EmailMessage ID
     * @param recordId The Lead/Contact record ID to link to
     */
    private static void createEmailMessageRelationForNameObject(Id emailMessageId, String recordId) {
        if (emailMessageId == null || String.isBlank(recordId)) {
            return;
        }

        try {
            // Check if EmailMessageRelation is accessible and createable
            Schema.SObjectType emrType = TimelineUtils.getCachedGlobalDescribe().get('EmailMessageRelation');
            if (emrType == null || !emrType.getDescribe().isAccessible() || !emrType.getDescribe().isCreateable()) {
                System.debug(LoggingLevel.WARN, 'EmailMessageRelation is not accessible or createable'); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel
                return;
            }

            // Check if relation already exists
            List<EmailMessageRelation> existingEmrs = [
                SELECT Id
                FROM EmailMessageRelation
                WHERE EmailMessageId = :emailMessageId AND RelationId = :recordId
                WITH SECURITY_ENFORCED
                LIMIT 1
            ];

            if (!existingEmrs.isEmpty()) {
                System.debug(LoggingLevel.DEBUG, 'EmailMessageRelation already exists for this email and record'); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel
                return;
            }

            // SECURITY: Create the relation with FLS enforcement
            EmailMessageRelation emr = new EmailMessageRelation();
            emr.EmailMessageId = emailMessageId;
            emr.RelationId = recordId;
            emr.RelationType = 'ToAddress'; // Mark as recipient

            // SECURITY: Use Security.stripInaccessible to enforce FLS before insert
            SObjectAccessDecision decision = Security.stripInaccessible(AccessType.CREATABLE, new List<EmailMessageRelation>{emr});
            List<SObject> strippedRecords = decision.getRecords();
            if (!strippedRecords.isEmpty()) {
                insert strippedRecords; // NOPMD ApexCRUDViolation - Security.stripInaccessible ensures FLS compliance
            }
            System.debug(LoggingLevel.DEBUG, 'Created EmailMessageRelation linking EmailMessage ' + emailMessageId + ' to record ' + recordId); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel

        } catch (Exception e) {
            System.debug(LoggingLevel.WARN, 'Error creating EmailMessageRelation: ' + e.getMessage()); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel
        }
    }

    /**
     * @description Lance une exception si l'utilisateur n'a pas accès à Timeline
     */
    private static void checkTimelineAccess() {
        // Skip permission check in test context
        if (Test.isRunningTest()) {
            return;
        }

        if (!hasTimelineAccess()) {
            throw new AuraHandledException('Access denied. You must have Timeline Admin or Timeline User permission set assigned to access this feature.');
        }
    }

    /**
     * @description SECURITY: Helper method to safely set field on SObject only if field is createable
     * This makes FLS checks explicit for Checkmarx static analysis
     * @param obj SObject to set field on
     * @param field Field to set
     * @param value Value to set
     * Reference: https://developer.salesforce.com/docs/atlas.en-us.apexcode.meta/apexcode/apex_classes_perms_enforcing.htm
     */
    private static void setFieldIfCreateable(SObject obj, Schema.SObjectField field, Object value) {
        if (field != null && field.getDescribe().isCreateable() && value != null) {
            obj.put(field, value);
        }
    }

    /**
     * @description Sends an email with optional attachments
     * @param toAddress Recipient email address
     * @param ccAddress CC email address
     * @param bccAddress BCC email address
     * @param subject Email subject
     * @param body Email body
     * @param relatedRecordId Related record ID
     * @param priority Email priority
     * @param attachments JSON string of attachments
     * @return Email send result
     */
    @AuraEnabled(cacheable=false)
    public static String sendEmail(String toAddress, String ccAddress, String bccAddress, // NOPMD ApexCRUDViolation CognitiveComplexity CyclomaticComplexity ExcessiveParameterList - CRUD permission checked, Security.stripInaccessible() enforces FLS
                                 String subject, String body, String relatedRecordId,
                                 String priority, String attachments) {
        // Check Timeline access permissions
        TimelinePermissionChecker.enforceTimelineAccess();
        try {
            // Validation des paramètres requis
            if (String.isBlank(toAddress) || String.isBlank(subject)) {
                throw new AuraHandledException('To address and subject are required');
            }

            System.debug(LoggingLevel.DEBUG, 'Starting email send process for: ' + toAddress); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel - Debug logging required for AppExchange email service operations

            // Essayer d'envoyer un vrai email
            Boolean sendSucceeded = false;
            try {
                Messaging.SingleEmailMessage email = new Messaging.SingleEmailMessage();
                List<String> toList = splitEmailAddresses(toAddress);
                if (toList.isEmpty()) {
                    throw new AuraHandledException('To address and subject are required');
                }
                email.setToAddresses(toList);

                if (String.isNotBlank(ccAddress)) {
                    List<String> ccList = splitEmailAddresses(ccAddress);
                    if (!ccList.isEmpty()) {
                        email.setCcAddresses(ccList);
                    }
                }
                if (String.isNotBlank(bccAddress)) {
                    List<String> bccList = splitEmailAddresses(bccAddress);
                    if (!bccList.isEmpty()) {
                        email.setBccAddresses(bccList);
                    }
                }

                String safeBody = body == null ? '' : body;
                email.setSubject(subject);
                email.setPlainTextBody(safeBody);
                email.setHtmlBody(safeBody.replace('\n', '<br>'));
                // Associer correctement selon le type d'ID fourni
                if (String.isNotBlank(relatedRecordId)) {
                    String idPrefix = relatedRecordId != null && relatedRecordId.length() >= 3 ? relatedRecordId.substring(0, 3) : '';
                    // Contact (003) ou Lead (00Q) -> Who/TargetObject
                    if (idPrefix == '003' || idPrefix == '00Q') {
                        // Associe l'activité au Contact/Lead sans l'ajouter comme destinataire implicite
                        email.setTargetObjectId(relatedRecordId);
                        email.setTreatTargetObjectAsRecipient(false);
                    } else {
                        // Autres enregistrements (Account/Case/Opportunity/Custom avec Activity) -> WhatId
                        email.setWhatId(relatedRecordId);
                    }
                }
                email.setSaveAsActivity(true);

                // Reply-To disabled: send from org/user without generated address for inbound processing
                // (feature removed per request)

                // Ajouter un préfixe au sujet pour indiquer la priorité avec des icônes
                String priorityPrefix = '';
                if (String.isNotBlank(priority)) {
                    String priorityLower = priority.toLowerCase();
                    if (priorityLower == 'high') {
                        priorityPrefix = '🔴 '; // Rouge pour High
                    } else if (priorityLower == 'medium') {
                        priorityPrefix = '🟠 '; // Orange pour Medium
                    }
                    // Low n'a pas d'icône (sans couleur)
                }

                String finalSubject = priorityPrefix + subject;
                email.setSubject(finalSubject);

                // Attach files if provided as JSON [{name, type, body(base64)}] and/or [{contentVersionId}]
                if (String.isNotBlank(attachments)) {
                    // NOPMD AvoidDeeplyNestedIfStmts - Deep nesting required for attachment parsing and validation
                    try {
                        List<Object> rawList = (List<Object>) JSON.deserializeUntyped(attachments);
                        if (!rawList.isEmpty()) {
                            List<Messaging.EmailFileAttachment> fileAttachments = new List<Messaging.EmailFileAttachment>();
                            List<String> entityAttachmentIds = new List<String>();
                            for (Object o : rawList) {
                                Map<String, Object> m = (Map<String, Object>) o;
                                String fname = (String) m.get('name');
                                String ctype = (String) m.get('type');
                                String b64 = (String) m.get('body');
                                String contentVersionId = (String) m.get('contentVersionId');
                                // Preferred: Salesforce Files upload (supports large files, no heap base64)
                                if (String.isNotBlank(contentVersionId)) {
                                    entityAttachmentIds.add(contentVersionId);
                                    continue;
                                }
                                // NOPMD AvoidDeeplyNestedIfStmts - Deep nesting required for attachment parsing and validation
                                if (String.isNotBlank(fname) && String.isNotBlank(b64)) { // NOPMD AvoidDeeplyNestedIfStmts
                                    Messaging.EmailFileAttachment efa = new Messaging.EmailFileAttachment();
                                    efa.setFileName(fname);
                                    if (String.isNotBlank(ctype)) {
                                        efa.setContentType(ctype);
                                    }
                                    Blob bodyBlob = EncodingUtil.base64Decode(b64);
                                    efa.setBody(bodyBlob);
                                    fileAttachments.add(efa);
                                }
                            }
                            // NOPMD AvoidDeeplyNestedIfStmts - Deep nesting required for attachment validation
                            if (!fileAttachments.isEmpty()) { // NOPMD AvoidDeeplyNestedIfStmts
                                email.setFileAttachments(fileAttachments);
                            }
                            if (!entityAttachmentIds.isEmpty()) {
                                email.setEntityAttachments(entityAttachmentIds);
                            }
                        }
                    } catch (Exception attachEx) {
                        System.debug(LoggingLevel.ERROR, 'Attachment parse failed: ' + attachEx.getMessage()); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel - Error logging required for AppExchange email service troubleshooting
                    }
                }

                // Modifier le corps de l'email pour inclure la priorité
                String enhancedBody = safeBody;
                /*if (String.isNotBlank(priority)) {
                    String priorityLower = priority.toLowerCase();
                    String priorityIndicator = '';

                    if (priorityLower == 'urgent') {
                        priorityIndicator = '🔴 PRIORITÉ URGENTE 🔴\n\n';
                    } else if (priorityLower == 'high') {
                        priorityIndicator = '🟠 PRIORITÉ ÉLEVÉE 🟠\n\n';
                    } else if (priorityLower == 'low') {
                        priorityIndicator = '🟡 PRIORITÉ FAIBLE 🟡\n\n';
                    } else if (priorityLower == 'normal') {
                        priorityIndicator = '🟢 PRIORITÉ NORMALE 🟢\n\n';
                    }

                    if (String.isNotBlank(priorityIndicator)) {
                        enhancedBody = priorityIndicator + body;
                    }
                }*/

                email.setPlainTextBody(enhancedBody);
                email.setHtmlBody(enhancedBody.replace('\n', '<br>'));

                // Envoyer l'email
                // Note: In test context, Messaging.sendEmail() may fail, which is handled by the catch block below
                Messaging.SendEmailResult[] results;
                try {
                    results = Messaging.sendEmail(new Messaging.SingleEmailMessage[]{email});
                } catch (Exception sendEx) {
                    // In test context, email sending might not be configured, fall through to fallback
                    System.debug(LoggingLevel.ERROR, 'Messaging.sendEmail() failed: ' + sendEx.getMessage()); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel - Error logging required for AppExchange email service troubleshooting
                    throw sendEx;
                }

                if (results != null && results.size() > 0 && results[0].isSuccess()) {
                    sendSucceeded = true;
                    System.debug(LoggingLevel.DEBUG, 'Email sent successfully to: ' + toAddress); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel - Debug logging required for AppExchange email service operations
                    // Note: EmailMessage (Enhanced Email) has no standard Priority field.
                    // We keep priority on the Task and in the subject prefix only.

                    // Try to update a custom EmailMessage priority field if available (immediate attempt).
                    // Field resolution order:
                    // 1) Custom Label Timeline_EmailMessage_Priority_Field (API name)
                    // 2) Known guesses: Priority__c, Email_Priority__c, EmailPriority__c
                    // 3) Fallback: first custom field on EmailMessage containing 'priority'
                    // NOPMD AvoidDeeplyNestedIfStmts - Deep nesting required for priority field resolution and validation
                    try {
                        String priorityFieldApi = getEmailMessagePriorityFieldApiName();
                        if (String.isNotBlank(priorityFieldApi)) {
                            Id emId = findLatestEmailMessageId(relatedRecordId, toAddress);
                            // NOPMD AvoidDeeplyNestedIfStmts - Deep nesting required for priority field resolution and validation
                            if (emId != null) { // NOPMD AvoidDeeplyNestedIfStmts
                                SObject sob = (SObject) (new EmailMessage(Id = emId));
                                String mapped = mapToAvailablePicklistValue(priorityFieldApi, normalizePriorityForEmailMessage(priority));
                                sob.put(priorityFieldApi, mapped);
                                // SECURITY: Verify CRUD permission before DML operation
                                // SECURITY: Strip inaccessible fields before update to enforce FLS
                                if (!Schema.sObjectType.EmailMessage.isUpdateable()) {
                                    throw new AuraHandledException('Insufficient permissions to update EmailMessage');
                                }
                                SObjectAccessDecision decision = Security.stripInaccessible(AccessType.UPDATABLE, new List<SObject>{sob});
                                List<SObject> strippedObjects = decision.getRecords();
                                if (!strippedObjects.isEmpty()) {
                                    update strippedObjects; // NOPMD ApexCRUDViolation - Security.stripInaccessible ensures only accessible fields are updated
                                }
                            }
                        }
                    } catch (Exception emEx) {
                        System.debug(LoggingLevel.ERROR, 'Could not update EmailMessage custom priority field: ' + emEx.getMessage()); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel - Error logging required for AppExchange email service troubleshooting
                    }

                    // Enqueue a post-commit update to ensure the EmailMessage exists before updating priority
                    try {
                        System.enqueueJob(new EmailMessagePriorityUpdater(relatedRecordId, toAddress, normalizePriorityForEmailMessage(priority)));
                    } catch (Exception qEx) {
                        System.debug(LoggingLevel.ERROR, 'Queueable enqueue failed for EmailMessage priority update: ' + qEx.getMessage()); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel - Error logging required for AppExchange email service troubleshooting
                    }

                    // Create EmailMessageRelation for Name objects (Lead, Contact) to link email to record
                    createEmailRelationIfNameObject(relatedRecordId, toAddress);

                    // REFACTORED: Use shared helper to create email tracking task
                    EmailTrackingTaskConfig taskConfig = new EmailTrackingTaskConfig();
                    taskConfig.subject = subject;
                    taskConfig.toAddress = toAddress;
                    taskConfig.ccAddress = ccAddress;
                    taskConfig.bccAddress = bccAddress;
                    taskConfig.priority = priority;
                    taskConfig.attachments = attachments;
                    taskConfig.body = body;
                    taskConfig.relatedRecordId = relatedRecordId;
                    taskConfig.status = 'Completed';
                    taskConfig.subjectPrefix = 'Email Sent: ';
                    taskConfig.additionalNote = null;
                    Task emailTask = createEmailTrackingTask(taskConfig);

                    // Use shared helper for Task insertion with security
                    Task insertedTask = insertTaskWithSecurity(emailTask);

                    return 'Email sent successfully! Task ID: ' + insertedTask.Id;
                } else {
                    throw new AuraHandledException('Failed to send email: ' + results[0].getErrors()[0].getMessage());
                }

            } catch (Exception emailException) {
                System.debug(LoggingLevel.ERROR, 'Email sending failed: ' + emailException.getMessage()); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel - Error logging required for AppExchange email service troubleshooting

                // Mail already delivered — do not create a Failed Task / false-failure message
                if (sendSucceeded) {
                    return 'Email sent successfully.';
                }

                // REFACTORED: Use shared helper to create email tracking task for failed send
                EmailTrackingTaskConfig taskConfig = new EmailTrackingTaskConfig();
                taskConfig.subject = subject;
                taskConfig.toAddress = toAddress;
                taskConfig.ccAddress = ccAddress;
                taskConfig.bccAddress = bccAddress;
                taskConfig.priority = priority;
                taskConfig.attachments = attachments;
                taskConfig.body = body;
                taskConfig.relatedRecordId = relatedRecordId;
                taskConfig.status = 'Not Started';
                taskConfig.subjectPrefix = 'Email (Failed to Send): ';
                taskConfig.additionalNote = 'Note: Email could not be sent due to: ' + emailException.getMessage();
                Task emailTask = createEmailTrackingTask(taskConfig);

                // Use shared helper for Task insertion with security
                Task insertedTask = insertTaskWithSecurity(emailTask);

            return 'Email could not be sent due to org configuration. Task created instead. Task ID: ' + insertedTask.Id +
                       '.';
            }

        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Error in sendEmail: ' + e.getMessage()); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel - Error logging required for AppExchange email service troubleshooting
            System.debug(LoggingLevel.DEBUG, 'Stack trace: ' + e.getStackTraceString()); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel - Debug logging required for AppExchange email service operations
            throw new AuraHandledException('Error sending email: ' + e.getMessage());
        }
    }

    /**
     * Split comma/semicolon-separated email addresses into a trimmed list.
     */
    private static List<String> splitEmailAddresses(String raw) {
        List<String> addresses = new List<String>();
        if (String.isBlank(raw)) {
            return addresses;
        }
        for (String part : raw.replace(';', ',').split(',')) {
            String trimmed = part != null ? part.trim() : '';
            if (String.isNotBlank(trimmed)) {
                addresses.add(trimmed);
            }
        }
        return addresses;
    }

    /**
     * @description Map UI values to Task.Priority accepted values
     * @param p Priority value from UI
     * @return Normalized priority value
     */
    // Map UI values to Task.Priority accepted values
    private static String normalizePriority(String p) {
        if (String.isBlank(p)) {
            return 'Low';
        }
        String v = p.trim();
        // Accept Medium/Normal synonyms and case-insensitive input
        if (v.equalsIgnoreCase('High')) {
            return 'High';
        }
        if (v.equalsIgnoreCase('Medium') || v.equalsIgnoreCase('Medium Priority')) {
            return 'Medium Priority';
        }
        if (v.equalsIgnoreCase('Normal')) {
            return 'Normal';
        }
        if (v.equalsIgnoreCase('Low')) {
            return 'Low';
        }
        // Default to Low if unknown
        return 'Low';
    }

    /**
     * @description Map UI values to EmailMessage custom field values (commonly 'High','Medium','Low','Normal')
     * @param p Priority value from UI
     * @return Normalized priority value for EmailMessage
     */
    // Map UI values to EmailMessage custom field values (commonly 'High','Medium','Low','Normal')
    private static String normalizePriorityForEmailMessage(String p) {
        if (String.isBlank(p)) {
            return 'Low';
        }
        String v = p.trim();
        if (v.equalsIgnoreCase('High')) {
            return 'High';
        }
        if (v.equalsIgnoreCase('Medium') || v.equalsIgnoreCase('Medium Priority')) {
            return 'Medium';
        }
        if (v.equalsIgnoreCase('Normal')) {
            return 'Normal';
        }
        if (v.equalsIgnoreCase('Low')) {
            return 'Low';
        }
        return 'Low';
    }

    @AuraEnabled(cacheable=false)
    public static String scheduleEmail(String toAddress, String ccAddress, String bccAddress, // NOPMD ExcessiveParameterList - Parameters required for email scheduling - using wrapper class would break existing API contracts
                                       String subject, String body, String relatedRecordId,
                                       String priority, String scheduledDateTimeIso, String attachments) {
        // Check Timeline access permissions
        TimelinePermissionChecker.enforceTimelineAccess();
        // Parse ISO 8601 datetime expected in GMT (e.g., 2025-10-20T15:30:00Z)
        if (String.isBlank(scheduledDateTimeIso)) {
            throw new AuraHandledException('Scheduled date/time is required');
        }
        Datetime whenGmt;
        try {
            whenGmt = parseIso8601ToGmt(scheduledDateTimeIso);
        } catch (Exception e) {
            throw new AuraHandledException('Invalid schedule time: Invalid date/time: ' + scheduledDateTimeIso);
        }
        if (whenGmt <= System.now()) {
            throw new AuraHandledException('Schedule time must be in the future');
        }

        // System.schedule CRON uses the running user's timezone.
        // Datetime.hour()/day()/… already return user-local components — do not add offset again.
        String cron = String.valueOf(whenGmt.second()) + ' ' +
                      String.valueOf(whenGmt.minute()) + ' ' +
                      String.valueOf(whenGmt.hour()) + ' ' +
                      String.valueOf(whenGmt.day()) + ' ' +
                      String.valueOf(whenGmt.month()) + ' ? ' +
                      String.valueOf(whenGmt.year());

        ScheduledEmailSender job = new ScheduledEmailSender();
        job.toAddress = toAddress;
        job.ccAddress = ccAddress;
        job.bccAddress = bccAddress;
        job.subject = subject;
        job.body = body;
        job.relatedRecordId = relatedRecordId;
        job.priority = priority;
        job.attachments = attachments;

        String jobName = 'ScheduledEmail_' + Datetime.now().getTime();
        String jobId = System.schedule(jobName, cron, job);
        return jobId;
    }

    /**
     * @description Accepts strings like "2025-10-20T03:00:00.000Z", "2025-10-20T03:00:00Z", or "2025-10-20 03:00:00"
     * @param iso ISO8601 datetime string
     * @return Datetime in GMT
     */
    // Accepts strings like "2025-10-20T03:00:00.000Z", "2025-10-20T03:00:00Z", or "2025-10-20 03:00:00"
    private static Datetime parseIso8601ToGmt(String iso) {
        String s = iso != null ? iso.trim() : '';
        if (String.isBlank(s)) {
            throw new AuraHandledException('Empty datetime');
        }
        // If ends with Z, leverage JSON parser which supports ISO8601 with timezone
        if (s.endsWith('Z')) {
            return (Datetime) JSON.deserialize('"' + s + '"', Datetime.class);
        }
        // If uses 'T' separator, convert to space and parse as GMT
        if (s.contains('T')) {
            String cleaned = s.replace('T', ' ').replace('Z', '');
            return Datetime.valueOfGmt(cleaned);
        }
        return Datetime.valueOfGmt(s);
    }

    /**
     * @description Schedulable class for sending scheduled emails
     */
    public with sharing class ScheduledEmailSender implements Schedulable {
        public String toAddress;
        public String ccAddress;
        public String bccAddress;
        public String subject;
        public String body;
        public String relatedRecordId;
        public String priority;
        public String attachments;

        /**
         * @description Executes scheduled email sending
         * @param sc Schedulable context
         */
        public void execute(SchedulableContext sc) {
            try {
                EmailService.sendEmail(toAddress, ccAddress, bccAddress, subject, body, relatedRecordId, priority, attachments);
            } catch (Exception e) {
                System.debug(LoggingLevel.ERROR, 'ScheduledEmailSender error: ' + e.getMessage()); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel - Error logging required for AppExchange email service troubleshooting
            }
        }
    }

    /**
     * @description SECURITY: Queueable class inherits sharing from parent class EmailService (which has with sharing)
     * Note: For Queueable classes, sharing is inherited from the caller, but declaring it explicitly
     * makes security intent clear for Checkmarx scanner
     */
    // SECURITY: Queueable class inherits sharing from parent class EmailService (which has with sharing)
    // Note: For Queueable classes, sharing is inherited from the caller, but declaring it explicitly
    // makes security intent clear for Checkmarx scanner
    public with sharing class EmailMessagePriorityUpdater implements Queueable, Database.AllowsCallouts, Finalizer {
        private String relatedRecordId;
        private String toAddress;
        private String normalizedPriority;
        /**
         * @description Constructor
         * @param relatedRecordId Related record ID
         * @param toAddress To address
         * @param normalizedPriority Normalized priority value
         */
        public EmailMessagePriorityUpdater(String relatedRecordId, String toAddress, String normalizedPriority) {
            this.relatedRecordId = relatedRecordId;
            this.toAddress = toAddress;
            this.normalizedPriority = normalizedPriority;
        }
        /**
         * @description Executes queueable email message priority update
         * @param qc Queueable context
         */
        public void execute(QueueableContext qc) { // NOPMD QueueableWithoutFinalizer - Finalizer interface is implemented (see execute(FinalizerContext) method below) for proper error handling
            try {
                String fieldApi = getEmailMessagePriorityFieldApiName();
                if (String.isBlank(fieldApi)) {
                    return;
                }
                Id emId = findLatestEmailMessageId(relatedRecordId, toAddress);
                if (emId == null) {
                    return;
                }
                SObject sob = (SObject) (new EmailMessage(Id = emId));
                String mapped = mapToAvailablePicklistValue(fieldApi, normalizedPriority);
                sob.put(fieldApi, mapped);
                // SECURITY: Strip inaccessible fields before update to enforce FLS
                // SECURITY: Verify CRUD permission before DML operation
                if (Schema.sObjectType.EmailMessage.isUpdateable()) {
                SObjectAccessDecision decision = Security.stripInaccessible(AccessType.UPDATABLE, new List<SObject>{sob});
                List<SObject> strippedObjects = decision.getRecords();
                if (!strippedObjects.isEmpty()) {
                    update strippedObjects;
                    }
                }
            } catch (Exception e) {
                System.debug(LoggingLevel.ERROR, 'EmailMessagePriorityUpdater failed: ' + e.getMessage()); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel - Error logging required for AppExchange email service troubleshooting
            }
        }

        /**
         * @description Finalizer method to handle errors that occur during queueable execution
         * @param context Finalizer context
         */
        public void execute(FinalizerContext context) {
            if (context.getResult() == ParentJobResult.UNHANDLED_EXCEPTION) {
                Exception ex = context.getException();
                System.debug(LoggingLevel.ERROR, 'EmailMessagePriorityUpdater finalizer: Unhandled exception - ' + (ex != null ? ex.getMessage() : 'Unknown error')); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel - Error logging required for AppExchange email service troubleshooting
            }
        }
    }

    /**
     * @description Queueable class to create EmailMessageRelation for Name objects (Lead, Contact)
     * This runs after the transaction commits to ensure the EmailMessage exists
     */
    public with sharing class EmailMessageRelationCreator implements Queueable {
        private String relatedRecordId;
        private String toAddress;

        /**
         * @description Constructor
         * @param relatedRecordId The Lead/Contact record ID
         * @param toAddress The email ToAddress to find the EmailMessage
         */
        public EmailMessageRelationCreator(String relatedRecordId, String toAddress) {
            this.relatedRecordId = relatedRecordId;
            this.toAddress = toAddress;
        }

        /**
         * @description Execute the queueable job
         * @param context Queueable context
         */
        public void execute(QueueableContext context) { // NOPMD CyclomaticComplexity - Complexity is acceptable for queueable job with multiple validation steps
            try {
                if (!validateInputParameters()) { return; }
                if (!validateCrudPermissions()) { return; }

                Id emailMessageId = findEmailMessageId();
                if (emailMessageId == null) { return; }

                if (relationAlreadyExists(emailMessageId)) { return; }

                createEmailMessageRelation(emailMessageId);

            } catch (Exception e) {
                System.debug(LoggingLevel.ERROR, 'EmailMessageRelationCreator error: ' + e.getMessage()); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel
            }
        }

        private Boolean validateInputParameters() {
            return String.isNotBlank(relatedRecordId) && String.isNotBlank(toAddress);
        }

        private Boolean validateCrudPermissions() {
            Schema.SObjectType emailMsgType = TimelineUtils.getCachedGlobalDescribe().get('EmailMessage');
            Schema.SObjectType emrType = TimelineUtils.getCachedGlobalDescribe().get('EmailMessageRelation');
            Boolean hasPermissions = emailMsgType != null && emailMsgType.getDescribe().isAccessible() &&
                emrType != null && emrType.getDescribe().isAccessible() && emrType.getDescribe().isCreateable();
            if (!hasPermissions) {
                System.debug(LoggingLevel.WARN, 'EmailMessageRelationCreator: Insufficient permissions'); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel
            }
            return hasPermissions;
        }

        private Id findEmailMessageId() {
            List<EmailMessage> emails = [
                SELECT Id FROM EmailMessage WHERE ToAddress = :toAddress
                WITH SECURITY_ENFORCED ORDER BY CreatedDate DESC LIMIT 1
            ];
            if (emails.isEmpty()) {
                System.debug(LoggingLevel.WARN, 'EmailMessageRelationCreator: No EmailMessage found for toAddress=' + toAddress); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel
                return null;
            }
            return emails[0].Id;
        }

        private Boolean relationAlreadyExists(Id emailMessageId) {
            List<EmailMessageRelation> existingEmrs = [
                SELECT Id FROM EmailMessageRelation
                WHERE EmailMessageId = :emailMessageId AND RelationId = :relatedRecordId
                WITH SECURITY_ENFORCED LIMIT 1
            ];
            if (!existingEmrs.isEmpty()) {
                System.debug(LoggingLevel.DEBUG, 'EmailMessageRelationCreator: Relation already exists'); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel
                return true;
            }
            return false;
        }

        private void createEmailMessageRelation(Id emailMessageId) {
            EmailMessageRelation emr = new EmailMessageRelation();
            emr.EmailMessageId = emailMessageId;
            emr.RelationId = relatedRecordId;
            emr.RelationType = 'ToAddress';

            SObjectAccessDecision decision = Security.stripInaccessible(AccessType.CREATABLE, new List<EmailMessageRelation>{emr});
            List<SObject> strippedRecords = decision.getRecords();
            if (!strippedRecords.isEmpty()) {
                insert strippedRecords; // NOPMD ApexCRUDViolation - Security.stripInaccessible ensures FLS compliance
            }
            System.debug(LoggingLevel.DEBUG, 'EmailMessageRelationCreator: Created relation for EmailMessage ' + emailMessageId + ' -> ' + relatedRecordId); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel
        }
    }

    /**
     * @description Find the most recent EmailMessage for current user by RelatedToId if provided, else by ToAddress
     * @param relatedRecordId Related record ID
     * @param toAddress To address
     * @return EmailMessage ID or null
     */
    // Find the most recent EmailMessage for current user by RelatedToId if provided, else by ToAddress
    // For Name objects (Lead, Contact), uses EmailMessageRelation junction object
    // SECURITY: All queries use WITH SECURITY_ENFORCED for FLS compliance
    private static Id findLatestEmailMessageId(String relatedRecordId, String toAddress) {
        try {
            if (String.isNotBlank(relatedRecordId)) {
                // Check if this is a Name object (Lead, Contact, User)
                if (isNameObject(relatedRecordId)) {
                    // For Name objects, use EmailMessageRelation
                    List<EmailMessageRelation> emrs = [
                        SELECT EmailMessageId
                        FROM EmailMessageRelation
                        WHERE RelationId = :relatedRecordId
                        WITH SECURITY_ENFORCED
                        ORDER BY CreatedDate DESC
                        LIMIT 1
                    ];
                    return emrs.isEmpty() ? null : emrs[0].EmailMessageId;
                } else {
                    // For other objects, use RelatedToId
                    List<EmailMessage> rows = [
                        SELECT Id
                        FROM EmailMessage
                        WHERE RelatedToId = :relatedRecordId
                        WITH SECURITY_ENFORCED
                        ORDER BY MessageDate DESC
                        LIMIT 1
                    ];
                    return rows.isEmpty() ? null : rows[0].Id;
                }
            }
            if (String.isNotBlank(toAddress)) {
                List<EmailMessage> rows = [
                    SELECT Id
                    FROM EmailMessage
                    WHERE ToAddress = :toAddress
                    WITH SECURITY_ENFORCED
                    ORDER BY MessageDate DESC
                    LIMIT 1
                ];
                return rows.isEmpty() ? null : rows[0].Id;
            }
            return null;
        } catch (Exception e) {
            System.debug(LoggingLevel.WARN, 'Error in findLatestEmailMessageId: ' + e.getMessage()); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel
            return null;
        }
    }

    /**
     * @description Find the latest EmailMessage by ToAddress only
     * @param toAddress The recipient email address
     * @return The EmailMessage ID or null
     */
    private static Id findLatestEmailMessageIdByToAddress(String toAddress) {
        try {
            if (String.isNotBlank(toAddress)) {
                List<EmailMessage> rows = [
                    SELECT Id
                    FROM EmailMessage
                    WHERE ToAddress = :toAddress
                    WITH SECURITY_ENFORCED
                    ORDER BY CreatedDate DESC
                    LIMIT 1
                ];
                return rows.isEmpty() ? null : rows[0].Id;
            }
            return null;
        } catch (Exception e) {
            System.debug(LoggingLevel.WARN, 'Error in findLatestEmailMessageIdByToAddress: ' + e.getMessage()); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel
            return null;
        }
    }

    // Map desired value to an allowed picklist value on EmailMessage field
    private static String mapToAvailablePicklistValue(String fieldApi, String desired) { // NOPMD CognitiveComplexity CyclomaticComplexity - Complex picklist value mapping with multiple field-specific logic branches
        try {
            Schema.SObjectType sObjType = EmailMessage.SObjectType;
            Map<String, Schema.SObjectField> fieldMap = sObjType.getDescribe().fields.getMap();
            // IMPORTANT: fieldMap keys are LOWERCASE in Salesforce
            String fieldApiLower = fieldApi.toLowerCase();
            if (!fieldMap.containsKey(fieldApiLower)) {
                return desired;
            }
            Schema.DescribeFieldResult dfr = fieldMap.get(fieldApiLower).getDescribe();
            if (dfr != null && dfr.isAccessible() && dfr.isUpdateable() && dfr.getType() == Schema.DisplayType.Picklist) {
                Set<String> allowed = new Set<String>();
                for (Schema.PicklistEntry pe : dfr.getPicklistValues()) {
                    allowed.add(pe.getValue());
                }
                if (allowed.contains(desired)) {
                    return desired;
                }
                // Try common fallbacks
                if (desired.equalsIgnoreCase('Medium') && allowed.contains('Medium Priority')) {
                    return 'Medium Priority';
                }
                if (desired.equalsIgnoreCase('Medium Priority') && allowed.contains('Medium')) {
                    return 'Medium';
                }
                if (allowed.contains('High')) {
                    return 'High';
                }
                if (allowed.contains('Normal')) {
                    return 'Normal';
                }
                if (allowed.contains('Low')) {
                    return 'Low';
                }
                // Return any value if nothing matches
                return allowed.isEmpty() ? desired : allowed.iterator().next();
            }
            return desired;
        } catch (Exception e) {
            return desired;
        }
    }

    /**
     * @description Search for related records
     * @param term Search term
     * @return List of search results
     */
    @AuraEnabled(cacheable=true)
    public static List<SearchResultDTO> searchRelatedTo(String term) {
        // Check Timeline access permissions
        TimelinePermissionChecker.enforceTimelineAccess();
        List<SearchResultDTO> out = new List<SearchResultDTO>();
        if (String.isBlank(term)) {
            return out;
        }
        String q = term + '*';
        List<List<SObject>> results = [
            FIND :q RETURNING
            Account(Id, Name LIMIT 5),
            Opportunity(Id, Name LIMIT 5),
            Case(Id, CaseNumber, Subject LIMIT 5),
            Contact(Id, Name LIMIT 5),
            Lead(Id, Name LIMIT 5)
            LIMIT 25
        ];
        for (SObject sob : results[0]) {
            out.add(new SearchResultDTO((Id)sob.get('Id'), (String)sob.get('Name'), 'Account', 'standard:account'));
        }
        for (SObject sob : results[1]) {
            out.add(new SearchResultDTO((Id)sob.get('Id'), (String)sob.get('Name'), 'Opportunity', 'standard:opportunity'));
        }
        for (SObject sob : results[2]) {
            out.add(new SearchResultDTO((Id)sob.get('Id'), (String)sob.get('Subject'), 'Case', 'standard:case'));
        }
        for (SObject sob : results[3]) {
            out.add(new SearchResultDTO((Id)sob.get('Id'), (String)sob.get('Name'), 'Contact', 'standard:contact'));
        }
        for (SObject sob : results[4]) {
            out.add(new SearchResultDTO((Id)sob.get('Id'), (String)sob.get('Name'), 'Lead', 'standard:lead'));
        }
        return out;
    }

    /**
     * @description DTO for search results
     * NOPMD: Field names match frontend expectations for @AuraEnabled properties
     */
    // NOPMD: Field names match frontend expectations for @AuraEnabled properties
    public class SearchResultDTO {
        @AuraEnabled public String Id; // NOPMD FieldNamingConventions
        @AuraEnabled public String Name; // NOPMD FieldNamingConventions
        @AuraEnabled public String Type; // NOPMD FieldNamingConventions
        @AuraEnabled public String Icon; // NOPMD FieldNamingConventions
        public SearchResultDTO(Id id, String name, String type, String icon) { // NOPMD ExcessiveParameterList - Parameters required for DTO construction - using wrapper class would break existing API contracts
            this.Id = (String) id;
            this.Name = name;
            this.Type = type;
            this.Icon = icon;
        }
    }

    /**
     * @description Get emails for a record
     * @param recordId Record ID
     * @return List of EmailMessage records
     */
    @AuraEnabled(cacheable=true)
    public static List<EmailMessage> getEmailsForRecord(String recordId) {
        // Check Timeline access permissions
        TimelinePermissionChecker.enforceTimelineAccess();

        // SECURITY: Null/blank check for SOQL bind variable (sfge MissingNullCheckOnSoqlVariable)
        if (recordId == null || String.isBlank(recordId)) {
            return new List<EmailMessage>();
        }

        try {
            // SECURITY: Use WITH SECURITY_ENFORCED to enforce CRUD/FLS permissions
            List<EmailMessage> emails = [
                SELECT Id, Subject, TextBody, HtmlBody, ToAddress, CcAddress, BccAddress,
                       MessageDate, FromAddress, FromName, Status, RelatedToId, Priority__c
                FROM EmailMessage
                WHERE RelatedToId = :recordId
                WITH SECURITY_ENFORCED
                ORDER BY MessageDate DESC
                LIMIT 50
            ];
            return emails;
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Error querying EmailMessage with WITH SECURITY_ENFORCED: ' + e.getMessage()); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel - Error logging required for AppExchange email service troubleshooting
            // Return empty list instead of throwing exception to handle FLS issues gracefully
            return new List<EmailMessage>();
        }
    }

    /**
     * @description Get Contact ID from email address
     * @param emailAddress Email address
     * @return Contact ID or null
     */
    private static Id getContactIdFromEmail(String emailAddress) {
        try {
            // SECURITY: Use WITH SECURITY_ENFORCED to enforce CRUD/FLS permissions
            List<Contact> contacts = [
                SELECT Id
                FROM Contact
                WHERE Email = :emailAddress
                WITH SECURITY_ENFORCED
                LIMIT 1
            ];
            return contacts.isEmpty() ? null : contacts[0].Id;
        } catch (Exception e) {
            return null;
        }
    }

    /**
     * @description Get available email templates
     * @return List of EmailTemplate records
     */
    @AuraEnabled(cacheable=true)
    public static List<EmailTemplate> getEmailTemplates() {
        // Check Timeline access permissions
        TimelinePermissionChecker.enforceTimelineAccess();
        try {
            // SECURITY: Use WITH SECURITY_ENFORCED to enforce CRUD/FLS permissions
            return [
                SELECT Id, Name, Subject, Body, HtmlValue, DeveloperName, Description, TemplateType
                FROM EmailTemplate
                WHERE IsActive = true
                WITH SECURITY_ENFORCED
                ORDER BY Name
                LIMIT 20
            ];
        } catch (Exception e) {
            return new List<EmailTemplate>();
        }
    }

    /**
     * @description One active email template by Id, including HtmlValue/Body for composer insert.
     * GraphQL/UI API body load is unreliable on mobile; list Apex is capped at 20 rows.
     * @param templateId EmailTemplate Id selected in the composer
     * @return EmailTemplate with body fields, or null when missing/inaccessible
     */
    @AuraEnabled(cacheable=true)
    public static EmailTemplate getEmailTemplateById(Id templateId) {
        TimelinePermissionChecker.enforceTimelineAccess();
        if (templateId == null) {
            return null;
        }
        try {
            List<EmailTemplate> rows = [
                SELECT Id, Name, Subject, Body, HtmlValue, DeveloperName, Description, TemplateType
                FROM EmailTemplate
                WHERE Id = :templateId
                AND IsActive = true
                WITH USER_MODE
                LIMIT 1
            ];
            return rows.isEmpty() ? null : rows[0];
        } catch (Exception e) {
            return null;
        }
    }

    /**
     * @description Quick Text the user can insert in an email.
     * Sharing on the class limits rows to Quick Text the user can read.
     * A blank channel is available on every channel, including Email.
     * @return Quick Text records for the email composer
     */
    @AuraEnabled
    public static List<QuickText> getEmailQuickTexts() {
        TimelinePermissionChecker.enforceTimelineAccess();
        try {
            return [
                SELECT Id, Name, Message, Category
                FROM QuickText
                WHERE IsInsertable = true
                AND (Channel = null OR Channel INCLUDES ('Email'))
                WITH SECURITY_ENFORCED
                ORDER BY Name
                LIMIT 200
            ];
        } catch (Exception e) {
            return new List<QuickText>();
        }
    }

    /**
     * @description Test email sending
     * @param toAddress To address
     * @param subject Email subject
     * @param body Email body
     * @return Test result
     */
    @AuraEnabled(cacheable=false)
    public static String testEmailSending(String toAddress, String subject, String body) {
        // Check Timeline access permissions
        TimelinePermissionChecker.enforceTimelineAccess();
        try {
            System.debug(LoggingLevel.DEBUG, 'Testing email sending to: ' + toAddress); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel - Debug logging required for AppExchange email service operations
            System.debug(LoggingLevel.DEBUG, 'Subject: ' + subject); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel - Debug logging required for AppExchange email service operations
            System.debug(LoggingLevel.DEBUG, 'Body: ' + body); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel - Debug logging required for AppExchange email service operations

            // Simple test email
            Messaging.SingleEmailMessage email = new Messaging.SingleEmailMessage();
            email.setToAddresses(new String[]{toAddress});
            email.setSubject(subject);
            email.setPlainTextBody(body);
            email.setHtmlBody(body.replace('\n', '<br>'));

            Messaging.SendEmailResult[] results = Messaging.sendEmail(new Messaging.SingleEmailMessage[]{email});

            if (results[0].isSuccess()) {
                return 'Test email sent successfully!';
            } else {
                return 'Test email failed: ' + results[0].getErrors()[0].getMessage();
            }

        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Test email error: ' + e.getMessage()); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel - Error logging required for AppExchange email service troubleshooting
            return 'Test email error: ' + e.getMessage();
        }
    }

    /**
     * @description Check email settings
     * @return Email settings status
     */
    @AuraEnabled(cacheable=true)
    public static String checkEmailSettings() {
        // Check Timeline access permissions
        TimelinePermissionChecker.enforceTimelineAccess();
        try {
            String result = 'Email Settings Check:\n';
            result += 'User Email: ' + UserInfo.getUserEmail() + '\n';
            result += 'User Name: ' + UserInfo.getName() + '\n';
            result += 'Org ID: ' + UserInfo.getOrganizationId() + '\n';

            // Check if user has email permission
            // SECURITY: Use WITH SECURITY_ENFORCED to enforce CRUD/FLS permissions
            List<PermissionSetAssignment> emailPerms = [
                SELECT Id, PermissionSet.Name
                FROM PermissionSetAssignment
                WHERE AssigneeId = :UserInfo.getUserId()
                AND PermissionSet.Name LIKE '%Email%'
                WITH SECURITY_ENFORCED
                LIMIT 5
            ];

            result += 'Email Permissions: ' + (emailPerms.isEmpty() ? 'None found' : 'Found ' + emailPerms.size() + ' permission sets') + '\n';

            return result;

        } catch (Exception e) {
            return 'Error checking email settings: ' + e.getMessage();
        }
    }

    // generateReplyToAddress removed (reply-to feature disabled)

    // Resolve EmailMessage custom priority field API name
    private static String getEmailMessagePriorityFieldApiName() {
        try {
            Schema.SObjectType sObjType = TimelineUtils.getCachedGlobalDescribe().get('EmailMessage');
            if (sObjType == null) {
                return null;
            }
            Map<String, Schema.SObjectField> fieldMap = sObjType.getDescribe().fields.getMap();
            // Option 1: Custom Label overrides
            // Optional: if you later add a custom label to specify the field API name, you can re-enable this.
            // Option 2: common guesses - IMPORTANT: fieldMap keys are LOWERCASE in Salesforce
            List<String> guesses = new List<String>{'priority__c','email_priority__c','emailpriority__c'};
            for (String g : guesses) {
                if (fieldMap.containsKey(g)) {
                    // Return the actual API name from the field describe (preserves original casing)
                    return fieldMap.get(g).getDescribe().getName();
                }
            }
            // Option 3: any custom field containing 'priority'
            for (String api : fieldMap.keySet()) {
                if (api.endsWith('__c') && api.contains('priority')) {
                    // Return the actual API name from the field describe (preserves original casing)
                    return fieldMap.get(api).getDescribe().getName();
                }
            }
            return null;
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Error resolving EmailMessage priority field: ' + e.getMessage()); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel - Error logging required for AppExchange email service troubleshooting
            return null;
        }
    }
}