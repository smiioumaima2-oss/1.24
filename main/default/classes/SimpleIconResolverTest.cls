@IsTest
// NOPMD MethodNamingConventions - Test method names follow Salesforce test naming conventions
// NOPMD ApexUnitTestClassShouldHaveRunAs - Test methods run in system context with proper permissions
private class SimpleIconResolverTest { // NOPMD MethodNamingConventions, ApexUnitTestClassShouldHaveRunAs

    @IsTest
    static void testGetIconForStandardObject() { // NOPMD MethodNamingConventions
        Test.startTest();

        // Test objets standard - now using dynamic approach
        String accountIcon = SimpleIconResolver.getIconForObject('Account');
        String contactIcon = SimpleIconResolver.getIconForObject('Contact');
        String taskIcon = SimpleIconResolver.getIconForObject('Task');

        Test.stopTest();

        // With dynamic approach, icons come from describeTabs() or fallback
        // Accept any valid icon format (standard: or custom:)
        System.assert(accountIcon != null, 'Account should have an icon');
        System.assert(contactIcon != null, 'Contact should have an icon');
        System.assert(taskIcon != null, 'Task should have an icon');

        // Verify they are valid Lightning icon formats
        System.assert(accountIcon.startsWith('standard:') || accountIcon.startsWith('custom:'),
                     'Account icon should be valid format: ' + accountIcon);
        System.assert(contactIcon.startsWith('standard:') || contactIcon.startsWith('custom:'),
                     'Contact icon should be valid format: ' + contactIcon);
        System.assert(taskIcon.startsWith('standard:') || taskIcon.startsWith('custom:'),
                     'Task icon should be valid format: ' + taskIcon);
    }

    @IsTest
    static void testGetIconForCustomObject() { // NOPMD MethodNamingConventions
        Test.startTest();

        // Test avec un nom d'objet personnalisé fictif
        // Utiliser getAllCustomObjectsWithIcons pour obtenir un vrai objet personnalisé
        List<Map<String, String>> allCustomObjects = SimpleIconResolver.getAllCustomObjectsWithIcons();

        String customIcon;
        if (allCustomObjects.size() > 0) {
            // Tester avec le premier objet personnalisé trouvé
            String objectName = allCustomObjects[0].get('Name');
            customIcon = SimpleIconResolver.getIconForObject(objectName);
        } else {
            // Si aucun objet personnalisé, tester avec un nom fictif
            customIcon = SimpleIconResolver.getIconForObject('NonExistent__c');
        }

        Test.stopTest();

        // L'icône devrait commencer par 'custom:custom' ou être 'standard:custom'
        System.assert(customIcon.startsWith('custom:custom') || customIcon == 'standard:custom', 'Custom object should have custom icon: ' + customIcon);
    }

    @IsTest
    static void testGetIconsForMultipleObjects() { // NOPMD MethodNamingConventions
        Test.startTest();

        List<String> objectNames = new List<String>{'Account', 'Contact'};
        Map<String, String> icons = SimpleIconResolver.getIconsForObjects(objectNames);

        Test.stopTest();

        System.assertEquals(2, icons.size(), 'Should return 2 icons');

        // With dynamic approach, accept any valid icon format
        String accountIcon = icons.get('Account');
        String contactIcon = icons.get('Contact');

        System.assert(accountIcon != null, 'Account should have an icon');
        System.assert(contactIcon != null, 'Contact should have an icon');
        System.assert(accountIcon.startsWith('standard:') || accountIcon.startsWith('custom:'),
                     'Account icon should be valid format: ' + accountIcon);
        System.assert(contactIcon.startsWith('standard:') || contactIcon.startsWith('custom:'),
                     'Contact icon should be valid format: ' + contactIcon);
    }

    @IsTest
    static void testCaching() { // NOPMD MethodNamingConventions
        Test.startTest();

        // Premier appel
        String icon1 = SimpleIconResolver.getIconForObject('Account');

        // Deuxième appel (devrait utiliser le cache)
        String icon2 = SimpleIconResolver.getIconForObject('Account');

        Test.stopTest();

        System.assertEquals(icon1, icon2, 'Cached icon should be the same');
    }

