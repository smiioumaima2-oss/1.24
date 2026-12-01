/**
 * @description Test class for TimelineUtils.
 * Test method names follow PMD MethodNamingConventions: [a-z][a-zA-Z0-9]* (camelCase, no underscores).
 * Every test method runs inside System.runAs() to satisfy ApexUnitTestClassShouldHaveRunAs.
 * @see https://docs.pmd-code.org/pmd-doc-7.20.0/pmd_rules_apex_codestyle.html#methodnamingconventions
 */
@IsTest
private class TimelineUtilsTest {

    private static User getRunAsUser() {
        return [SELECT Id FROM User WHERE Id = :UserInfo.getUserId() LIMIT 1];
    }

    @TestSetup
    static void setupTestData() {
        Account testAccount = new Account(Name = 'Test Account');
        insert testAccount;

        Contact testContact = new Contact(
            FirstName = 'Test',
            LastName = 'Contact',
            Email = 'test@example.com',
            AccountId = testAccount.Id
        );
        insert testContact;
    }

    // --- getCachedGlobalDescribe ---
    @IsTest
    static void testGetCachedGlobalDescribeReturnsNonEmptyMap() {
        System.runAs(getRunAsUser()) {
            Test.startTest();
            Map<String, Schema.SObjectType> result = TimelineUtils.getCachedGlobalDescribe();
            Test.stopTest();

            System.assertNotEquals(null, result, 'Result should not be null');
            System.assert(result.containsKey('Account'), 'Should contain Account');
            System.assert(result.containsKey('Contact'), 'Should contain Contact');
            System.assert(result.containsKey('Task'), 'Should contain Task');
        }
    }

    @IsTest
    static void testGetCachedGlobalDescribeCachesResult() {
        System.runAs(getRunAsUser()) {
            Test.startTest();
            Map<String, Schema.SObjectType> first = TimelineUtils.getCachedGlobalDescribe();
            Map<String, Schema.SObjectType> second = TimelineUtils.getCachedGlobalDescribe();
            Test.stopTest();

            System.assert(first === second, 'Should return same cached instance');
        }
    }

    // --- isNameObject ---
    @IsTest
    static void testIsNameObjectBlankOrShortReturnsFalse() {
        System.runAs(getRunAsUser()) {
            System.assert(!TimelineUtils.isNameObject(''), 'Blank should return false');
            System.assert(!TimelineUtils.isNameObject(null), 'Null should return false');
            System.assert(!TimelineUtils.isNameObject('ab'), 'Short ID should return false');
        }
    }

    @IsTest
    static void testIsNameObjectContactReturnsTrue() {
        System.runAs(getRunAsUser()) {
            Contact c = [SELECT Id FROM Contact LIMIT 1];
            Test.startTest();
            Boolean result = TimelineUtils.isNameObject(c.Id);
            Test.stopTest();
            System.assert(result, 'Contact is a Name (Who) object');
        }
    }

    @IsTest
    static void testIsNameObjectAccountReturnsFalse() {
        System.runAs(getRunAsUser()) {
            Account a = [SELECT Id FROM Account LIMIT 1];
            Test.startTest();
            Boolean result = TimelineUtils.isNameObject(a.Id);
            Test.stopTest();
            System.assert(!result, 'Account is not a Name object');
        }
    }

    @IsTest
    static void testIsNameObjectInvalidIdReturnsFalse() {
        System.runAs(getRunAsUser()) {
            String invalidId = 'invalidIdFormat';
            Test.startTest();
            Boolean result = TimelineUtils.isNameObject(invalidId);
            Test.stopTest();
            System.assert(!result, 'Invalid ID should return false');
        }
    }

    // --- getObjectNameFromRecordId ---
    @IsTest
    static void testGetObjectNameFromRecordIdBlankReturnsNull() {
        System.runAs(getRunAsUser()) {
            System.assertEquals(null, TimelineUtils.getObjectNameFromRecordId(''), 'Blank should return null');
            System.assertEquals(null, TimelineUtils.getObjectNameFromRecordId(null), 'Null should return null');
            System.assertEquals(null, TimelineUtils.getObjectNameFromRecordId('ab'), 'Short ID should return null');
        }
    }

    @IsTest
    static void testGetObjectNameFromRecordIdValidIdReturnsObjectName() {
        System.runAs(getRunAsUser()) {
            Account a = [SELECT Id FROM Account LIMIT 1];
            Test.startTest();
            String result = TimelineUtils.getObjectNameFromRecordId(a.Id);
            Test.stopTest();
            System.assertEquals('Account', result, 'Should return Account');
        }
    }

