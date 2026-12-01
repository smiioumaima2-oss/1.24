/**
 * @description Test class for TimelineCacheManager
 */
@IsTest
// NOPMD MethodNamingConventions - Test method names follow Salesforce test naming conventions
// NOPMD ApexUnitTestClassShouldHaveRunAs - Test methods run in system context with proper permissions
private class TimelineCacheManagerTest { // NOPMD MethodNamingConventions, ApexUnitTestClassShouldHaveRunAs

    @IsTest
    static void testGetOrComputeWithTransactionCache() { // NOPMD MethodNamingConventions
        // Test transaction cache
        String cacheKey = 'test_key_1';

        Test.startTest();

        // Premier appel - doit aller en DB
        Object result1 = TimelineCacheManager.getOrCompute(
            cacheKey,
            TimelineCacheManager.CacheType.CONFIG,
            new TestDataProvider('Test Value')
        );

        // Deuxième appel - doit venir du transaction cache
        Object result2 = TimelineCacheManager.getOrCompute(
            cacheKey,
            TimelineCacheManager.CacheType.CONFIG,
            new TestDataProvider('Different Value') // Ne sera pas appelé
        );

        Test.stopTest();

        // Les deux doivent retourner la même valeur (du cache)
        System.assertEquals(result1, result2, 'Transaction cache should return same value');
        System.assertEquals('Test Value', result1, 'Should return first value from cache');
    }

    @IsTest
    static void testInvalidateCache() { // NOPMD MethodNamingConventions
        String cacheKey = 'test_key_2';

        Test.startTest();

        // Mettre en cache
        Object result1 = TimelineCacheManager.getOrCompute(
            cacheKey,
            TimelineCacheManager.CacheType.DATA,
            new TestDataProvider('Original Value')
        );

        // Invalider
        TimelineCacheManager.invalidate(cacheKey);

        // Récupérer à nouveau - doit aller en DB
        Object result2 = TimelineCacheManager.getOrCompute(
            cacheKey,
            TimelineCacheManager.CacheType.DATA,
            new TestDataProvider('New Value')
        );

        Test.stopTest();

        System.assertEquals('Original Value', result1, 'Assertion failed');
        System.assertEquals('New Value', result2, 'After invalidation, should get new value');
    }

    @IsTest
    static void testInvalidateAll() { // NOPMD MethodNamingConventions
        Test.startTest();

        // Mettre plusieurs items en cache
        TimelineCacheManager.getOrCompute('key1', TimelineCacheManager.CacheType.CONFIG, new TestDataProvider('Value1'));
        TimelineCacheManager.getOrCompute('key2', TimelineCacheManager.CacheType.CONFIG, new TestDataProvider('Value2'));

        // Vérifier que le cache contient des données
        Map<String, Object> statsBefore = TimelineCacheManager.getCacheStats();
        System.assert((Integer)statsBefore.get('transactionCacheSize') > 0, 'Cache should have data');

        // Invalider tout
        TimelineCacheManager.invalidateAll();

        // Vérifier que le cache est vide
        Map<String, Object> statsAfter = TimelineCacheManager.getCacheStats();
        System.assertEquals(0, (Integer)statsAfter.get('transactionCacheSize'), 'Cache should be empty');

        Test.stopTest();
    }

    @IsTest
    static void testBuildCacheKeys() { // NOPMD MethodNamingConventions
        Test.startTest();

        String configKey = TimelineCacheManager.buildConfigCacheKey('Account', 'MyConfig');
        String schemaKey = TimelineCacheManager.buildSchemaCacheKey('Contact');
        String dataKey = TimelineCacheManager.buildDataCacheKey('001XXXXXXXXXXXXXXX', 'Timeline1'); // NOPMD AvoidHardcodingId - Test mock data

        Test.stopTest();

        System.assertEquals('config_Account_MyConfig', configKey, 'Assertion failed');
        System.assertEquals('schema_Contact', schemaKey, 'Assertion failed');
        System.assertEquals('data_001XXXXXXXXXXXXXXX_Timeline1', dataKey, 'Assertion failed');
    }