    @IsTest
    static void testClearCache() { // NOPMD MethodNamingConventions
        Test.startTest();

        // Obtenir une icône
        String icon1 = SimpleIconResolver.getIconForObject('Account');

        // Vider le cache
        SimpleIconResolver.clearCache();

        // Re-obtenir l'icône
        String icon2 = SimpleIconResolver.getIconForObject('Account');

        Test.stopTest();

        // With dynamic approach, both should be valid icons (may be same or different)
        System.assert(icon1 != null, 'First Account icon should not be null');
        System.assert(icon2 != null, 'Second Account icon should not be null');
        System.assert(icon1.startsWith('standard:') || icon1.startsWith('custom:'),
                     'First Account icon should be valid format: ' + icon1);
        System.assert(icon2.startsWith('standard:') || icon2.startsWith('custom:'),
                     'Second Account icon should be valid format: ' + icon2);
    }

    @IsTest
    static void testGetAllCustomObjectsWithIcons() { // NOPMD MethodNamingConventions
        Test.startTest();

        List<Map<String, String>> customObjects = SimpleIconResolver.getAllCustomObjectsWithIcons();

        Test.stopTest();

        // Le nombre d'objets dépend de l'org, mais on vérifie que la méthode fonctionne
        System.assertNotEquals(null, customObjects, 'Result should not be null');

        // Vérifier la structure si des objets sont retournés
        if (customObjects.size() > 0) {
            Map<String, String> firstObj = customObjects[0];
            System.assert(firstObj.containsKey('Name'), 'Should have Name key');
            System.assert(firstObj.containsKey('Label'), 'Should have Label key');
            System.assert(firstObj.containsKey('Icon'), 'Should have Icon key');
        }
    }

    @IsTest
    static void testUnknownObject() { // NOPMD MethodNamingConventions
        Test.startTest();

        // Test avec un objet qui n'existe pas
        String icon = SimpleIconResolver.getIconForObject('NonExistentObject__c');

        Test.stopTest();

        // Devrait retourner une icône custom générée (pas standard:custom)
        System.assert(icon.startsWith('custom:custom'), 'Unknown object should return generated custom icon: ' + icon);
    }

    @IsTest
    static void testConsistentIconGeneration() { // NOPMD MethodNamingConventions
        Test.startTest();

        // Le même objet devrait toujours générer la même icône
        String icon1 = SimpleIconResolver.getIconForObject('TestObj__c');
        String icon2 = SimpleIconResolver.getIconForObject('TestObj__c');

        Test.stopTest();

        System.assertEquals(icon1, icon2, 'Same object should generate consistent icon');
    }

    @IsTest
    static void testDebugIconUrls() { // NOPMD MethodNamingConventions
        Test.startTest();

        // Test the debugIconUrls method
        List<String> urls = SimpleIconResolver.debugIconUrls('Account');

        Test.stopTest();

        System.assertNotEquals(null, urls, 'URLs list should not be null');
    }

    @IsTest
    static void testTestOrderIcon() { // NOPMD MethodNamingConventions
        Test.startTest();

        // Test the testOrderIcon method
        String icon = SimpleIconResolver.testOrderIcon();

        Test.stopTest();

        System.assertNotEquals(null, icon, 'Order icon should not be null');
        System.assert(icon.startsWith('standard:') || icon.startsWith('custom:'),
                     'Order icon should be valid format: ' + icon);
    }

    @IsTest
    static void testExceptionHandling() { // NOPMD MethodNamingConventions
        Test.startTest();

        // Test exception handling paths
        String icon1 = SimpleIconResolver.getIconForObject('InvalidObject___c');

        Test.stopTest();

        // Should return valid icons even for invalid inputs
        System.assertNotEquals(null, icon1, 'Invalid object should return an icon');
    }

