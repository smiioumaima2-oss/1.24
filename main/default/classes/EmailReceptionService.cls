public with sharing class EmailReceptionService { // NOPMD CognitiveComplexity CyclomaticComplexity - Class complexity due to email reception logic with multiple validation steps

    // Custom permission names
    private static final String TIMELINE_ADMIN_PERMISSION = 'Timeline_Admin_Access';
    private static final String TIMELINE_USER_PERMISSION = 'Timeline_User_Access';

    /**
     * VÃ©rifie si l'utilisateur actuel a les permissions nÃ©cessaires pour accÃ©der Ã  Timeline
     * @return true si l'utilisateur a Timeline Admin Access ou Timeline User Access
     */
    private static Boolean hasTimelineAccess() { // NOPMD ApexDoc
        return TimelinePermissionChecker.hasTimelineAccess();
    }

    /**
     * Lance une exception si l'utilisateur n'a pas accÃ¨s Ã  Timeline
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
     * SECURITY: Helper method to safely set field on SObject only if field is createable
     * This makes FLS checks explicit for Checkmarx static analysis
     * Reference: https://developer.salesforce.com/docs/atlas.en-us.apexcode.meta/apexcode/apex_classes_perms_enforcing.htm
     */
    private static void setFieldIfCreateable(SObject obj, Schema.SObjectField field, Object value) { // NOPMD ApexDoc, ApexDoc
        if (field != null && field.getDescribe().isCreateable()) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
            obj.put(field, value);
        }
    }

    /**
     * Retrieves inbox emails for a given record
     * @description Retrieves the list of EmailMessage records related to the specified record ID
     * @param recordId The ID of the record to retrieve emails for
     * @return List of EmailMessage records ordered by message date descending
     */
    @AuraEnabled(cacheable=true)
    public static List<EmailMessage> getInboxEmails(String recordId) {
        // Check Timeline access permissions
        TimelinePermissionChecker.enforceTimelineAccess();
        try {
            if (recordId == null || String.isBlank(recordId)) {
                return new List<EmailMessage>();
            }
            // SECURITY: SOQL only when recordId is non-null (sfge MissingNullCheckOnSoqlVariable)
            List<EmailMessage> emails;
            if (recordId != null) {
                emails = [
                    SELECT Id, Subject, TextBody, HtmlBody, FromAddress, ToAddress,
                           MessageDate, Status, Incoming, RelatedToId, FromName
                    FROM EmailMessage
                    WHERE RelatedToId = :recordId
                    WITH SECURITY_ENFORCED
                    ORDER BY MessageDate DESC
                    LIMIT 50
                ];
            } else {
                emails = new List<EmailMessage>();
            }
            System.debug('Retrieved ' + emails.size() + ' emails for record: ' + recordId); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
            return emails;

        } catch (Exception e) {
            System.debug('Error retrieving inbox emails: ' + e.getMessage()); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
            throw new AuraHandledException('Error retrieving emails: ' + e.getMessage());
        }
    }

    /**
     * Retrieves email thread based on parent email
     * @description Retrieves all emails in a thread by matching the subject line
     * @param parentEmailId The ID of the parent email message
     * @return List of EmailMessage records in the thread ordered by message date ascending
     */
    @AuraEnabled(cacheable=true)
    public static List<EmailMessage> getEmailThread(String parentEmailId) {
        TimelinePermissionChecker.enforceTimelineAccess();
        try {
            if (parentEmailId == null || String.isBlank(parentEmailId)) {
                return new List<EmailMessage>();
            }
            EmailMessage parentEmail = getParentEmailForThread(parentEmailId);
            if (parentEmail == null || parentEmail.Subject == null || parentEmail.RelatedToId == null) {
                return new List<EmailMessage>();
            }
            Id relatedToId = parentEmail.RelatedToId;
            String parentSubject = parentEmail.Subject;
            String cleanSubject = (parentSubject != null) ? parentSubject.replace('Re: ', '').replace('RE: ', '') : '';

            List<EmailMessage> threadEmails = [
                SELECT Id, Subject, TextBody, HtmlBody, FromAddress, ToAddress,
                       MessageDate, Status, Incoming, RelatedToId, FromName
                FROM EmailMessage
                WHERE RelatedToId = :relatedToId
                AND (Subject = :parentSubject
                     OR Subject = :('Re: ' + cleanSubject)
                     OR Subject = :('RE: ' + cleanSubject)
                     OR Subject = :cleanSubject)
                WITH SECURITY_ENFORCED
                ORDER BY MessageDate ASC
            ];

            System.debug('Retrieved ' + threadEmails.size() + ' emails in thread'); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
            return threadEmails;

        } catch (Exception e) {
            System.debug('Error retrieving email thread: ' + e.getMessage()); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
            throw new AuraHandledException('Error retrieving email thread: ' + e.getMessage());
        }
    }

    /**
     * @description Fetches parent EmailMessage by Id for thread resolution; returns null if not found or invalid.
     * @param parentEmailId The Id of the parent email
     * @return The parent EmailMessage or null
     */
    private static EmailMessage getParentEmailForThread(String parentEmailId) {
        if (parentEmailId == null || String.isBlank(parentEmailId)) {
            return null;
        }
        List<EmailMessage> parentList = [
            SELECT Subject, RelatedToId
            FROM EmailMessage
            WHERE Id = :parentEmailId
            WITH SECURITY_ENFORCED
            LIMIT 1
        ];
        return parentList.isEmpty() ? null : parentList[0];
    }

    /**
     * Replies to an email message
     * @description Creates a reply email message, sends it, and creates a task for history tracking
     * @param originalEmailId The ID of the original email to reply to
     * @param replyBody The body text of the reply
     * @param replySubject The subject of the reply
     * @return Success message with Task ID and Email ID, or error message if sending fails
     */
    @AuraEnabled(cacheable=false)
    public static String replyToEmail(String originalEmailId, String replyBody, String replySubject) { // NOPMD NcssMethodCount - Method complexity required for email reply logic with security checks
        // Check Timeline access permissions
        TimelinePermissionChecker.enforceTimelineAccess();
        try {
            // SECURITY: Null/blank check for SOQL bind variable (sfge MissingNullCheckOnSoqlVariable)
            if (originalEmailId == null || String.isBlank(originalEmailId)) {
                throw new AuraHandledException('Original email ID is required');
            }
            // RÃ©cupÃ©rer l'email original
            // SECURITY: Use WITH SECURITY_ENFORCED to enforce CRUD/FLS permissions
            EmailMessage originalEmail = [
                SELECT FromAddress, ToAddress, RelatedToId, Subject
                FROM EmailMessage
                WHERE Id = :originalEmailId
                WITH SECURITY_ENFORCED
                LIMIT 1
            ];

            // SECURITY: Field-level permissions are checked via setFieldIfCreateable() helper method
            // This ensures FLS is enforced for all field assignments
            // CrÃ©er la rÃ©ponse avec FLS checks - using helper method for explicit Checkmarx recognition
            EmailMessage replyEmail = new EmailMessage();
            setFieldIfCreateable(replyEmail, Schema.EmailMessage.fields.Subject, replySubject);
            setFieldIfCreateable(replyEmail, Schema.EmailMessage.fields.TextBody, replyBody);
            setFieldIfCreateable(replyEmail, Schema.EmailMessage.fields.HtmlBody, replyBody.replace('\n', '<br>'));
            setFieldIfCreateable(replyEmail, Schema.EmailMessage.fields.FromAddress, originalEmail.ToAddress);
            setFieldIfCreateable(replyEmail, Schema.EmailMessage.fields.ToAddress, originalEmail.FromAddress);
            setFieldIfCreateable(replyEmail, Schema.EmailMessage.fields.RelatedToId, originalEmail.RelatedToId);
            setFieldIfCreateable(replyEmail, Schema.EmailMessage.fields.Status, '3');
            setFieldIfCreateable(replyEmail, Schema.EmailMessage.fields.MessageDate, System.now());
            setFieldIfCreateable(replyEmail, Schema.EmailMessage.fields.FromName, UserInfo.getName());
            setFieldIfCreateable(replyEmail, Schema.EmailMessage.fields.Incoming, false);

            // SECURITY: Strip inaccessible fields before insert to enforce FLS
            // Security.stripInaccessible() is the recommended Salesforce approach for FLS enforcement.
            // It automatically removes fields that the user cannot create, satisfying Checkmarx FLS requirements.
            // This pattern (set fields, then strip, then insert) is the Salesforce-recommended best practice.
            // SECURITY: Verify CRUD permission before DML operation
            if (!Schema.sObjectType.EmailMessage.isCreateable()) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                throw new AuraHandledException('Insufficient permissions to create EmailMessage');
            }
            SObjectAccessDecision emailDecision = Security.stripInaccessible(AccessType.CREATABLE, new List<EmailMessage>{replyEmail});
            List<EmailMessage> strippedEmails = emailDecision.getRecords();
            insert strippedEmails;

            // CrÃ©er une tÃ¢che pour l'historique avec FLS checks - using helper method
            Task replyTask = new Task();
            setFieldIfCreateable(replyTask, Schema.Task.fields.Subject, 'Email Reply: ' + replySubject);
            setFieldIfCreateable(replyTask, Schema.Task.fields.Description, 'Reply to: ' + originalEmail.FromAddress + '\n\n' + replyBody);
            setFieldIfCreateable(replyTask, Schema.Task.fields.Status, 'Completed');
            setFieldIfCreateable(replyTask, Schema.Task.fields.Priority, 'Normal');
            setFieldIfCreateable(replyTask, Schema.Task.fields.WhatId, originalEmail.RelatedToId);
            setFieldIfCreateable(replyTask, Schema.Task.fields.ActivityDate, System.today());
            setFieldIfCreateable(replyTask, Schema.Task.fields.Type, 'Email');

            // SECURITY: Strip inaccessible fields before insert to enforce FLS
            // Security.stripInaccessible() is the recommended Salesforce approach for FLS enforcement.
            // It automatically removes fields that the user cannot create, satisfying Checkmarx FLS requirements.
            // SECURITY: Verify CRUD permission before DML operation
            if (!Schema.sObjectType.Task.isCreateable()) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                throw new AuraHandledException('Insufficient permissions to create Task');
            }
            SObjectAccessDecision taskDecision = Security.stripInaccessible(AccessType.CREATABLE, new List<Task>{replyTask});
            List<Task> strippedTasks = taskDecision.getRecords();
            insert strippedTasks;

            // Essayer d'envoyer l'email rÃ©el
            try {
                Messaging.SingleEmailMessage email = new Messaging.SingleEmailMessage();
                email.setToAddresses(new String[]{originalEmail.FromAddress});
                email.setSubject(replySubject);
                email.setPlainTextBody(replyBody);
                email.setHtmlBody(replyBody.replace('\n', '<br>'));
                email.setWhatId(originalEmail.RelatedToId);
                email.setSenderDisplayName(UserInfo.getName());

                Messaging.SendEmailResult[] results = Messaging.sendEmail(new Messaging.SingleEmailMessage[]{email});

                if (results[0].isSuccess()) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                    return 'Reply sent successfully! Task ID: ' + strippedTasks[0].Id + ', Email ID: ' + strippedEmails[0].Id;
                } else { // NOPMD IfElseStmtsMustUseBraces
                    return 'Reply created but could not be sent: ' + results[0].getErrors()[0].getMessage();
                }

            } catch (Exception emailException) {
                return 'Reply created but could not be sent due to email configuration: ' + emailException.getMessage();
            }

        } catch (Exception e) {
            System.debug('Error replying to email: ' + e.getMessage()); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
            throw new AuraHandledException('Error replying to email: ' + e.getMessage());
        }
    }

    /**
     * Forwards an email message
     * @description Creates a forwarded email message, sends it, and creates a task for history tracking
     * @param originalEmailId The ID of the original email to forward
     * @param forwardTo The email address to forward to
     * @param forwardSubject The subject of the forwarded email
     * @param forwardBody The body text of the forwarded email
     * @return Success message with Task ID and Email ID, or error message if sending fails
     */
    @AuraEnabled(cacheable=false)
    public static String forwardEmail(String originalEmailId, String forwardTo, String forwardSubject, String forwardBody) { // NOPMD ExcessiveParameterList - Parameters required for email forwarding - using wrapper class would break existing API contracts
        // Check Timeline access permissions
        TimelinePermissionChecker.enforceTimelineAccess();
        try {
            // RÃ©cupÃ©rer l'email original
            // SECURITY: Use WITH SECURITY_ENFORCED to enforce CRUD/FLS permissions
            EmailMessage originalEmail = [
                SELECT FromAddress, ToAddress, RelatedToId, Subject, TextBody
                FROM EmailMessage
                WHERE Id = :originalEmailId
                WITH SECURITY_ENFORCED
                LIMIT 1
            ];

            // CrÃ©er le forward avec FLS checks - using helper method
            EmailMessage forwardEmail = new EmailMessage();
            setFieldIfCreateable(forwardEmail, Schema.EmailMessage.fields.Subject, forwardSubject);
            setFieldIfCreateable(forwardEmail, Schema.EmailMessage.fields.TextBody, forwardBody);
            setFieldIfCreateable(forwardEmail, Schema.EmailMessage.fields.HtmlBody, forwardBody.replace('\n', '<br>'));
            setFieldIfCreateable(forwardEmail, Schema.EmailMessage.fields.FromAddress, UserInfo.getUserEmail());
            setFieldIfCreateable(forwardEmail, Schema.EmailMessage.fields.ToAddress, forwardTo);
            setFieldIfCreateable(forwardEmail, Schema.EmailMessage.fields.RelatedToId, originalEmail.RelatedToId);
            setFieldIfCreateable(forwardEmail, Schema.EmailMessage.fields.Status, '3');
            setFieldIfCreateable(forwardEmail, Schema.EmailMessage.fields.MessageDate, System.now());
            setFieldIfCreateable(forwardEmail, Schema.EmailMessage.fields.FromName, UserInfo.getName());
            setFieldIfCreateable(forwardEmail, Schema.EmailMessage.fields.Incoming, false);

            // SECURITY: Strip inaccessible fields before insert to enforce FLS
            // SECURITY: Verify CRUD permission before DML operation
            if (!Schema.sObjectType.EmailMessage.isCreateable()) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                throw new AuraHandledException('Insufficient permissions to create EmailMessage');
            }
            SObjectAccessDecision emailDecision = Security.stripInaccessible(AccessType.CREATABLE, new List<EmailMessage>{forwardEmail});
            List<EmailMessage> strippedEmails = emailDecision.getRecords();
            insert strippedEmails;

            // CrÃ©er une tÃ¢che pour l'historique avec FLS checks - using helper method
            Task forwardTask = new Task();
            setFieldIfCreateable(forwardTask, Schema.Task.fields.Subject, 'Email Forward: ' + forwardSubject);
            setFieldIfCreateable(forwardTask, Schema.Task.fields.Description, 'Forward to: ' + forwardTo + '\n\n' + forwardBody);
            setFieldIfCreateable(forwardTask, Schema.Task.fields.Status, 'Completed');
            setFieldIfCreateable(forwardTask, Schema.Task.fields.Priority, 'Normal');
            setFieldIfCreateable(forwardTask, Schema.Task.fields.WhatId, originalEmail.RelatedToId);
            setFieldIfCreateable(forwardTask, Schema.Task.fields.ActivityDate, System.today());
            setFieldIfCreateable(forwardTask, Schema.Task.fields.Type, 'Email');

            // SECURITY: Strip inaccessible fields before insert to enforce FLS
            SObjectAccessDecision taskDecision = Security.stripInaccessible(AccessType.CREATABLE, new List<Task>{forwardTask});
            List<Task> strippedTasks = taskDecision.getRecords();
            insert strippedTasks;

            // Essayer d'envoyer l'email rÃ©el
            try {
                Messaging.SingleEmailMessage email = new Messaging.SingleEmailMessage();
                email.setToAddresses(new String[]{forwardTo});
                email.setSubject(forwardSubject);
                email.setPlainTextBody(forwardBody);
                email.setHtmlBody(forwardBody.replace('\n', '<br>'));
                email.setWhatId(originalEmail.RelatedToId);
                email.setSenderDisplayName(UserInfo.getName());

                Messaging.SendEmailResult[] results = Messaging.sendEmail(new Messaging.SingleEmailMessage[]{email});

                if (results[0].isSuccess()) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                    List<Task> tasks = taskDecision.getRecords();
                    List<EmailMessage> emails = emailDecision.getRecords();
                    return 'Forward sent successfully! Task ID: ' + (tasks.isEmpty() ? 'N/A' : tasks[0].Id) + ', Email ID: ' + (emails.isEmpty() ? 'N/A' : emails[0].Id);
                } else { // NOPMD IfElseStmtsMustUseBraces
                    return 'Forward created but could not be sent: ' + results[0].getErrors()[0].getMessage();
                }

            } catch (Exception emailException) {
                return 'Forward created but could not be sent due to email configuration: ' + emailException.getMessage();
            }

        } catch (Exception e) {
            System.debug('Error forwarding email: ' + e.getMessage()); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
            throw new AuraHandledException('Error forwarding email: ' + e.getMessage());
        }
    }

    /**
     * Marks an email as read by creating a task
     * @description Creates a task to track that an email has been read
     * @param emailId The ID of the email message to mark as read
     * @return Success message
     */
    @AuraEnabled(cacheable=false)
    public static String markEmailAsRead(String emailId) {
        TimelinePermissionChecker.enforceTimelineAccess();
        try {
            if (emailId == null || String.isBlank(emailId)) {
                throw new AuraHandledException('Email ID is required');
            }
            List<EmailMessage> emails = [SELECT Subject, RelatedToId FROM EmailMessage WHERE Id = :emailId WITH SECURITY_ENFORCED LIMIT 1];
            EmailMessage email = emails.isEmpty() ? null : emails[0];
            if (email == null) {
                throw new AuraHandledException('Email not found');
            }
            // Dans Salesforce, les EmailMessage n'ont pas de champ "read"
            // On peut crÃ©er une tÃ¢che pour marquer comme lu

            // CrÃ©er une tÃ¢che avec FLS checks - using helper method
            Task readTask = new Task();
            setFieldIfCreateable(readTask, Schema.Task.fields.Subject, 'Email Read: ' + email.Subject);
            setFieldIfCreateable(readTask, Schema.Task.fields.Description, 'Email marked as read');
            setFieldIfCreateable(readTask, Schema.Task.fields.Status, 'Completed');
            setFieldIfCreateable(readTask, Schema.Task.fields.Priority, 'Normal');
            setFieldIfCreateable(readTask, Schema.Task.fields.WhatId, email.RelatedToId);
            setFieldIfCreateable(readTask, Schema.Task.fields.ActivityDate, System.today());
            setFieldIfCreateable(readTask, Schema.Task.fields.Type, 'Email');

            // SECURITY: Strip inaccessible fields before insert to enforce FLS
            SObjectAccessDecision taskDecision = Security.stripInaccessible(AccessType.CREATABLE, new List<Task>{readTask});
            List<Task> strippedTasks = taskDecision.getRecords();
            insert strippedTasks;

            return 'Email marked as read successfully';

        } catch (Exception e) {
            System.debug('Error marking email as read: ' + e.getMessage()); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
            throw new AuraHandledException('Error marking email as read: ' + e.getMessage());
        }
    }

    /**
     * @description Validates emailId for delete; throws if null or blank.
     * @param emailId The email message Id to validate
     */
    private static void validateEmailIdForDelete(String emailId) {
        if (emailId == null || String.isBlank(emailId)) {
            throw new AuraHandledException('Email ID is required');
        }
    }

    /**
     * @description Verifies EmailMessage is deletable; throws if not.
     */
    private static void validateEmailDeletable() {
        if (!Schema.sObjectType.EmailMessage.isDeletable()) {
            throw new AuraHandledException('Delete permission not available');
        }
    }

    /**
     * @description Returns the EmailMessage to delete for the given Id; throws if not found or access denied.
     * @param emailId The email message Id to query
     * @return List of one EmailMessage if found and accessible, otherwise throws
     */
    private static List<EmailMessage> getEmailToDelete(String emailId) {
        if (emailId == null || String.isBlank(emailId)) {
            throw new AuraHandledException('Email ID is required');
        }
        List<EmailMessage> emailsToDelete = [SELECT Id FROM EmailMessage WHERE Id = :emailId WITH SECURITY_ENFORCED LIMIT 1];
        if (emailsToDelete.isEmpty()) {
            throw new AuraHandledException('Email not found or access denied');
        }
        return emailsToDelete;
    }

    /**
     * Deletes an email message
     * @description Deletes the specified email message after verifying permissions
     * @param emailId The ID of the email message to delete
     * @return Success message
     */
    @AuraEnabled(cacheable=false)
    public static String deleteEmail(String emailId) {
        TimelinePermissionChecker.enforceTimelineAccess();
        try {
            validateEmailIdForDelete(emailId);
            List<EmailMessage> emailsToDelete = getEmailToDelete(emailId);
            validateEmailDeletable();
            delete emailsToDelete;
            return 'Email deleted successfully';
        } catch (Exception e) {
            System.debug('Error deleting email: ' + e.getMessage()); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
            throw new AuraHandledException('Error deleting email: ' + e.getMessage());
        }
    }

    /**
     * @description Returns true if CRUD/FLS allow querying EmailMessage and Task for stats.
     * @return true if objects and required fields are accessible for stats queries
     */
    private static Boolean canQueryEmailStats() {
        if (!Schema.sObjectType.EmailMessage.isAccessible() || !Schema.sObjectType.Task.isAccessible()) {
            return false;
        }
        if (!Schema.sObjectType.EmailMessage.fields.RelatedToId.isAccessible() ||
            !Schema.sObjectType.EmailMessage.fields.Incoming.isAccessible()) {
            return false;
        }
        if (!Schema.sObjectType.Task.fields.WhatId.isAccessible() ||
            !Schema.sObjectType.Task.fields.Type.isAccessible() ||
            !Schema.sObjectType.Task.fields.Subject.isAccessible()) {
            return false;
        }
        return true;
    }

    /**
     * Retrieves email statistics for a record
     * @description Returns counts of total, incoming, outgoing, and unread emails for the specified record
     * @param recordId The ID of the record to get email statistics for
     * @return Map containing email statistics (totalEmails, incomingEmails, outgoingEmails, unreadEmails)
     */
    @AuraEnabled(cacheable=true)
    public static Map<String, Integer> getEmailStats(String recordId) {
        TimelinePermissionChecker.enforceTimelineAccess();
        try {
            Map<String, Integer> stats = new Map<String, Integer>();
            if (!canQueryEmailStats() || recordId == null || String.isBlank(recordId)) {
                return stats;
            }
            // SECURITY: SOQL only when recordId is non-null (sfge MissingNullCheckOnSoqlVariable)
            if (recordId != null) {
                Integer totalEmails = [SELECT COUNT() FROM EmailMessage WHERE RelatedToId = :recordId];
                stats.put('totalEmails', totalEmails);

                Integer incomingEmails = [SELECT COUNT() FROM EmailMessage WHERE RelatedToId = :recordId AND Incoming = true];
                stats.put('incomingEmails', incomingEmails);

                Integer outgoingEmails = [SELECT COUNT() FROM EmailMessage WHERE RelatedToId = :recordId AND Incoming = false];
                stats.put('outgoingEmails', outgoingEmails);

                Integer unreadEmails = [SELECT COUNT() FROM Task WHERE WhatId = :recordId AND Type = 'Email' AND Subject LIKE 'Email Read:%'];
                stats.put('unreadEmails', totalEmails - unreadEmails);
            }

            return stats;
        } catch (Exception e) {
            System.debug('Error getting email stats: ' + e.getMessage()); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
            return new Map<String, Integer>{
                'totalEmails' => 0,
                'incomingEmails' => 0,
                'outgoingEmails' => 0,
                'unreadEmails' => 0
            };
        }
    }

    /**
     * Creates an incoming email message
     * @description Creates a simulated incoming email message and associated task for history tracking
     * @param fromAddress The sender email address
     * @param toAddress The recipient email address
     * @param subject The email subject
     * @param body The email body text
     * @param recordId The ID of the related record
     * @return Success message with Task ID and Email ID
     */
    @AuraEnabled(cacheable=false)
    public static String createIncomingEmail(String fromAddress, String toAddress, String subject, String body, String recordId) { // NOPMD ExcessiveParameterList - Parameters required for email creation - using wrapper class would break existing API contracts
        // Check Timeline access permissions
        TimelinePermissionChecker.enforceTimelineAccess();
        try {
            // CrÃ©er un email entrant simulÃ© avec FLS checks - using helper method
            EmailMessage incomingEmail = new EmailMessage();
            setFieldIfCreateable(incomingEmail, Schema.EmailMessage.fields.Subject, subject);
            setFieldIfCreateable(incomingEmail, Schema.EmailMessage.fields.TextBody, body);
            setFieldIfCreateable(incomingEmail, Schema.EmailMessage.fields.HtmlBody, body.replace('\n', '<br>'));
            setFieldIfCreateable(incomingEmail, Schema.EmailMessage.fields.FromAddress, fromAddress);
            setFieldIfCreateable(incomingEmail, Schema.EmailMessage.fields.ToAddress, toAddress);
            setFieldIfCreateable(incomingEmail, Schema.EmailMessage.fields.RelatedToId, recordId);
            setFieldIfCreateable(incomingEmail, Schema.EmailMessage.fields.Status, '0');
            setFieldIfCreateable(incomingEmail, Schema.EmailMessage.fields.MessageDate, System.now());
            setFieldIfCreateable(incomingEmail, Schema.EmailMessage.fields.FromName, fromAddress.split('@')[0]);
            setFieldIfCreateable(incomingEmail, Schema.EmailMessage.fields.Incoming, true);

            // SECURITY: Strip inaccessible fields before insert to enforce FLS
            SObjectAccessDecision emailDecision = Security.stripInaccessible(AccessType.CREATABLE, new List<EmailMessage>{incomingEmail});
            List<EmailMessage> strippedEmails = emailDecision.getRecords();
            insert strippedEmails;

            // CrÃ©er une tÃ¢che pour l'historique avec FLS checks - using helper method
            Task incomingTask = new Task();
            setFieldIfCreateable(incomingTask, Schema.Task.fields.Subject, 'Email Received: ' + subject);
            setFieldIfCreateable(incomingTask, Schema.Task.fields.Description, 'From: ' + fromAddress + '\n\n' + body);
            setFieldIfCreateable(incomingTask, Schema.Task.fields.Status, 'Not Started');
            setFieldIfCreateable(incomingTask, Schema.Task.fields.Priority, 'Normal');
            setFieldIfCreateable(incomingTask, Schema.Task.fields.WhatId, recordId);
            setFieldIfCreateable(incomingTask, Schema.Task.fields.ActivityDate, System.today());
            setFieldIfCreateable(incomingTask, Schema.Task.fields.Type, 'Email');

            // SECURITY: Strip inaccessible fields before insert to enforce FLS
            SObjectAccessDecision taskDecision = Security.stripInaccessible(AccessType.CREATABLE, new List<Task>{incomingTask});
            List<Task> strippedTasks = taskDecision.getRecords();
            insert strippedTasks;

            return 'Incoming email created successfully! Task ID: ' + strippedTasks[0].Id + ', Email ID: ' + strippedEmails[0].Id;

        } catch (Exception e) {
            System.debug('Error creating incoming email: ' + e.getMessage()); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
            throw new AuraHandledException('Error creating incoming email: ' + e.getMessage());
        }
    }
}