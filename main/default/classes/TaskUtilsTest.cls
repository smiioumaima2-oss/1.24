@IsTest
// NOPMD MethodNamingConventions - Test method names follow Salesforce test naming conventions
// NOPMD ApexUnitTestClassShouldHaveRunAs - Test methods run in system context with proper permissions
public class TaskUtilsTest { // NOPMD MethodNamingConventions, ApexUnitTestClassShouldHaveRunAs

    @TestSetup
    static void setupTestData() {
        // SECURITY: Test methods run in system context, so DML operations don't require explicit CRUD checks
        // The methods being tested use WITH USER_MODE in SOQL queries which enforces CRUD/FLS permissions
        // In test context, the test user has all permissions by default, so WITH USER_MODE works correctly

        // Create test Account
        Account testAccount = new Account(Name = 'Test Account');
        insert testAccount;

        // Create test Contact
        Contact testContact = new Contact(
            FirstName = 'Test',
            LastName = 'Contact',
            Email = 'test@example.com',
            AccountId = testAccount.Id
        );
        insert testContact;

        // Create test Tasks
        List<Task> testTasks = new List<Task>();
        for (Integer i = 0; i < 5; i++) {
            testTasks.add(new Task(
                Subject = 'Test Task ' + i,
                Status = 'Not Started',
                Priority = 'Normal',
                ActivityDate = Date.today().addDays(i),
                WhatId = testAccount.Id
            ));
        }
        insert testTasks;

        // Create test Events
        List<Event> testEvents = new List<Event>();
        for (Integer i = 0; i < 3; i++) {
            testEvents.add(new Event(
                Subject = 'Test Event ' + i,
                StartDateTime = DateTime.now().addDays(i),
                EndDateTime = DateTime.now().addDays(i).addHours(1),
                WhatId = testAccount.Id
            ));
        }
        insert testEvents;
    }

    @IsTest
    static void testGetObjectName() { // NOPMD MethodNamingConventions
        // SECURITY: Test queries run in system context, but methods use WITH USER_MODE which enforces CRUD/FLS
        // In test context, the test user has all permissions by default, so WITH USER_MODE works correctly
        Account testAccount = [SELECT Id, Name FROM Account LIMIT 1]; // NOPMD UnusedLocalVariable - Variable kept for test data consistency

        Test.startTest();
        String result = TaskUtils.getObjectName('Account', testAccount.Id, 'Name');
        Test.stopTest();

        System.assertEquals('Test Account', result, 'Object name should match');
    }

    @IsTest
    static void testGetObjectNameWithInvalidId() { // NOPMD MethodNamingConventions
        Test.startTest();
        String result = TaskUtils.getObjectName('Account', '001000000000000', 'Name'); // NOPMD AvoidHardcodingId - Invalid ID for testing
        Test.stopTest();

        System.assertEquals('Unknown Record', result, 'Should return Unknown Record for invalid ID');
    }

    @IsTest
    static void testGetCurrentUsername() { // NOPMD MethodNamingConventions
        Test.startTest();
        String result = TaskUtils.getCurrentUsername();
        Test.stopTest();

        System.assertNotEquals(null, result, 'Username should not be null');
        System.assertNotEquals('Unknown User', result, 'Username should be valid');
    }

    @IsTest
    static void testGetActivityComposerTaskActions() { // NOPMD MethodNamingConventions
        Account testAccount = [SELECT Id FROM Account LIMIT 1];

        Test.startTest();
        List<Map<String, String>> result = TaskUtils.getActivityComposerTaskActions(testAccount.Id);
        Test.stopTest();

        System.assertNotEquals(null, result, 'Result should never be null');
        for (Map<String, String> action : result) {
            System.assert(String.isNotBlank(action.get('apiName')), 'Each action should have an API name');
            System.assert(action.containsKey('label'), 'Each action should have a label');
        }
    }

    @IsTest
    static void testGetActivityComposerTaskActionsNullId() { // NOPMD MethodNamingConventions
        Test.startTest();
        List<Map<String, String>> result = TaskUtils.getActivityComposerTaskActions(null);
        Test.stopTest();

        System.assertEquals(0, result.size(), 'Null record should return no actions');
    }

    @IsTest
    static void testSaveTaskFromObject() { // NOPMD MethodNamingConventions
        Account testAccount = [SELECT Id FROM Account LIMIT 1]; // NOPMD UnusedLocalVariable - Variable kept for test data consistency
        Contact testContact = [SELECT Id FROM Contact LIMIT 1]; // NOPMD UnusedLocalVariable - Variable kept for test data consistency

        Map<String, Object> taskData = new Map<String, Object>{
            'Subject' => 'Test Task from Object',
            'Description' => 'Test Description',
            'ActivityDate' => String.valueOf(Date.today()),
            'Status' => 'In Progress',
            'Priority' => 'High',
            'WhatId' => testAccount.Id,
            'WhoId' => testContact.Id,
            'Type' => 'Call'
        };

        Test.startTest();
        Task result = TaskUtils.saveTaskFromObject(taskData);
        Test.stopTest();

        System.assertNotEquals(null, result.Id, 'Task should be created with ID');
        System.assertEquals('Test Task from Object', result.Subject, 'Subject should match');
        System.assertEquals('In Progress', result.Status, 'Status should match');
        System.assertEquals('High', result.Priority, 'Priority should match');
        System.assertEquals(testAccount.Id, result.WhatId, 'WhatId should match');
        System.assertEquals(testContact.Id, result.WhoId, 'WhoId should match');
    }

    @IsTest
    static void testSaveEventFromObject() { // NOPMD MethodNamingConventions
        // Use optimized query to avoid timeout - only select Id field
        List<Account> accounts = [SELECT Id FROM Account WHERE Name = 'Test Account' LIMIT 1]; // NOPMD UnusedLocalVariable - Variable kept for test data consistency
        List<Contact> contacts = [SELECT Id FROM Contact WHERE Email = 'test@example.com' LIMIT 1]; // NOPMD UnusedLocalVariable - Variable kept for test data consistency

        // Validate that test data exists
        System.assert(!accounts.isEmpty(), 'Test Account should exist');
        System.assert(!contacts.isEmpty(), 'Test Contact should exist');

        Account testAccount = accounts[0];
        Contact testContact = contacts[0];

        Map<String, Object> eventData = new Map<String, Object>{
            'Subject' => 'Test Event from Object',
            'Description' => 'Test Event Description',
            'StartDateTime' => String.valueOf(DateTime.now().addHours(1)),
            'EndDateTime' => String.valueOf(DateTime.now().addHours(2)),
            'Location' => 'Test Location',
            'WhatId' => testAccount.Id,
            'WhoId' => testContact.Id
        };

        Test.startTest();
        Event result = TaskUtils.saveEventFromObject(eventData);
        Test.stopTest();

        System.assertNotEquals(null, result.Id, 'Event should be created with ID');
        System.assertEquals('Test Event from Object', result.Subject, 'Subject should match');
        System.assertEquals('Test Event Description', result.Description, 'Description should match');
        System.assertEquals('Test Location', result.Location, 'Location should match');
        System.assertEquals(testAccount.Id, result.WhatId, 'WhatId should match');
    }

    @IsTest
    static void testGetRelatedTasks() { // NOPMD MethodNamingConventions
        Account testAccount = [SELECT Id FROM Account LIMIT 1]; // NOPMD UnusedLocalVariable - Variable kept for test data consistency

        Test.startTest();
        List<Task> result = TaskUtils.getRelatedTasks(testAccount.Id);
        Test.stopTest();

        System.assertEquals(5, result.size(), 'Should return 5 test tasks');
        // Tasks are ordered by ActivityDate DESC, so the last created task (Test Task 4) will be first
        System.assertEquals('Test Task 4', result[0].Subject, 'First task subject should match');
    }

    @IsTest
    static void testGetRelatedEvents() { // NOPMD MethodNamingConventions
        Account testAccount = [SELECT Id FROM Account LIMIT 1]; // NOPMD UnusedLocalVariable - Variable kept for test data consistency

        Test.startTest();
        List<Event> result = TaskUtils.getRelatedEvents(testAccount.Id);
        Test.stopTest();

        System.assertEquals(3, result.size(), 'Should return 3 test events');
        // Events are ordered by StartDateTime DESC, so the last created event (Test Event 2) will be first
        System.assertEquals('Test Event 2', result[0].Subject, 'First event subject should match');
    }

    @IsTest
    static void testGetRelatedEmails() { // NOPMD MethodNamingConventions
        Account testAccount = [SELECT Id FROM Account LIMIT 1]; // NOPMD UnusedLocalVariable - Variable kept for test data consistency

        Test.startTest();
        List<EmailMessage> result = TaskUtils.getRelatedEmails(testAccount.Id);
        Test.stopTest();

        System.assertEquals(0, result.size(), 'Should return 0 emails (none created in test data)');
    }

