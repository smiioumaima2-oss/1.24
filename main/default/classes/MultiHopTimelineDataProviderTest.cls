/**
 * @description Tests for MultiHopTimelineDataProvider (direct + via hops).
 * Uses standard Account → Contact → Case (no NHBC custom objects required).
 */
@IsTest
public class MultiHopTimelineDataProviderTest {
    @TestSetup
    static void setupTestData() {
        Account acct = new Account(Name = 'MultiHop Account');
        insert acct;

        Contact con = new Contact(
            FirstName = 'Multi',
            LastName = 'Hop',
            AccountId = acct.Id
        );
        insert con;

        Case c = new Case(
            Subject = 'MultiHop Case',
            Status = 'New',
            Origin = 'Web',
            AccountId = acct.Id,
            ContactId = con.Id
        );
        insert c;
    }

    @IsTest
    static void testGetMultiHopTimelineData_BlankParams() {
        Test.startTest();
        List<MultiHopTimelineDataProvider.TimelineItem> emptyId =
            MultiHopTimelineDataProvider.getMultiHopTimelineData(
                null,
                'Account',
                'Cfg',
                null
            );
        List<MultiHopTimelineDataProvider.TimelineItem> emptyJson =
            MultiHopTimelineDataProvider.getMultiHopTimelineData(
                [SELECT Id FROM Account LIMIT 1].Id,
                'Account',
                'Cfg',
                ''
            );
        Test.stopTest();

        System.assertEquals(0, emptyId.size(), 'Blank recordId returns empty');
        System.assertEquals(0, emptyJson.size(), 'No JSON / config returns empty');
    }

    @IsTest
    static void testGetMultiHopTimelineData_InvalidJson() {
        Account acct = [SELECT Id FROM Account LIMIT 1];
        Test.startTest();
        List<MultiHopTimelineDataProvider.TimelineItem> result =
            MultiHopTimelineDataProvider.getMultiHopTimelineData(
                acct.Id,
                'Account',
                'Cfg',
                '{not-json'
            );
        Test.stopTest();
        System.assertEquals(0, result.size(), 'Invalid JSON returns empty');
    }

    @IsTest
    static void testDirectHop_ContactByAccountId() {
        Account acct = [SELECT Id FROM Account LIMIT 1];
        String json =
            '{"sources":[{' +
            '"leafObject":"Contact",' +
            '"titleField":"LastName",' +
            '"dateField":"CreatedDate",' +
            '"label":"Contact",' +
            '"iconName":"standard:contact",' +
            '"maxRecords":50,' +
            '"path":[{"filterField":"AccountId"}],' +
            '"displayFields":["Email"]' +
            '}]}';

        Test.startTest();
        List<MultiHopTimelineDataProvider.TimelineItem> result =
            MultiHopTimelineDataProvider.getMultiHopTimelineData(
                acct.Id,
                'Account',
                'Cfg',
                json
            );
        Test.stopTest();

        System.assert(!result.isEmpty(), 'Direct hop should return Contact');
        System.assertEquals('Contact', result[0].objectApiName);
        System.assertNotEquals(null, result[0].id);
        System.assertNotEquals(null, result[0].title);
        System.assertNotEquals(null, result[0].keyFields, 'keyFields map should be present');
        System.assert(
            result[0].keyFields.containsKey('field1'),
            'Email display field should populate collapsed keyFields.field1'
        );
        System.assert(
            result[0].displayFields != null && result[0].displayFields.containsKey('Email'),
            'displayFields should include Email with label/value'
        );
    }