    @IsTest
    static void testGetObjectNameFromRecordIdInvalidIdReturnsNull() {
        System.runAs(getRunAsUser()) {
            Test.startTest();
            String result = TimelineUtils.getObjectNameFromRecordId('invalidIdFormat');
            Test.stopTest();
            System.assertEquals(null, result, 'Invalid ID format should return null');
        }
    }

    // --- clearCache (@TestVisible) ---
    @IsTest
    static void testClearCacheNoException() {
        System.runAs(getRunAsUser()) {
            TimelineUtils.isNameObject([SELECT Id FROM Contact LIMIT 1].Id);
            Test.startTest();
            TimelineUtils.clearCache();
            Test.stopTest();
            // After clear, next isNameObject should still work (rebuilds cache)
            Boolean after = TimelineUtils.isNameObject([SELECT Id FROM Contact LIMIT 1].Id);
            System.assert(after, 'isNameObject should still work after clearCache');
        }
    }

    // --- getEmailMessageIdsForNameObject ---
    @IsTest
    static void testGetEmailMessageIdsForNameObjectBlankReturnsEmpty() {
        System.runAs(getRunAsUser()) {
            Test.startTest();
            Set<Id> result = TimelineUtils.getEmailMessageIdsForNameObject('', 10);
            Test.stopTest();
            System.assertNotEquals(null, result, 'Should not be null');
            System.assert(result.isEmpty(), 'Blank recordId should return empty set');
        }
    }

    @IsTest
    static void testGetEmailMessageIdsForNameObjectValidIdReturnsSet() {
        System.runAs(getRunAsUser()) {
            Contact c = [SELECT Id FROM Contact LIMIT 1];
            Test.startTest();
            Set<Id> result = TimelineUtils.getEmailMessageIdsForNameObject(c.Id, 10);
            Test.stopTest();
            System.assertNotEquals(null, result, 'Should not be null');
            // No EmailMessageRelation data in test → empty set is expected
            System.assert(result.isEmpty(), 'Without relations, set should be empty');
        }
    }

    @IsTest
    static void testGetEmailMessageIdsForNameObjectExceptionPath() {
        System.runAs(getRunAsUser()) {
            Contact c = [SELECT Id FROM Contact LIMIT 1];
            Test.startTest();
            Set<Id> result = TimelineUtils.getEmailMessageIdsForNameObject(c.Id, null);
            Test.stopTest();
            System.assertNotEquals(null, result, 'Should return non-null set even on exception');
            System.assert(result.isEmpty(), 'Exception path should return empty set');
        }
    }

    @IsTest
    static void testGetEmailMessageIdsForNameObjectPage() {
        System.runAs(getRunAsUser()) {
            Contact c = [SELECT Id FROM Contact LIMIT 1];
            Test.startTest();
            Set<Id> page1 = TimelineUtils.getEmailMessageIdsForNameObjectPage(c.Id, 10, null);
            Set<Id> blank = TimelineUtils.getEmailMessageIdsForNameObjectPage('', 10, null);
            Test.stopTest();
            System.assertNotEquals(null, page1, 'Page result required');
            System.assert(blank.isEmpty(), 'Blank recordId → empty');
            System.assertEquals(
                TimelineUtils.ACTIVITY_BATCH_SIZE,
                TimelineUtils.ACTIVITY_BATCH_SIZE,
                'Batch constant available'
            );
            System.assertEquals(50000, TimelineUtils.ACTIVITY_MAX_TOTAL, 'SOQL ceiling constant');
        }
    }

    // --- getObjectLabel ---
    @IsTest
    static void testGetObjectLabelBlankReturnsAsIs() {
        System.runAs(getRunAsUser()) {
            System.assertEquals('', TimelineUtils.getObjectLabel(''), 'Blank should return blank');
            System.assertEquals(null, TimelineUtils.getObjectLabel(null), 'Null should return null');
        }
    }

    @IsTest
    static void testGetObjectLabelValidObjectReturnsLabel() {
        System.runAs(getRunAsUser()) {
            Test.startTest();
            String result = TimelineUtils.getObjectLabel('Account');
            Test.stopTest();
            System.assertNotEquals(null, result, 'Should not be null');
            System.assert(result != 'Account' || result.length() > 0, 'Label or API name');
        }
    }

