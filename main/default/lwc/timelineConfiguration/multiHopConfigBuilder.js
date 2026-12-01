/**
 * P2/A — 2-level multi-hop drafts → GraphQL path JSON.
 * Level 1 = object related to parent; Level 2 = optional leaf via intermediate.
 */

import {
  isMultiHopApiName,
  multiHopRelationKey,
  parseMultiHopRelationKey
} from "./multiHopApiNames";

const MAX_SOURCES = 3;
const MAX_DISPLAY_FIELDS = 7;

/** Sentinel Level-2 key: use Level 1 object only (direct lookup to parent). */
export const MULTI_HOP_DIRECT_ONLY_KEY = "__direct__";

/** System / noisy fields hidden from the multi-hop display picker by default. */
const HIDDEN_DISPLAY_FIELD_NAMES = {
  Id: true,
  IsDeleted: true,
  SystemModstamp: true,
  LastViewedDate: true,
  LastReferencedDate: true,
  UserRecordAccessId: true,
  RecordVisibilityId: true
};

export { isMultiHopApiName, multiHopRelationKey, parseMultiHopRelationKey };

/** Default Lightning icons for common leaf objects. */
const DEFAULT_OBJECT_ICONS = {
  Account: "standard:account",
  Contact: "standard:contact",
  Lead: "standard:lead",
  Opportunity: "standard:opportunity",
  Case: "standard:case",
  Task: "standard:task",
  Event: "standard:event",
  Note: "standard:note",
  EmailMessage: "standard:email",
  Campaign: "standard:campaign",
  Contract: "standard:contract",
  Asset: "standard:asset",
  Order: "standard:orders",
  Quote: "standard:quotes",
  Product2: "standard:product",
  Document: "standard:document",
  ContentDocument: "standard:document",
  ContentVersion: "standard:document"
};

/**
 * @param {string} objectApiName
 * @returns {string}
 */
export function defaultIconForObject(objectApiName) {
  if (!objectApiName) {
    return "standard:custom";
  }
  return DEFAULT_OBJECT_ICONS[objectApiName] || "standard:custom";
}

/**
 * @param {string} objectApiName
 * @returns {string}
 */
export function defaultTitleFieldForObject(objectApiName) {
  return objectApiName === "Case" ||
    objectApiName === "Task" ||
    objectApiName === "Event"
    ? "Subject"
    : "Name";
}

/**
 * Derive GraphQL/UI parent relationship name from a lookup field API name.
 * AccountId → Account ; My_Lookup__c → My_Lookup__r ; Contact → Contact
 * @param {string} lookupField
 * @returns {string|null}
 */
export function relationshipNameFromLookupField(lookupField) {
  const field = String(lookupField || "").trim();
  if (!field || !isMultiHopApiName(field)) {
    return null;
  }
  if (field.endsWith("__c")) {
    return `${field.slice(0, -3)}__r`;
  }
  if (field.endsWith("__r")) {
    return field;
  }
  if (field.endsWith("Id") && field.length > 2) {
    return field.slice(0, -2);
  }
  return field;
}

/**
 * @param {string} [parentObjectApiName]
 * @returns {object}
 */
/**
 * True when a Salesforce field type is Date or DateTime (for timeline positioning).
 * @param {string} fieldType
 * @returns {boolean}
 */
export function isMultiHopDateFieldType(fieldType) {
  const t = String(fieldType || "").toLowerCase();
  return t === "date" || t === "datetime" || t === "date/time";
}

/**
 * Resolve key field API names from draft (explicit Key Field 1/2), matching direct children.
 * Falls back to first display fields only when no key fields were configured.
 * @param {object} draft
 * @param {string[]} displayFields
 * @returns {string[]}
 */