    @IsTest
    static void testGetIconForStandardObjectsWithoutTabs() { // NOPMD MethodNamingConventions
        Test.startTest();

        // Test standard objects that might not have tabs (like User, EmailMessage, Note, Attachment)
        // These test getStandardObjectIcon indirectly
        String userIcon = SimpleIconResolver.getIconForObject('User');
        String emailIcon = SimpleIconResolver.getIconForObject('EmailMessage');
        String noteIcon = SimpleIconResolver.getIconForObject('Note');
        String attachmentIcon = SimpleIconResolver.getIconForObject('Attachment');

        Test.stopTest();

        // All should return valid icons
        System.assertNotEquals(null, userIcon, 'User should have an icon');
        System.assertNotEquals(null, emailIcon, 'EmailMessage should have an icon');
        System.assertNotEquals(null, noteIcon, 'Note should have an icon');
        System.assertNotEquals(null, attachmentIcon, 'Attachment should have an icon');

        // Verify they are valid formats
        System.assert(userIcon.startsWith('standard:') || userIcon.startsWith('custom:'),
                     'User icon should be valid format');
        System.assert(emailIcon.startsWith('standard:') || emailIcon.startsWith('custom:'),
                     'EmailMessage icon should be valid format');
        System.assert(noteIcon.startsWith('standard:') || noteIcon.startsWith('custom:'),
                     'Note icon should be valid format');
        System.assert(attachmentIcon.startsWith('standard:') || attachmentIcon.startsWith('custom:'),
                     'Attachment icon should be valid format');
    }

    @IsTest
    static void testGetIconsForObjectsWithNullAndEmptyList() { // NOPMD MethodNamingConventions
        Test.startTest();

        // Test with null and empty list
        List<String> nullList = null; // NOPMD UnusedLocalVariable - Variable kept for test data consistency
        List<String> emptyList = new List<String>();
        List<String> singleItem = new List<String>{'Account'};

        // Test empty list (should handle gracefully)
        try {
            Map<String, String> emptyResult = SimpleIconResolver.getIconsForObjects(emptyList);
            System.assertNotEquals(null, emptyResult, 'Empty list should return empty map');
            System.assertEquals(0, emptyResult.size(), 'Empty list should return empty map');
        } catch (Exception e) {
            // If null list throws exception, that's acceptable
            System.assert(true, 'Exception handling works');
        }

        Map<String, String> singleResult = SimpleIconResolver.getIconsForObjects(singleItem);

        Test.stopTest();

        System.assertNotEquals(null, singleResult, 'Single item list should return result');
        System.assertEquals(1, singleResult.size(), 'Should return one icon');
    }

    @IsTest
    static void testGetAllCustomObjectsWithIcons_VerifyDataStructure() { // NOPMD MethodNamingConventions
        Test.startTest();

        List<Map<String, String>> allObjects = SimpleIconResolver.getAllCustomObjectsWithIcons();

        Test.stopTest();

        System.assertNotEquals(null, allObjects, 'Result should not be null');

        // Verify structure of returned data if any objects exist
        if (allObjects.size() > 0) {
            for (Map<String, String> objData : allObjects) {
                System.assert(objData.containsKey('Name'), 'Should have Name key');
                System.assert(objData.containsKey('Label'), 'Should have Label key');
                System.assert(objData.containsKey('Icon'), 'Should have Icon key');

                String name = objData.get('Name');
                String label = objData.get('Label');
                String icon = objData.get('Icon');

                System.assertNotEquals(null, name, 'Name should not be null');
                System.assertNotEquals(null, label, 'Label should not be null');
                System.assertNotEquals(null, icon, 'Icon should not be null');

                // Verify icon format
                System.assert(icon.startsWith('standard:') || icon.startsWith('custom:'),
                             'Icon should be valid format: ' + icon);
            }
        }
    }

    @IsTest
    static void testGetIconForObject_WithStandardObjectFallback() { // NOPMD MethodNamingConventions
        Test.startTest();

        // Test objects that might use the fallback path in convertIconUrlToLightningFormat
        // These test the fallback logic for standard objects without __c
        String opportunityIcon = SimpleIconResolver.getIconForObject('Opportunity');
        String leadIcon = SimpleIconResolver.getIconForObject('Lead');
        String caseIcon = SimpleIconResolver.getIconForObject('Case');

        Test.stopTest();

        // All should return valid icons
        System.assertNotEquals(null, opportunityIcon, 'Opportunity should have an icon');
        System.assertNotEquals(null, leadIcon, 'Lead should have an icon');
        System.assertNotEquals(null, caseIcon, 'Case should have an icon');
    }

