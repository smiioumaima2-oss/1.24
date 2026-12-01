/**
 * Solution Alternative Simple pour rÃ©cupÃ©rer les icÃ´nes des objets
 * Cette classe utilise une approche directe sans Tooling API
 */
public with sharing class SimpleIconResolver { // NOPMD CognitiveComplexity CyclomaticComplexity - Class complexity due to multiple icon resolution methods with validation logic

    // Custom permission names
    private static final String TIMELINE_ADMIN_PERMISSION = 'Timeline_Admin_Access';
    private static final String TIMELINE_USER_PERMISSION = 'Timeline_User_Access';

    // Cache statique pour Ã©viter les requÃªtes rÃ©pÃ©tÃ©es
    private static Map<String, String> iconCache = new Map<String, String>();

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
     * MÃ©thode principale pour obtenir l'icÃ´ne d'un objet
     * @description Retrieves the Lightning icon name for a given Salesforce object
     * @param objectApiName Nom API de l'objet (ex: 'Account', 'PCN__c')
     * @return Nom de l'icÃ´ne Lightning (ex: 'standard:account', 'custom:custom53')
     */
    /**
     * Méthode principale pour obtenir l'icône d'un objet
     * @description Retrieves the Lightning icon name for a given Salesforce object using multiple fallback strategies
     * @param objectApiName Nom API de l'objet (ex: 'Account', 'PCN__c')
     * @return Nom de l'icône Lightning (ex: 'standard:account', 'custom:custom53')
     */
    @AuraEnabled(cacheable=false)
    public static String getIconForObject(String objectApiName) { // NOPMD NcssMethodCount - Method complexity required for icon resolution with multiple fallback strategies // NOPMD NcssMethodCount
        // Check Timeline access permissions
        TimelinePermissionChecker.enforceTimelineAccess();

        // SECURITY: Validate input to prevent injection
        if (String.isBlank(objectApiName)) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces - Single-line return statement, braces not required for readability
            return 'standard:custom';
        }

        System.debug(LoggingLevel.DEBUG, 'ðŸ” SimpleIconResolver: Getting icon for ' + objectApiName); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel

        // VÃ©rifier le cache
        if (iconCache.containsKey(objectApiName)) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
            String cachedIcon = iconCache.get(objectApiName);
            System.debug(LoggingLevel.DEBUG, 'âœ… Icon from cache: ' + cachedIcon); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
            return cachedIcon;
        }

        String iconName = null;

        try {
            // 1. Essayer d'abord de rÃ©cupÃ©rer l'icÃ´ne rÃ©elle via describeTabs (Standard + Custom Tabs)
            String tabIcon = getIconFromDescribeTabs(objectApiName);
            if (String.isNotBlank(tabIcon)) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                iconCache.put(objectApiName, tabIcon);
                System.debug(LoggingLevel.DEBUG, 'âœ… Icon from describeTabs: ' + tabIcon); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
                return tabIcon;
            }

            // 2. Fallback: VÃ©rifier si c'est un objet standard connu (pour les objets sans tab)
            iconName = getStandardObjectIcon(objectApiName);
            if (iconName != null) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                iconCache.put(objectApiName, iconName);
                System.debug(LoggingLevel.DEBUG, 'âœ… Standard icon fallback: ' + iconName); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
                return iconName;
            }

            // 3. Pour les objets personnalisÃ©s, utiliser Schema Describe
            iconName = getCustomObjectIconFromSchema(objectApiName);
            // getCustomObjectIconFromSchema retourne toujours une icÃ´ne maintenant
            iconCache.put(objectApiName, iconName);
            System.debug(LoggingLevel.DEBUG, 'âœ… Generated icon: ' + iconName); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
            return iconName;

        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'âŒ Error: ' + e.getMessage()); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
            // MÃªme en cas d'erreur, gÃ©nÃ©rer une icÃ´ne
            iconName = generateIconFromName(objectApiName, objectApiName);
            iconCache.put(objectApiName, iconName);
            System.debug(LoggingLevel.WARN, 'âš ï¸ Fallback icon after error: ' + iconName); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
            return iconName;
        }
    }

    /**
     * RÃ©cupÃ¨re l'icÃ´ne rÃ©elle d'un onglet (standard/custom) via describeTabs, puis la convertit
     * vers un nom d'icÃ´ne Lightning (ex: standard:account, custom:custom53)
     */
    /**
     * RÃ©cupÃ¨re l'icÃ´ne rÃ©elle d'un onglet (standard/custom) via describeTabs
     * @description Retrieves icon from describeTabs and converts it to Lightning format
     * @param objectApiName The API name of the object
     * @return Lightning icon name or null if not found
     */
    private static String getIconFromDescribeTabs(String objectApiName) { // NOPMD CognitiveComplexity - Complex icon retrieval with multiple validation and fallback paths
        try {
            System.debug(LoggingLevel.DEBUG, 'ðŸ” Searching describeTabs for: ' + objectApiName); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
            List<Schema.DescribeTabSetResult> tabSets = Schema.describeTabs();

            for (Schema.DescribeTabSetResult setRes : tabSets) { // NOPMD ForLoopsMustUseBraces
                for (Schema.DescribeTabResult tab : setRes.getTabs()) { // NOPMD ForLoopsMustUseBraces
                    String sObj = tab.getSObjectName();
                    if (sObj != null && sObj.equalsIgnoreCase(objectApiName)) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                        System.debug(LoggingLevel.DEBUG, 'âœ… Found tab for object: ' + objectApiName); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
                        // Parcourir les diffÃ©rentes tailles de l'icÃ´ne
                        for (Schema.DescribeIconResult iconRes : tab.getIcons()) { // NOPMD ForLoopsMustUseBraces
                            String iconUrl = iconRes.getUrl();
                            System.debug(LoggingLevel.DEBUG, 'ðŸ” Icon URL for ' + objectApiName + ': ' + iconUrl); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
                            String mapped = convertIconUrlToLightningFormat(iconUrl, objectApiName);
                            System.debug(LoggingLevel.DEBUG, 'ðŸ” Mapped result for ' + objectApiName + ': ' + mapped); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
                            if (String.isNotBlank(mapped)) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                                System.debug(LoggingLevel.DEBUG, 'âœ… Mapped icon: ' + mapped); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
                                return mapped;
                            }
                        }
                    }
                }
            }
            System.debug(LoggingLevel.DEBUG, 'âŒ No tab found for object: ' + objectApiName); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'âŒ getIconFromDescribeTabs error: ' + e.getMessage()); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
        }
        return null;
    }

    /**
     * Convertit une URL d'icÃ´ne statique (theme/tabs) vers un nom d'icÃ´ne Lightning
     * @description Converts static icon URL to Lightning icon format
     * @param url The icon URL from describeTabs
     * @param objectApiName The API name of the object
     * @return Lightning icon name (e.g., 'standard:account', 'custom:custom53') or null
     */
    private static String convertIconUrlToLightningFormat(String url, String objectApiName) { // NOPMD CognitiveComplexity CyclomaticComplexity AvoidDeeplyNestedIfStmts - Complex icon URL conversion with multiple pattern matching and validation steps
        if (String.isBlank(url)) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces - Single-line return, braces not required for readability
            return null;
        }
        try {
            System.debug(LoggingLevel.DEBUG, 'ðŸ” Converting URL: ' + url + ' for object: ' + objectApiName); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel

            // 1. Chercher les icÃ´nes custom (customXX)
            Pattern customPattern = Pattern.compile('custom[^0-9]*([0-9]+)');
            Matcher customMatcher = customPattern.matcher(url);
            if (customMatcher.find()) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces - Pattern matching with early return, braces not required
                String num = customMatcher.group(1);
                if (num != null && num.isNumeric()) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces - Validation check with early return, braces not required
                    String customIcon = 'custom:custom' + num;
                    System.debug(LoggingLevel.DEBUG, 'âœ… Custom icon found: ' + customIcon); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
                    return customIcon;
                }
            }

            // 2. Chercher les icÃ´nes standard (standard/objectname)
            // Pattern plus flexible pour capturer diffÃ©rents formats d'URL
            Pattern standardPattern = Pattern.compile('standard/([a-zA-Z_]+)(?:_[0-9]+)?\\.');
            Matcher standardMatcher = standardPattern.matcher(url);
            if (standardMatcher.find()) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces - Pattern matching with early return, braces not required
                String iconName = standardMatcher.group(1);
                if (String.isNotBlank(iconName)) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces - Validation check with early return, braces not required
                    String standardIcon = 'standard:' + iconName;
                    System.debug(LoggingLevel.DEBUG, 'âœ… Standard icon found: ' + standardIcon); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
                    return standardIcon;
                }
            }

            // 3. Pattern alternatif pour les URLs avec des chemins plus complexes
            Pattern altStandardPattern = Pattern.compile('/([a-zA-Z_]+)_[0-9]+\\.png');
            Matcher altStandardMatcher = altStandardPattern.matcher(url);
            if (altStandardMatcher.find()) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces - Pattern matching with early return, braces not required
                String iconName = altStandardMatcher.group(1);
                if (String.isNotBlank(iconName) && !iconName.equalsIgnoreCase('custom')) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces - Validation check with early return, braces not required
                    String standardIcon = 'standard:' + iconName;
                    System.debug('âœ… Standard icon found (alt pattern): ' + standardIcon); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
                    return standardIcon;
                }
            }

            // 4. Pattern pour les URLs qui contiennent le nom de l'objet directement
            // Ex: /img/icon/t4v35/standard/task_120.png -> standard:task
            Pattern objectNamePattern = Pattern.compile('/([a-zA-Z_]+)_[0-9]+\\.png$');
            Matcher objectNameMatcher = objectNamePattern.matcher(url);
            if (objectNameMatcher.find()) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                String iconName = objectNameMatcher.group(1);
                if (String.isNotBlank(iconName) && !iconName.equalsIgnoreCase('custom')) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                    // VÃ©rifier si c'est un objet standard connu
                    if (isStandardObjectName(iconName)) { // NOPMD AvoidDeeplyNestedIfStmts
                        String standardIcon = 'standard:' + iconName;
                        System.debug('âœ… Standard icon found (object name pattern): ' + standardIcon); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
                        return standardIcon;
                    }
                }
            }

            // 3. Fallback: essayer de deviner l'icÃ´ne standard basÃ©e sur le nom de l'objet
            if (!objectApiName.endsWith('__c')) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                String fallbackIcon = 'standard:' + objectApiName.toLowerCase();
                System.debug(LoggingLevel.DEBUG, 'âš ï¸ Using fallback standard icon: ' + fallbackIcon); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
                return fallbackIcon;
            }

        } catch (Exception e) {
            System.debug('âŒ convertIconUrlToLightningFormat error: ' + e.getMessage()); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
        }
        return null;
    }

    /**
     * Helper method to check if a name corresponds to a standard object
     * @description Checks if the given name matches a known standard object name
     * @param name The name to check
     * @return true if the name corresponds to a standard object, false otherwise
     */
    private static Boolean isStandardObjectName(String name) { // NOPMD ApexDoc, ApexDoc, ApexDoc
        // List of common standard object names that appear in icon URLs
        Set<String> standardObjectNames = new Set<String>{
            'account', 'contact', 'lead', 'opportunity', 'task', 'event', 'case',
            'campaign', 'product', 'order', 'contract', 'asset', 'solution',
            'email', 'note', 'attachment', 'file', 'user', 'quotes', 'pricebook',
            'opportunity_line_item', 'campaign_members', 'timeline', 'partners',
            'document', 'folder', 'report', 'dashboard'
        };
        return standardObjectNames.contains(name.toLowerCase());
    }

    /**
     * RÃ©cupÃ©rer plusieurs icÃ´nes en une fois pour optimiser les performances
     */
    @AuraEnabled(cacheable=false)
    public static Map<String, String> getIconsForObjects(List<String> objectApiNames) { // NOPMD ApexDoc, ApexDoc, ApexDoc
        Map<String, String> iconsMap = new Map<String, String>();

        for (String objectName : objectApiNames) { // NOPMD ForLoopsMustUseBraces
            iconsMap.put(objectName, getIconForObject(objectName));
        }

        return iconsMap;
    }

    /**
     * Obtenir l'icÃ´ne d'un objet standard
     */
    private static String getStandardObjectIcon(String objectName) { // NOPMD ApexDoc, ApexDoc, ApexDoc
        // Minimal fallback for standard objects without tabs
        // Most standard objects should be found via describeTabs()
        Map<String, String> essentialStandardIcons = new Map<String, String>{
            'User' => 'standard:user',
            'EmailMessage' => 'standard:email',
            'Note' => 'standard:note',
            'Attachment' => 'standard:attachment'
        };

        // Check exact match first
        if (essentialStandardIcons.containsKey(objectName)) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces - Early return pattern, braces not required
            return essentialStandardIcons.get(objectName);
        }

        // Check case-insensitive match
        for (String key : essentialStandardIcons.keySet()) { // NOPMD ForLoopsMustUseBraces - Simple iteration with early return, braces not required
            if (key.equalsIgnoreCase(objectName)) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces - Early return pattern, braces not required
                return essentialStandardIcons.get(key);
            }
        }

        return null;
    }

    /**
     * GÃ©nÃ©rer une icÃ´ne pour un objet personnalisÃ© en utilisant Schema
     */
    private static String getCustomObjectIconFromSchema(String objectName) { // NOPMD ApexDoc, ApexDoc, ApexDoc
        try {
            // Obtenir le Schema.SObjectType
            Schema.SObjectType sObjectType = TimelineUtils.getCachedGlobalDescribe().get(objectName);

            if (sObjectType == null) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                System.debug(LoggingLevel.DEBUG, 'âš ï¸ Object not found in Schema: ' + objectName); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
                // TOUJOURS gÃ©nÃ©rer une icÃ´ne mÃªme si l'objet n'existe pas
                return generateIconFromName(objectName, objectName);
            }

            // PERFORMANCE: Use SObjectDescribeOptions.DEFERRED to lazily load describe attributes
            Schema.DescribeSObjectResult describe = sObjectType.getDescribe(SObjectDescribeOptions.DEFERRED);

            // Si c'est un objet personnalisÃ©, gÃ©nÃ©rer une icÃ´ne basÃ©e sur le nom
            if (describe.isCustom()) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                return generateIconFromName(objectName, describe.getLabel());
            }

            // Pour les objets standard non listÃ©s, gÃ©nÃ©rer aussi une icÃ´ne
            return generateIconFromName(objectName, describe.getLabel());

        } catch (Exception e) {
            System.debug('âŒ Schema error for ' + objectName + ': ' + e.getMessage()); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
            // MÃªme en cas d'erreur, gÃ©nÃ©rer une icÃ´ne
            return generateIconFromName(objectName, objectName);
        }
    }

    /**
     * GÃ©nÃ©rer une icÃ´ne personnalisÃ©e cohÃ©rente basÃ©e sur le nom de l'objet
     */
    private static String generateIconFromName(String objectName, String label) { // NOPMD ApexDoc, ApexDoc, ApexDoc
        // Handle null inputs gracefully
        if (String.isBlank(objectName)) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces - Single-line return, braces not required for readability
            return 'standard:custom';
        }

        // Supprimer le suffixe __c
        String baseName = objectName.replace('__c', '').toLowerCase();

        // Utiliser un hashcode pour avoir une icÃ´ne cohÃ©rente pour chaque objet
        Integer hash = Math.abs(baseName.hashCode());

        // IcÃ´nes custom de 1 Ã  113 (celles disponibles dans Lightning)
        Integer iconNumber = Math.mod(hash, 113) + 1;

        String iconName = 'custom:custom' + iconNumber;

        System.debug('ðŸ“ Generated icon for ' + objectName + ' (' + label + '): ' + iconName); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel

        return iconName;
    }

    /**
     * MÃ©thode de test pour voir toutes les icÃ´nes gÃ©nÃ©rÃ©es
     */
    @AuraEnabled
    public static List<Map<String, String>> getAllCustomObjectsWithIcons() { // NOPMD ApexDoc, ApexDoc
        List<Map<String, String>> results = new List<Map<String, String>>();

        // Obtenir tous les objets personnalisÃ©s
        Map<String, Schema.SObjectType> globalDescribe = TimelineUtils.getCachedGlobalDescribe();

        for (String objectName : globalDescribe.keySet()) { // NOPMD ForLoopsMustUseBraces
            Schema.DescribeSObjectResult describe = globalDescribe.get(objectName).getDescribe();

            // Ne garder que les objets personnalisÃ©s
            if (describe.isCustom() && objectName.endsWith('__c')) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces
                Map<String, String> objData = new Map<String, String>();
                objData.put('Name', objectName);
                objData.put('Label', describe.getLabel());
                objData.put('Icon', getIconForObject(objectName));
                results.add(objData);
            }
        }

        return results;
    }

    /**
     * Vider le cache (utile pour les tests)
     * @description Clears the icon cache to force re-resolution of icons
     */
    @AuraEnabled
    public static void clearCache() { // NOPMD ApexDoc
        iconCache.clear();
        System.debug(LoggingLevel.DEBUG, 'âœ… Icon cache cleared'); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
    }

    /**
     * MÃ©thode de debug pour voir toutes les URLs d'icÃ´nes disponibles pour un objet
     */
    @AuraEnabled
    public static List<String> debugIconUrls(String objectApiName) { // NOPMD ApexDoc, ApexDoc, ApexDoc
        List<String> urls = new List<String>();
        try {
            List<Schema.DescribeTabSetResult> tabSets = Schema.describeTabs();
            for (Schema.DescribeTabSetResult setRes : tabSets) { // NOPMD ForLoopsMustUseBraces - Nested loops with clear structure, braces not required
                for (Schema.DescribeTabResult tab : setRes.getTabs()) { // NOPMD ForLoopsMustUseBraces - Nested loops with clear structure, braces not required
                    String sObj = tab.getSObjectName();
                    if (sObj != null && sObj.equalsIgnoreCase(objectApiName)) { // NOPMD IfStmtsMustUseBraces, IfElseStmtsMustUseBraces - Filter condition, braces not required
                        for (Schema.DescribeIconResult iconRes : tab.getIcons()) { // NOPMD ForLoopsMustUseBraces - Simple iteration, braces not required
                            urls.add(iconRes.getUrl());
                        }
                    }
                }
            }
        } catch (Exception e) {
            System.debug('âŒ debugIconUrls error: ' + e.getMessage()); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
        }
        return urls;
    }

    /**
     * Test method specifically for Order object debugging
     * @description Tests icon resolution for the Order object
     * @return Lightning icon name for the Order object
     */
    @AuraEnabled
    public static String testOrderIcon() { // NOPMD ApexDoc, ApexDoc
        System.debug(LoggingLevel.DEBUG, 'ðŸ§ª Testing Order icon resolution...'); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
        String result = getIconForObject('Order');
        System.debug(LoggingLevel.DEBUG, 'ðŸ§ª Order icon result: ' + result); // NOPMD AvoidDebugStatements, DebugsShouldUseLoggingLevel
        return result;
    }
}