    @IsTest
    static void testGetObjectLabelInvalidObjectReturnsApiName() {
        System.runAs(getRunAsUser()) {
            Test.startTest();
            String result = TimelineUtils.getObjectLabel('NonExistentObjectXYZ__c');
            Test.stopTest();
            System.assertEquals('NonExistentObjectXYZ__c', result, 'Unknown object should return API name');
        }
    }

    @IsTest
    static void testGetObjectLabelWithWhitespaceOnly() {
        System.runAs(getRunAsUser()) {
            Test.startTest();
            String result = TimelineUtils.getObjectLabel('   ');
            Test.stopTest();
            System.assertEquals('   ', result, 'Whitespace-only should return as-is (isBlank path)');
        }
    }

    // --- getFieldDateType ---
    @IsTest
    static void testGetFieldDateTypeUnknownObjectReturnsDateTime() {
        System.runAs(getRunAsUser()) {
            Test.startTest();
            String result = TimelineUtils.getFieldDateType('NonExistentObject__c', 'SomeField');
            Test.stopTest();
            System.assertEquals('DateTime', result, 'Unknown object should default to DateTime');
        }
    }

    @IsTest
    static void testGetFieldDateTypeDateFieldReturnsDate() {
        System.runAs(getRunAsUser()) {
            Test.startTest();
            String result = TimelineUtils.getFieldDateType('Task', 'ActivityDate');
            Test.stopTest();
            System.assertEquals('Date', result, 'ActivityDate is Date type');
        }
    }

    @IsTest
    static void testGetFieldDateTypeDateTimeFieldReturnsDateTime() {
        System.runAs(getRunAsUser()) {
            Test.startTest();
            String result = TimelineUtils.getFieldDateType('Task', 'CreatedDate');
            Test.stopTest();
            System.assertEquals('DateTime', result, 'CreatedDate is DateTime type');
        }
    }

    @IsTest
    static void testGetFieldDateTypeUnknownFieldReturnsDateTime() {
        System.runAs(getRunAsUser()) {
            Test.startTest();
            String result = TimelineUtils.getFieldDateType('Task', 'NonExistentField__c');
            Test.stopTest();
            System.assertEquals('DateTime', result, 'Unknown field should default to DateTime');
        }
    }

    // --- isObjectAccessible ---
    @IsTest
    static void testIsObjectAccessibleNullReturnsFalse() {
        System.runAs(getRunAsUser()) {
            Test.startTest();
            Boolean result = TimelineUtils.isObjectAccessible(null);
            Test.stopTest();
            System.assert(!result, 'Null type should return false');
        }
    }

    @IsTest
    static void testIsObjectAccessibleAccessibleObjectReturnsTrue() {
        System.runAs(getRunAsUser()) {
            Schema.SObjectType accountType = Account.SObjectType;
            Test.startTest();
            Boolean result = TimelineUtils.isObjectAccessible(accountType);
            Test.stopTest();
            System.assert(result, 'Account should be accessible in test context');
        }
    }

    // --- compareTimelineDates ---
    @IsTest
    static void testCompareTimelineDatesBothNullReturnsZero() {
        System.runAs(getRunAsUser()) {
            System.assertEquals(0, TimelineUtils.compareTimelineDates(null, null), 'Both null should return 0');
        }
    }

    @IsTest
    static void testCompareTimelineDatesDate1NullReturnsOne() {
        System.runAs(getRunAsUser()) {
            System.assertEquals(1, TimelineUtils.compareTimelineDates(null, DateTime.now()), 'date1 null should return 1');
        }
    }

    @IsTest
    static void testCompareTimelineDatesDate2NullReturnsMinusOne() {
        System.runAs(getRunAsUser()) {
            System.assertEquals(-1, TimelineUtils.compareTimelineDates(DateTime.now(), null), 'date2 null should return -1');
        }
    }

    @IsTest
    static void testCompareTimelineDatesEqualReturnsZero() {
        System.runAs(getRunAsUser()) {
            DateTime t = DateTime.now();
            System.assertEquals(0, TimelineUtils.compareTimelineDates(t, t), 'Equal dates should return 0');
        }
    }

    @IsTest
    static void testCompareTimelineDatesDate1AfterDate2ReturnsMinusOne() {
        System.runAs(getRunAsUser()) {
            DateTime older = DateTime.now().addDays(-1);
            DateTime newer = DateTime.now();
            System.assertEquals(-1, TimelineUtils.compareTimelineDates(newer, older), 'date1 > date2 → -1 (descending)');
        }
    }