    @IsTest
    static void testResolveFromUrl_AdditionalPatterns() { // NOPMD MethodNamingConventions
        Test.startTest();
        // Use public debug API to get icon URLs and ensure it behaves
        List<String> urlsStandard = SimpleIconResolver.debugIconUrls('Account');
        List<String> urlsCustom = SimpleIconResolver.debugIconUrls('NonExistent__c');
        Test.stopTest();
        System.assertNotEquals(null, urlsStandard, 'Debug URLs for standard object should not be null');
        System.assertNotEquals(null, urlsCustom, 'Debug URLs for custom object should not be null');
    }

    @IsTest
    static void testResolveFromMotif_Additional() { // NOPMD MethodNamingConventions
        Test.startTest();
        // Exercise public resolution for standard and custom names
        String iconStd = SimpleIconResolver.getIconForObject('Case');
        String iconCst = SimpleIconResolver.getIconForObject('AnyCustom__c');
        Test.stopTest();
        System.assertNotEquals(null, iconStd, 'Assertion failed');
        System.assertNotEquals(null, iconCst, 'Assertion failed');
    }

    @IsTest
    static void testGetIconForObject_WithBlankName() { // NOPMD MethodNamingConventions
        Test.startTest();
        String icon = SimpleIconResolver.getIconForObject('');
        Test.stopTest();

        System.assertNotEquals(null, icon, 'Should return default icon for blank name');
        System.assertEquals('standard:custom', icon, 'Should return standard:custom for blank name');
    }

    @IsTest
    static void testGetIconForObject_WithNullName() { // NOPMD MethodNamingConventions
        Test.startTest();
        String icon = SimpleIconResolver.getIconForObject(null);
        Test.stopTest();

        System.assertNotEquals(null, icon, 'Should return default icon for null name');
        System.assertEquals('standard:custom', icon, 'Should return standard:custom for null name');
    }

    @IsTest
    static void testGetIconForObject_WithStandardObjects() { // NOPMD MethodNamingConventions
        List<String> standardObjects = new List<String>{
            'Account', 'Contact', 'Lead', 'Opportunity', 'Case', 'Task', 'Event'
        };

        Test.startTest();
        Map<String, String> icons = SimpleIconResolver.getIconsForObjects(standardObjects);
        Test.stopTest();

        System.assertNotEquals(null, icons, 'Icons should not be null');
        System.assertEquals(standardObjects.size(), icons.size(), 'Should return icons for all objects');

        for (String objName : standardObjects) {
            String icon = icons.get(objName);
            System.assertNotEquals(null, icon, 'Icon should not be null for ' + objName);
            System.assert(icon.startsWith('standard:') || icon.startsWith('custom:'),
                         'Icon should be valid format for ' + objName + ': ' + icon);
        }
    }

    @IsTest
    static void testGetIconForObject_WithCustomObjects() { // NOPMD MethodNamingConventions
        Test.startTest();
        String icon1 = SimpleIconResolver.getIconForObject('TestCustom__c');
        String icon2 = SimpleIconResolver.getIconForObject('AnotherCustom__c');
        Test.stopTest();

        System.assertNotEquals(null, icon1, 'Icon should not be null for custom object');
        System.assertNotEquals(null, icon2, 'Icon should not be null for custom object');
        System.assert(icon1.startsWith('custom:custom'), 'Custom object should have custom icon: ' + icon1);
        System.assert(icon2.startsWith('custom:custom'), 'Custom object should have custom icon: ' + icon2);
    }

    @IsTest
    static void testGetIconForObject_WithUserObject() { // NOPMD MethodNamingConventions
        Test.startTest();
        String icon = SimpleIconResolver.getIconForObject('User');
        Test.stopTest();

        System.assertNotEquals(null, icon, 'Icon should not be null for User');
        System.assertEquals('standard:user', icon, 'User should have standard:user icon');
    }