export function resolveMultiHopKeyFieldNames(draft, displayFields) {
  const keys = [];
  const push = (name) => {
    const fieldName = String(name || "").trim();
    if (
      fieldName &&
      isMultiHopApiName(fieldName.split(".")[0]) &&
      !keys.includes(fieldName) &&
      keys.length < 2
    ) {
      keys.push(fieldName);
    }
  };
  if (draft) {
    if (Array.isArray(draft.keyFields)) {
      draft.keyFields.forEach(push);
    }
    push(draft.keyField1);
    push(draft.keyField2);
  }
  if (keys.length > 0) {
    return keys;
  }
  const titleField = draft && draft.titleField ? String(draft.titleField).trim() : "";
  const dateField = draft && draft.dateField ? String(draft.dateField).trim() : "";
  (displayFields || []).forEach((name) => {
    if (name !== titleField && name !== dateField) {
      push(name);
    }
  });
  return keys;
}

/**
 * Pick dateField like Apex buildChildObjectConfig: use a key field only if it is Date/DateTime.
 * @param {object} draft
 * @param {{ name: string, type?: string }[]} [fieldDefs]
 * @returns {string}
 */
export function resolveMultiHopDateField(draft, fieldDefs) {
  const defs = Array.isArray(fieldDefs) ? fieldDefs : [];
  const typeOf = (apiName) => {
    const hit = defs.find((f) => f && f.name === apiName);
    return hit ? hit.type : "";
  };
  const key1 = draft && draft.keyField1 ? String(draft.keyField1).trim() : "";
  const key2 = draft && draft.keyField2 ? String(draft.keyField2).trim() : "";
  if (key1 && isMultiHopDateFieldType(typeOf(key1))) {
    return key1;
  }
  if (key2 && isMultiHopDateFieldType(typeOf(key2))) {
    return key2;
  }
  const existing = draft && draft.dateField ? String(draft.dateField).trim() : "";
  if (existing && isMultiHopApiName(existing.split(".")[0])) {
    // Keep prior dateField when keys are not date-typed (e.g. CreatedDate default)
    if (
      existing !== key1 &&
      existing !== key2 &&
      (!defs.length || isMultiHopDateFieldType(typeOf(existing)) || existing === "CreatedDate")
    ) {
      return existing;
    }
  }
  return "CreatedDate";
}

export function createEmptyMultiHopDraft(parentObjectApiName) {
  return {
    key: "",
    label: "",
    leafObject: "",
    titleField: "Name",
    dateField: "CreatedDate",
    keyField1: "",
    keyField2: "",
    displayFieldsText: "",
    selectedDisplayFields: [],
    iconName: "standard:custom",
    maxRecords: 500,
    linkMode: "via",
    // Direct: lookup on leaf → parent
    directLookupField: "",
    // Via: leaf → intermediate → parent
    viaObject: "",
    leafToViaLookupField: "",
    viaToParentLookupField: parentObjectApiName
      ? `${parentObjectApiName}Id`
      : "AccountId",
    // Level-2 discovery UI (0 / 1 / N)
    linkOptionKey: "",
    linkOptions: [],
    isLinkDiscoveryLoading: false,
    hasNoCompatibleLink: false,
    hasMultipleLinkOptions: false,
    // Interactive wizard (parent → level 1 → optional level 2)
    wizardAskFirstLevel: "",
    wizardFirstLevelObject: "",
    wizardAskSecondLevel: "",
    wizardSecondLevelObject: "",
    secondLevelOptions: [],
    secondLevelChildren: [],
    isSecondLevelLoading: false,
    secondLevelError: "",
    // Simplified relation keys (object|lookupField)
    firstLevelKey: "",
    secondLevelKey: "",
    showAdvanced: false,
    displayFieldOptions: [],
    displayFieldSearch: "",
    isDisplayFieldsLoading: false,
    displayFieldsLoadError: "",
    firstLevelSearch: "",
    secondLevelSearch: "",
    validationAttempted: false
  };
}

/**
 * @param {string} fieldApiName
 * @returns {boolean}
 */
export function isHiddenMultiHopDisplayField(fieldApiName) {
  const name = String(fieldApiName || "");
  return Boolean(HIDDEN_DISPLAY_FIELD_NAMES[name]);
}

/**
 * Filter display-field options by search text (label or API name).
 * @param {Array<{ label?: string, value?: string }>} options
 * @param {string} searchText
 * @returns {Array<{ label?: string, value?: string }>}
 */