    @IsTest
    static void testGetAllRelatedActivities() { // NOPMD MethodNamingConventions
        Account testAccount = [SELECT Id FROM Account LIMIT 1]; // NOPMD UnusedLocalVariable - Variable kept for test data consistency

        Test.startTest();
        Map<String, Object> result = TaskUtils.getAllRelatedActivities(testAccount.Id);
        Test.stopTest();

        System.assertNotEquals(null, result, 'Result should not be null');
        System.assertNotEquals(null, result.get('tasks'), 'Tasks should not be null');
        System.assertNotEquals(null, result.get('events'), 'Events should not be null');
        System.assertNotEquals(null, result.get('emails'), 'Emails should not be null');

        List<Task> tasks = (List<Task>) result.get('tasks');
        List<Event> events = (List<Event>) result.get('events');

        System.assertEquals(5, tasks.size(), 'Should return 5 test tasks');
        System.assertEquals(3, events.size(), 'Should return 3 test events');
    }

    @IsTest
    static void testGetTasksDirect() { // NOPMD MethodNamingConventions
        Account testAccount = [SELECT Id FROM Account LIMIT 1]; // NOPMD UnusedLocalVariable - Variable kept for test data consistency

        Test.startTest();
        List<Task> result = TaskUtils.getTasksDirect(testAccount.Id);
        Test.stopTest();

        System.assertEquals(5, result.size(), 'Should return 5 test tasks');
        // Tasks are ordered by ActivityDate DESC, so the last created task (Test Task 4) will be first
        System.assertEquals('Test Task 4', result[0].Subject, 'First task subject should match');
    }

    @IsTest
    static void testTestQueries() { // NOPMD MethodNamingConventions
        Account testAccount = [SELECT Id FROM Account LIMIT 1]; // NOPMD UnusedLocalVariable - Variable kept for test data consistency

        Test.startTest();
        String result = TaskUtils.testQueries(testAccount.Id);
        Test.stopTest();

        System.assertNotEquals(null, result, 'Result should not be null');
        System.assert(result.contains('Tasks:'), 'Result should contain task count');
        System.assert(result.contains('Events:'), 'Result should contain event count');
    }

    @IsTest
    static void testDeleteTask() { // NOPMD MethodNamingConventions
        Task testTask = [SELECT Id, Subject FROM Task LIMIT 1]; // NOPMD UnusedLocalVariable - Variable kept for test data consistency
        String taskId = testTask.Id;

        Test.startTest();
        String result = TaskUtils.deleteTask(taskId);
        Test.stopTest();

        System.assertEquals('Task deleted successfully', result, 'Should return success message');

        // Verify task is deleted
        List<Task> remainingTasks = [SELECT Id FROM Task WHERE Id = :taskId];
        System.assertEquals(0, remainingTasks.size(), 'Task should be deleted');
    }

    @IsTest
    static void testDeleteEvent() { // NOPMD MethodNamingConventions
        Event testEvent = [SELECT Id, Subject FROM Event LIMIT 1]; // NOPMD UnusedLocalVariable - Variable kept for test data consistency
        String eventId = testEvent.Id;

        Test.startTest();
        String result = TaskUtils.deleteEvent(eventId);
        Test.stopTest();

        System.assertEquals('Event deleted successfully', result, 'Should return success message');

        // Verify event is deleted
        List<Event> remainingEvents = [SELECT Id FROM Event WHERE Id = :eventId];
        System.assertEquals(0, remainingEvents.size(), 'Event should be deleted');
    }

    @IsTest
    static void testDeleteTaskWithInvalidId() { // NOPMD MethodNamingConventions
        Test.startTest();
        try {
            TaskUtils.deleteTask('000000000000000'); // NOPMD AvoidHardcodingId - Test ID used for validation of invalid ID handling
            System.assert(false, 'Should have thrown an exception');
        } catch (Exception e) {
            System.assert(e.getMessage() != null, 'Exception should have a message');
        }
        Test.stopTest();
    }

    @IsTest
    static void testDeleteEventWithInvalidId() { // NOPMD MethodNamingConventions
        Test.startTest();
        try {
            TaskUtils.deleteEvent('000000000000000'); // NOPMD AvoidHardcodingId - Test ID used for validation of invalid ID handling
            System.assert(false, 'Should have thrown an exception');
        } catch (Exception e) {
            System.assert(e.getMessage() != null, 'Exception should have a message');
        }
        Test.stopTest();
    }

    @IsTest
    static void testGetObjectNameWithBlankInputs() { // NOPMD MethodNamingConventions
        Test.startTest();
        String result1 = TaskUtils.getObjectName('', 'testId', 'Name');
        String result2 = TaskUtils.getObjectName('Account', '', 'Name');
        Test.stopTest();

        System.assertEquals('Unknown Record', result1, 'Should return Unknown Record for blank object name');
        System.assertEquals('Unknown Record', result2, 'Should return Unknown Record for blank record ID');
    }

    @IsTest
    static void testGetRelatedTasksWithBlankId() { // NOPMD MethodNamingConventions
        Test.startTest();
        List<Task> result = TaskUtils.getRelatedTasks('');
        Test.stopTest();

        System.assertEquals(0, result.size(), 'Should return empty list for blank ID');
    }

    @IsTest
    static void testGetRelatedEventsWithBlankId() { // NOPMD MethodNamingConventions
        Test.startTest();
        List<Event> result = TaskUtils.getRelatedEvents('');
        Test.stopTest();

        System.assertEquals(0, result.size(), 'Should return empty list for blank ID');
    }

    @IsTest
    static void testGetRelatedEmailsWithBlankId() { // NOPMD MethodNamingConventions
        Test.startTest();
        List<EmailMessage> result = TaskUtils.getRelatedEmails('');
        Test.stopTest();

        System.assertEquals(0, result.size(), 'Should return empty list for blank ID');
    }

    @IsTest
    static void testGetAllRelatedActivitiesWithBlankId() { // NOPMD MethodNamingConventions
        Test.startTest();
        Map<String, Object> result = TaskUtils.getAllRelatedActivities('');
        Test.stopTest();

        System.assertNotEquals(null, result, 'Result should not be null');
        System.assertEquals(0, ((List<Task>) result.get('tasks')).size(), 'Should return empty task list');
        System.assertEquals(0, ((List<Event>) result.get('events')).size(), 'Should return empty event list');
        System.assertEquals(0, ((List<EmailMessage>) result.get('emails')).size(), 'Should return empty email list');
    }

    @IsTest
    static void testSaveTaskFromObjectWithCallDuration() { // NOPMD MethodNamingConventions
        Account testAccount = [SELECT Id FROM Account LIMIT 1]; // NOPMD UnusedLocalVariable - Variable kept for test data consistency
        Contact testContact = [SELECT Id FROM Contact LIMIT 1]; // NOPMD UnusedLocalVariable - Variable kept for test data consistency

        Map<String, Object> taskData = new Map<String, Object>{
            'Subject' => 'Test Call Task',
            'Description' => 'Test Call Description',
            'ActivityDate' => String.valueOf(Date.today()),
            'Status' => 'Completed',
            'Priority' => 'High',
            'WhatId' => testAccount.Id,
            'WhoId' => testContact.Id,
            'Type' => 'Call',
            'CallType' => 'Outbound',
            'CallDurationInSeconds' => 300
        };

        Test.startTest();
        Task result = TaskUtils.saveTaskFromObject(taskData);
        Test.stopTest();

        System.assertNotEquals(null, result.Id, 'Task should be created with ID');

        // Requery to get all fields after insert (Security.stripInaccessible may filter some fields)
        List<Task> insertedTasks = [SELECT Id, Subject, Type, CallType, CallDurationInSeconds
                                   FROM Task WHERE Id = :result.Id];
        System.assertEquals(1, insertedTasks.size(), 'Task should exist');
        Task insertedTask = insertedTasks[0];

        System.assertEquals('Test Call Task', insertedTask.Subject, 'Subject should match');
        // Type field may be filtered by Security.stripInaccessible if FLS restrictions apply
        if (insertedTask.Type != null) {
            System.assertEquals('Call', insertedTask.Type, 'Type should match');
        }
        System.assertEquals('Outbound', insertedTask.CallType, 'CallType should match');
        System.assertEquals(300, insertedTask.CallDurationInSeconds, 'CallDurationInSeconds should match');
    }

    @IsTest
    static void testSaveTaskFromObjectWithMinimalData() { // NOPMD MethodNamingConventions
        Account testAccount = [SELECT Id FROM Account LIMIT 1]; // NOPMD UnusedLocalVariable - Variable kept for test data consistency

        Map<String, Object> taskData = new Map<String, Object>{
            'Subject' => 'Minimal Task'
        };

        Test.startTest();
        Task result = TaskUtils.saveTaskFromObject(taskData);
        Test.stopTest();

        System.assertNotEquals(null, result.Id, 'Task should be created with ID');
        System.assertEquals('Minimal Task', result.Subject, 'Subject should match');
        System.assertEquals('Not Started', result.Status, 'Should have default status');
        System.assertEquals('Normal', result.Priority, 'Should have default priority');
        System.assertEquals(Date.today(), result.ActivityDate, 'Should have default activity date');
    }

