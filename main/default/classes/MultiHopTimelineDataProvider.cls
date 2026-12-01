/**
 * @description Apex Data Provider for Activity Timeline indirect (multi-hop) relationships.
 * Reuses the multi-hop JSON contract produced by timelineConfiguration / multiHopConfigBuilder
 * and returns TimelineItem rows via USER_MODE SOQL (CRUD/FLS + sharing).
 *
 * Example NHBC path: Claim → Doc_Gen_Details__c → Doc_Gen_Request__c
 * WHERE Doc_Gen_Details__r.Claim__r.Id = :recordId
 *
 * @author Timeline Plugin
 * @version 1.0
 */
public with sharing class MultiHopTimelineDataProvider {
    private static final Integer MAX_SOURCES = 3;
    private static final Integer MAX_PATH_HOPS = 4;
    private static final Integer DEFAULT_MAX_RECORDS = 500;
    private static final Integer MAX_RECORDS = 50000;
    private static final Integer MAX_DISPLAY_FIELDS = 7;
    private static final String CONFIG_OBJECT = 'Timeline_Multi_Hop_Config__c';
    private static final String FIELD_PARENT_OBJECT = 'Parent_Object__c';
    private static final String FIELD_CONFIGURATION_NAME = 'Configuration_Name__c';
    private static final String FIELD_MULTI_HOP_JSON = 'Multi_Hop_Sources_JSON__c';
    private static final Pattern API_NAME_PATTERN = Pattern.compile(
        '^(?:[A-Za-z][A-Za-z0-9]*__)?[A-Za-z][A-Za-z0-9_]*(?:__c|__r|__x|__mdt)?$'
    );

    private static String cachedPackageNamespace;

    /**
     * @description Aura entry point: load multi-hop timeline items for a parent record.
     * App Builder JSON override wins; otherwise loads Timeline_Multi_Hop_Config__c.
     * Soft-fail per source — never throws for empty / invalid config (except access denial).
     * @param recordId Parent record Id
     * @param parentObjectApiName Parent object API name (e.g. Claim__c)
     * @param configurationName Dynamic Timeline configuration name
     * @param multiHopSourcesJson Optional App Builder / client JSON override
     * @return Timeline items for configured leaf objects
     */
    @AuraEnabled
    public static List<TimelineItem> getMultiHopTimelineData(
        String recordId,
        String parentObjectApiName,
        String configurationName,
        String multiHopSourcesJson
    ) {
        TimelinePermissionChecker.enforceTimelineAccess();
        List<TimelineItem> results = new List<TimelineItem>();

        try {
            if (!isValidSalesforceId(recordId)) {
                return results;
            }

            String jsonPayload = resolveSourcesJson(
                multiHopSourcesJson,
                parentObjectApiName,
                configurationName
            );
            if (String.isBlank(jsonPayload)) {
                return results;
            }

            ParsedConfig cfg = parseSources(jsonPayload);
            if (cfg.sources.isEmpty()) {
                return results;
            }

            Set<String> seenIds = new Set<String>();
            for (SourceConfig source : cfg.sources) {
                try {
                    List<TimelineItem> batch = fetchSource(source, recordId);
                    for (TimelineItem item : batch) {
                        if (item == null || String.isBlank(item.id) || seenIds.contains(item.id)) {
                            continue;
                        }
                        seenIds.add(item.id);
                        results.add(item);
                    }
                } catch (Exception sourceEx) {
                    System.debug(
                        LoggingLevel.WARN,
                        'Multi-hop source skipped: ' +
                            (source != null ? source.leafObject : 'null') +
                            ' — ' +
                            sourceEx.getMessage()
                    ); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel
                }
            }

            if (!results.isEmpty()) {
                results.sort(new TimelineItemComparator());
            }
        } catch (AuraHandledException ahe) {
            throw ahe;
        } catch (Exception e) {
            System.debug(
                LoggingLevel.ERROR,
                'MultiHopTimelineDataProvider error: ' + e.getMessage()
            ); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel
        }

        return results;
    }

    /**
     * @description Resolve JSON: non-blank override wins; else companion config record.
     */
    @TestVisible
    private static String resolveSourcesJson(
        String multiHopSourcesJson,
        String parentObjectApiName,
        String configurationName
    ) {
        if (String.isNotBlank(multiHopSourcesJson)) {
            return multiHopSourcesJson.trim();
        }
        if (String.isBlank(parentObjectApiName) || String.isBlank(configurationName)) {
            return null;
        }
        String cacheKey =
            'multihop_cfg_' + parentObjectApiName + '_' + configurationName;
        Object cached = TimelineCacheManager.getOrCompute(
            cacheKey,
            TimelineCacheManager.CacheType.CONFIG,
            new ConfigJsonDataProvider(parentObjectApiName, configurationName)
        );
        return cached == null ? null : String.valueOf(cached);
    }

    /**
     * @description Parse and normalize multi-hop JSON (same contract as LWC GraphQL loader).
     */
    @TestVisible
    private static ParsedConfig parseSources(String jsonPayload) {
        ParsedConfig cfg = new ParsedConfig();
        if (String.isBlank(jsonPayload)) {
            return cfg;
        }
        Object rootObj;
        try {
            rootObj = JSON.deserializeUntyped(jsonPayload);
        } catch (Exception e) {
            return cfg;
        }
        if (!(rootObj instanceof Map<String, Object>)) {
            return cfg;
        }
        Map<String, Object> root = (Map<String, Object>) rootObj;
        List<Object> rawList;
        if (root.containsKey('sources') && root.get('sources') instanceof List<Object>) {
            rawList = (List<Object>) root.get('sources');
        } else {
            return cfg;
        }

        Integer defaultsFirst = DEFAULT_MAX_RECORDS;
        if (root.get('defaults') instanceof Map<String, Object>) {
            Map<String, Object> defaults = (Map<String, Object>) root.get('defaults');
            defaultsFirst = clampInt(defaults.get('first'), DEFAULT_MAX_RECORDS, MAX_RECORDS);
        }

        for (Object raw : rawList) {
            if (cfg.sources.size() >= MAX_SOURCES) {
                break;
            }
            SourceConfig source = normalizeSource(raw, defaultsFirst);
            if (source != null) {
                cfg.sources.add(source);
            }
        }
        return cfg;
    }

    private static SourceConfig normalizeSource(Object raw, Integer defaultsFirst) {
        if (!(raw instanceof Map<String, Object>)) {
            return null;
        }
        Map<String, Object> m = (Map<String, Object>) raw;
        String leafObject = firstNonBlank(
            stringVal(m.get('leafObject')),
            firstNonBlank(stringVal(m.get('objectApiName')), stringVal(m.get('object')))
        );
        if (!isApiName(leafObject)) {
            return null;
        }

        List<Object> pathRaw = m.get('path') instanceof List<Object>
            ? (List<Object>) m.get('path')
            : new List<Object>();
        if (pathRaw.isEmpty() || pathRaw.size() > MAX_PATH_HOPS) {
            return null;
        }

        List<PathHop> path = new List<PathHop>();
        for (Integer i = 0; i < pathRaw.size(); i++) {
            PathHop hop = normalizeHop(pathRaw[i], i == pathRaw.size() - 1);
            if (hop == null) {
                return null;
            }
            path.add(hop);
        }

        String titleField = firstNonBlank(stringVal(m.get('titleField')), 'Name');
        String dateField = firstNonBlank(stringVal(m.get('dateField')), 'CreatedDate');
        if (!isApiName(titleField) || !isApiName(dateField)) {
            return null;
        }

        List<String> displayFields = new List<String>();
        if (m.get('displayFields') instanceof List<Object>) {
            for (Object f : (List<Object>) m.get('displayFields')) {
                if (displayFields.size() >= MAX_DISPLAY_FIELDS) {
                    break;
                }
                String fieldName = stringVal(f);
                if (String.isNotBlank(fieldName) && isDisplayFieldPath(fieldName)) {
                    displayFields.add(fieldName);
                }
            }
        }

        List<String> keyFields = parseKeyFieldNames(m, displayFields, titleField, dateField);

        SourceConfig source = new SourceConfig();
        source.key = firstNonBlank(stringVal(m.get('key')), leafObject);
        source.label = firstNonBlank(stringVal(m.get('label')), leafObject);
        source.leafObject = leafObject;
        source.titleField = titleField;
        source.dateField = dateField;
        source.displayFields = displayFields;
        source.keyFields = keyFields;
        source.iconName = firstNonBlank(stringVal(m.get('iconName')), 'standard:custom');
        source.maxRecords = clampInt(m.get('maxRecords'), defaultsFirst, MAX_RECORDS);
        source.path = path;
        return source;
    }

    /**
     * @description Resolve key field API names from JSON (keyFields / keyField1+2)
     * or fall back to the first display fields (skipping title/date).
     */
    private static List<String> parseKeyFieldNames(
        Map<String, Object> m,
        List<String> displayFields,
        String titleField,
        String dateField
    ) {
        List<String> keyFields = new List<String>();
        if (m.get('keyFields') instanceof List<Object>) {
            for (Object f : (List<Object>) m.get('keyFields')) {
                if (keyFields.size() >= 2) {
                    break;
                }
                String fieldName = stringVal(f);
                if (String.isNotBlank(fieldName) &&
                    isDisplayFieldPath(fieldName) &&
                    !keyFields.contains(fieldName)) {
                    keyFields.add(fieldName);
                }
            }
        }
        if (keyFields.isEmpty()) {
            String keyField1 = stringVal(m.get('keyField1'));
            String keyField2 = stringVal(m.get('keyField2'));
            if (String.isNotBlank(keyField1) && isDisplayFieldPath(keyField1)) {
                keyFields.add(keyField1);
            }
            if (String.isNotBlank(keyField2) &&
                isDisplayFieldPath(keyField2) &&
                !keyFields.contains(keyField2)) {
                keyFields.add(keyField2);
            }
        }
        if (keyFields.isEmpty() && displayFields != null) {
            for (String fieldName : displayFields) {
                if (keyFields.size() >= 2) {
                    break;
                }
                if (String.isBlank(fieldName) ||
                    fieldName == titleField ||
                    fieldName == dateField ||
                    fieldName.contains('.')) {
                    continue;
                }
                keyFields.add(fieldName);
            }
        }
        return keyFields;
    }

    private static PathHop normalizeHop(Object raw, Boolean isLast) {
        if (!(raw instanceof Map<String, Object>)) {
            return null;
        }
        Map<String, Object> hopMap = (Map<String, Object>) raw;
        String relationshipName = firstNonBlank(
            stringVal(hopMap.get('relationshipName')),
            stringVal(hopMap.get('relationship'))
        );
        String filterField = stringVal(hopMap.get('filterField'));
        if (String.isBlank(filterField) && isLast) {
            filterField = 'Id';
        }
        if (String.isNotBlank(relationshipName) && !isApiName(relationshipName)) {
            return null;
        }
        if (String.isNotBlank(filterField) && !isApiName(filterField)) {
            return null;
        }
        if (String.isBlank(relationshipName) && String.isBlank(filterField)) {
            return null;
        }
        if (!isLast && String.isBlank(relationshipName)) {
            return null;
        }
        PathHop hop = new PathHop();
        hop.relationshipName = relationshipName;
        hop.filterField = isLast ? (String.isBlank(filterField) ? 'Id' : filterField) : null;
        return hop;
    }

    /**
     * @description Query one multi-hop source and map to TimelineItem.
     */
    @TestVisible
    private static List<TimelineItem> fetchSource(SourceConfig source, String recordId) {
        List<TimelineItem> items = new List<TimelineItem>();
        if (source == null || String.isBlank(source.leafObject)) {
            return items;
        }

        Schema.SObjectType leafType = resolveSObjectType(source.leafObject);
        if (leafType == null) {
            return items;
        }
        Schema.DescribeSObjectResult leafDescribe = leafType.getDescribe(
            SObjectDescribeOptions.DEFERRED
        );
        if (!leafDescribe.isAccessible() || !leafDescribe.isQueryable()) {
            return items;
        }
        String resolvedLeafName = leafDescribe.getName();

        String wherePath = buildValidatedWherePath(resolvedLeafName, source.path);
        if (String.isBlank(wherePath)) {
            return items;
        }

        Set<String> fieldsToSelect = buildSelectFields(resolvedLeafName, source, leafDescribe);
        if (fieldsToSelect.isEmpty() || !fieldsToSelect.contains('Id')) {
            return items;
        }

        String orderByField = resolveOrderByField(resolvedLeafName, source.dateField, leafDescribe);
        Integer limitSize = source.maxRecords > 0 ? source.maxRecords : DEFAULT_MAX_RECORDS;

        // SECURITY: object/field/relationship tokens validated via Schema; Id bound as :recordId
        String query =
            'SELECT ' +
            String.join(new List<String>(fieldsToSelect), ', ') +
            ' FROM ' +
            resolvedLeafName +
            ' WHERE ' +
            wherePath +
            ' = :recordId';
        if (String.isNotBlank(orderByField)) {
            query += ' ORDER BY ' + orderByField + ' DESC';
        }
        query += ' LIMIT ' + limitSize;

        List<SObject> records = Database.query(query, AccessLevel.USER_MODE); // NOPMD ApexSOQLInjection - tokens Schema-validated; Id bind variable
        for (SObject record : records) {
            TimelineItem item = mapToTimelineItem(record, source, resolvedLeafName);
            if (item != null && String.isNotBlank(item.id)) {
                items.add(item);
            }
        }
        return items;
    }

    /**
     * @description Validate path hops against Schema and build dotted WHERE left-hand side.
     * Direct: AccountId  |  Account.Id
     * Via: Doc_Gen_Details__r.Claim__r.Id
     */
    @TestVisible
    private static String buildValidatedWherePath(String leafObjectApiName, List<PathHop> path) {
        if (String.isBlank(leafObjectApiName) || path == null || path.isEmpty()) {
            return null;
        }

        Schema.SObjectType currentType = resolveSObjectType(leafObjectApiName);
        if (currentType == null) {
            return null;
        }

        List<String> segments = new List<String>();
        for (Integer i = 0; i < path.size(); i++) {
            PathHop hop = path[i];
            Boolean isLast = i == path.size() - 1;
            Map<String, Schema.SObjectField> fieldMap = currentType
                .getDescribe(SObjectDescribeOptions.DEFERRED)
                .fields.getMap();

            if (String.isNotBlank(hop.relationshipName)) {
                Schema.SObjectField relField = findLookupByRelationshipName(
                    fieldMap,
                    hop.relationshipName
                );
                if (relField == null) {
                    return null;
                }
                Schema.DescribeFieldResult relDescribe = relField.getDescribe();
                if (!relDescribe.isAccessible()) {
                    return null;
                }
                String relName = relDescribe.getRelationshipName();
                if (String.isBlank(relName)) {
                    return null;
                }
                segments.add(relName);

                if (isLast) {
                    String filterField = String.isBlank(hop.filterField) ? 'Id' : hop.filterField;
                    if (!isApiName(filterField)) {
                        return null;
                    }
                    List<Schema.SObjectType> refs = relDescribe.getReferenceTo();
                    if (refs == null || refs.isEmpty()) {
                        return null;
                    }
                    Schema.SObjectType parentType = refs[0];
                    Map<String, Schema.SObjectField> parentFields = parentType
                        .getDescribe(SObjectDescribeOptions.DEFERRED)
                        .fields.getMap();
                    if (!parentFields.containsKey(filterField) &&
                        !parentFields.containsKey(filterField.toLowerCase())) {
                        // Id is always valid on parent
                        if (!'Id'.equalsIgnoreCase(filterField)) {
                            return null;
                        }
                    }
                    segments.add(filterField);
                } else {
                    List<Schema.SObjectType> refs = relDescribe.getReferenceTo();
                    if (refs == null || refs.isEmpty()) {
                        return null;
                    }
                    currentType = refs[0];
                }
            } else if (isLast && String.isNotBlank(hop.filterField)) {
                // Direct scalar lookup / Id on leaf
                if (!isApiName(hop.filterField)) {
                    return null;
                }
                Schema.SObjectField filterFld = fieldMap.get(hop.filterField);
                if (filterFld == null) {
                    filterFld = fieldMap.get(hop.filterField.toLowerCase());
                }
                if (filterFld == null && !'Id'.equalsIgnoreCase(hop.filterField)) {
                    return null;
                }
                if (filterFld != null && !filterFld.getDescribe().isAccessible()) {
                    return null;
                }
                segments.add(hop.filterField);
            } else {
                return null;
            }
        }

        if (segments.isEmpty()) {
            return null;
        }
        return String.join(segments, '.');
    }

    private static Schema.SObjectField findLookupByRelationshipName(
        Map<String, Schema.SObjectField> fieldMap,
        String relationshipName
    ) {
        if (fieldMap == null || String.isBlank(relationshipName)) {
            return null;
        }
        for (Schema.SObjectField field : fieldMap.values()) {
            Schema.DescribeFieldResult d = field.getDescribe();
            if (d.getType() != Schema.DisplayType.REFERENCE) {
                continue;
            }
            String relName = d.getRelationshipName();
            if (String.isNotBlank(relName) && relName.equalsIgnoreCase(relationshipName)) {
                return field;
            }
        }
        return null;
    }

    private static Set<String> buildSelectFields(
        String leafObjectApiName,
        SourceConfig source,
        Schema.DescribeSObjectResult leafDescribe
    ) {
        Set<String> fields = new Set<String>{ 'Id' };
        Map<String, Schema.SObjectField> fieldMap = leafDescribe.fields.getMap();

        addAccessibleField(fields, fieldMap, source.titleField);
        addAccessibleField(fields, fieldMap, source.dateField);
        addAccessibleField(fields, fieldMap, 'LastModifiedDate');
        addAccessibleField(fields, fieldMap, 'CreatedDate');

        String preferred = TimelineUtils.getPreferredActivityTitleField(leafObjectApiName);
        if (String.isNotBlank(preferred)) {
            addAccessibleField(fields, fieldMap, preferred);
        }

        if (source.displayFields != null) {
            Integer added = 0;
            for (String displayField : source.displayFields) {
                if (added >= MAX_DISPLAY_FIELDS) {
                    break;
                }
                if (String.isBlank(displayField) || displayField.contains('.')) {
                    continue;
                }
                Integer before = fields.size();
                addAccessibleField(fields, fieldMap, displayField);
                if (fields.size() > before) {
                    added++;
                }
            }
        }
        if (source.keyFields != null) {
            for (String keyField : source.keyFields) {
                if (String.isBlank(keyField) || keyField.contains('.')) {
                    continue;
                }
                addAccessibleField(fields, fieldMap, keyField);
            }
        }
        return fields;
    }

    private static void addAccessibleField(
        Set<String> fields,
        Map<String, Schema.SObjectField> fieldMap,
        String fieldName
    ) {
        if (String.isBlank(fieldName) || fieldMap == null) {
            return;
        }
        Schema.SObjectField field = fieldMap.get(fieldName);
        if (field == null) {
            field = fieldMap.get(fieldName.toLowerCase());
        }
        if (field == null) {
            return;
        }
        Schema.DescribeFieldResult d = field.getDescribe();
        if (d.isAccessible()) {
            fields.add(d.getName());
        }
    }

    private static String resolveOrderByField(
        String leafObjectApiName,
        String dateField,
        Schema.DescribeSObjectResult leafDescribe
    ) {
        Map<String, Schema.SObjectField> fieldMap = leafDescribe.fields.getMap();
        List<String> candidates = new List<String>{
            dateField,
            'LastModifiedDate',
            'CreatedDate',
            'Id'
        };
        for (String candidate : candidates) {
            if (String.isBlank(candidate)) {
                continue;
            }
            Schema.SObjectField field = fieldMap.get(candidate);
            if (field == null) {
                field = fieldMap.get(candidate.toLowerCase());
            }
            if (field == null) {
                continue;
            }
            Schema.DescribeFieldResult d = field.getDescribe();
            if (d.isAccessible() && d.isSortable()) {
                return d.getName();
            }
        }
        return null;
    }

    private static TimelineItem mapToTimelineItem(
        SObject record,
        SourceConfig source,
        String leafObjectApiName
    ) {
        TimelineItem item = new TimelineItem();
        item.id = (String) record.get('Id');
        item.title = TimelineUtils.resolveActivityTitle(
            record,
            leafObjectApiName,
            source.titleField
        );
        if (String.isBlank(item.title)) {
            item.title = source.label + ' (' + item.id + ')';
        }
        item.type = source.label;
        item.objectApiName = leafObjectApiName;
        item.activityDate = coerceToDateTime(record, source.dateField);
        if (item.activityDate == null) {
            item.activityDate = coerceToDateTime(record, 'CreatedDate');
        }
        item.activityDateType = TimelineUtils.getFieldDateType(
            leafObjectApiName,
            source.dateField
        );
        item.lastModified = coerceToDateTime(record, 'LastModifiedDate');
        item.recordUrl = '/lightning/r/' + leafObjectApiName + '/' + item.id + '/view';
        item.icon = source.iconName;
        item.isSampleData = false;
        item.description = '';
        item.multiHopKey = source.key;
        Map<String, Schema.SObjectField> fieldMap = record.getSObjectType()
            .getDescribe()
            .fields.getMap();
        item.displayFields = buildDisplayFieldsMap(record, source, fieldMap);
        item.keyFields = buildKeyFieldsMap(record, source, fieldMap);
        return item;
    }

    /**
     * @description Collapsed-view key fields (field1/field2) — same contract as GenericTimelineDataController.
     */
    @TestVisible
    private static Map<String, Object> buildKeyFieldsMap(
        SObject record,
        SourceConfig source,
        Map<String, Schema.SObjectField> fieldMap
    ) {
        Map<String, Object> keyFieldsMap = new Map<String, Object>();
        List<String> keyFieldNames = source != null ? source.keyFields : null;
        if (keyFieldNames == null || keyFieldNames.isEmpty()) {
            return keyFieldsMap;
        }
        Integer slot = 0;
        for (String fieldName : keyFieldNames) {
            if (slot >= 2) {
                break;
            }
            if (String.isBlank(fieldName) || fieldName.contains('.')) {
                continue;
            }
            String value = getFieldValueAsString(record, fieldName);
            String fieldLabel = resolveFieldLabel(fieldMap, fieldName);
            slot++;
            keyFieldsMap.put(
                'field' + slot,
                new Map<String, Object>{
                    'label' => fieldLabel,
                    'value' => value,
                    'apiName' => fieldName
                }
            );
        }
        return keyFieldsMap;
    }

    /**
     * @description Expanded-view display fields with label/value (Generic-compatible).
     */
    @TestVisible
    private static Map<String, Object> buildDisplayFieldsMap(
        SObject record,
        SourceConfig source,
        Map<String, Schema.SObjectField> fieldMap
    ) {
        Map<String, Object> displayFieldsMap = new Map<String, Object>();
        if (source == null || source.displayFields == null) {
            return displayFieldsMap;
        }
        Integer mapped = 0;
        for (String fieldName : source.displayFields) {
            if (mapped >= MAX_DISPLAY_FIELDS) {
                break;
            }
            if (String.isBlank(fieldName) || fieldName.contains('.')) {
                continue;
            }
            if (fieldName == 'Id' ||
                fieldName == 'SystemModstamp' ||
                fieldName == 'LastActivityDate') {
                continue;
            }
            if (source.dateField != null && fieldName == source.dateField) {
                continue;
            }
            String value = getFieldValueAsString(record, fieldName);
            String fieldLabel = resolveFieldLabel(fieldMap, fieldName);
            displayFieldsMap.put(
                fieldName,
                new Map<String, Object>{
                    'label' => fieldLabel,
                    'value' => value
                }
            );
            mapped++;
        }
        return displayFieldsMap;
    }

    private static String resolveFieldLabel(
        Map<String, Schema.SObjectField> fieldMap,
        String fieldName
    ) {
        if (fieldMap == null || String.isBlank(fieldName)) {
            return fieldName;
        }
        Schema.SObjectField field = fieldMap.get(fieldName);
        if (field == null) {
            field = fieldMap.get(fieldName.toLowerCase());
        }
        if (field == null) {
            return fieldName;
        }
        return field.getDescribe().getLabel();
    }

    private static String getFieldValueAsString(SObject record, String fieldName) {
        if (record == null || String.isBlank(fieldName)) {
            return '';
        }
        try {
            Object value = record.get(fieldName);
            return value == null ? '' : String.valueOf(value);
        } catch (Exception e) {
            return '';
        }
    }

    private static DateTime coerceToDateTime(SObject record, String fieldName) {
        if (record == null || String.isBlank(fieldName)) {
            return null;
        }
        try {
            Object value = record.get(fieldName);
            if (value == null) {
                return null;
            }
            if (value instanceof DateTime) {
                return (DateTime) value;
            }
            if (value instanceof Date) {
                return DateTime.newInstance((Date) value, Time.newInstance(0, 0, 0, 0));
            }
        } catch (Exception e) {
            return null;
        }
        return null;
    }

    /**
     * @description Load Multi_Hop_Sources_JSON__c from companion object (local or namespaced).
     */
    @TestVisible
    private static String loadConfigJsonFromCompanion(
        String parentObjectApiName,
        String configurationName
    ) {
        if (String.isBlank(parentObjectApiName) || String.isBlank(configurationName)) {
            return null;
        }
        if (!isApiName(parentObjectApiName) &&
            !Pattern.matches('^[A-Za-z][A-Za-z0-9_]*$', parentObjectApiName)) {
            return null;
        }

        List<String> objectCandidates = buildNamespacedCandidates(CONFIG_OBJECT);
        for (String objectApiName : objectCandidates) {
            Schema.SObjectType configType = TimelineUtils.getCachedGlobalDescribe()
                .get(objectApiName);
            if (configType == null) {
                continue;
            }
            Schema.DescribeSObjectResult configDescribe = configType.getDescribe(
                SObjectDescribeOptions.DEFERRED
            );
            if (!configDescribe.isAccessible() || !configDescribe.isQueryable()) {
                continue;
            }

            Map<String, Schema.SObjectField> fields = configDescribe.fields.getMap();
            String parentField = resolveFieldApiName(fields, FIELD_PARENT_OBJECT);
            String nameField = resolveFieldApiName(fields, FIELD_CONFIGURATION_NAME);
            String jsonField = resolveFieldApiName(fields, FIELD_MULTI_HOP_JSON);
            if (String.isBlank(parentField) ||
                String.isBlank(nameField) ||
                String.isBlank(jsonField)) {
                continue;
            }
            if (!fields.get(parentField).getDescribe().isAccessible() ||
                !fields.get(nameField).getDescribe().isAccessible() ||
                !fields.get(jsonField).getDescribe().isAccessible()) {
                continue;
            }

            // Merge sources across duplicate companion rows (same parent + config)
            String soql =
                'SELECT ' +
                jsonField +
                ' FROM ' +
                objectApiName +
                ' WHERE ' +
                parentField +
                ' = :parentObjectApiName AND ' +
                nameField +
                ' = :configurationName ORDER BY LastModifiedDate DESC LIMIT 20';
            try {
                List<SObject> rows = Database.query(soql, AccessLevel.USER_MODE); // NOPMD ApexSOQLInjection - object/field names from Schema
                if (!rows.isEmpty()) {
                    List<String> payloads = new List<String>();
                    for (SObject row : rows) {
                        Object jsonVal = row.get(jsonField);
                        if (jsonVal != null) {
                            payloads.add(String.valueOf(jsonVal));
                        }
                    }
                    String merged = mergeCompanionJsonPayloads(payloads);
                    if (String.isNotBlank(merged)) {
                        return merged;
                    }
                    Object jsonVal = rows[0].get(jsonField);
                    return jsonVal == null ? null : String.valueOf(jsonVal);
                }
            } catch (Exception e) {
                System.debug(
                    LoggingLevel.WARN,
                    'Multi-hop config query failed for ' + objectApiName + ': ' + e.getMessage()
                ); // NOPMD AvoidDebugStatements DebugsShouldUseLoggingLevel
            }
        }
        return null;
    }

    /**
     * @description Union sources from duplicate companion JSON payloads (cap MAX_SOURCES).
     */
    @TestVisible
    private static String mergeCompanionJsonPayloads(List<String> payloads) {
        if (payloads == null || payloads.isEmpty()) {
            return null;
        }
        List<Object> mergedSources = new List<Object>();
        Set<String> seenKeys = new Set<String>();
        Map<String, Object> defaults = new Map<String, Object>{
            'first' => DEFAULT_MAX_RECORDS,
            'maxPages' => 2
        };
        for (String raw : payloads) {
            if (String.isBlank(raw)) {
                continue;
            }
            Object rootObj;
            try {
                rootObj = JSON.deserializeUntyped(raw);
            } catch (Exception e) {
                continue;
            }
            if (!(rootObj instanceof Map<String, Object>)) {
                continue;
            }
            Map<String, Object> root = (Map<String, Object>) rootObj;
            if (root.get('defaults') instanceof Map<String, Object>) {
                defaults.putAll((Map<String, Object>) root.get('defaults'));
            }
            if (!(root.get('sources') instanceof List<Object>)) {
                continue;
            }
            for (Object srcObj : (List<Object>) root.get('sources')) {
                if (!(srcObj instanceof Map<String, Object>)) {
                    continue;
                }
                if (mergedSources.size() >= MAX_SOURCES) {
                    break;
                }
                Map<String, Object> src = (Map<String, Object>) srcObj;
                String key = stringVal(src.get('key'));
                if (String.isBlank(key)) {
                    key =
                        stringVal(src.get('leafObject')) +
                        '|' +
                        stringVal(src.get('viaObject')) +
                        '|' +
                        firstNonBlank(
                            stringVal(src.get('leafToViaLookupField')),
                            stringVal(src.get('directLookupField'))
                        );
                }
                if (String.isBlank(key) || seenKeys.contains(key)) {
                    continue;
                }
                seenKeys.add(key);
                mergedSources.add(src);
            }
            if (mergedSources.size() >= MAX_SOURCES) {
                break;
            }
        }
        if (mergedSources.isEmpty()) {
            return null;
        }
        Map<String, Object> mergedRoot = new Map<String, Object>{
            'sources' => mergedSources,
            'defaults' => defaults
        };
        return JSON.serialize(mergedRoot);
    }

    private static List<String> buildNamespacedCandidates(String localApiName) {
        List<String> candidates = new List<String>{ localApiName };
        String ns = getPackageNamespace();
        if (String.isNotBlank(ns)) {
            candidates.add(ns + localApiName);
        }
        return candidates;
    }

    private static String resolveFieldApiName(
        Map<String, Schema.SObjectField> fields,
        String localName
    ) {
        if (fields == null || String.isBlank(localName)) {
            return null;
        }
        if (fields.containsKey(localName)) {
            return localName;
        }
        String ns = getPackageNamespace();
        if (String.isNotBlank(ns)) {
            String namespaced = ns + localName;
            if (fields.containsKey(namespaced)) {
                return namespaced;
            }
        }
        // Case-insensitive fallback
        for (String key : fields.keySet()) {
            if (key != null &&
                (key.equalsIgnoreCase(localName) ||
                 (String.isNotBlank(ns) && key.equalsIgnoreCase(ns + localName)))) {
                return key;
            }
        }
        return null;
    }

    private static String getPackageNamespace() {
        if (cachedPackageNamespace != null) {
            return cachedPackageNamespace;
        }
        String className = MultiHopTimelineDataProvider.class.getName();
        if (className.contains('.')) {
            String namespace = className.substringBefore('.');
            if (String.isNotBlank(namespace) &&
                !namespace.equalsIgnoreCase('Schema') &&
                !namespace.equalsIgnoreCase('System') &&
                !namespace.equalsIgnoreCase('Database')) {
                cachedPackageNamespace = namespace + '__';
                return cachedPackageNamespace;
            }
        }
        cachedPackageNamespace = '';
        return cachedPackageNamespace;
    }

    private static Schema.SObjectType resolveSObjectType(String objectApiName) {
        if (String.isBlank(objectApiName)) {
            return null;
        }
        Map<String, Schema.SObjectType> globalDescribe = TimelineUtils.getCachedGlobalDescribe();
        if (globalDescribe.containsKey(objectApiName)) {
            return globalDescribe.get(objectApiName);
        }
        String ns = getPackageNamespace();
        if (String.isNotBlank(ns)) {
            String namespaced = ns + objectApiName;
            if (globalDescribe.containsKey(namespaced)) {
                return globalDescribe.get(namespaced);
            }
        }
        return null;
    }

    private static Boolean isValidSalesforceId(String recordId) {
        if (String.isBlank(recordId)) {
            return false;
        }
        try {
            Id.valueOf(recordId);
            return recordId.length() == 15 || recordId.length() == 18;
        } catch (Exception e) {
            return false;
        }
    }

    private static Boolean isApiName(String value) {
        return String.isNotBlank(value) && API_NAME_PATTERN.matcher(value).matches();
    }

    private static Boolean isDisplayFieldPath(String field) {
        List<String> parts = field.split('\\.');
        if (parts.size() > 2) {
            return false;
        }
        for (String part : parts) {
            if (!isApiName(part)) {
                return false;
            }
        }
        return true;
    }

    private static Integer clampInt(Object raw, Integer fallback, Integer maxVal) {
        Integer value = fallback;
        if (raw instanceof Integer) {
            value = (Integer) raw;
        } else if (raw instanceof Decimal) {
            value = ((Decimal) raw).intValue();
        } else if (raw instanceof Long) {
            value = ((Long) raw).intValue();
        } else if (raw instanceof String && String.isNotBlank((String) raw)) {
            try {
                value = Integer.valueOf((String) raw);
            } catch (Exception e) {
                value = fallback;
            }
        }
        if (value == null || value < 1) {
            return fallback;
        }
        return Math.min(value, maxVal);
    }

    private static String stringVal(Object value) {
        return value == null ? null : String.valueOf(value).trim();
    }

    private static String firstNonBlank(String a, String b) {
        return String.isNotBlank(a) ? a : b;
    }

    /**
     * @description Timeline item DTO aligned with GenericTimelineDataController + multiHopKey.
     */
    public class TimelineItem {
        @AuraEnabled public String id;
        @AuraEnabled public String title;
        @AuraEnabled public String description;
        @AuraEnabled public String type;
        @AuraEnabled public String objectApiName;
        @AuraEnabled public DateTime activityDate;
        @AuraEnabled public String activityDateType;
        @AuraEnabled public DateTime lastModified;
        @AuraEnabled public String recordUrl;
        @AuraEnabled public String icon;
        @AuraEnabled public Boolean isSampleData;
        @AuraEnabled public Map<String, Object> keyFields;
        @AuraEnabled public Map<String, Object> displayFields;
        @AuraEnabled public String multiHopKey;
    }

    /**
     * @description Sort newest-first using shared TimelineUtils comparator.
     */
    public class TimelineItemComparator implements Comparator<TimelineItem> {
        /**
         * @description Compare by activityDate descending (via shared util which returns newest first).
         */
        public Integer compare(TimelineItem item1, TimelineItem item2) {
            DateTime d1 = item1 == null ? null : item1.activityDate;
            DateTime d2 = item2 == null ? null : item2.activityDate;
            return TimelineUtils.compareTimelineDates(d1, d2);
        }
    }

    /**
     * @description Lazy loader for companion multi-hop JSON (TimelineCacheManager.DataProvider).
     */
    private with sharing class ConfigJsonDataProvider implements TimelineCacheManager.DataProvider {
        private String parentObjectApiName;
        private String configurationName;

        /**
         * @description Constructor
         * @param parentObjectApiName Parent object API name
         * @param configurationName Configuration name key
         */
        public ConfigJsonDataProvider(String parentObjectApiName, String configurationName) {
            this.parentObjectApiName = parentObjectApiName;
            this.configurationName = configurationName;
        }

        /**
         * @description Load JSON string from Timeline_Multi_Hop_Config__c
         * @return JSON string or null
         */
        public Object getData() {
            return loadConfigJsonFromCompanion(this.parentObjectApiName, this.configurationName);
        }
    }

    @TestVisible
    private class ParsedConfig {
        public List<SourceConfig> sources = new List<SourceConfig>();
    }

    @TestVisible
    private class SourceConfig {
        public String key;
        public String label;
        public String leafObject;
        public String titleField;
        public String dateField;
        public List<String> displayFields;
        public List<String> keyFields;
        public String iconName;
        public Integer maxRecords;
        public List<PathHop> path;
    }

    @TestVisible
    private class PathHop {
        public String relationshipName;
        public String filterField;
    }
}