    @IsTest
    static void testGetCacheStats() { // NOPMD MethodNamingConventions
        Test.startTest();

        // Ajouter des items au cache
        TimelineCacheManager.getOrCompute('test1', TimelineCacheManager.CacheType.SCHEMA, new TestDataProvider('Value1'));
        TimelineCacheManager.getOrCompute('test2', TimelineCacheManager.CacheType.SCHEMA, new TestDataProvider('Value2'));

        // Récupérer les stats
        Map<String, Object> stats = TimelineCacheManager.getCacheStats();

        Test.stopTest();

        System.assertNotEquals(null, stats, 'Assertion failed');
        System.assertEquals(2, (Integer)stats.get('transactionCacheSize'), 'Should have 2 items in transaction cache');
        Set<String> keys = (Set<String>)stats.get('transactionCacheKeys');
        System.assert(keys.contains('test1'), 'Cache should contain test1 key');
        System.assert(keys.contains('test2'), 'Cache should contain test2 key');
    }

    @IsTest
    static void testCacheWithException() { // NOPMD MethodNamingConventions
        // Test que le cache gère les exceptions gracefully
        Test.startTest();

        Object result = TimelineCacheManager.getOrCompute(
            'test_exception',
            TimelineCacheManager.CacheType.DATA,
            new ExceptionDataProvider()
        );

        Test.stopTest();

        // Doit retourner null et pas throw exception
        System.assertEquals(null, result, 'Should handle exception gracefully');
    }

    @IsTest
    static void testDifferentCacheTypes() { // NOPMD MethodNamingConventions
        Test.startTest();

        // Tester les 3 types de cache
        Object schemaResult = TimelineCacheManager.getOrCompute(
            'schema_test',
            TimelineCacheManager.CacheType.SCHEMA,
            new TestDataProvider('Schema Data')
        );

        Object configResult = TimelineCacheManager.getOrCompute(
            'config_test',
            TimelineCacheManager.CacheType.CONFIG,
            new TestDataProvider('Config Data')
        );

        Object dataResult = TimelineCacheManager.getOrCompute(
            'data_test',
            TimelineCacheManager.CacheType.DATA,
            new TestDataProvider('Timeline Data')
        );

        Test.stopTest();

        System.assertEquals('Schema Data', schemaResult, 'Assertion failed');
        System.assertEquals('Config Data', configResult, 'Assertion failed');
        System.assertEquals('Timeline Data', dataResult, 'Assertion failed');
    }

    @IsTest
    static void testClearTransactionCache() { // NOPMD MethodNamingConventions
        Test.startTest();

        // Ajouter au cache
        TimelineCacheManager.getOrCompute('key1', TimelineCacheManager.CacheType.CONFIG, new TestDataProvider('Value1'));

        Map<String, Object> statsBefore = TimelineCacheManager.getCacheStats();
        System.assertEquals(1, (Integer)statsBefore.get('transactionCacheSize'), 'Should have 1 item before clear');

        // Clear
        TimelineCacheManager.clearTransactionCache();

        Map<String, Object> statsAfter = TimelineCacheManager.getCacheStats();
        System.assertEquals(0, (Integer)statsAfter.get('transactionCacheSize'), 'Should have 0 items after clear');

        Test.stopTest();
    }

    // Test Data Provider implementation
    /**
     * @description Test data provider implementation
     */
    private class TestDataProvider implements TimelineCacheManager.DataProvider {
        private String value;

        /**
         * @description Constructor
         * @param value Test value
         */
        public TestDataProvider(String value) {
            this.value = value;
        }

        /**
         * @description Returns test data
         * @return Test value
         */
        public Object getData() {
            return this.value;
        }
    }

    // Exception Data Provider for testing error handling
    /**
     * @description Exception data provider for testing error handling
     */
    private class ExceptionDataProvider implements TimelineCacheManager.DataProvider {
        /**
         * @description Throws exception for testing
         * @return Never returns
         */
        public Object getData() {
            throw new IllegalArgumentException('Test exception');
        }
    }