export function filterMultiHopDisplayFieldOptions(options, searchText) {
  const list = Array.isArray(options) ? options : [];
  const q = String(searchText || "")
    .trim()
    .toLowerCase();
  const visible = list.filter(
    (opt) => opt && opt.value && !isHiddenMultiHopDisplayField(opt.value)
  );
  if (!q) {
    return visible;
  }
  return visible.filter((opt) => {
    const label = String(opt.label || "").toLowerCase();
    const value = String(opt.value || "").toLowerCase();
    return label.includes(q) || value.includes(q);
  });
}

/**
 * Filter Level 1 / Level 2 relation radio options by search.
 * Matches label, detail, object API name, and lookup field.
 * @param {Array<{ label?: string, detail?: string, value?: string, objectLabel?: string }>} options
 * @param {string} searchText
 * @returns {Array<object>}
 */
export function filterMultiHopRelationOptions(options, searchText) {
  const list = Array.isArray(options) ? options : [];
  const q = String(searchText || "")
    .trim()
    .toLowerCase();
  if (!q) {
    return list;
  }
  return list.filter((opt) => {
    if (!opt) {
      return false;
    }
    const haystack = [
      opt.label,
      opt.detail,
      opt.value,
      opt.objectLabel,
      opt.objectApiName,
      opt.lookupFieldApiName,
      opt.lookupFieldLabel
    ]
      .filter(Boolean)
      .join(" ")
      .toLowerCase();
    return haystack.includes(q);
  });
}

/**
 * Map a persisted Direct/Via draft back into wizard selections.
 * @param {object} draft
 * @returns {object}
 */
export function hydrateMultiHopWizardState(draft) {
  const base =
    draft && typeof draft === "object"
      ? draft
      : createEmptyMultiHopDraft();
  if (base.linkMode === "direct" && base.leafObject) {
    const firstKey = multiHopRelationKey(
      base.leafObject,
      base.directLookupField || base.viaToParentLookupField || ""
    );
    return {
      ...base,
      wizardAskFirstLevel: "yes",
      wizardFirstLevelObject: base.leafObject,
      wizardAskSecondLevel: "no",
      wizardSecondLevelObject: "",
      firstLevelKey: firstKey,
      // Must be __direct__ — empty secondLevelKey clears leafObject on apply
      secondLevelKey: MULTI_HOP_DIRECT_ONLY_KEY
    };
  }
  if (base.linkMode === "via" && base.leafObject && base.viaObject) {
    const firstKey = multiHopRelationKey(
      base.viaObject,
      base.viaToParentLookupField || ""
    );
    const secondKey = multiHopRelationKey(
      base.leafObject,
      base.leafToViaLookupField || ""
    );
    return {
      ...base,
      wizardAskFirstLevel: "yes",
      wizardFirstLevelObject: base.viaObject,
      wizardAskSecondLevel: "yes",
      wizardSecondLevelObject: base.leafObject,
      firstLevelKey: firstKey,
      secondLevelKey: secondKey
    };
  }
  return {
    ...base,
    wizardAskFirstLevel: base.wizardAskFirstLevel || "",
    wizardFirstLevelObject: base.wizardFirstLevelObject || "",
    wizardAskSecondLevel: base.wizardAskSecondLevel || "",
    wizardSecondLevelObject: base.wizardSecondLevelObject || "",
    firstLevelKey: base.firstLevelKey || "",
    secondLevelKey: base.secondLevelKey || ""
  };
}

/**
 * Human-readable path: Parent ← Level1 ← Level2
 * @param {string} parentLabel
 * @param {string} firstLabel
 * @param {string} [secondLabel]
 * @returns {string}
 */
export function buildMultiHopPathSummary(parentLabel, firstLabel, secondLabel) {
  const parts = [parentLabel || "Parent", firstLabel].filter(Boolean);
  if (secondLabel) {
    parts.push(secondLabel);
  }
  return parts.join(" ← ");
}

/**
 * Map a related-lookup DTO (Apex/LWC) to a radio/card option.
 * @param {{ optionKey?: string, objectApiName?: string, objectLabel?: string, lookupFieldApiName?: string, lookupFieldLabel?: string, relationType?: string }} row
 * @returns {{ key: string, value: string, label: string, detail: string, objectApiName: string, lookupFieldApiName: string }}
 */