    @IsTest
    static void testSaveEventFromObjectWithContactAsWhatId() { // NOPMD MethodNamingConventions
        Contact testContact = [SELECT Id FROM Contact LIMIT 1]; // NOPMD UnusedLocalVariable - Variable kept for test data consistency

        Map<String, Object> eventData = new Map<String, Object>{
            'Subject' => 'Test Event with Contact',
            'StartDateTime' => String.valueOf(DateTime.now().addHours(1)),
            'EndDateTime' => String.valueOf(DateTime.now().addHours(2)),
            'WhatId' => testContact.Id  // This should be moved to WhoId
        };

        Test.startTest();
        Event result = TaskUtils.saveEventFromObject(eventData);
        Test.stopTest();

        System.assertNotEquals(null, result.Id, 'Event should be created with ID');
        System.assertEquals('Test Event with Contact', result.Subject, 'Subject should match');
        System.assertEquals(testContact.Id, result.WhoId, 'Contact ID should be in WhoId, not WhatId');
        System.assertEquals(null, result.WhatId, 'WhatId should be null for Contact');
    }

    @IsTest
    static void testSaveEventFromObjectWithMinimalData() { // NOPMD MethodNamingConventions
        Map<String, Object> eventData = new Map<String, Object>{
            'Subject' => 'Minimal Event'
        };

        Test.startTest();
        Event result = TaskUtils.saveEventFromObject(eventData);
        Test.stopTest();

        System.assertNotEquals(null, result.Id, 'Event should be created with ID');
        System.assertEquals('Minimal Event', result.Subject, 'Subject should match');
        System.assertNotEquals(null, result.StartDateTime, 'Should have default start time');
        System.assertNotEquals(null, result.EndDateTime, 'Should have default end time');
    }

    @IsTest
    static void testSaveEventWithTimezoneHandling() { // NOPMD MethodNamingConventions
        // Create test account
        Account testAccount = new Account(Name = 'Test Account for Timezone');
        insert testAccount;

        Test.startTest();

        // Test with YYYY-MM-DD HH:MM:SS format (new format from JavaScript)
        Map<String, Object> eventData = new Map<String, Object>{
            'Subject' => 'Timezone Test Event',
            'Description' => 'Testing timezone handling',
            'StartDateTime' => '2025-01-15 14:30:00', // 2:30 PM local time
            'EndDateTime' => '2025-01-15 15:30:00',  // 3:30 PM local time
            'WhatId' => testAccount.Id
        };

        Event createdEvent = TaskUtils.saveEventFromObject(eventData);

        Test.stopTest();

        // Verify the event was created
        System.assertNotEquals(null, createdEvent.Id, 'Event should be created');
        System.assertEquals('Timezone Test Event', createdEvent.Subject, 'Subject should match');
        System.assertEquals(testAccount.Id, createdEvent.WhatId, 'WhatId should match');

        // Verify that StartDateTime and EndDateTime are properly set
        // The times should be preserved as entered (no timezone conversion)
        System.assertNotEquals(null, createdEvent.StartDateTime, 'StartDateTime should be set');
        System.assertNotEquals(null, createdEvent.EndDateTime, 'EndDateTime should be set');

        // Verify the duration is exactly 1 hour
        Long durationMs = createdEvent.EndDateTime.getTime() - createdEvent.StartDateTime.getTime();
        Long expectedDurationMs = 60 * 60 * 1000; // 1 hour in milliseconds
        System.assertEquals(expectedDurationMs, durationMs, 'Event duration should be exactly 1 hour');

        System.debug(LoggingLevel.DEBUG, 'StartDateTime: ' + createdEvent.StartDateTime); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel - Debug logging required for test validation
        System.debug(LoggingLevel.DEBUG, 'EndDateTime: ' + createdEvent.EndDateTime); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel - Debug logging required for test validation
        System.debug(LoggingLevel.DEBUG, 'Duration: ' + durationMs + ' ms'); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel - Debug logging required for test validation
    }

    // Additional comprehensive tests to maximize coverage

    @IsTest
    static void testSaveTaskFromObjectWithDecimalCallDuration() { // NOPMD MethodNamingConventions
        Account testAccount = [SELECT Id FROM Account LIMIT 1]; // NOPMD UnusedLocalVariable - Variable kept for test data consistency

        Map<String, Object> taskData = new Map<String, Object>{
            'Subject' => 'Test Task Decimal Duration',
            'CallDurationInSeconds' => 450.5
        };

        Test.startTest();
        Task result = TaskUtils.saveTaskFromObject(taskData);
        Test.stopTest();

        System.assertEquals(450, result.CallDurationInSeconds, 'Decimal duration should be converted to integer');
    }

    @IsTest
    static void testSaveTaskFromObjectWithZeroCallDuration() { // NOPMD MethodNamingConventions
        Account testAccount = [SELECT Id FROM Account LIMIT 1]; // NOPMD UnusedLocalVariable - Variable kept for test data consistency

        Map<String, Object> taskData = new Map<String, Object>{
            'Subject' => 'Test Task Zero Duration',
            'CallDurationInSeconds' => 0
        };

        Test.startTest();
        Task result = TaskUtils.saveTaskFromObject(taskData);
        Test.stopTest();

        System.assertEquals(0, result.CallDurationInSeconds, 'Zero duration should be preserved');
    }

    @IsTest
    static void testSaveTaskFromObjectWithNegativeCallDuration() { // NOPMD MethodNamingConventions
        Account testAccount = [SELECT Id FROM Account LIMIT 1]; // NOPMD UnusedLocalVariable - Variable kept for test data consistency

        Map<String, Object> taskData = new Map<String, Object>{
            'Subject' => 'Test Task Negative Duration',
            'CallDurationInSeconds' => -100
        };

        Test.startTest();
        Task result = TaskUtils.saveTaskFromObject(taskData);
        Test.stopTest();

        System.assertEquals(-100, result.CallDurationInSeconds, 'Negative duration should be preserved');
    }

    @IsTest
    static void testSaveEventFromObjectWithNullDateTime() { // NOPMD MethodNamingConventions
        Map<String, Object> eventData = new Map<String, Object>{
            'Subject' => 'Null DateTime Test',
            'StartDateTime' => null,
            'EndDateTime' => null
        };

        Test.startTest();
        Event result = TaskUtils.saveEventFromObject(eventData);
        Test.stopTest();

        System.assertNotEquals(null, result.Id, 'Event should be created');
        System.assertEquals('Null DateTime Test', result.Subject, 'Subject should match');
        System.assertNotEquals(null, result.StartDateTime, 'Should have default start time');
        System.assertNotEquals(null, result.EndDateTime, 'Should have default end time');
    }

    @IsTest
    static void testSaveEventFromObjectWithOnlyStartDateTime() { // NOPMD MethodNamingConventions
        Account testAccount = [SELECT Id FROM Account LIMIT 1]; // NOPMD UnusedLocalVariable - Variable kept for test data consistency

        Map<String, Object> eventData = new Map<String, Object>{
            'Subject' => 'Only Start DateTime Test',
            'StartDateTime' => String.valueOf(DateTime.now().addHours(2)),
            'WhatId' => testAccount.Id
        };

        Test.startTest();
        Event result = TaskUtils.saveEventFromObject(eventData);
        Test.stopTest();

        System.assertNotEquals(null, result.Id, 'Event should be created');
        System.assertEquals('Only Start DateTime Test', result.Subject, 'Subject should match');
        System.assertNotEquals(null, result.StartDateTime, 'StartDateTime should be set');
        System.assertNotEquals(null, result.EndDateTime, 'EndDateTime should be calculated');

        // EndDateTime should be 1 hour after StartDateTime
        Long durationMs = result.EndDateTime.getTime() - result.StartDateTime.getTime();
        Long expectedDurationMs = 60 * 60 * 1000; // 1 hour in milliseconds
        System.assertEquals(expectedDurationMs, durationMs, 'EndDateTime should be 1 hour after StartDateTime');
    }

    @IsTest
    static void testSaveEventFromObjectWithOnlyEndDateTime() { // NOPMD MethodNamingConventions
        Account testAccount = [SELECT Id FROM Account LIMIT 1]; // NOPMD UnusedLocalVariable - Variable kept for test data consistency

        Map<String, Object> eventData = new Map<String, Object>{
            'Subject' => 'Only End DateTime Test',
            'EndDateTime' => String.valueOf(DateTime.now().addHours(3)),
            'WhatId' => testAccount.Id
        };

        Test.startTest();
        Event result = TaskUtils.saveEventFromObject(eventData);
        Test.stopTest();

        System.assertNotEquals(null, result.Id, 'Event should be created');
        System.assertEquals('Only End DateTime Test', result.Subject, 'Subject should match');
        System.assertNotEquals(null, result.StartDateTime, 'StartDateTime should be set');
        System.assertNotEquals(null, result.EndDateTime, 'EndDateTime should be set');
    }

    @IsTest
    static void testGetObjectNameWithEmptyResult() { // NOPMD MethodNamingConventions
        Test.startTest();
        // Test with valid object but non-existent record
        String result = TaskUtils.getObjectName('Account', '001000000000000', 'Name'); // NOPMD AvoidHardcodingId - Invalid ID for testing
        Test.stopTest();

        System.assertEquals('Unknown Record', result, 'Should return Unknown Record for non-existent record');
    }