    @IsTest
    static void testViaHop_CaseThroughContactToAccount() {
        Account acct = [SELECT Id FROM Account LIMIT 1];
        // Case → Contact → Account (NHBC-equivalent shape)
        String json =
            '{"sources":[{' +
            '"key":"case-via-contact",' +
            '"leafObject":"Case",' +
            '"titleField":"Subject",' +
            '"dateField":"CreatedDate",' +
            '"label":"Case",' +
            '"iconName":"standard:case",' +
            '"maxRecords":50,' +
            '"path":[' +
            '{"relationshipName":"Contact"},' +
            '{"relationshipName":"Account","filterField":"Id"}' +
            '],' +
            '"displayFields":["Status"],' +
            '"linkMode":"via",' +
            '"parentObject":"Account"' +
            '}]}';

        Test.startTest();
        List<MultiHopTimelineDataProvider.TimelineItem> result =
            MultiHopTimelineDataProvider.getMultiHopTimelineData(
                acct.Id,
                'Account',
                'Cfg',
                json
            );
        Test.stopTest();

        System.assert(!result.isEmpty(), 'Via hop should return Case through Contact');
        System.assertEquals('Case', result[0].objectApiName);
        System.assertEquals('case-via-contact', result[0].multiHopKey);
        System.assert(
            result[0].title != null && result[0].title.contains('MultiHop'),
            'Title should resolve from Subject'
        );
        System.assert(
            result[0].keyFields != null && result[0].keyFields.containsKey('field1'),
            'Status display field should populate keyFields.field1 for via hop'
        );
    }

    @IsTest
    static void testViaHop_RelationshipPlusIdOnLastHop() {
        Account acct = [SELECT Id FROM Account LIMIT 1];
        // Contact.Account.Id filter (relationship + Id)
        String json =
            '{"sources":[{' +
            '"leafObject":"Contact",' +
            '"titleField":"LastName",' +
            '"dateField":"CreatedDate",' +
            '"label":"Contact",' +
            '"path":[{"relationshipName":"Account","filterField":"Id"}]' +
            '}]}';

        Test.startTest();
        List<MultiHopTimelineDataProvider.TimelineItem> result =
            MultiHopTimelineDataProvider.getMultiHopTimelineData(
                acct.Id,
                'Account',
                null,
                json
            );
        Test.stopTest();

        System.assert(!result.isEmpty(), 'Relationship.Id hop should return Contact');
    }

    @IsTest
    static void testInvalidLeafObject_Skipped() {
        Account acct = [SELECT Id FROM Account LIMIT 1];
        String json =
            '{"sources":[{' +
            '"leafObject":"Not_A_Real_Object__c",' +
            '"titleField":"Name",' +
            '"dateField":"CreatedDate",' +
            '"path":[{"filterField":"AccountId"}]' +
            '}]}';

        Test.startTest();
        List<MultiHopTimelineDataProvider.TimelineItem> result =
            MultiHopTimelineDataProvider.getMultiHopTimelineData(
                acct.Id,
                'Account',
                'Cfg',
                json
            );
        Test.stopTest();

        System.assertEquals(0, result.size(), 'Invalid leaf is soft-skipped');
    }

    @IsTest
    static void testMaxSourcesCap() {
        Account acct = [SELECT Id FROM Account LIMIT 1];
        // 4 sources configured — only first 3 accepted
        String source =
            '{"leafObject":"Contact","titleField":"LastName","dateField":"CreatedDate",' +
            '"path":[{"filterField":"AccountId"}]}';
        String json =
            '{"sources":[' +
            source +
            ',' +
            source +
            ',' +
            source +
            ',' +
            source +
            ']}';

        Test.startTest();
        MultiHopTimelineDataProvider.ParsedConfig cfg =
            MultiHopTimelineDataProvider.parseSources(json);
        Test.stopTest();

        System.assertEquals(3, cfg.sources.size(), 'Max 3 sources enforced');
    }

