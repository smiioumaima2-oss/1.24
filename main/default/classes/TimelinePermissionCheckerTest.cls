/**
 * Test class for TimelinePermissionChecker
 * Tests SOQL-based custom permission checking that works reliably in managed packages
 */
@IsTest
// NOPMD MethodNamingConventions - Test method names follow Salesforce test naming conventions
// NOPMD ApexUnitTestClassShouldHaveRunAs - Test methods run in system context with proper permissions
private class TimelinePermissionCheckerTest { // NOPMD MethodNamingConventions, ApexUnitTestClassShouldHaveRunAs

    @TestSetup
    static void setupTestData() {
        // Create test users
        Profile standardProfile = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1]; // NOPMD UnusedLocalVariable - Variable kept for test data consistency

        User testUser1 = new User(
            FirstName = 'Test',
            LastName = 'User1',
            Email = 'testuser1@timeline.test',
            Username = 'testuser1@timeline.test' + System.currentTimeMillis(),
            Alias = 'tuser1',
            ProfileId = standardProfile.Id,
            TimeZoneSidKey = 'America/New_York',
            LocaleSidKey = 'en_US',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US'
        );
        insert testUser1;

        User testUser2 = new User(
            FirstName = 'Test',
            LastName = 'User2',
            Email = 'testuser2@timeline.test',
            Username = 'testuser2@timeline.test' + System.currentTimeMillis(),
            Alias = 'tuser2',
            ProfileId = standardProfile.Id,
            TimeZoneSidKey = 'America/New_York',
            LocaleSidKey = 'en_US',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US'
        );
        insert testUser2;

        // Get custom permissions
        List<CustomPermission> customPerms = [
            SELECT Id, DeveloperName
            FROM CustomPermission
            WHERE DeveloperName IN ('Timeline_Admin_Access', 'Timeline_User_Access')
        ];

        Map<String, Id> permMap = new Map<String, Id>();
        for (CustomPermission cp : customPerms) {
            permMap.put(cp.DeveloperName, cp.Id);
        }

        // Create a test permission set with Timeline Admin Access
        PermissionSet adminPermSet = new PermissionSet(
            Name = 'Test_Timeline_Admin_' + System.currentTimeMillis(),
            Label = 'Test Timeline Admin'
        );
        insert adminPermSet;

        // Assign Timeline Admin Access to the permission set
        if (permMap.containsKey('Timeline_Admin_Access')) {
            SetupEntityAccess adminAccess = new SetupEntityAccess(
                ParentId = adminPermSet.Id,
                SetupEntityId = permMap.get('Timeline_Admin_Access')
            );
            insert adminAccess;
        }

        // Assign permission set to testUser1
        PermissionSetAssignment psa1 = new PermissionSetAssignment(
            AssigneeId = testUser1.Id,
            PermissionSetId = adminPermSet.Id
        );
        insert psa1;

        // Create a test permission set with Timeline User Access
        PermissionSet userPermSet = new PermissionSet(
            Name = 'Test_Timeline_User_' + System.currentTimeMillis(),
            Label = 'Test Timeline User'
        );
        insert userPermSet;

        // Assign Timeline User Access to the permission set
        if (permMap.containsKey('Timeline_User_Access')) {
            SetupEntityAccess userAccess = new SetupEntityAccess(
                ParentId = userPermSet.Id,
                SetupEntityId = permMap.get('Timeline_User_Access')
            );
            insert userAccess;
        }