export function mapRelatedLookupToOption(row) {
  const objectApiName = (row && row.objectApiName) || "";
  const lookupFieldApiName = (row && row.lookupFieldApiName) || "";
  const key =
    (row && row.optionKey) ||
    multiHopRelationKey(objectApiName, lookupFieldApiName);
  const objectLabel = (row && row.objectLabel) || objectApiName;
  const fieldLabel =
    (row && row.lookupFieldLabel) || lookupFieldApiName || "Lookup";
  const relationType = (row && row.relationType) || "Lookup";
  return {
    key,
    value: key,
    label: `${objectLabel} · ${fieldLabel}`,
    detail: `${objectApiName}.${lookupFieldApiName} (${relationType})`,
    objectApiName,
    lookupFieldApiName,
    objectLabel,
    fieldLabel
  };
}

/**
 * Stable key for a Direct/Via link option.
 * @param {object} option
 * @returns {string}
 */
export function linkOptionKey(option) {
  if (!option || typeof option !== "object") {
    return "";
  }
  if (option.key) {
    return String(option.key);
  }
  if (option.linkMode === "direct") {
    return `direct:${option.directLookupField || ""}`;
  }
  return `via:${option.viaObject || ""}:${option.leafToViaLookupField || ""}:${option.viaToParentLookupField || ""}`;
}

/**
 * Build a linkOptionKey from a draft's Direct/Via fields (for restore after load).
 * @param {object} draft
 * @returns {string}
 */
export function linkOptionKeyFromDraft(draft) {
  if (!draft || typeof draft !== "object") {
    return "";
  }
  if (draft.linkOptionKey) {
    return String(draft.linkOptionKey);
  }
  if (draft.linkMode === "direct" && draft.directLookupField) {
    return `direct:${draft.directLookupField}`;
  }
  if (
    draft.linkMode === "via" &&
    draft.viaObject &&
    draft.leafToViaLookupField &&
    draft.viaToParentLookupField
  ) {
    return `via:${draft.viaObject}:${draft.leafToViaLookupField}:${draft.viaToParentLookupField}`;
  }
  return "";
}

/**
 * Apply a discovered link option onto a draft (Level 2).
 * @param {object} draft
 * @param {object|null} option
 * @returns {object}
 */
export function applyLinkOptionToDraft(draft, option) {
  const base = draft && typeof draft === "object" ? draft : createEmptyMultiHopDraft();
  if (!option || typeof option !== "object") {
    return {
      ...base,
      linkOptionKey: "",
      linkMode: base.linkMode || "via",
      directLookupField: "",
      viaObject: "",
      leafToViaLookupField: "",
      viaToParentLookupField: base.viaToParentLookupField || ""
    };
  }
  const key = linkOptionKey(option);
  if (option.linkMode === "direct") {
    return {
      ...base,
      linkOptionKey: key,
      linkMode: "direct",
      directLookupField: option.directLookupField || "",
      viaObject: "",
      leafToViaLookupField: "",
      viaToParentLookupField: ""
    };
  }
  return {
    ...base,
    linkOptionKey: key,
    linkMode: "via",
    directLookupField: "",
    viaObject: option.viaObject || "",
    leafToViaLookupField: option.leafToViaLookupField || "",
    viaToParentLookupField: option.viaToParentLookupField || ""
  };
}

/**
 * Choose link option for 0 / 1 / N (same spirit as Relationship Field).
 * @param {string} existingKey
 * @param {Array<{key?: string}>} options
 * @returns {string}
 */
export function resolveLinkOptionSelection(existingKey, options) {
  const list = Array.isArray(options) ? options : [];
  const existing = existingKey ? String(existingKey) : "";
  if (list.length === 0) {
    return "";
  }
  if (existing && list.some((opt) => linkOptionKey(opt) === existing)) {
    return existing;
  }
  if (list.length === 1) {
    return linkOptionKey(list[0]);
  }
  return "";
}

/**
 * @param {object} draft
 * @param {string} [parentObjectApiName]
 * @returns {{ ok: boolean, error?: string, source?: object }}
 */