    @IsTest
    static void testBuildValidatedWherePath_DirectAndVia() {
        List<MultiHopTimelineDataProvider.PathHop> direct =
            new List<MultiHopTimelineDataProvider.PathHop>();
        MultiHopTimelineDataProvider.PathHop d = new MultiHopTimelineDataProvider.PathHop();
        d.filterField = 'AccountId';
        direct.add(d);

        List<MultiHopTimelineDataProvider.PathHop> via =
            new List<MultiHopTimelineDataProvider.PathHop>();
        MultiHopTimelineDataProvider.PathHop h1 = new MultiHopTimelineDataProvider.PathHop();
        h1.relationshipName = 'Contact';
        via.add(h1);
        MultiHopTimelineDataProvider.PathHop h2 = new MultiHopTimelineDataProvider.PathHop();
        h2.relationshipName = 'Account';
        h2.filterField = 'Id';
        via.add(h2);

        Test.startTest();
        String directPath = MultiHopTimelineDataProvider.buildValidatedWherePath(
            'Contact',
            direct
        );
        String viaPath = MultiHopTimelineDataProvider.buildValidatedWherePath('Case', via);
        String bad = MultiHopTimelineDataProvider.buildValidatedWherePath(
            'Case',
            new List<MultiHopTimelineDataProvider.PathHop>()
        );
        Test.stopTest();

        System.assertEquals('AccountId', directPath);
        System.assertEquals('Contact.Account.Id', viaPath);
        System.assertEquals(null, bad);
    }

    @IsTest
    static void testAccessDenied() {
        Account acct = [SELECT Id FROM Account LIMIT 1];
        TimelinePermissionChecker.forcePermissionCheck = true;
        TimelinePermissionChecker.simulateNoAccess = true;
        Boolean thrown = false;
        Test.startTest();
        try {
            MultiHopTimelineDataProvider.getMultiHopTimelineData(
                acct.Id,
                'Account',
                'Cfg',
                '{"sources":[]}'
            );
        } catch (AuraHandledException e) {
            thrown = true;
        } finally {
            TimelinePermissionChecker.forcePermissionCheck = false;
            TimelinePermissionChecker.simulateNoAccess = false;
        }
        Test.stopTest();
        System.assert(thrown, 'Missing Timeline permission must throw');
    }

    @IsTest
    static void testLoadFromCompanionConfig_WhenPresent() {
        Account acct = [SELECT Id FROM Account LIMIT 1];
        String json =
            '{"sources":[{' +
            '"leafObject":"Contact",' +
            '"titleField":"LastName",' +
            '"dateField":"CreatedDate",' +
            '"path":[{"filterField":"AccountId"}]' +
            '}]}';

        // Insert companion only if object exists in org (packaging / scratch)
        Boolean inserted = false;
        try {
            Schema.SObjectType cfgType = Schema.getGlobalDescribe()
                .get('Timeline_Multi_Hop_Config__c');
            if (cfgType != null) {
                SObject row = cfgType.newSObject();
                row.put('Parent_Object__c', 'Account');
                row.put('Configuration_Name__c', 'MultiHopTestCfg');
                row.put('Multi_Hop_Sources_JSON__c', json);
                insert row;
                inserted = true;
            }
        } catch (Exception e) {
            inserted = false;
        }

        Test.startTest();
        List<MultiHopTimelineDataProvider.TimelineItem> result =
            MultiHopTimelineDataProvider.getMultiHopTimelineData(
                acct.Id,
                'Account',
                'MultiHopTestCfg',
                null
            );
        Test.stopTest();

        if (inserted) {
            System.assert(
                !result.isEmpty(),
                'Companion config JSON should load Contacts'
            );
        } else {
            System.assertEquals(
                0,
                result.size(),
                'Without companion object, empty is expected'
            );
        }
    }

    @IsTest
    static void testResolveSourcesJson_OverrideWins() {
        Test.startTest();
        String resolved = MultiHopTimelineDataProvider.resolveSourcesJson(
            ' {"sources":[]} ',
            'Account',
            'Cfg'
        );
        Test.stopTest();
        System.assertEquals('{"sources":[]}', resolved);
    }