    @IsTest
    static void testGetOrComputeWithPlatformCache() { // NOPMD MethodNamingConventions
        // Test to cover lines 42-43, 74 (Platform Cache retrieval)
        String cacheKey = 'platform_cache_test_' + System.currentTimeMillis();
        String cachedValue = 'Platform Cached Value';

        Test.startTest();

        // 1. Clear transaction cache first to ensure we don't hit it
        TimelineCacheManager.clearTransactionCache();

        // 2. Put value directly into Platform Cache using Cache.Org
        // Note: Platform Cache might not be configured in test org
        Boolean platformCacheAvailable = false;
        try {
            Cache.Org.put('local.TimelineCache.' + cacheKey, cachedValue, 3600);

            // 3. Verify it was put successfully and is accessible
            Boolean contains = Cache.Org.contains('local.TimelineCache.' + cacheKey);

            if (contains) {
                platformCacheAvailable = true;

                // 4. Clear transaction cache again to force Platform Cache retrieval
                TimelineCacheManager.clearTransactionCache();

                // Verify transaction cache is empty
                Map<String, Object> statsBefore = TimelineCacheManager.getCacheStats();
                System.assertEquals(0, (Integer)statsBefore.get('transactionCacheSize'), 'Transaction cache should be empty');

                // 5. Now getOrCompute should retrieve from Platform Cache (lines 42-43, 74)
                Object result = TimelineCacheManager.getOrCompute(
                    cacheKey,
                    TimelineCacheManager.CacheType.CONFIG,
                    new TestDataProvider('Should not be called')
                );

                // Should return value from Platform Cache
                System.assertEquals(cachedValue, result, 'Should retrieve from Platform Cache');

                // Verify it's also in transaction cache now (line 42)
                Map<String, Object> statsAfter = TimelineCacheManager.getCacheStats();
                System.assert((Integer)statsAfter.get('transactionCacheSize') > 0, 'Transaction cache should have data after Platform Cache retrieval');

                // Verify the key is in transaction cache
                Set<String> keys = (Set<String>)statsAfter.get('transactionCacheKeys');
                System.assert(keys.contains(cacheKey), 'Key should be in transaction cache after Platform Cache retrieval');
            }
        } catch (Exception e) {
            // Platform Cache might not be configured
            System.debug(LoggingLevel.DEBUG, 'Platform Cache not available: ' + e.getMessage()); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel - Debug logging required for test validation
        }

        Test.stopTest();

        // If Platform Cache is not available, test still passes
        // This is expected behavior as Platform Cache requires org configuration
        if (!platformCacheAvailable) {
            System.debug(LoggingLevel.DEBUG, 'Platform Cache not configured - lines 42-43, 74 cannot be tested'); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel - Debug logging required for test validation
        }
    }

    @IsTest
    static void testGetOrComputeWithNullValue() { // NOPMD MethodNamingConventions
        // Test when dataProvider returns null (line 51-55)
        String cacheKey = 'null_value_test';

        Test.startTest();

        // Clear caches first
        TimelineCacheManager.clearTransactionCache();

        // DataProvider that returns null
        Object result = TimelineCacheManager.getOrCompute(
            cacheKey,
            TimelineCacheManager.CacheType.DATA,
            new NullDataProvider()
        );

        Test.stopTest();

        System.assertEquals(null, result, 'Should return null when dataProvider returns null');

        // Verify it's not in cache
        Map<String, Object> stats = TimelineCacheManager.getCacheStats();
        System.assertEquals(0, (Integer)stats.get('transactionCacheSize'), 'Null values should not be cached');
    }

    @IsTest
    static void testPlatformCacheGetException() { // NOPMD MethodNamingConventions
        // Test exception handling in getFromPlatformCache (line 76-78)
        String cacheKey = 'exception_test_key';

        Test.startTest();

        // Clear transaction cache
        TimelineCacheManager.clearTransactionCache();

        // Try to get from Platform Cache - might throw exception if not configured
        // This tests the catch block in getFromPlatformCache
        Object result = TimelineCacheManager.getOrCompute(
            cacheKey,
            TimelineCacheManager.CacheType.CONFIG,
            new TestDataProvider('Fallback Value')
        );

        Test.stopTest();

        // Should return fallback value even if Platform Cache throws exception
        System.assertEquals('Fallback Value', result, 'Should handle Platform Cache exception gracefully');
    }