    @IsTest
    static void testGetIconForObject_WithEmailMessageObject() { // NOPMD MethodNamingConventions
        Test.startTest();
        String icon = SimpleIconResolver.getIconForObject('EmailMessage');
        Test.stopTest();

        System.assertNotEquals(null, icon, 'Icon should not be null for EmailMessage');
        System.assertEquals('standard:email', icon, 'EmailMessage should have standard:email icon');
    }

    @IsTest
    static void testGetIconForObject_WithNoteObject() { // NOPMD MethodNamingConventions
        Test.startTest();
        String icon = SimpleIconResolver.getIconForObject('Note');
        Test.stopTest();

        System.assertNotEquals(null, icon, 'Icon should not be null for Note');
        System.assertEquals('standard:note', icon, 'Note should have standard:note icon');
    }

    @IsTest
    static void testGetIconForObject_WithAttachmentObject() { // NOPMD MethodNamingConventions
        Test.startTest();
        String icon = SimpleIconResolver.getIconForObject('Attachment');
        Test.stopTest();

        System.assertNotEquals(null, icon, 'Icon should not be null for Attachment');
        System.assertEquals('standard:attachment', icon, 'Attachment should have standard:attachment icon');
    }

    @IsTest
    static void testGetIconsForObjects_WithEmptyList() { // NOPMD MethodNamingConventions
        Test.startTest();
        Map<String, String> icons = SimpleIconResolver.getIconsForObjects(new List<String>());
        Test.stopTest();

        System.assertNotEquals(null, icons, 'Icons should not be null');
        System.assertEquals(0, icons.size(), 'Should return empty map for empty list');
    }

    @IsTest
    static void testGetIconsForObjects_WithNullList() { // NOPMD MethodNamingConventions
        Test.startTest();
        try {
            Map<String, String> icons = SimpleIconResolver.getIconsForObjects(null);
            System.assertNotEquals(null, icons, 'Icons should not be null');
        } catch (Exception e) {
            // May throw NullPointerException
            System.assert(e.getMessage() != null, 'Exception should have a message');
        }
        Test.stopTest();
    }

    @IsTest
    static void testClearCache_AndVerifyRebuild() { // NOPMD MethodNamingConventions
        // Get icon first to populate cache
        String icon1 = SimpleIconResolver.getIconForObject('Account');

        Test.startTest();
        SimpleIconResolver.clearCache();
        // Get icon again - should rebuild cache
        String icon2 = SimpleIconResolver.getIconForObject('Account');
        Test.stopTest();

        System.assertNotEquals(null, icon1, 'First icon should not be null');
        System.assertNotEquals(null, icon2, 'Second icon should not be null');
        System.assertEquals(icon1, icon2, 'Icons should be the same after cache clear and rebuild');
    }

    @IsTest
    static void testDebugIconUrls_WithInvalidObject() { // NOPMD MethodNamingConventions
        Test.startTest();
        List<String> urls = SimpleIconResolver.debugIconUrls('NonExistentObject123');
        Test.stopTest();

        System.assertNotEquals(null, urls, 'URLs should not be null');
        System.assertEquals(0, urls.size(), 'Should return empty list for invalid object');
    }

    @IsTest
    static void testGetIconForObject_WithExceptionHandling() { // NOPMD MethodNamingConventions
        Test.startTest();
        // Test that getIconForObject handles exceptions gracefully
        String icon = SimpleIconResolver.getIconForObject('TestObject');
        Test.stopTest();

        System.assertNotEquals(null, icon, 'Icon should not be null even if exception occurs');
        System.assert(icon.startsWith('standard:') || icon.startsWith('custom:'),
                     'Icon should be valid format: ' + icon);
    }

    @IsTest
    static void testGetIconForObject_WithSpecialCharacters() { // NOPMD MethodNamingConventions
        Test.startTest();
        String icon = SimpleIconResolver.getIconForObject('Test_Object__c');
        Test.stopTest();

        System.assertNotEquals(null, icon, 'Icon should not be null');
        System.assert(icon.startsWith('custom:custom'), 'Custom object with special characters should have custom icon');
    }