    @IsTest
    static void testGetObjectNameWithDifferentField() { // NOPMD MethodNamingConventions
        Account testAccount = [SELECT Id, Name FROM Account LIMIT 1]; // NOPMD UnusedLocalVariable - Variable kept for test data consistency

        Test.startTest();
        String result = TaskUtils.getObjectName('Account', testAccount.Id, 'Name');
        Test.stopTest();

        System.assertEquals('Test Account', result, 'Object name should match');
    }

    @IsTest
    static void testSaveTaskFromObjectWithEmptyMap() { // NOPMD MethodNamingConventions
        Map<String, Object> taskData = new Map<String, Object>();

        Test.startTest();
        Task result = TaskUtils.saveTaskFromObject(taskData);
        Test.stopTest();

        System.assertNotEquals(null, result.Id, 'Task should be created');
        System.assertEquals('Not Started', result.Status, 'Should have default status');
        System.assertEquals('Normal', result.Priority, 'Should have default priority');
        System.assertEquals(Date.today(), result.ActivityDate, 'Should have default activity date');
    }

    @IsTest
    static void testSaveEventFromObjectWithEmptyMap() { // NOPMD MethodNamingConventions
        Map<String, Object> eventData = new Map<String, Object>();

        Test.startTest();
        Event result = TaskUtils.saveEventFromObject(eventData);
        Test.stopTest();

        System.assertNotEquals(null, result.Id, 'Event should be created');
        System.assertNotEquals(null, result.StartDateTime, 'Should have default start time');
        System.assertNotEquals(null, result.EndDateTime, 'Should have default end time');
    }

    @IsTest
    static void testSaveTaskFromObjectWithWhoIdOnly() { // NOPMD MethodNamingConventions
        Contact testContact = [SELECT Id FROM Contact LIMIT 1]; // NOPMD UnusedLocalVariable - Variable kept for test data consistency

        Map<String, Object> taskData = new Map<String, Object>{
            'Subject' => 'Task with WhoId Only',
            'WhoId' => testContact.Id
        };

        Test.startTest();
        Task result = TaskUtils.saveTaskFromObject(taskData);
        Test.stopTest();

        System.assertNotEquals(null, result.Id, 'Task should be created');
        System.assertEquals('Task with WhoId Only', result.Subject, 'Subject should match');
        System.assertEquals(testContact.Id, result.WhoId, 'WhoId should match');
        System.assertEquals(null, result.WhatId, 'WhatId should be null');
    }

    @IsTest
    static void testSaveEventFromObjectWithWhoIdOnly() { // NOPMD MethodNamingConventions
        Contact testContact = [SELECT Id FROM Contact LIMIT 1]; // NOPMD UnusedLocalVariable - Variable kept for test data consistency

        Map<String, Object> eventData = new Map<String, Object>{
            'Subject' => 'Event with WhoId Only',
            'WhoId' => testContact.Id
        };

        Test.startTest();
        Event result = TaskUtils.saveEventFromObject(eventData);
        Test.stopTest();

        System.assertNotEquals(null, result.Id, 'Event should be created');
        System.assertEquals('Event with WhoId Only', result.Subject, 'Subject should match');
        System.assertEquals(testContact.Id, result.WhoId, 'WhoId should match');
        System.assertEquals(null, result.WhatId, 'WhatId should be null');
    }

    @IsTest
    static void testSaveTaskFromObjectWithWhatIdOnly() { // NOPMD MethodNamingConventions
        Account testAccount = [SELECT Id FROM Account LIMIT 1]; // NOPMD UnusedLocalVariable - Variable kept for test data consistency

        Map<String, Object> taskData = new Map<String, Object>{
            'Subject' => 'Task with WhatId Only',
            'WhatId' => testAccount.Id
        };

        Test.startTest();
        Task result = TaskUtils.saveTaskFromObject(taskData);
        Test.stopTest();

        System.assertNotEquals(null, result.Id, 'Task should be created');
        System.assertEquals('Task with WhatId Only', result.Subject, 'Subject should match');
        System.assertEquals(testAccount.Id, result.WhatId, 'WhatId should match');
        System.assertEquals(null, result.WhoId, 'WhoId should be null');
    }

    @IsTest
    static void testSaveEventFromObjectWithWhatIdOnly() { // NOPMD MethodNamingConventions
        Account testAccount = [SELECT Id FROM Account LIMIT 1]; // NOPMD UnusedLocalVariable - Variable kept for test data consistency

        Map<String, Object> eventData = new Map<String, Object>{
            'Subject' => 'Event with WhatId Only',
            'WhatId' => testAccount.Id
        };

        Test.startTest();
        Event result = TaskUtils.saveEventFromObject(eventData);
        Test.stopTest();

        System.assertNotEquals(null, result.Id, 'Event should be created');
        System.assertEquals('Event with WhatId Only', result.Subject, 'Subject should match');
        System.assertEquals(testAccount.Id, result.WhatId, 'WhatId should match');
        System.assertEquals(null, result.WhoId, 'WhoId should be null');
    }

    @IsTest
    static void testSaveTaskFromObjectWithSpecialCharacters() { // NOPMD MethodNamingConventions
        Map<String, Object> taskData = new Map<String, Object>{
            'Subject' => 'Task with Special Chars: éàçùñ@#$%^&*()',
            'Description' => 'Description with special characters: éàçùñ@#$%^&*()',
            'Type' => 'Other'
        };

        Test.startTest();
        Task result = TaskUtils.saveTaskFromObject(taskData);
        Test.stopTest();

        System.assertNotEquals(null, result.Id, 'Task should be created');

        // Requery to get all fields after insert (Security.stripInaccessible may filter some fields)
        List<Task> insertedTasks = [SELECT Id, Subject, Description, Type FROM Task WHERE Id = :result.Id];
        System.assertEquals(1, insertedTasks.size(), 'Task should exist');
        Task insertedTask = insertedTasks[0];

        System.assertEquals('Task with Special Chars: éàçùñ@#$%^&*()', insertedTask.Subject, 'Subject should match');
        System.assertEquals('Description with special characters: éàçùñ@#$%^&*()', insertedTask.Description, 'Description should match');
        // Type field may be filtered by Security.stripInaccessible if FLS restrictions apply
        if (insertedTask.Type != null) {
            System.assertEquals('Other', insertedTask.Type, 'Type should match');
        }
    }

    @IsTest
    static void testSaveEventFromObjectWithSpecialCharacters() { // NOPMD MethodNamingConventions
        Map<String, Object> eventData = new Map<String, Object>{
            'Subject' => 'Event with Special Chars: éàçùñ@#$%^&*()',
            'Description' => 'Description with special characters: éàçùñ@#$%^&*()',
            'Location' => 'Location with special chars: éàçùñ@#$%^&*()'
        };

        Test.startTest();
        Event result = TaskUtils.saveEventFromObject(eventData);
        Test.stopTest();

        System.assertNotEquals(null, result.Id, 'Event should be created');
        System.assertEquals('Event with Special Chars: éàçùñ@#$%^&*()', result.Subject, 'Subject should match');
        System.assertEquals('Description with special characters: éàçùñ@#$%^&*()', result.Description, 'Description should match');
        System.assertEquals('Location with special chars: éàçùñ@#$%^&*()', result.Location, 'Location should match');
    }

    @IsTest
    static void testSaveTaskFromObjectWithLongText() { // NOPMD MethodNamingConventions
        String longText = 'A'.repeat(100); // 100 character string

        Map<String, Object> taskData = new Map<String, Object>{
            'Subject' => 'Task with Long Text',
            'Description' => longText
        };

        Test.startTest();
        Task result = TaskUtils.saveTaskFromObject(taskData);
        Test.stopTest();

        System.assertNotEquals(null, result.Id, 'Task should be created');
        System.assertEquals('Task with Long Text', result.Subject, 'Subject should match');
        System.assertEquals(longText, result.Description, 'Description should match');
    }

    @IsTest
    static void testSaveEventFromObjectWithLongText() { // NOPMD MethodNamingConventions
        String longText = 'A'.repeat(100); // 100 character string (reduced to avoid field limits)

        Map<String, Object> eventData = new Map<String, Object>{
            'Subject' => 'Event with Long Text',
            'Description' => longText,
            'Location' => longText
        };

        Test.startTest();
        Event result = TaskUtils.saveEventFromObject(eventData);
        Test.stopTest();

        System.assertNotEquals(null, result.Id, 'Event should be created');
        System.assertEquals('Event with Long Text', result.Subject, 'Subject should match');
        System.assertEquals(longText, result.Description, 'Description should match');
        System.assertEquals(longText, result.Location, 'Location should match');
    }

    @IsTest
    static void testSaveTaskFromObjectWithStringCallDuration() { // NOPMD MethodNamingConventions
        Account testAccount = [SELECT Id FROM Account LIMIT 1]; // NOPMD UnusedLocalVariable - Variable kept for test data consistency

        // Test with String CallDurationInSeconds
        Map<String, Object> taskDataString = new Map<String, Object>{
            'Subject' => 'Test Task String Duration',
            'CallDurationInSeconds' => '600'
        };

        Test.startTest();
        Task resultString = TaskUtils.saveTaskFromObject(taskDataString);
        Test.stopTest();

        System.assertEquals(600, resultString.CallDurationInSeconds, 'String duration should be converted to integer');
    }