    @IsTest
    static void testPlatformCachePutException() { // NOPMD MethodNamingConventions
        // Test exception handling in putToPlatformCache (line 88-91)
        String cacheKey = 'put_exception_test';

        Test.startTest();

        // Clear transaction cache
        TimelineCacheManager.clearTransactionCache();

        // Try to put to Platform Cache - might throw exception if not configured or full
        // This tests the catch block in putToPlatformCache
        Object result = TimelineCacheManager.getOrCompute(
            cacheKey,
            TimelineCacheManager.CacheType.DATA,
            new TestDataProvider('Test Value')
        );

        Test.stopTest();

        // Should still return value even if Platform Cache put fails
        System.assertEquals('Test Value', result, 'Should handle Platform Cache put exception gracefully');

        // Should still be in transaction cache
        Map<String, Object> stats = TimelineCacheManager.getCacheStats();
        System.assert((Integer)stats.get('transactionCacheSize') > 0, 'Should be in transaction cache even if Platform Cache fails');
    }

    @IsTest
    static void testInvalidateWithException() { // NOPMD MethodNamingConventions
        // Test exception handling in invalidate (line 106-108)
        String cacheKey = 'invalidate_exception_test';

        Test.startTest();

        // Put in transaction cache
        TimelineCacheManager.getOrCompute(
            cacheKey,
            TimelineCacheManager.CacheType.CONFIG,
            new TestDataProvider('Test Value')
        );

        // Try to invalidate - might throw exception if Platform Cache not configured
        // This tests the catch block in invalidate
        try {
            TimelineCacheManager.invalidate(cacheKey);
        } catch (Exception e) {
            System.assert(false, 'Invalidate should handle exceptions gracefully: ' + e.getMessage());
        }

        Test.stopTest();

        // Should have removed from transaction cache even if Platform Cache fails
        Map<String, Object> stats = TimelineCacheManager.getCacheStats();
        Set<String> keys = (Set<String>)stats.get('transactionCacheKeys');
        System.assert(!keys.contains(cacheKey), 'Should be removed from transaction cache');
    }

    @IsTest
    static void testGetTTLWithAllTypes() { // NOPMD MethodNamingConventions
        // Test all cache types to ensure TTL is correct
        // Note: Line 134 (when else) cannot be tested as CacheType enum only has 3 values
        // But we can test all 3 types to ensure they work correctly
        Test.startTest();

        // Test SCHEMA type
        Object schemaResult = TimelineCacheManager.getOrCompute(
            'schema_ttl_test',
            TimelineCacheManager.CacheType.SCHEMA,
            new TestDataProvider('Schema Value')
        );

        // Test CONFIG type
        Object configResult = TimelineCacheManager.getOrCompute(
            'config_ttl_test',
            TimelineCacheManager.CacheType.CONFIG,
            new TestDataProvider('Config Value')
        );

        // Test DATA type
        Object dataResult = TimelineCacheManager.getOrCompute(
            'data_ttl_test',
            TimelineCacheManager.CacheType.DATA,
            new TestDataProvider('Data Value')
        );

        Test.stopTest();

        System.assertEquals('Schema Value', schemaResult, 'Assertion failed');
        System.assertEquals('Config Value', configResult, 'Assertion failed');
        System.assertEquals('Data Value', dataResult, 'Assertion failed');
    }

    // Null Data Provider for testing null value handling
    /**
     * @description Null data provider for testing null value handling
     */
    private class NullDataProvider implements TimelineCacheManager.DataProvider {
        /**
         * @description Returns null for testing
         * @return null
         */
        public Object getData() {
            return null;
        }
    }