    @IsTest
    static void testInvalidPath_SoftSkip() {
        Account acct = [SELECT Id FROM Account LIMIT 1];
        String json =
            '{"sources":[{' +
            '"leafObject":"Case",' +
            '"titleField":"Subject",' +
            '"dateField":"CreatedDate",' +
            '"path":[{"relationshipName":"NotARealRel__r"},' +
            '{"relationshipName":"Account","filterField":"Id"}]' +
            '}]}';

        Test.startTest();
        List<MultiHopTimelineDataProvider.TimelineItem> result =
            MultiHopTimelineDataProvider.getMultiHopTimelineData(
                acct.Id,
                'Account',
                'Cfg',
                json
            );
        Test.stopTest();

        System.assertEquals(0, result.size(), 'Invalid relationship path soft-skips');
    }

    @IsTest
    static void testParseSources_DefaultsAndEdgeCases() {
        Test.startTest();
        MultiHopTimelineDataProvider.ParsedConfig blank =
            MultiHopTimelineDataProvider.parseSources(null);
        MultiHopTimelineDataProvider.ParsedConfig notObject =
            MultiHopTimelineDataProvider.parseSources('[1,2,3]');
        MultiHopTimelineDataProvider.ParsedConfig noSources =
            MultiHopTimelineDataProvider.parseSources('{"foo":1}');
        MultiHopTimelineDataProvider.ParsedConfig withDefaults =
            MultiHopTimelineDataProvider.parseSources(
                '{"defaults":{"first":"25"},"sources":[{' +
                '"leafObject":"Contact",' +
                '"titleField":"LastName",' +
                '"dateField":"CreatedDate",' +
                '"maxRecords":"999",' +
                '"displayFields":["Email","AccountId","Bogus__c","Email","Status","Phone","MobilePhone","Fax"],' +
                '"path":[{"filterField":"AccountId"}]' +
                '}]}'
            );
        Test.stopTest();

        System.assertEquals(0, blank.sources.size());
        System.assertEquals(0, notObject.sources.size());
        System.assertEquals(0, noSources.sources.size());
        System.assertEquals(1, withDefaults.sources.size());
        System.assert(
            withDefaults.sources[0].maxRecords <= 50000,
            'maxRecords must be clamped'
        );
        System.assert(
            withDefaults.sources[0].displayFields.size() <= 7,
            'displayFields capped at 7'
        );
    }

    @IsTest
    static void testResolveSourcesJson_MissingParentOrName() {
        Test.startTest();
        String missingParent = MultiHopTimelineDataProvider.resolveSourcesJson(
            null,
            '',
            'Cfg'
        );
        String missingName = MultiHopTimelineDataProvider.resolveSourcesJson(
            null,
            'Account',
            ''
        );
        Test.stopTest();
        System.assertEquals(null, missingParent);
        System.assertEquals(null, missingName);
    }

    @IsTest
    static void testInvalidRecordId_ReturnsEmpty() {
        String json =
            '{"sources":[{' +
            '"leafObject":"Contact",' +
            '"titleField":"LastName",' +
            '"dateField":"CreatedDate",' +
            '"path":[{"filterField":"AccountId"}]' +
            '}]}';
        Test.startTest();
        List<MultiHopTimelineDataProvider.TimelineItem> result =
            MultiHopTimelineDataProvider.getMultiHopTimelineData(
                'not-an-id',
                'Account',
                'Cfg',
                json
            );
        Test.stopTest();
        System.assertEquals(0, result.size(), 'Invalid Salesforce Id returns empty');
    }