export function validateMultiHopDraft(draft, parentObjectApiName) {
  if (!draft || typeof draft !== "object") {
    return { ok: false, error: "Missing source." };
  }
  if (!isMultiHopApiName(draft.leafObject)) {
    return {
      ok: false,
      error: "Level 1: choose the child object API name (e.g. Case)."
    };
  }
  if (!isMultiHopApiName(draft.titleField)) {
    return { ok: false, error: "Title field API name is invalid." };
  }
  if (!isMultiHopApiName(draft.dateField)) {
    return { ok: false, error: "Date field API name is invalid." };
  }

  const mode = draft.linkMode === "direct" ? "direct" : "via";
  let path;
  if (mode === "direct") {
    const lookup = String(draft.directLookupField || "").trim();
    if (!isMultiHopApiName(lookup)) {
      return {
        ok: false,
        error:
          "Level 2 (Direct): lookup field on the child pointing to the parent (e.g. AccountId)."
      };
    }
    const rel = relationshipNameFromLookupField(lookup);
    if (!rel) {
      return { ok: false, error: "Level 2 (Direct): cannot derive relationship." };
    }
    // Filter on parent Id through the relationship, or scalar Id field on leaf
    if (lookup === "Id" || lookup.toLowerCase() === "id") {
      path = [{ filterField: "Id" }];
    } else if (lookup.endsWith("Id") || lookup.endsWith("__c")) {
      // Prefer filtering the Id field on leaf for GraphQL when it's a reference field name
      // Case.AccountId = parent → where: { AccountId: { eq: recordId } } works as scalar
      path = [{ filterField: lookup }];
    } else {
      path = [{ relationshipName: rel, filterField: "Id" }];
    }
  } else {
    if (!isMultiHopApiName(draft.viaObject)) {
      return {
        ok: false,
        error: "Level 2 (Via): intermediate object API name (e.g. Contact)."
      };
    }
    const leafToVia = String(draft.leafToViaLookupField || "").trim();
    const viaToParent = String(draft.viaToParentLookupField || "").trim();
    if (!isMultiHopApiName(leafToVia)) {
      return {
        ok: false,
        error:
          "Level 2 (Via): lookup on child → intermediate (e.g. ContactId on Case)."
      };
    }
    if (!isMultiHopApiName(viaToParent)) {
      return {
        ok: false,
        error:
          "Level 2 (Via): lookup on intermediate → parent (e.g. AccountId on Contact)."
      };
    }
    const relLeafToVia = relationshipNameFromLookupField(leafToVia);
    const relViaToParent = relationshipNameFromLookupField(viaToParent);
    if (!relLeafToVia || !relViaToParent) {
      return { ok: false, error: "Level 2 (Via): invalid lookup field names." };
    }
    // Case where Contact: { Account: { Id: eq parent } } }
    // If viaToParent is AccountId, relationship Account + filter Id
    path = [
      { relationshipName: relLeafToVia },
      { relationshipName: relViaToParent, filterField: "Id" }
    ];
  }

  const fromMulti =
    Array.isArray(draft.selectedDisplayFields) &&
    draft.selectedDisplayFields.length > 0
      ? draft.selectedDisplayFields
      : String(draft.displayFieldsText || "").split(",");
  const displayFields = fromMulti
    .map((s) => String(s || "").trim())
    .filter((s) => s && isMultiHopApiName(s.split(".")[0]))
    .slice(0, MAX_DISPLAY_FIELDS);

  // Same semantics as direct children: Key Field 1/2 drive the collapsed strip.
  const keyFields = resolveMultiHopKeyFieldNames(draft, displayFields);
  const titleField = String(
    (keyFields[0] || draft.titleField || defaultTitleFieldForObject(draft.leafObject))
  ).trim();
  const dateField = resolveMultiHopDateField(
    {
      ...draft,
      keyField1: keyFields[0] || draft.keyField1 || "",
      keyField2: keyFields[1] || draft.keyField2 || "",
      titleField,
      dateField: draft.dateField
    },
    Array.isArray(draft.fieldTypeHints) ? draft.fieldTypeHints : []
  );

  const source = {
    leafObject: draft.leafObject.trim(),
    titleField,
    dateField,
    keyField1: keyFields[0] || "",
    keyField2: keyFields[1] || "",
    label: (draft.label || draft.leafObject || "").trim(),
    iconName: (draft.iconName || "standard:custom").trim(),
    maxRecords: Math.min(Math.max(Number(draft.maxRecords) || 500, 1), 50000),
    path,
    displayFields,
    keyFields,
    linkMode: mode,
    parentObject: parentObjectApiName || ""
  };
  // Persist wizard lookup fields so Level-2 can round-trip without guessing
  // relationshipName → object/field API names (lossy for custom rel names).
  if (mode === "direct") {
    source.directLookupField = String(draft.directLookupField || "").trim();
  } else {
    source.viaObject = String(draft.viaObject || "").trim();
    source.leafToViaLookupField = String(draft.leafToViaLookupField || "").trim();
    source.viaToParentLookupField = String(
      draft.viaToParentLookupField || ""
    ).trim();
  }
  if (draft.key && String(draft.key).trim()) {
    source.key = String(draft.key).trim();
  }
  return { ok: true, source };
}