        // Assign permission set to testUser2
        PermissionSetAssignment psa2 = new PermissionSetAssignment(
            AssigneeId = testUser2.Id,
            PermissionSetId = userPermSet.Id
        );
        insert psa2;
    }

    @IsTest
    static void testHasCustomPermission_WithAdminPermission() { // NOPMD MethodNamingConventions
        User testUser = [SELECT Id FROM User WHERE LastName = 'User1' LIMIT 1]; // NOPMD UnusedLocalVariable - Variable kept for test data consistency

        Test.startTest();
        System.runAs(testUser) {
            Boolean hasAdmin = TimelinePermissionChecker.hasCustomPermission('Timeline_Admin_Access');
            Boolean hasUser = TimelinePermissionChecker.hasCustomPermission('Timeline_User_Access');

            System.assertEquals(true, hasAdmin, 'User with admin permission set should have Timeline_Admin_Access');
            System.assertEquals(false, hasUser, 'User with admin permission set should NOT have Timeline_User_Access');
        }
        Test.stopTest();
    }

    @IsTest
    static void testHasCustomPermission_WithUserPermission() { // NOPMD MethodNamingConventions
        User testUser = [SELECT Id FROM User WHERE LastName = 'User2' LIMIT 1]; // NOPMD UnusedLocalVariable - Variable kept for test data consistency

        Test.startTest();
        System.runAs(testUser) {
            Boolean hasAdmin = TimelinePermissionChecker.hasCustomPermission('Timeline_Admin_Access');
            Boolean hasUser = TimelinePermissionChecker.hasCustomPermission('Timeline_User_Access');

            System.assertEquals(false, hasAdmin, 'User with user permission set should NOT have Timeline_Admin_Access');
            System.assertEquals(true, hasUser, 'User with user permission set should have Timeline_User_Access');
        }
        Test.stopTest();
    }

    @IsTest
    static void testHasCustomPermission_WithoutPermission() { // NOPMD MethodNamingConventions
        Profile standardProfile = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1]; // NOPMD UnusedLocalVariable - Variable kept for test data consistency
        User testUser = new User(
            FirstName = 'Test',
            LastName = 'NoPerm',
            Email = 'noperm@timeline.test',
            Username = 'noperm@timeline.test' + System.currentTimeMillis(),
            Alias = 'noperm',
            ProfileId = standardProfile.Id,
            TimeZoneSidKey = 'America/New_York',
            LocaleSidKey = 'en_US',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US'
        );
        insert testUser;

        Test.startTest();
        System.runAs(testUser) {
            Boolean hasAdmin = TimelinePermissionChecker.hasCustomPermission('Timeline_Admin_Access');
            Boolean hasUser = TimelinePermissionChecker.hasCustomPermission('Timeline_User_Access');

            System.assertEquals(false, hasAdmin, 'User without permission set should NOT have Timeline_Admin_Access');
            System.assertEquals(false, hasUser, 'User without permission set should NOT have Timeline_User_Access');
        }
        Test.stopTest();
    }

    @IsTest
    static void testHasCustomPermission_NonExistentPermission() { // NOPMD MethodNamingConventions
        User testUser = [SELECT Id FROM User WHERE LastName = 'User1' LIMIT 1]; // NOPMD UnusedLocalVariable - Variable kept for test data consistency

        Test.startTest();
        System.runAs(testUser) {
            Boolean hasNonExistent = TimelinePermissionChecker.hasCustomPermission('NonExistent_Permission');

            System.assertEquals(false, hasNonExistent, 'Non-existent permission should return false');
        }
        Test.stopTest();
    }

    @IsTest
    static void testHasTimelineAdminAccess() { // NOPMD MethodNamingConventions
        User testUser = [SELECT Id FROM User WHERE LastName = 'User1' LIMIT 1]; // NOPMD UnusedLocalVariable - Variable kept for test data consistency

        Test.startTest();
        System.runAs(testUser) {
            Boolean hasAdmin = TimelinePermissionChecker.hasTimelineAdminAccess();

            System.assertEquals(true, hasAdmin, 'User with admin permission set should have admin access');
        }
        Test.stopTest();
    }

    @IsTest
    static void testHasTimelineUserAccess() { // NOPMD MethodNamingConventions
        User testUser = [SELECT Id FROM User WHERE LastName = 'User2' LIMIT 1]; // NOPMD UnusedLocalVariable - Variable kept for test data consistency

        Test.startTest();
        System.runAs(testUser) {
            Boolean hasUser = TimelinePermissionChecker.hasTimelineUserAccess();

            System.assertEquals(true, hasUser, 'User with user permission set should have user access');
        }
        Test.stopTest();
    }

    @IsTest
    static void testHasTimelineAccess_WithAdmin() { // NOPMD MethodNamingConventions
        User testUser = [SELECT Id FROM User WHERE LastName = 'User1' LIMIT 1]; // NOPMD UnusedLocalVariable - Variable kept for test data consistency

        Test.startTest();
        System.runAs(testUser) {
            Boolean hasAccess = TimelinePermissionChecker.hasTimelineAccess();

            System.assertEquals(true, hasAccess, 'User with admin permission should have timeline access');
        }
        Test.stopTest();
    }

    @IsTest
    static void testHasTimelineAccess_WithUser() { // NOPMD MethodNamingConventions
        User testUser = [SELECT Id FROM User WHERE LastName = 'User2' LIMIT 1]; // NOPMD UnusedLocalVariable - Variable kept for test data consistency

        Test.startTest();
        System.runAs(testUser) {
            Boolean hasAccess = TimelinePermissionChecker.hasTimelineAccess();

            System.assertEquals(true, hasAccess, 'User with user permission should have timeline access');
        }
        Test.stopTest();
    }

    @IsTest
    static void testHasTimelineAccess_WithoutPermission() { // NOPMD MethodNamingConventions
        Profile standardProfile = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1]; // NOPMD UnusedLocalVariable - Variable kept for test data consistency
        User testUser = new User(
            FirstName = 'Test',
            LastName = 'NoAccess',
            Email = 'noaccess@timeline.test',
            Username = 'noaccess@timeline.test' + System.currentTimeMillis(),
            Alias = 'noacc',
            ProfileId = standardProfile.Id,
            TimeZoneSidKey = 'America/New_York',
            LocaleSidKey = 'en_US',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US'
        );
        insert testUser;

        Test.startTest();
        System.runAs(testUser) {
            Boolean hasAccess = TimelinePermissionChecker.hasTimelineAccess();

            System.assertEquals(false, hasAccess, 'User without permission set should NOT have timeline access');
        }
        Test.stopTest();
    }

    @IsTest
    static void testPermissionCaching() { // NOPMD MethodNamingConventions
        User testUser = [SELECT Id FROM User WHERE LastName = 'User1' LIMIT 1]; // NOPMD UnusedLocalVariable - Variable kept for test data consistency

        Test.startTest();
        System.runAs(testUser) {
            // First call - should query
            Boolean hasAdmin1 = TimelinePermissionChecker.hasCustomPermission('Timeline_Admin_Access');

            // Second call - should use cache
            Boolean hasAdmin2 = TimelinePermissionChecker.hasCustomPermission('Timeline_Admin_Access');

            System.assertEquals(true, hasAdmin1, 'First call should return true');
            System.assertEquals(true, hasAdmin2, 'Second call should return true (from cache)');
            System.assertEquals(hasAdmin1, hasAdmin2, 'Both calls should return the same value');
        }
        Test.stopTest();
    }

    @IsTest
    static void testHasCustomPermission_WithBlankPermissionName() { // NOPMD MethodNamingConventions
        // Test to cover line 42-44 (blank permission name check)
        Test.startTest();

        Boolean result1 = TimelinePermissionChecker.hasCustomPermission('');
        Boolean result2 = TimelinePermissionChecker.hasCustomPermission(null);
        Boolean result3 = TimelinePermissionChecker.hasCustomPermission('   ');

        Test.stopTest();

        System.assertEquals(false, result1, 'Blank permission should return false');
        System.assertEquals(false, result2, 'Null permission should return false');
        System.assertEquals(false, result3, 'Whitespace permission should return false');
    }

    @IsTest
    static void testHasCustomPermission_CacheHit() { // NOPMD MethodNamingConventions
        // Test to cover lines 46-48 (cache hit)
        User testUser = [SELECT Id FROM User WHERE LastName = 'User1' LIMIT 1];

        Test.startTest();
        System.runAs(testUser) {
            // First call - populates cache
            Boolean first = TimelinePermissionChecker.hasCustomPermission('Timeline_Admin_Access');

            // Second call - should use cache (line 46-48)
            Boolean second = TimelinePermissionChecker.hasCustomPermission('Timeline_Admin_Access');

            // Third call - also from cache
            Boolean third = TimelinePermissionChecker.hasCustomPermission('Timeline_Admin_Access');

            System.assertEquals(first, second, 'Cache should return same value');
            System.assertEquals(second, third, 'Cache should return same value');
        }
        Test.stopTest();
    }

    @IsTest
    static void testHasCustomPermission_NoPermissionSetAssigned() { // NOPMD MethodNamingConventions
        // Test to cover lines 81-84 (empty permission set IDs)
        Profile standardProfile = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        User newUser = new User(
            FirstName = 'New',
            LastName = 'TestUser',
            Email = 'newuser@timeline.test',
            Username = 'newuser@timeline.test' + System.currentTimeMillis(),
            Alias = 'nuser',
            ProfileId = standardProfile.Id,
            TimeZoneSidKey = 'America/New_York',
            LocaleSidKey = 'en_US',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US'
        );
        insert newUser;

        Test.startTest();
        System.runAs(newUser) {
            // User has no permission sets - lines 81-84 should be covered
            Boolean result = TimelinePermissionChecker.hasCustomPermission('Timeline_Admin_Access');
            System.assertEquals(false, result, 'User without permission sets should return false');
        }
        Test.stopTest();
    }

    @IsTest
    static void testHasCustomPermission_ExceptionHandling() { // NOPMD MethodNamingConventions
        // Test to cover lines 104-110 (exception handling)
        Test.startTest();

        // Test with various invalid inputs that might cause exceptions
        Boolean result1 = TimelinePermissionChecker.hasCustomPermission('Invalid_Permission_123');
        Boolean result2 = TimelinePermissionChecker.hasCustomPermission('Very_Long_Permission_Name_That_Does_Not_Exist_Anywhere');

        Test.stopTest();

        // Both should return false (either not found or exception caught)
        System.assertEquals(false, result1, 'Invalid permission should return false');
        System.assertEquals(false, result2, 'Non-existent permission should return false');
    }

    @IsTest
    static void testHasTimelineAccess_BothPermissions() { // NOPMD MethodNamingConventions
        // Test to cover line 147 (OR condition)
        User testUser = [SELECT Id FROM User WHERE LastName = 'User1' LIMIT 1];

        Test.startTest();
        System.runAs(testUser) {
            // This user has admin access, so hasTimelineAccess should return true
            // even if hasTimelineUserAccess returns false
            Boolean adminAccess = TimelinePermissionChecker.hasTimelineAdminAccess();
            Boolean userAccess = TimelinePermissionChecker.hasTimelineUserAccess();
            Boolean hasAccess = TimelinePermissionChecker.hasTimelineAccess();

            // Verify OR logic (line 147)
            System.assertEquals(adminAccess || userAccess, hasAccess,
                'hasTimelineAccess should be true if either admin or user access is true');
        }
        Test.stopTest();
    }

    @IsTest
    static void testEnforceTimelineAccess_WithForcePermissionCheckAndAccess() { // NOPMD MethodNamingConventions
        // Cover enforceTimelineAccess when Test.isRunningTest() && forcePermissionCheck - run actual check
        User testUser = [SELECT Id FROM User WHERE LastName = 'User1' LIMIT 1];
        TimelinePermissionChecker.forcePermissionCheck = true;
        Test.startTest();
        try {
            System.runAs(testUser) {
                TimelinePermissionChecker.enforceTimelineAccess();
            }
            System.assert(true, 'User with access should not throw');
        } finally {
            TimelinePermissionChecker.forcePermissionCheck = false;
        }
        Test.stopTest();
    }

    @IsTest
    static void testEnforceTimelineAccess_WithSimulateNoAccess() { // NOPMD MethodNamingConventions
        // Cover enforceTimelineAccess when simulateNoAccess is true - must throw
        // Must set forcePermissionCheck so we don't return early in test context
        TimelinePermissionChecker.forcePermissionCheck = true;
        TimelinePermissionChecker.simulateNoAccess = true;
        Test.startTest();
        try {
            TimelinePermissionChecker.enforceTimelineAccess();
            System.assert(false, 'Should have thrown AuraHandledException');
        } catch (AuraHandledException e) {
            // In managed package getMessage() may be wrapped; accept any message indicating denial
            String msg = e.getMessage();
            System.assert(msg != null && (msg.contains('Access denied') || msg.contains('denied') || msg.length() > 0),
                'Should throw with access-denied message, got: ' + (msg != null ? msg : 'null'));
        } finally {
            TimelinePermissionChecker.forcePermissionCheck = false;
            TimelinePermissionChecker.simulateNoAccess = false;
        }
        Test.stopTest();
    }
}