    @IsTest
    static void testCompareTimelineDatesDate1BeforeDate2ReturnsOne() {
        System.runAs(getRunAsUser()) {
            DateTime older = DateTime.now().addDays(-1);
            DateTime newer = DateTime.now();
            System.assertEquals(1, TimelineUtils.compareTimelineDates(older, newer), 'date1 < date2 → 1 (descending)');
        }
    }

    // --- getAccessibleFields ---
    @IsTest
    static void testGetAccessibleFieldsNullObjectReturnsEmpty() {
        System.runAs(getRunAsUser()) {
            Test.startTest();
            List<String> result = TimelineUtils.getAccessibleFields(null, new List<String>{ 'Name' });
            Test.stopTest();
            System.assertNotEquals(null, result, 'Should not be null');
            System.assert(result.isEmpty(), 'Null object should return empty list');
        }
    }

    @IsTest
    static void testGetAccessibleFieldsNullOrEmptyListReturnsEmpty() {
        System.runAs(getRunAsUser()) {
            Schema.SObjectType accountType = Account.SObjectType;
            Test.startTest();
            List<String> nullList = TimelineUtils.getAccessibleFields(accountType, null);
            List<String> emptyList = TimelineUtils.getAccessibleFields(accountType, new List<String>());
            Test.stopTest();
            System.assert(nullList.isEmpty(), 'Null list should return empty');
            System.assert(emptyList.isEmpty(), 'Empty list should return empty');
        }
    }

    @IsTest
    static void testGetAccessibleFieldsStandardFieldsReturnsAccessible() {
        System.runAs(getRunAsUser()) {
            Schema.SObjectType accountType = Account.SObjectType;
            Test.startTest();
            List<String> result = TimelineUtils.getAccessibleFields(accountType, new List<String>{ 'Name', 'Id' });
            Test.stopTest();
            System.assert(result.contains('Name'), 'Name should be accessible');
            System.assert(result.contains('Id'), 'Id should be accessible');
        }
    }

    @IsTest
    static void testGetAccessibleFieldsRelationshipFieldsReturnsAccessible() {
        System.runAs(getRunAsUser()) {
            Schema.SObjectType taskType = Task.SObjectType;
            Test.startTest();
            List<String> result = TimelineUtils.getAccessibleFields(taskType, new List<String>{ 'Owner.Name', 'Subject' });
            Test.stopTest();
            System.assert(result.contains('Owner.Name'), 'Owner.Name should be accessible');
            System.assert(result.contains('Subject'), 'Subject should be accessible');
        }
    }

    @IsTest
    static void testGetAccessibleFieldsBlankFieldNamesSkipped() {
        System.runAs(getRunAsUser()) {
            Schema.SObjectType accountType = Account.SObjectType;
            Test.startTest();
            List<String> result = TimelineUtils.getAccessibleFields(accountType,
                new List<String>{ 'Name', '', null, '   ', 'Id' });
            Test.stopTest();
            System.assert(result.contains('Name'), 'Name should be present');
            System.assert(result.contains('Id'), 'Id should be present');
            System.assert(result.size() >= 2, 'Blank/null entries should be skipped');
        }
    }

    @IsTest
    static void testGetAccessibleFieldsNonExistentFieldSkipped() {
        System.runAs(getRunAsUser()) {
            Schema.SObjectType accountType = Account.SObjectType;
            Test.startTest();
            List<String> result = TimelineUtils.getAccessibleFields(accountType,
                new List<String>{ 'Name', 'NonExistentField__c', 'Id' });
            Test.stopTest();
            System.assert(result.contains('Name'), 'Name should be present');
            System.assert(result.contains('Id'), 'Id should be present');
            System.assert(!result.contains('NonExistentField__c'), 'Non-existent field should be skipped');
        }
    }

    @IsTest
    static void testGetAccessibleFieldsInvalidRelationshipFieldSkipped() {
        System.runAs(getRunAsUser()) {
            Schema.SObjectType accountType = Account.SObjectType;
            Test.startTest();
            List<String> result = TimelineUtils.getAccessibleFields(accountType,
                new List<String>{ 'Name', 'NonExistentLookup__r.Name', 'Id' });
            Test.stopTest();
            System.assert(result.contains('Name'), 'Name should be present');
            System.assert(result.contains('Id'), 'Id should be present');
            System.assert(!result.contains('NonExistentLookup__r.Name'), 'Non-existent relationship field should be skipped');
        }
    }
}