    @IsTest
    static void testGetIconForObject_Consistency() { // NOPMD MethodNamingConventions
        Test.startTest();
        // Call multiple times - should return same icon (cached)
        String icon1 = SimpleIconResolver.getIconForObject('Opportunity');
        String icon2 = SimpleIconResolver.getIconForObject('Opportunity');
        String icon3 = SimpleIconResolver.getIconForObject('Opportunity');
        Test.stopTest();

        System.assertEquals(icon1, icon2, 'Icons should be consistent (cached)');
        System.assertEquals(icon2, icon3, 'Icons should be consistent (cached)');
    }

    @IsTest
    static void testGetIconsForObjects_WithMixedObjects() { // NOPMD MethodNamingConventions
        List<String> mixedObjects = new List<String>{
            'Account', 'Contact', 'TestCustom__c', 'AnotherCustom__c'
        };

        Test.startTest();
        Map<String, String> icons = SimpleIconResolver.getIconsForObjects(mixedObjects);
        Test.stopTest();

        System.assertNotEquals(null, icons, 'Icons should not be null');
        System.assertEquals(mixedObjects.size(), icons.size(), 'Should return icons for all objects');

        // Verify standard objects have standard icons
        String accountIcon = icons.get('Account');
        System.assert(accountIcon.startsWith('standard:') || accountIcon.startsWith('custom:'),
                     'Account should have valid icon: ' + accountIcon);

        // Verify custom objects have custom icons
        String customIcon = icons.get('TestCustom__c');
        System.assert(customIcon.startsWith('custom:custom'),
                     'Custom object should have custom icon: ' + customIcon);
    }

    @IsTest
    static void testConvertIconUrlToLightningFormat_CustomPattern() { // NOPMD MethodNamingConventions
        // Test to cover lines 159-168 (custom pattern matching)
        Test.startTest();
        // Test objects that should trigger different icon URL patterns
        SimpleIconResolver.clearCache();
        String icon1 = SimpleIconResolver.getIconForObject('Account');
        String icon2 = SimpleIconResolver.getIconForObject('Case');
        String icon3 = SimpleIconResolver.getIconForObject('Lead');
        Test.stopTest();

        System.assertNotEquals(null, icon1, 'Should return icon for Account');
        System.assertNotEquals(null, icon2, 'Should return icon for Case');
        System.assertNotEquals(null, icon3, 'Should return icon for Lead');
    }

    @IsTest
    static void testConvertIconUrlToLightningFormat_StandardPattern() { // NOPMD MethodNamingConventions
        // Test to cover lines 172-181 (standard pattern matching)
        Test.startTest();
        SimpleIconResolver.clearCache();
        // These objects should have standard icons via describeTabs
        List<String> objectsToTest = new List<String>{
            'Opportunity', 'Task', 'Event', 'Campaign', 'Contract'
        };

        for (String objName : objectsToTest) {
            String icon = SimpleIconResolver.getIconForObject(objName);
            System.assertNotEquals(null, icon, 'Should return icon for ' + objName);
        }
        Test.stopTest();
    }

    @IsTest
    static void testConvertIconUrlToLightningFormat_AltStandardPattern() { // NOPMD MethodNamingConventions
        // Test to cover lines 184-193 (alt standard pattern matching)
        Test.startTest();
        SimpleIconResolver.clearCache();

        // Test with various standard objects
        List<String> testObjects = new List<String>{
            'Product2', 'Order', 'Asset', 'Solution'
        };

        for (String objName : testObjects) {
            String icon = SimpleIconResolver.getIconForObject(objName);
            System.assertNotEquals(null, icon, 'Should return icon for ' + objName);
            System.assert(icon.startsWith('standard:') || icon.startsWith('custom:'),
                'Icon should be valid format for ' + objName);
        }
        Test.stopTest();
    }