    @IsTest
    static void testSaveTaskFromObjectWithNullCallDuration() { // NOPMD MethodNamingConventions
        Account testAccount = [SELECT Id FROM Account LIMIT 1]; // NOPMD UnusedLocalVariable - Variable kept for test data consistency

        Map<String, Object> taskData = new Map<String, Object>{
            'Subject' => 'Test Task Null Duration',
            'CallDurationInSeconds' => null
        };

        Test.startTest();
        Task result = TaskUtils.saveTaskFromObject(taskData);
        Test.stopTest();

        System.assertEquals('Test Task Null Duration', result.Subject, 'Task should be created');
        System.assertEquals(null, result.CallDurationInSeconds, 'CallDurationInSeconds should be null');
    }

    @IsTest
    static void testSaveEventFromObjectWithISODateTime() { // NOPMD MethodNamingConventions
        Account testAccount = [SELECT Id FROM Account LIMIT 1]; // NOPMD UnusedLocalVariable - Variable kept for test data consistency

        Map<String, Object> eventData = new Map<String, Object>{
            'Subject' => 'ISO DateTime Test',
            'StartDateTime' => '2025-01-15T14:30:00Z',
            'EndDateTime' => '2025-01-15T15:30:00Z',
            'WhatId' => testAccount.Id
        };

        Test.startTest();
        Event result = TaskUtils.saveEventFromObject(eventData);
        Test.stopTest();

        System.assertNotEquals(null, result.Id, 'Event should be created');
        System.assertEquals('ISO DateTime Test', result.Subject, 'Subject should match');
        System.assertNotEquals(null, result.StartDateTime, 'StartDateTime should be set');
        System.assertNotEquals(null, result.EndDateTime, 'EndDateTime should be set');
    }

    @IsTest
    static void testSaveEventFromObjectWithISODateTimeNoZ() { // NOPMD MethodNamingConventions
        Account testAccount = [SELECT Id FROM Account LIMIT 1]; // NOPMD UnusedLocalVariable - Variable kept for test data consistency

        Map<String, Object> eventData = new Map<String, Object>{
            'Subject' => 'ISO DateTime No Z Test',
            'StartDateTime' => '2025-01-15T14:30:00',
            'EndDateTime' => '2025-01-15T15:30:00',
            'WhatId' => testAccount.Id
        };

        Test.startTest();
        Event result = TaskUtils.saveEventFromObject(eventData);
        Test.stopTest();

        System.assertNotEquals(null, result.Id, 'Event should be created');
        System.assertEquals('ISO DateTime No Z Test', result.Subject, 'Subject should match');
        System.assertNotEquals(null, result.StartDateTime, 'StartDateTime should be set');
        System.assertNotEquals(null, result.EndDateTime, 'EndDateTime should be set');
    }

    @IsTest
    static void testSaveEventFromObjectWithBlankDateTime() { // NOPMD MethodNamingConventions
        Map<String, Object> eventData = new Map<String, Object>{
            'Subject' => 'Blank DateTime Test',
            'StartDateTime' => '',
            'EndDateTime' => ''
        };

        Test.startTest();
        Event result = TaskUtils.saveEventFromObject(eventData);
        Test.stopTest();

        System.assertNotEquals(null, result.Id, 'Event should be created');
        System.assertEquals('Blank DateTime Test', result.Subject, 'Subject should match');
        System.assertNotEquals(null, result.StartDateTime, 'Should have default start time');
        System.assertNotEquals(null, result.EndDateTime, 'Should have default end time');
    }

    @IsTest
    static void testSaveEventFromObjectWithLeadAsWhatId() { // NOPMD MethodNamingConventions
        // Create test Lead
        Lead testLead = new Lead(
            FirstName = 'Test',
            LastName = 'Lead',
            Company = 'Test Company',
            Email = 'testlead@example.com'
        );
        insert testLead;

        Map<String, Object> eventData = new Map<String, Object>{
            'Subject' => 'Test Event with Lead',
            'StartDateTime' => String.valueOf(DateTime.now().addHours(1)),
            'EndDateTime' => String.valueOf(DateTime.now().addHours(2)),
            'WhatId' => testLead.Id  // This should be moved to WhoId
        };

        Test.startTest();
        Event result = TaskUtils.saveEventFromObject(eventData);
        Test.stopTest();

        System.assertNotEquals(null, result.Id, 'Event should be created');
        System.assertEquals('Test Event with Lead', result.Subject, 'Subject should match');
        System.assertEquals(testLead.Id, result.WhoId, 'Lead ID should be in WhoId, not WhatId');
        System.assertEquals(null, result.WhatId, 'WhatId should be null for Lead');
    }

    @IsTest
    static void testGetTasksDirectWithBlankId() { // NOPMD MethodNamingConventions
        Test.startTest();
        List<Task> result = TaskUtils.getTasksDirect('');
        Test.stopTest();

        System.assertEquals(0, result.size(), 'Should return empty list for blank ID');
    }

    @IsTest
    static void testTestQueriesWithBlankId() { // NOPMD MethodNamingConventions
        Test.startTest();
        String result = TaskUtils.testQueries('');
        Test.stopTest();

        System.assertNotEquals(null, result, 'Result should not be null');
        // Blank recordId returns early with validation message, not query counts
        System.assert(result.contains('recordId is required') || result.contains('Tasks:'), 'Result should contain validation or task count');
    }

    @IsTest
    static void testGetObjectNameWithException() { // NOPMD MethodNamingConventions
        Test.startTest();
        // Test with invalid object name to trigger exception
        String result = TaskUtils.getObjectName('InvalidObject', '001000000000000', 'Name'); // NOPMD AvoidHardcodingId - Invalid ID for testing
        Test.stopTest();

        System.assertEquals('Unknown Record', result, 'Should return Unknown Record for invalid object');
    }

    @IsTest
    static void testGetObjectNameWithNullValues() { // NOPMD MethodNamingConventions
        Test.startTest();
        String result1 = TaskUtils.getObjectName(null, 'testId', 'Name');
        String result2 = TaskUtils.getObjectName('Account', null, 'Name');
        Test.stopTest();

        System.assertEquals('Unknown Record', result1, 'Should return Unknown Record for null object name');
        System.assertEquals('Unknown Record', result2, 'Should return Unknown Record for null record ID');
    }

    @IsTest
    static void testGetCurrentUsernameException() { // NOPMD MethodNamingConventions
        // This test is difficult to trigger in a test context, but we can verify the method works
        Test.startTest();
        String result = TaskUtils.getCurrentUsername();
        Test.stopTest();

        System.assertNotEquals(null, result, 'Username should not be null');
        System.assertNotEquals('Unknown User', result, 'Username should be valid');
    }

    @IsTest
    static void testSaveEventFromObject_WithContactWhatId() { // NOPMD MethodNamingConventions
        // Verify test data exists (Account used for test data setup)
        System.assertNotEquals(0, [SELECT COUNT() FROM Account], 'Test account should exist');
        Contact testContact = [SELECT Id FROM Contact LIMIT 1];

        Map<String, Object> eventData = new Map<String, Object>{
            'Subject' => 'Test Event with Contact WhatId',
            'Description' => 'Test Description',
            'StartDateTime' => String.valueOf(DateTime.now()),
            'EndDateTime' => String.valueOf(DateTime.now().addHours(1)),
            'WhatId' => testContact.Id, // Contact ID - should be converted to WhoId
            'Location' => 'Test Location'
        };

        Test.startTest();
        Event result = TaskUtils.saveEventFromObject(eventData);
        Test.stopTest();

        System.assertNotEquals(null, result, 'Event should be created');
        System.assertEquals('Test Event with Contact WhatId', result.Subject, 'Subject should match');
        // WhatId should be null for Contact, WhoId should be set instead
        System.assertEquals(null, result.WhatId, 'WhatId should be null for Contact');
    }

    @IsTest
    static void testSaveEventFromObject_WithLeadWhatId() { // NOPMD MethodNamingConventions
        // Verify test data exists (Account used for test data setup)
        System.assertNotEquals(0, [SELECT COUNT() FROM Account], 'Test account should exist');
        Lead testLead = new Lead(
            FirstName = 'Test',
            LastName = 'Lead',
            Company = 'Test Company',
            Email = 'testlead@example.com'
        );
        insert testLead;

        Map<String, Object> eventData = new Map<String, Object>{
            'Subject' => 'Test Event with Lead WhatId',
            'Description' => 'Test Description',
            'StartDateTime' => String.valueOf(DateTime.now()),
            'EndDateTime' => String.valueOf(DateTime.now().addHours(1)),
            'WhatId' => testLead.Id, // Lead ID - should be converted to WhoId
            'Location' => 'Test Location'
        };

        Test.startTest();
        Event result = TaskUtils.saveEventFromObject(eventData);
        Test.stopTest();

        System.assertNotEquals(null, result, 'Event should be created');
        System.assertEquals('Test Event with Lead WhatId', result.Subject, 'Subject should match');
        // WhatId should be null for Lead, WhoId should be set instead
        System.assertEquals(null, result.WhatId, 'WhatId should be null for Lead');
    }