/**
 * @param {object[]} drafts
 * @param {string} [parentObjectApiName]
 * @returns {{ ok: boolean, error?: string, json?: string, payload?: object }}
 */
export function buildMultiHopSourcesJson(drafts, parentObjectApiName) {
  const list = Array.isArray(drafts) ? drafts : [];
  if (list.length === 0) {
    return { ok: false, error: "Add at least one multi-hop child source." };
  }
  if (list.length > MAX_SOURCES) {
    return { ok: false, error: `Maximum ${MAX_SOURCES} sources.` };
  }
  const sources = [];
  for (let i = 0; i < list.length; i += 1) {
    const result = validateMultiHopDraft(list[i], parentObjectApiName);
    if (!result.ok) {
      return { ok: false, error: `Source ${i + 1}: ${result.error}` };
    }
    sources.push(result.source);
  }
  const payload = {
    sources,
    defaults: { first: 50, maxPages: 2 }
  };
  return {
    ok: true,
    payload,
    json: JSON.stringify(payload)
  };
}

/**
 * Reverse JSON → UI drafts (best effort).
 * @param {string|object} jsonOrObject
 * @returns {object[]}
 */
/**
 * Best-effort: relationship API name → lookup field API name.
 * Doc_Gen_Details__r → Doc_Gen_Details__c ; Contact → ContactId
 * @param {string} relationshipName
 * @returns {string}
 */
function lookupFieldFromRelationshipName(relationshipName) {
  const rel = String(relationshipName || "").trim();
  if (!rel) {
    return "";
  }
  if (rel.endsWith("__r")) {
    return `${rel.slice(0, -3)}__c`;
  }
  if (rel.endsWith("Id") || rel.endsWith("__c")) {
    return rel;
  }
  return `${rel}Id`;
}