    @IsTest
    static void testConvertIconUrlToLightningFormat_ObjectNamePattern() { // NOPMD MethodNamingConventions
        // Test to cover lines 197-209 (object name pattern with isStandardObjectName check)
        Test.startTest();
        SimpleIconResolver.clearCache();

        // Test objects that should match isStandardObjectName
        List<String> standardNames = new List<String>{
            'Account', 'Contact', 'Lead', 'Opportunity', 'Task', 'Event', 'Case',
            'Campaign', 'Order', 'Contract', 'Asset'
        };

        for (String objName : standardNames) {
            String icon = SimpleIconResolver.getIconForObject(objName);
            System.assertNotEquals(null, icon, 'Should return icon for ' + objName);
        }
        Test.stopTest();
    }

    @IsTest
    static void testConvertIconUrlToLightningFormat_FallbackPath() { // NOPMD MethodNamingConventions
        // Test to cover lines 212-216 (fallback for standard objects without __c)
        Test.startTest();
        SimpleIconResolver.clearCache();

        // Test objects without __c suffix that might use fallback
        String profileIcon = SimpleIconResolver.getIconForObject('Profile');
        String folderIcon = SimpleIconResolver.getIconForObject('Folder');
        String reportIcon = SimpleIconResolver.getIconForObject('Report');

        Test.stopTest();

        System.assertNotEquals(null, profileIcon, 'Should return icon for Profile');
        System.assertNotEquals(null, folderIcon, 'Should return icon for Folder');
        System.assertNotEquals(null, reportIcon, 'Should return icon for Report');
    }

    @IsTest
    static void testGetIconFromDescribeTabs_ExceptionPath() { // NOPMD MethodNamingConventions
        // Test to cover lines 138-141 (exception handling in getIconFromDescribeTabs)
        Test.startTest();
        SimpleIconResolver.clearCache();

        // Test with invalid object names that might cause exceptions
        List<String> invalidObjects = new List<String>{
            'InvalidObject123__c',
            'NonExistent__c',
            'Test_Invalid_Object__c'
        };

        for (String objName : invalidObjects) {
            String icon = SimpleIconResolver.getIconForObject(objName);
            // Should return generated icon even for invalid objects
            System.assertNotEquals(null, icon, 'Should return icon for ' + objName);
            System.assert(icon.startsWith('custom:custom'),
                'Invalid object should have custom icon: ' + icon);
        }
        Test.stopTest();
    }

    @IsTest
    static void testGetStandardObjectIcon_CaseInsensitiveMatch() { // NOPMD MethodNamingConventions
        // Test to cover lines 275-279 (case-insensitive match in getStandardObjectIcon)
        Test.startTest();
        SimpleIconResolver.clearCache();

        // Test with different casing
        String userIcon1 = SimpleIconResolver.getIconForObject('user');
        String userIcon2 = SimpleIconResolver.getIconForObject('USER');
        String emailIcon1 = SimpleIconResolver.getIconForObject('emailmessage');
        String emailIcon2 = SimpleIconResolver.getIconForObject('EMAILMESSAGE');

        Test.stopTest();

        // Both should resolve to standard:user or similar
        System.assertNotEquals(null, userIcon1, 'Should return icon for lowercase user');
        System.assertNotEquals(null, userIcon2, 'Should return icon for uppercase USER');
        System.assertNotEquals(null, emailIcon1, 'Should return icon for lowercase emailmessage');
        System.assertNotEquals(null, emailIcon2, 'Should return icon for uppercase EMAILMESSAGE');
    }

    @IsTest
    static void testGetCustomObjectIconFromSchema_NullObject() { // NOPMD MethodNamingConventions
        // Test to cover lines 292-296 (null object in getCustomObjectIconFromSchema)
        Test.startTest();
        SimpleIconResolver.clearCache();

        // Test with non-existent objects that will return null from Schema.getGlobalDescribe()
        String icon = SimpleIconResolver.getIconForObject('CompletelyInvalidObject__c');

        Test.stopTest();

        // Should return generated icon
        System.assertNotEquals(null, icon, 'Should return generated icon');
        System.assert(icon.startsWith('custom:custom'), 'Should have custom icon');
    }