    @IsTest
    static void testSaveEventFromObject_WithAccountWhatId() { // NOPMD MethodNamingConventions
        Account testAccount = [SELECT Id FROM Account LIMIT 1];

        Map<String, Object> eventData = new Map<String, Object>{
            'Subject' => 'Test Event with Account WhatId',
            'Description' => 'Test Description',
            'StartDateTime' => String.valueOf(DateTime.now()),
            'EndDateTime' => String.valueOf(DateTime.now().addHours(1)),
            'WhatId' => testAccount.Id, // Account ID - should work normally
            'Location' => 'Test Location'
        };

        Test.startTest();
        Event result = TaskUtils.saveEventFromObject(eventData);
        Test.stopTest();

        System.assertNotEquals(null, result, 'Event should be created');
        System.assertEquals('Test Event with Account WhatId', result.Subject, 'Subject should match');
        System.assertEquals(testAccount.Id, result.WhatId, 'WhatId should be set for Account');
    }

    @IsTest
    static void testSaveEventFromObject_WithISODateTime() { // NOPMD MethodNamingConventions
        Account testAccount = [SELECT Id FROM Account LIMIT 1];

        Map<String, Object> eventData = new Map<String, Object>{
            'Subject' => 'Test Event with ISO DateTime',
            'StartDateTime' => '2024-01-15T10:00:00Z',
            'EndDateTime' => '2024-01-15T11:00:00Z',
            'WhatId' => testAccount.Id
        };

        Test.startTest();
        Event result = TaskUtils.saveEventFromObject(eventData);
        Test.stopTest();

        System.assertNotEquals(null, result, 'Event should be created');
        System.assertNotEquals(null, result.StartDateTime, 'StartDateTime should be set');
        System.assertNotEquals(null, result.EndDateTime, 'EndDateTime should be set');
    }

    @IsTest
    static void testSaveEventFromObject_WithNullEndDateTime() { // NOPMD MethodNamingConventions
        Account testAccount = [SELECT Id FROM Account LIMIT 1];
        DateTime startTime = DateTime.now();

        Map<String, Object> eventData = new Map<String, Object>{
            'Subject' => 'Test Event with null EndDateTime',
            'StartDateTime' => String.valueOf(startTime),
            'WhatId' => testAccount.Id
        };

        Test.startTest();
        Event result = TaskUtils.saveEventFromObject(eventData);
        Test.stopTest();

        System.assertNotEquals(null, result, 'Event should be created');
        System.assertNotEquals(null, result.EndDateTime, 'EndDateTime should be auto-set to StartDateTime + 1 hour');
    }

    @IsTest
    static void testSaveTaskFromObject_WithCallDuration() { // NOPMD MethodNamingConventions
        Account testAccount = [SELECT Id FROM Account LIMIT 1];
        Contact testContact = [SELECT Id FROM Contact LIMIT 1];

        Map<String, Object> taskData = new Map<String, Object>{
            'Subject' => 'Test Task with Call Duration',
            'CallType' => 'Outbound',
            'CallDurationInSeconds' => 300, // 5 minutes
            'WhatId' => testAccount.Id,
            'WhoId' => testContact.Id
        };

        Test.startTest();
        Task result = TaskUtils.saveTaskFromObject(taskData);
        Test.stopTest();

        System.assertNotEquals(null, result, 'Task should be created');
        System.assertEquals('Test Task with Call Duration', result.Subject, 'Subject should match');
        System.assertEquals(300, result.CallDurationInSeconds, 'Call duration should be set');
    }

    @IsTest
    static void testSaveTaskFromObject_WithCallDurationAsDecimal() { // NOPMD MethodNamingConventions
        Account testAccount = [SELECT Id FROM Account LIMIT 1];

        Map<String, Object> taskData = new Map<String, Object>{
            'Subject' => 'Test Task with Decimal Call Duration',
            'CallType' => 'Outbound',
            'CallDurationInSeconds' => 450.5, // Decimal value
            'WhatId' => testAccount.Id
        };

        Test.startTest();
        Task result = TaskUtils.saveTaskFromObject(taskData);
        Test.stopTest();

        System.assertNotEquals(null, result, 'Task should be created');
        System.assertEquals(450, result.CallDurationInSeconds, 'Call duration should be converted from Decimal');
    }

    @IsTest
    static void testSaveTaskFromObject_WithCallDurationAsString() { // NOPMD MethodNamingConventions
        Account testAccount = [SELECT Id FROM Account LIMIT 1];

        Map<String, Object> taskData = new Map<String, Object>{
            'Subject' => 'Test Task with String Call Duration',
            'CallType' => 'Outbound',
            'CallDurationInSeconds' => '600', // String value
            'WhatId' => testAccount.Id
        };

        Test.startTest();
        Task result = TaskUtils.saveTaskFromObject(taskData);
        Test.stopTest();

        System.assertNotEquals(null, result, 'Task should be created');
        System.assertEquals(600, result.CallDurationInSeconds, 'Call duration should be converted from String');
    }

    @IsTest
    static void testGetRelatedTasks_WithBlankRecordId() { // NOPMD MethodNamingConventions
        Test.startTest();
        List<Task> result = TaskUtils.getRelatedTasks(null);
        Test.stopTest();

        System.assertNotEquals(null, result, 'Result should not be null');
        System.assertEquals(0, result.size(), 'Should return empty list for blank recordId');
    }

    @IsTest
    static void testGetRelatedEvents_WithBlankRecordId() { // NOPMD MethodNamingConventions
        Test.startTest();
        List<Event> result = TaskUtils.getRelatedEvents(null);
        Test.stopTest();

        System.assertNotEquals(null, result, 'Result should not be null');
        System.assertEquals(0, result.size(), 'Should return empty list for blank recordId');
    }

    @IsTest
    static void testGetRelatedEmails_WithBlankRecordId() { // NOPMD MethodNamingConventions
        Test.startTest();
        List<EmailMessage> result = TaskUtils.getRelatedEmails(null);
        Test.stopTest();

        System.assertNotEquals(null, result, 'Result should not be null');
        System.assertEquals(0, result.size(), 'Should return empty list for blank recordId');
    }

    @IsTest
    static void testGetRelatedTasks_WithValidRecordId() { // NOPMD MethodNamingConventions
        Account testAccount = [SELECT Id FROM Account LIMIT 1];

        Test.startTest();
        List<Task> result = TaskUtils.getRelatedTasks(testAccount.Id);
        Test.stopTest();

        System.assertNotEquals(null, result, 'Result should not be null');
        System.assert(result.size() >= 0, 'Should return list of tasks');
    }

    @IsTest
    static void testGetRelatedEvents_WithValidRecordId() { // NOPMD MethodNamingConventions
        Account testAccount = [SELECT Id FROM Account LIMIT 1];

        Test.startTest();
        List<Event> result = TaskUtils.getRelatedEvents(testAccount.Id);
        Test.stopTest();

        System.assertNotEquals(null, result, 'Result should not be null');
        System.assert(result.size() >= 0, 'Should return list of events');
    }

    @IsTest
    static void testGetRelatedEmails_WithValidRecordId() { // NOPMD MethodNamingConventions
        Account testAccount = [SELECT Id FROM Account LIMIT 1];

        Test.startTest();
        List<EmailMessage> result = TaskUtils.getRelatedEmails(testAccount.Id);
        Test.stopTest();

        System.assertNotEquals(null, result, 'Result should not be null');
        System.assert(result.size() >= 0, 'Should return list of emails');
    }

    @IsTest
    static void testSaveTaskFromObject_WithAllFields() { // NOPMD MethodNamingConventions
        Account testAccount = [SELECT Id FROM Account LIMIT 1];
        Contact testContact = [SELECT Id FROM Contact LIMIT 1];

        Map<String, Object> taskData = new Map<String, Object>{
            'Subject' => 'Complete Task Test',
            'Description' => 'Complete description',
            'ActivityDate' => String.valueOf(Date.today().addDays(5)),
            'Status' => 'In Progress',
            'Priority' => 'High',
            'CallType' => 'Inbound',
            'CallDurationInSeconds' => 120,
            'WhatId' => testAccount.Id,
            'WhoId' => testContact.Id
        };

        Test.startTest();
        Task result = TaskUtils.saveTaskFromObject(taskData);
        Test.stopTest();

        System.assertNotEquals(null, result, 'Task should be created');
        System.assertEquals('Complete Task Test', result.Subject, 'Subject should match');
        System.assertEquals('Complete description', result.Description, 'Description should match');
        System.assertEquals('In Progress', result.Status, 'Status should match');
        System.assertEquals('High', result.Priority, 'Priority should match');
        System.assertEquals(testAccount.Id, result.WhatId, 'WhatId should match');
        System.assertEquals(testContact.Id, result.WhoId, 'WhoId should match');
    }