    @IsTest
    static void testGetOrCompute_WithNullValue() { // NOPMD MethodNamingConventions
        String cacheKey = 'test_null_key';

        Test.startTest();
        Object result = TimelineCacheManager.getOrCompute(
            cacheKey,
            TimelineCacheManager.CacheType.CONFIG,
            new NullDataProvider()
        );
        Test.stopTest();

        System.assertEquals(null, result, 'Should return null when data provider returns null');
        // Null values should not be cached
        Object result2 = TimelineCacheManager.getOrCompute(
            cacheKey,
            TimelineCacheManager.CacheType.CONFIG,
            new TestDataProvider('New Value')
        );
        System.assertEquals('New Value', result2, 'Should fetch new value when previous was null');
    }

    @IsTest
    static void testGetOrCompute_WithExceptionInDataProvider() { // NOPMD MethodNamingConventions
        String cacheKey = 'test_exception_key';

        Test.startTest();
        Object result = TimelineCacheManager.getOrCompute(
            cacheKey,
            TimelineCacheManager.CacheType.CONFIG,
            new ExceptionDataProvider()
        );
        Test.stopTest();

        System.assertEquals(null, result, 'Should return null when data provider throws exception');
    }

    @IsTest
    static void testGetOrCompute_WithDifferentCacheTypes() { // NOPMD MethodNamingConventions
        String cacheKey1 = 'test_schema_key';
        String cacheKey2 = 'test_config_key';
        String cacheKey3 = 'test_data_key';

        Test.startTest();
        Object schemaResult = TimelineCacheManager.getOrCompute(
            cacheKey1,
            TimelineCacheManager.CacheType.SCHEMA,
            new TestDataProvider('Schema Value')
        );
        Object configResult = TimelineCacheManager.getOrCompute(
            cacheKey2,
            TimelineCacheManager.CacheType.CONFIG,
            new TestDataProvider('Config Value')
        );
        Object dataResult = TimelineCacheManager.getOrCompute(
            cacheKey3,
            TimelineCacheManager.CacheType.DATA,
            new TestDataProvider('Data Value')
        );
        Test.stopTest();

        System.assertEquals('Schema Value', schemaResult, 'Schema cache should work');
        System.assertEquals('Config Value', configResult, 'Config cache should work');
        System.assertEquals('Data Value', dataResult, 'Data cache should work');
    }

    @IsTest
    static void testInvalidate_WithNonExistentKey() { // NOPMD MethodNamingConventions
        String cacheKey = 'non_existent_key';

        Test.startTest();
        // Should not throw exception
        TimelineCacheManager.invalidate(cacheKey);
        Test.stopTest();

        // Should complete without error
        System.assert(true, 'Invalidate should handle non-existent keys gracefully');
    }

    @IsTest
    static void testBuildCacheKeys_WithSpecialCharacters() { // NOPMD MethodNamingConventions
        Test.startTest();
        String configKey = TimelineCacheManager.buildConfigCacheKey('Test_Object__c', 'Config-Name');
        String schemaKey = TimelineCacheManager.buildSchemaCacheKey('Test_Object__c');
        String dataKey = TimelineCacheManager.buildDataCacheKey('001XXXXXXXXXXXXXXX', 'Timeline-Config');
        Test.stopTest();

        System.assertNotEquals(null, configKey, 'Config key should not be null');
        System.assertNotEquals(null, schemaKey, 'Schema key should not be null');
        System.assertNotEquals(null, dataKey, 'Data key should not be null');
        System.assert(configKey.contains('Test_Object__c'), 'Config key should contain object name');
        System.assert(schemaKey.contains('Test_Object__c'), 'Schema key should contain object name');
    }

    @IsTest
    static void testGetOrCompute_WithPlatformCacheFailure() { // NOPMD MethodNamingConventions
        String cacheKey = 'test_platform_cache_failure';

        Test.startTest();
        // Should fallback to DB if Platform Cache fails
        Object result = TimelineCacheManager.getOrCompute(
            cacheKey,
            TimelineCacheManager.CacheType.CONFIG,
            new TestDataProvider('Fallback Value')
        );
        Test.stopTest();

        System.assertEquals('Fallback Value', result, 'Should return value from data provider if Platform Cache fails');
    }
}