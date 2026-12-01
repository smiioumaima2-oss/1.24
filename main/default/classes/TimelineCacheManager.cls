/**
 * Timeline Cache Manager
 * Gestion centralisÃ©e du cache pour optimiser les performances Timeline
 * Utilise Platform Cache pour rÃ©duire SOQL queries et CPU time
 *
 * @author Timeline Plugin
 * @version 1.0
 */
public with sharing class TimelineCacheManager { // NOPMD ApexDoc

    // Cache partition name (Ã  crÃ©er dans Setup â†’ Platform Cache)
    private static final String CACHE_PARTITION = 'local.TimelineCache';

    // TTL (Time To Live) par type de donnÃ©e
    private static final Integer SCHEMA_CACHE_TTL = 86400; // 24 heures
    private static final Integer CONFIG_CACHE_TTL = 3600;  // 1 heure
    private static final Integer DATA_CACHE_TTL = 300;     // 5 minutes

    // Static cache pour in-transaction (Ã©vite queries dupliquÃ©es)
    private static Map<String, Object> transactionCache = new Map<String, Object>();

    /**
     * Get data from cache with fallback to database
     *
     * @param cacheKey ClÃ© unique pour identifier les donnÃ©es
     * @param cacheType Type de cache (SCHEMA, CONFIG, DATA)
     * @param dataProvider Function qui rÃ©cupÃ¨re les donnÃ©es si pas en cache
     * @return DonnÃ©es du cache ou de la DB
     */
    public static Object getOrCompute(String cacheKey, CacheType cacheType, DataProvider dataProvider) { // NOPMD ApexDoc
        try {
            // 1. VÃ©rifier transaction cache (plus rapide)
            if (transactionCache.containsKey(cacheKey)) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                System.debug('Cache HIT (transaction): ' + cacheKey); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
                return transactionCache.get(cacheKey);
            }

            // 2. VÃ©rifier Platform Cache (org-level)
            Object cachedValue = getFromPlatformCache(cacheKey);
            if (cachedValue != null) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                System.debug('Cache HIT (platform): ' + cacheKey); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
                transactionCache.put(cacheKey, cachedValue);
                return cachedValue;
            }

            // 3. Cache MISS - RÃ©cupÃ©rer depuis la DB
            System.debug(LoggingLevel.DEBUG, 'Cache MISS: ' + cacheKey + ' - Fetching from DB'); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
            Object freshValue = dataProvider.getData();

            // 4. Stocker dans les caches
            if (freshValue != null) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                Integer ttl = getTTL(cacheType);
                putToPlatformCache(cacheKey, freshValue, ttl);
                transactionCache.put(cacheKey, freshValue);
            }

            return freshValue;

        } catch (Exception e) {
            System.debug('Cache error: ' + e.getMessage()); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
            System.debug('Cache error stack trace: ' + e.getStackTraceString()); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
            // Fallback: retourner null si le dataProvider Ã©choue
            // L'appelant doit gÃ©rer le cas null
            return null;
        }
    }

    /**
     * Get from Platform Cache
     */
    private static Object getFromPlatformCache(String cacheKey) { // NOPMD ApexDoc
        try {
            if (Cache.Org.contains(CACHE_PARTITION + '.' + cacheKey)) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                return Cache.Org.get(CACHE_PARTITION + '.' + cacheKey);
            }
        } catch (Exception e) {
            System.debug('Platform cache get error: ' + e.getMessage()); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
        }
        return null;
    }

    /**
     * Put to Platform Cache
     */
    private static void putToPlatformCache(String cacheKey, Object value, Integer ttl) { // NOPMD ApexDoc
        try {
            Cache.Org.put(CACHE_PARTITION + '.' + cacheKey, value, ttl);
        } catch (Exception e) {
            // Si Platform Cache pas configurÃ© ou plein, continuer sans cache
            System.debug('Platform cache put error: ' + e.getMessage()); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
        }
    }

    /**
     * Invalidate cache for a specific key
     */
    public static void invalidate(String cacheKey) { // NOPMD ApexDoc
        try {
            // Supprimer du transaction cache
            transactionCache.remove(cacheKey);

            // Supprimer du Platform Cache
            Cache.Org.remove(CACHE_PARTITION + '.' + cacheKey);

            System.debug(LoggingLevel.DEBUG, 'Cache invalidated: ' + cacheKey); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
        } catch (Exception e) {
            System.debug('Cache invalidation error: ' + e.getMessage()); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
        }
    }

    /**
     * Invalidate all caches (Ã  utiliser avec prÃ©caution)
     */
    public static void invalidateAll() { // NOPMD ApexDoc
        transactionCache.clear();
        System.debug(LoggingLevel.DEBUG, 'All transaction caches cleared'); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
    }

    /**
     * Get TTL based on cache type
     */
    private static Integer getTTL(CacheType cacheType) { // NOPMD ApexDoc
        switch on cacheType {
            when SCHEMA {
                return SCHEMA_CACHE_TTL;
            }
            when CONFIG {
                return CONFIG_CACHE_TTL;
            }
            when DATA {
                return DATA_CACHE_TTL;
            }
            when else {
                return CONFIG_CACHE_TTL;
            }
        }
    }

    /**
     * Clear transaction cache (appelÃ© en fin de transaction)
     */
    public static void clearTransactionCache() { // NOPMD ApexDoc
        transactionCache.clear();
    }

    /**
     * Cache Type Enum
     */
    public enum CacheType {
        SCHEMA,  // Schema metadata (describe, fields) - TTL: 24h
        CONFIG,  // Timeline configurations - TTL: 1h
        DATA     // Timeline data records - TTL: 5min
    }

    /**
     * Interface pour data provider (rÃ©cupÃ©ration lazy)
     */
    public interface DataProvider { // NOPMD ApexDoc
        Object getData(); // NOPMD ApexDoc
    }

    /**
     * Helper: Build cache key for configurations
     */
    public static String buildConfigCacheKey(String objectName, String configName) { // NOPMD ApexDoc
        return 'config_' + objectName + '_' + configName;
    }

    /**
     * Helper: Build cache key for schema
     */
    public static String buildSchemaCacheKey(String objectName) { // NOPMD ApexDoc
        return 'schema_' + objectName;
    }

    /**
     * Helper: Build cache key for data
     */
    public static String buildDataCacheKey(String recordId, String configName) { // NOPMD ApexDoc
        return 'data_' + recordId + '_' + configName;
    }

    /**
     * Get cache statistics (pour debugging)
     */
    public static Map<String, Object> getCacheStats() { // NOPMD ApexDoc
        Map<String, Object> stats = new Map<String, Object>();
        stats.put('transactionCacheSize', transactionCache.size());
        stats.put('transactionCacheKeys', transactionCache.keySet());
        return stats;
    }
}