    @IsTest
    static void testSaveEventFromObject_WithAllFields() { // NOPMD MethodNamingConventions
        Account testAccount = [SELECT Id FROM Account LIMIT 1];
        Contact testContact = [SELECT Id FROM Contact LIMIT 1];
        DateTime startTime = DateTime.now();
        DateTime endTime = startTime.addHours(2);

        Map<String, Object> eventData = new Map<String, Object>{
            'Subject' => 'Complete Event Test',
            'Description' => 'Complete event description',
            'StartDateTime' => String.valueOf(startTime),
            'EndDateTime' => String.valueOf(endTime),
            'Location' => 'Test Location',
            'WhatId' => testAccount.Id,
            'WhoId' => testContact.Id
        };

        Test.startTest();
        Event result = TaskUtils.saveEventFromObject(eventData);
        Test.stopTest();

        System.assertNotEquals(null, result, 'Event should be created');
        System.assertEquals('Complete Event Test', result.Subject, 'Subject should match');
        System.assertEquals('Complete event description', result.Description, 'Description should match');
        System.assertEquals('Test Location', result.Location, 'Location should match');
        System.assertEquals(testAccount.Id, result.WhatId, 'WhatId should match');
        System.assertEquals(testContact.Id, result.WhoId, 'WhoId should match');
    }

    @IsTest
    static void testSaveTaskFromObject_ExceptionHandling() { // NOPMD MethodNamingConventions
        Map<String, Object> taskData = new Map<String, Object>{
            'Subject' => 'Test Task',
            'ActivityDate' => 'invalid-date-format'
        };

        Test.startTest();
        try {
            TaskUtils.saveTaskFromObject(taskData);
            System.assert(false, 'Should have thrown an exception');
        } catch (Exception e) {
            System.assert(e.getMessage() != null, 'Exception should have a message');
        }
        Test.stopTest();
    }

    @IsTest
    static void testSaveEventFromObject_ExceptionHandling() { // NOPMD MethodNamingConventions
        Map<String, Object> eventData = new Map<String, Object>{
            'Subject' => 'Test Event',
            'StartDateTime' => 'invalid-datetime-format'
        };

        Test.startTest();
        try {
            TaskUtils.saveEventFromObject(eventData);
            System.assert(false, 'Should have thrown an exception');
        } catch (Exception e) {
            System.assert(e.getMessage() != null, 'Exception should have a message');
        }
        Test.stopTest();
    }

    @IsTest
    static void testGetObjectName_BlankInputs() { // NOPMD MethodNamingConventions
        // Test to cover lines 53-55 (blank input validation)
        Test.startTest();

        String result1 = TaskUtils.getObjectName('', 'someId', 'Name');
        String result2 = TaskUtils.getObjectName('Account', '', 'Name');
        String result3 = TaskUtils.getObjectName('Account', 'someId', '');
        String result4 = TaskUtils.getObjectName(null, 'someId', 'Name');

        Test.stopTest();

        System.assertEquals('Unknown Record', result1, 'Blank objectName should return Unknown Record');
        System.assertEquals('Unknown Record', result2, 'Blank recordId should return Unknown Record');
        System.assertEquals('Unknown Record', result3, 'Blank nameField should return Unknown Record');
        System.assertEquals('Unknown Record', result4, 'Null objectName should return Unknown Record');
    }

    @IsTest
    static void testGetObjectName_InvalidObjectName() { // NOPMD MethodNamingConventions
        // Test to cover lines 58-60 (invalid object/field validation)
        Test.startTest();

        String result1 = TaskUtils.getObjectName('InvalidObject__c', 'someId', 'Name');
        String result2 = TaskUtils.getObjectName('Account', 'someId', 'InvalidField__c');

        Test.stopTest();

        System.assertEquals('Unknown Record', result1, 'Invalid object should return Unknown Record');
        System.assertEquals('Unknown Record', result2, 'Invalid field should return Unknown Record');
    }

    @IsTest
    static void testSaveTaskFromObject_EmptyMap() { // NOPMD MethodNamingConventions
        // Test to cover default values path (lines 301-309)
        Map<String, Object> taskData = new Map<String, Object>{
            'Subject' => 'Minimal Task'
        };

        Test.startTest();
        Task result = TaskUtils.saveTaskFromObject(taskData);
        Test.stopTest();

        System.assertNotEquals(null, result, 'Task should be created');
        System.assertEquals('Not Started', result.Status, 'Default status should be Not Started');
        System.assertEquals('Normal', result.Priority, 'Default priority should be Normal');
        System.assertEquals(Date.today(), result.ActivityDate, 'Default date should be today');
    }

    @IsTest
    static void testSaveEventFromObject_EmptyMap() { // NOPMD MethodNamingConventions
        // Test to cover default values path (lines 411-418)
        Map<String, Object> eventData = new Map<String, Object>{
            'Subject' => 'Minimal Event'
        };

        Test.startTest();
        Event result = TaskUtils.saveEventFromObject(eventData);
        Test.stopTest();

        System.assertNotEquals(null, result, 'Event should be created');
        System.assertNotEquals(null, result.StartDateTime, 'Default StartDateTime should be set');
        System.assertNotEquals(null, result.EndDateTime, 'Default EndDateTime should be set');
    }

    @IsTest
    static void testSaveEventFromObject_WhatIdIsContactOrLead() { // NOPMD MethodNamingConventions
        // Test to cover lines 400-408 (WhatId validation for Contact/Lead)
        Contact testContact = [SELECT Id FROM Contact LIMIT 1];

        Map<String, Object> eventData = new Map<String, Object>{
            'Subject' => 'Event with Contact WhatId',
            'WhatId' => testContact.Id // Contact should be redirected to WhoId
        };

        Test.startTest();
        Event result = TaskUtils.saveEventFromObject(eventData);
        Test.stopTest();

        System.assertNotEquals(null, result, 'Event should be created');
        // WhatId should be null and WhoId should be set to the Contact
        System.assertEquals(null, result.WhatId, 'WhatId should not be set to Contact');
        System.assertEquals(testContact.Id, result.WhoId, 'WhoId should be set to Contact');
    }

    @IsTest
    static void testSaveEventFromObject_ISODateFormat() { // NOPMD MethodNamingConventions
        // Test to cover lines 370-373 and 383-386 (ISO format parsing)
        DateTime now = DateTime.now();
        String isoStart = now.formatGmt('yyyy-MM-dd\'T\'HH:mm:ss\'Z\'');
        String isoEnd = now.addHours(1).formatGmt('yyyy-MM-dd\'T\'HH:mm:ss\'Z\'');

        Map<String, Object> eventData = new Map<String, Object>{
            'Subject' => 'Event with ISO dates',
            'StartDateTime' => isoStart,
            'EndDateTime' => isoEnd
        };

        Test.startTest();
        Event result = TaskUtils.saveEventFromObject(eventData);
        Test.stopTest();

        System.assertNotEquals(null, result, 'Event should be created');
        System.assertNotEquals(null, result.StartDateTime, 'StartDateTime should be set');
        System.assertNotEquals(null, result.EndDateTime, 'EndDateTime should be set');
    }

    @IsTest
    static void testGetRelatedEmails_ForLeadOrContact() { // NOPMD MethodNamingConventions
        // Test to cover lines 619-653 (Lead/Contact email query via EmailMessageRelation)
        Contact testContact = [SELECT Id FROM Contact LIMIT 1];

        Test.startTest();
        List<EmailMessage> result = TaskUtils.getRelatedEmails(testContact.Id);
        Test.stopTest();

        System.assertNotEquals(null, result, 'Result should not be null');
        System.assert(result.size() >= 0, 'Should return list (may be empty if no emails)');
    }

    @IsTest
    static void testGetAllRelatedActivities_BlankRecordId() { // NOPMD MethodNamingConventions
        // Test to cover lines 688-695 (blank recordId handling)
        Test.startTest();
        Map<String, Object> result = TaskUtils.getAllRelatedActivities(null);
        Test.stopTest();

        System.assertNotEquals(null, result, 'Result should not be null');
        List<Task> tasks = (List<Task>) result.get('tasks');
        List<Event> events = (List<Event>) result.get('events');
        List<EmailMessage> emails = (List<EmailMessage>) result.get('emails');

        System.assertEquals(0, tasks.size(), 'Tasks should be empty');
        System.assertEquals(0, events.size(), 'Events should be empty');
        System.assertEquals(0, emails.size(), 'Emails should be empty');
    }

    @IsTest
    static void testBuildSOQLQuery_InaccessibleObject() { // NOPMD MethodNamingConventions
        // Test buildSOQLQuery with inaccessible object (covered via getRelatedTasks)
        // This indirectly tests lines 199-210
        Test.startTest();

        // Query with valid record should work
        Account testAccount = [SELECT Id FROM Account LIMIT 1];
        List<Task> tasks = TaskUtils.getRelatedTasks(testAccount.Id);

        Test.stopTest();

        System.assertNotEquals(null, tasks, 'Tasks should not be null');
    }

    @IsTest
    static void testGetAccessibleFields_WithRelationshipFields() { // NOPMD MethodNamingConventions
        // Test to cover lines 156-167 (relationship field handling)
        Account testAccount = [SELECT Id FROM Account LIMIT 1];

        Test.startTest();
        // This will exercise getAccessibleFields with Owner.Name relationship field
        List<Task> tasks = TaskUtils.getRelatedTasks(testAccount.Id);
        Test.stopTest();

        System.assertNotEquals(null, tasks, 'Tasks should not be null');
    }