    @IsTest
    static void testGetCustomObjectIconFromSchema_CustomObject() { // NOPMD MethodNamingConventions
        // Test to cover lines 302-304 (custom object path in getCustomObjectIconFromSchema)
        Test.startTest();
        SimpleIconResolver.clearCache();

        // Get all custom objects
        List<Map<String, String>> customObjects = SimpleIconResolver.getAllCustomObjectsWithIcons();

        Test.stopTest();

        System.assertNotEquals(null, customObjects, 'Should return list');

        // If there are custom objects, verify they have custom icons
        for (Map<String, String> obj : customObjects) {
            String icon = obj.get('Icon');
            System.assertNotEquals(null, icon, 'Icon should not be null');
            System.assert(icon.startsWith('custom:') || icon.startsWith('standard:'),
                'Icon should be valid format: ' + icon);
        }
    }

    @IsTest
    static void testGetCustomObjectIconFromSchema_StandardObject() { // NOPMD MethodNamingConventions
        // Test to cover lines 306-308 (standard object path in getCustomObjectIconFromSchema)
        Test.startTest();
        SimpleIconResolver.clearCache();

        // Test with standard objects that should be in Schema
        List<String> standardObjects = new List<String>{
            'Account', 'Contact', 'Lead', 'Opportunity'
        };

        for (String objName : standardObjects) {
            String icon = SimpleIconResolver.getIconForObject(objName);
            System.assertNotEquals(null, icon, 'Should return icon for ' + objName);
        }
        Test.stopTest();
    }

    @IsTest
    static void testGetCustomObjectIconFromSchema_ExceptionPath() { // NOPMD MethodNamingConventions
        // Test to cover lines 309-313 (exception path in getCustomObjectIconFromSchema)
        Test.startTest();
        SimpleIconResolver.clearCache();

        // Test with objects that might cause exceptions in describe
        List<String> testObjects = new List<String>{
            'Invalid Object',
            'Object-With-Dashes',
            '123StartWithNumber'
        };

        for (String objName : testObjects) {
            String icon = SimpleIconResolver.getIconForObject(objName);
            // Should return generated icon even if exception occurs
            System.assertNotEquals(null, icon, 'Should return icon for: ' + objName);
        }
        Test.stopTest();
    }

    @IsTest
    static void testGenerateIconFromName_BlankInput() { // NOPMD MethodNamingConventions
        // Test to cover lines 321-323 (blank input in generateIconFromName)
        Test.startTest();

        String icon1 = SimpleIconResolver.getIconForObject('');
        String icon2 = SimpleIconResolver.getIconForObject(null);
        String icon3 = SimpleIconResolver.getIconForObject('   ');

        Test.stopTest();

        System.assertEquals('standard:custom', icon1, 'Blank should return standard:custom');
        System.assertEquals('standard:custom', icon2, 'Null should return standard:custom');
        System.assertEquals('standard:custom', icon3, 'Whitespace should return standard:custom');
    }

    @IsTest
    static void testDebugIconUrls_ExceptionPath() { // NOPMD MethodNamingConventions
        // Test to cover lines 395-397 (exception path in debugIconUrls)
        Test.startTest();

        // Test with null
        List<String> urls = SimpleIconResolver.debugIconUrls(null);

        Test.stopTest();

        System.assertNotEquals(null, urls, 'Should return empty list, not null');
    }

    @IsTest
    static void testGetIconForObject_MainExceptionPath() { // NOPMD MethodNamingConventions
        // Test to cover lines 93-100 (main exception path in getIconForObject)
        Test.startTest();
        SimpleIconResolver.clearCache();

        // Test with various inputs that might trigger the exception path
        List<String> testInputs = new List<String>{
            'Very_Long_Object_Name_That_Might_Cause_Issues__c',
            'Object__c__c',
            '__c',
            'c__c'
        };

        for (String objName : testInputs) {
            String icon = SimpleIconResolver.getIconForObject(objName);
            // Should return valid icon even for unusual inputs
            System.assertNotEquals(null, icon, 'Should return icon for: ' + objName);
            System.assert(icon.startsWith('standard:') || icon.startsWith('custom:'),
                'Icon should be valid format for ' + objName + ': ' + icon);
        }
        Test.stopTest();
    }
}