    @IsTest
    static void testTaskDirectHop_WithDisplayFields() {
        Account acct = [SELECT Id FROM Account LIMIT 1];
        Task t = new Task(
            Subject = 'MultiHop Task',
            Status = 'Not Started',
            Priority = 'Normal',
            WhatId = acct.Id,
            ActivityDate = System.today()
        );
        insert t;

        String json =
            '{"sources":[{' +
            '"leafObject":"Task",' +
            '"titleField":"Subject",' +
            '"dateField":"ActivityDate",' +
            '"label":"Task",' +
            '"iconName":"standard:task",' +
            '"path":[{"filterField":"WhatId"}],' +
            '"displayFields":["Status","Priority"]' +
            '}]}';

        Test.startTest();
        List<MultiHopTimelineDataProvider.TimelineItem> result =
            MultiHopTimelineDataProvider.getMultiHopTimelineData(
                acct.Id,
                'Account',
                'Cfg',
                json
            );
        Test.stopTest();

        System.assert(!result.isEmpty(), 'Task direct hop should return items');
        System.assertEquals('Task', result[0].objectApiName);
        System.assertNotEquals(null, result[0].activityDate, 'Date field coerced');
        System.assertNotEquals(null, result[0].title);
    }

    @IsTest
    static void testDuplicateIds_DedupedAcrossSources() {
        Account acct = [SELECT Id FROM Account LIMIT 1];
        String source =
            '{"leafObject":"Contact","titleField":"LastName","dateField":"CreatedDate",' +
            '"path":[{"filterField":"AccountId"}]}';
        String json = '{"sources":[' + source + ',' + source + ']}';

        Test.startTest();
        List<MultiHopTimelineDataProvider.TimelineItem> result =
            MultiHopTimelineDataProvider.getMultiHopTimelineData(
                acct.Id,
                'Account',
                'Cfg',
                json
            );
        Test.stopTest();

        Set<String> ids = new Set<String>();
        for (MultiHopTimelineDataProvider.TimelineItem item : result) {
            System.assert(!ids.contains(item.id), 'Duplicate ids must be deduped');
            ids.add(item.id);
        }
        System.assert(!result.isEmpty(), 'Should still return Contacts once');
    }

    @IsTest
    static void testComparator_NullDates() {
        MultiHopTimelineDataProvider.TimelineItem a =
            new MultiHopTimelineDataProvider.TimelineItem();
        MultiHopTimelineDataProvider.TimelineItem b =
            new MultiHopTimelineDataProvider.TimelineItem();
        b.activityDate = System.now();
        MultiHopTimelineDataProvider.TimelineItemComparator cmp =
            new MultiHopTimelineDataProvider.TimelineItemComparator();
        Test.startTest();
        Integer bothNull = cmp.compare(null, null);
        Integer leftNull = cmp.compare(a, b);
        Integer rightNull = cmp.compare(b, a);
        Test.stopTest();
        System.assertNotEquals(null, bothNull);
        System.assertNotEquals(null, leftNull);
        System.assertNotEquals(null, rightNull);
    }

    @IsTest
    static void testBuildValidatedWherePath_InvalidFilterField() {
        List<MultiHopTimelineDataProvider.PathHop> hops =
            new List<MultiHopTimelineDataProvider.PathHop>();
        MultiHopTimelineDataProvider.PathHop hop = new MultiHopTimelineDataProvider.PathHop();
        hop.filterField = 'Not A Valid Field!';
        hops.add(hop);

        List<MultiHopTimelineDataProvider.PathHop> missing =
            new List<MultiHopTimelineDataProvider.PathHop>();
        MultiHopTimelineDataProvider.PathHop hop2 = new MultiHopTimelineDataProvider.PathHop();
        hop2.filterField = 'DefinitelyNotAField__c';
        missing.add(hop2);

        Test.startTest();
        String badApi = MultiHopTimelineDataProvider.buildValidatedWherePath('Contact', hops);
        String missingField = MultiHopTimelineDataProvider.buildValidatedWherePath(
            'Contact',
            missing
        );
        String blankLeaf = MultiHopTimelineDataProvider.buildValidatedWherePath(
            '',
            hops
        );
        Test.stopTest();

        System.assertEquals(null, badApi);
        System.assertEquals(null, missingField);
        System.assertEquals(null, blankLeaf);
    }
}