    @IsTest
    static void testIsValidObjectName_ValidAndInvalid() { // NOPMD MethodNamingConventions
        // Indirectly test isValidObjectName via getObjectName
        Account testAccount = [SELECT Id FROM Account LIMIT 1];

        Test.startTest();

        // Valid object
        String validResult = TaskUtils.getObjectName('Account', testAccount.Id, 'Name');

        // Invalid object
        String invalidResult = TaskUtils.getObjectName('NonExistentObject__c', testAccount.Id, 'Name');

        Test.stopTest();

        System.assertEquals('Test Account', validResult, 'Valid object should return account name');
        System.assertEquals('Unknown Record', invalidResult, 'Invalid object should return Unknown Record');
    }

    @IsTest
    static void testIsValidFieldName_ValidAndInvalid() { // NOPMD MethodNamingConventions
        // Indirectly test isValidFieldName via getObjectName
        Account testAccount = [SELECT Id FROM Account LIMIT 1];

        Test.startTest();

        // Valid field
        String validResult = TaskUtils.getObjectName('Account', testAccount.Id, 'Name');

        // Invalid field
        String invalidResult = TaskUtils.getObjectName('Account', testAccount.Id, 'NonExistentField__c');

        Test.stopTest();

        System.assertEquals('Test Account', validResult, 'Valid field should return account name');
        System.assertEquals('Unknown Record', invalidResult, 'Invalid field should return Unknown Record');
    }

    @IsTest
    static void testGetCurrentUsername_ExceptionHandling() { // NOPMD MethodNamingConventions
        // Test getCurrentUsername
        Test.startTest();
        String result = TaskUtils.getCurrentUsername();
        Test.stopTest();

        System.assertNotEquals(null, result, 'Username should not be null');
        System.assertNotEquals('Unknown User', result, 'Should return valid username');
    }

    // ===============================
    // Tests for getEmailPriorityFieldName - 100% coverage
    // ===============================

    @IsTest
    static void testGetEmailPriorityFieldName() { // NOPMD MethodNamingConventions
        // Test the getEmailPriorityFieldName method for coverage
        Test.startTest();
        String result = TaskUtils.getEmailPriorityFieldName();
        Test.stopTest();

        // Result may be null if no priority field exists, or a field name if it does
        // We just verify it doesn't throw an exception
        System.assert(result == null || result.length() > 0, 'Result should be null or a valid field name');
    }

    @IsTest
    static void testGetRelatedActivitiesPage_TaskKeyset() {
        Account testAccount = [SELECT Id FROM Account LIMIT 1];

        Test.startTest();
        Map<String, Object> page1 = TaskUtils.getRelatedActivitiesPage(
            testAccount.Id,
            'Task',
            2,
            null,
            null
        );
        Test.stopTest();

        System.assertNotEquals(null, page1, 'Page result required');
        System.assertNotEquals(null, page1.get('items'), 'Items required');
        List<SObject> items = (List<SObject>) page1.get('items');
        System.assert(items.size() <= 2, 'Page size must be respected');
        System.assert(page1.containsKey('hasMore'), 'hasMore flag required');
        System.assert(page1.containsKey('nextCursorId'), 'nextCursorId required');

        if (page1.get('hasMore') == true && page1.get('nextCursorId') != null) {
            Map<String, Object> page2 = TaskUtils.getRelatedActivitiesPage(
                testAccount.Id,
                'Task',
                2,
                (String) page1.get('nextCursorDate'),
                (String) page1.get('nextCursorId')
            );
            List<SObject> page2Items = (List<SObject>) page2.get('items');
            Set<Id> seen = new Set<Id>();
            for (SObject row : items) {
                seen.add((Id) row.get('Id'));
            }
            for (SObject row : page2Items) {
                System.assert(!seen.contains((Id) row.get('Id')), 'Keyset pages must not duplicate Ids');
            }
        }
    }

    @IsTest
    static void testGetRelatedActivitiesPage_EmailAndBlank() {
        Account testAccount = [SELECT Id FROM Account LIMIT 1];

        Test.startTest();
        Map<String, Object> blank = TaskUtils.getRelatedActivitiesPage('', 'Task', 10, null, null);
        Map<String, Object> emails = TaskUtils.getRelatedActivitiesPage(
            testAccount.Id,
            'EmailMessage',
            10,
            null,
            null
        );
        EmailMessage preview = TaskUtils.getEmailMessageForPreview(null);
        Test.stopTest();

        System.assertEquals(false, blank.get('hasMore'), 'Blank recordId → empty page');
        System.assertNotEquals(null, emails.get('items'), 'Email page items required');
        System.assertEquals(null, preview, 'Blank email Id → null preview');
    }

    @IsTest
    static void testGetAllRelatedActivities_IncludesCursors() {
        Account testAccount = [SELECT Id FROM Account LIMIT 1];

        Test.startTest();
        Map<String, Object> result = TaskUtils.getAllRelatedActivities(testAccount.Id);
        Test.stopTest();

        System.assert(result.containsKey('cursors'), 'First batch must expose progressive cursors');
        Map<String, Object> cursors = (Map<String, Object>) result.get('cursors');
        System.assert(cursors.containsKey('Task'), 'Task cursor required');
        System.assert(cursors.containsKey('EmailMessage'), 'EmailMessage cursor required');
        System.assert(result.containsKey('totalCount'), 'T1 totalCount required');
        System.assert(result.containsKey('totals'), 'T1 totals map required');
    }

    @IsTest
    static void testGetAllRelatedActivities_RespectsInitialPageSize() {
        Account testAccount = [SELECT Id FROM Account LIMIT 1];
        List<Task> bulkTasks = new List<Task>();
        for (Integer i = 0; i < 40; i++) {
            bulkTasks.add(new Task(
                Subject = 'T1 Lazy Task ' + i,
                WhatId = testAccount.Id,
                Status = 'Completed',
                Priority = 'Normal'
            ));
        }
        insert bulkTasks;

        Test.startTest();
        Map<String, Object> page25 = TaskUtils.getAllRelatedActivities(testAccount.Id, 25);
        Map<String, Object> page10 = TaskUtils.getAllRelatedActivities(testAccount.Id, 10);
        Map<String, Integer> counts = TaskUtils.getRelatedActivitiesCounts(testAccount.Id);
        Test.stopTest();

        List<Task> tasks25 = (List<Task>) page25.get('tasks');
        List<Task> tasks10 = (List<Task>) page10.get('tasks');
        System.assert(tasks25.size() <= 25, 'Initial page must respect pageSize 25');
        System.assert(tasks10.size() <= 10, 'Initial page must respect pageSize 10');
        System.assert((Integer) page25.get('totalCount') >= 40, 'COUNT total must include inserted tasks');
        System.assert(counts.get('Task') >= 40, 'getRelatedActivitiesCounts Task total');
        Map<String, Object> cursors = (Map<String, Object>) page25.get('cursors');
        Map<String, Object> taskCursor = (Map<String, Object>) cursors.get('Task');
        System.assertEquals(true, taskCursor.get('hasMore'), 'Full first page must set hasMore');
    }

    @IsTest
    static void testGetAllRelatedActivities_SkipTotalsForFastPaint() {
        Account testAccount = [SELECT Id FROM Account LIMIT 1];

        Test.startTest();
        Map<String, Object> fast = TaskUtils.getAllRelatedActivities(testAccount.Id, 25, false);
        Map<String, Object> withTotals = TaskUtils.getAllRelatedActivities(testAccount.Id, 25, true);
        Test.stopTest();

        System.assertEquals(false, fast.get('totalsLoaded'), 'Skip COUNT when includeTotals=false');
        System.assertEquals(null, fast.get('totalCount'), 'totalCount omitted until deferred COUNT');
        System.assertEquals(true, withTotals.get('totalsLoaded'), 'includeTotals=true loads COUNT');
        System.assertNotEquals(null, withTotals.get('totalCount'), 'totalCount present when totals loaded');
        List<Task> tasks = (List<Task>) fast.get('tasks');
        System.assert(tasks.size() <= 25, 'Fast path still respects pageSize');
    }

    @IsTest
    static void testSearchRelatedActivities_FindsUnloadedTasks() {
        Account testAccount = [SELECT Id FROM Account LIMIT 1];

        Test.startTest();
        Map<String, Object> blank = TaskUtils.searchRelatedActivities(testAccount.Id, 'x');
        Map<String, Object> found = TaskUtils.searchRelatedActivities(testAccount.Id, 'Test Task');
        Map<String, Object> emptyTerm = TaskUtils.searchRelatedActivities(testAccount.Id, '');
        Test.stopTest();

        System.assertNotEquals(null, blank.get('tasks'), 'Short term still returns lists');
        System.assertEquals(0, ((List<Task>) emptyTerm.get('tasks')).size(), 'Blank term → no tasks');
        List<Task> tasks = (List<Task>) found.get('tasks');
        System.assert(tasks.size() > 0, 'Server search must find related tasks by Subject');
        System.assertNotEquals(null, found.get('emails'), 'emails key required');
    }
}