export function draftsFromMultiHopJson(jsonOrObject) {
  let root = jsonOrObject;
  if (typeof jsonOrObject === "string") {
    try {
      root = JSON.parse(jsonOrObject);
    } catch {
      return [];
    }
  }
  const list =
    root && Array.isArray(root.sources)
      ? root.sources
      : Array.isArray(root)
        ? root
        : [];
  return list.map((source) => {
    const draft = createEmptyMultiHopDraft(source.parentObject || "");
    draft.leafObject = source.leafObject || "";
    draft.label = source.label || "";
    draft.titleField = source.titleField || "Name";
    draft.dateField = source.dateField || "CreatedDate";
    const loadedKeys = resolveMultiHopKeyFieldNames(
      {
        keyFields: source.keyFields,
        keyField1: source.keyField1,
        keyField2: source.keyField2
      },
      Array.isArray(source.displayFields) ? source.displayFields : []
    );
    draft.keyField1 = loadedKeys[0] || source.keyField1 || "";
    draft.keyField2 = loadedKeys[1] || source.keyField2 || "";
    // Legacy JSON: Key Fields were incorrectly stored as title/date only
    if (!draft.keyField1 && source.titleField) {
      draft.keyField1 = source.titleField;
    }
    if (!draft.keyField2 && source.dateField && source.dateField !== "CreatedDate") {
      draft.keyField2 = source.dateField;
    }
    draft.iconName =
      source.iconName || defaultIconForObject(source.leafObject || "");
    draft.maxRecords = source.maxRecords || 500;
    draft.selectedDisplayFields = Array.isArray(source.displayFields)
      ? source.displayFields.slice()
      : [];
    draft.displayFieldsText = draft.selectedDisplayFields.join(", ");
    draft.key = source.key || "";
    const path = Array.isArray(source.path) ? source.path : [];
    const savedMode =
      source.linkMode === "direct" || source.linkMode === "via"
        ? source.linkMode
        : path.length <= 1
          ? "direct"
          : "via";
    draft.linkMode = savedMode;

    if (savedMode === "direct") {
      const hop = path[0] || {};
      draft.directLookupField =
        source.directLookupField ||
        (hop.filterField && hop.filterField !== "Id"
          ? hop.filterField
          : hop.relationshipName
            ? lookupFieldFromRelationshipName(hop.relationshipName)
            : "");
      draft.viaObject = "";
      draft.leafToViaLookupField = "";
      draft.viaToParentLookupField = "";
    } else {
      const hop0 = path[0] || {};
      const last = path[path.length - 1] || {};
      // Prefer persisted wizard fields (accurate for custom relationship names)
      draft.viaObject = source.viaObject || "";
      draft.leafToViaLookupField =
        source.leafToViaLookupField ||
        lookupFieldFromRelationshipName(hop0.relationshipName);
      draft.viaToParentLookupField =
        source.viaToParentLookupField ||
        lookupFieldFromRelationshipName(last.relationshipName) ||
        "AccountId";
      // Legacy JSON: viaObject was wrongly derived from leaf→via relationship name
      if (!draft.viaObject && hop0.relationshipName) {
        const fromRel = String(hop0.relationshipName).replace(/__r$/, "");
        draft.viaObject = fromRel.endsWith("__c")
          ? fromRel
          : fromRel.includes("__")
            ? `${fromRel}__c`
            : fromRel;
      }
      draft.directLookupField = "";
    }
    draft.linkOptionKey = linkOptionKeyFromDraft(draft);
    return draft;
  });
}

export const MULTI_HOP_MAX_SOURCES = MAX_SOURCES;
export const MULTI_HOP_MAX_DISPLAY_FIELDS = MAX_DISPLAY_FIELDS;
export const MULTI_HOP_LINK_MODE_OPTIONS = [
  { label: "Via intermediate object", value: "via" },
  { label: "Direct lookup to parent", value: "direct" }
];

/**
 * Stable Step 2 card key for a second-level (via) child.
 * Must match TimelineConfigurationController.buildLevel2OptionKey.
 * @param {string} viaObject
 * @param {string} leafObject
 * @param {string} leafToViaField
 * @returns {string}
 */
export function buildSecondLevelOptionKey(viaObject, leafObject, leafToViaField) {
  return `2:${String(viaObject || "")}|${String(leafObject || "")}|${String(leafToViaField || "")}`;
}

/**
 * Option key for a via multi-hop draft (for Step 2 selection sync).
 * @param {object} draft
 * @returns {string}
 */
export function secondLevelOptionKeyFromDraft(draft) {
  if (!draft || typeof draft !== "object") {
    return "";
  }
  if (draft.linkMode === "direct") {
    return "";
  }
  const viaObject = draft.viaObject || draft.wizardFirstLevelObject || "";
  const leafObject = draft.leafObject || draft.wizardSecondLevelObject || "";
  const leafToVia =
    draft.leafToViaLookupField ||
    parseMultiHopRelationKey(draft.secondLevelKey || "").lookupFieldApiName ||
    "";
  if (!viaObject || !leafObject || !leafToVia) {
    return "";
  }
  return buildSecondLevelOptionKey(viaObject, leafObject, leafToVia);
}

/**
 * Build a via multi-hop draft from a Step 2 second-level child card.
 * @param {object} child
 * @param {string} [parentObjectApiName]
 * @returns {object}
 */
export function draftFromStep2SecondLevelChild(child, parentObjectApiName) {
  const viaObject = (child && child.viaObject) || "";
  const viaToParent =
    (child && (child.viaToParentField || child.viaToParentLookupField)) || "";
  const leafObject = (child && child.name) || "";
  const leafToVia =
    (child && (child.leafToViaField || child.relationField)) || "";
  const optionKey =
    (child && child.optionKey) ||
    buildSecondLevelOptionKey(viaObject, leafObject, leafToVia);

  const draft = createEmptyMultiHopDraft(parentObjectApiName);
  draft.key = optionKey;
  draft.firstLevelKey = multiHopRelationKey(viaObject, viaToParent);
  draft.secondLevelKey = multiHopRelationKey(leafObject, leafToVia);
  draft.wizardAskFirstLevel = "yes";
  draft.wizardFirstLevelObject = viaObject;
  draft.wizardAskSecondLevel = "yes";
  draft.wizardSecondLevelObject = leafObject;
  draft.leafObject = leafObject;
  draft.label = (child && child.label) || leafObject;
  draft.viaObject = viaObject;
  draft.leafToViaLookupField = leafToVia;
  draft.viaToParentLookupField = viaToParent;
  draft.linkMode = "via";
  draft.directLookupField = "";
  draft.titleField = defaultTitleFieldForObject(leafObject);
  draft.dateField = "CreatedDate";
  draft.iconName = defaultIconForObject(leafObject);
  draft.linkOptionKey = `via:${viaObject}:${leafToVia}:${viaToParent}`;
  return draft;
}

/**
 * Map a persisted multi-hop draft into a Management "Configured objects" row.
 * Generic for any 2nd-level (via) source — not limited to Doc Gen Request.
 * @param {object} draft
 * @returns {object|null}
 */
export function configuredChildFromMultiHopDraft(draft) {
  if (!draft || typeof draft !== "object") {
    return null;
  }
  // Direct-link multi-hop rows are not shown as 2nd-level Step 2 cards today;
  // still surface them in Management when a leaf object is configured.
  const leafObject = String(draft.leafObject || "").trim();
  if (!leafObject) {
    return null;
  }

  const viaObject = String(
    draft.viaObject || draft.wizardFirstLevelObject || ""
  ).trim();
  const leafToVia = String(
    draft.leafToViaLookupField ||
      parseMultiHopRelationKey(draft.secondLevelKey || "").lookupFieldApiName ||
      draft.directLookupField ||
      ""
  ).trim();
  const viaToParent = String(
    draft.viaToParentLookupField ||
      parseMultiHopRelationKey(draft.firstLevelKey || "").lookupFieldApiName ||
      ""
  ).trim();
  const viaLabel = viaObject || "intermediate";
  const optionKey =
    secondLevelOptionKeyFromDraft(draft) ||
    (viaObject && leafToVia
      ? buildSecondLevelOptionKey(viaObject, leafObject, leafToVia)
      : `mh:${leafObject}|${draft.linkMode || "via"}|${viaObject}|${leafToVia}`);

  const displayFields = Array.isArray(draft.selectedDisplayFields)
    ? draft.selectedDisplayFields.slice()
    : [];
  const keyFields = resolveMultiHopKeyFieldNames(draft, displayFields);
  const keyField1 = keyFields[0] || draft.keyField1 || "";
  const keyField2 = keyFields[1] || draft.keyField2 || "";
  const label = draft.label || leafObject;
  const indirectBadgeLabel = viaObject
    ? `Indirect · via ${viaLabel}`
    : "Indirect";

  return {
    id: optionKey,
    name: leafObject,
    label,
    relationField: leafToVia || draft.directLookupField || "",
    relationType: "Lookup",
    titleField: draft.titleField || defaultTitleFieldForObject(leafObject),
    dateField: draft.dateField || "CreatedDate",
    displayFields,
    selectedFields: displayFields.slice(),
    keyField1,
    keyField2,
    iconName: draft.iconName || defaultIconForObject(leafObject),
    relationshipLevel: 2,
    isIndirect: true,
    viaObject,
    viaObjectLabel: viaLabel,
    viaToParentField: viaToParent,
    leafToViaField: leafToVia,
    optionKey,
    indirectBadgeLabel,
    linkMode: draft.linkMode || (viaObject ? "via" : "direct")
  };
}