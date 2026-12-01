/**
 * Resolve local vs namespaced Timeline_Multi_Hop_Config__c API names.
 * Related-lookup discovery uses UI API object-info (no custom Apex).
 * multiHopLdsStore delegates here so package vs unpackaged stays consistent.
 *
 * Primary: @salesforce/schema (platform injects MS2TECH__ in managed package).
 * Fallback: live Describe when schema import is unavailable.
 */

import MULTI_HOP_CONFIG_OBJECT_SCHEMA from "@salesforce/schema/Timeline_Multi_Hop_Config__c";
import FIELD_PARENT_OBJECT_SCHEMA from "@salesforce/schema/Timeline_Multi_Hop_Config__c.Parent_Object__c";
import FIELD_CONFIGURATION_NAME_SCHEMA from "@salesforce/schema/Timeline_Multi_Hop_Config__c.Configuration_Name__c";
import FIELD_MULTI_HOP_JSON_SCHEMA from "@salesforce/schema/Timeline_Multi_Hop_Config__c.Multi_Hop_Sources_JSON__c";

const API_VERSION = "68.0";

export const MULTI_HOP_CONFIG_OBJECT = "Timeline_Multi_Hop_Config__c";
export const FIELD_PARENT_OBJECT = "Parent_Object__c";
export const FIELD_CONFIGURATION_NAME = "Configuration_Name__c";
export const FIELD_MULTI_HOP_JSON = "Multi_Hop_Sources_JSON__c";

const NS_OBJECT = "MS2TECH__Timeline_Multi_Hop_Config__c";

const API_NAME_RE =
  /^(?:[A-Za-z][A-Za-z0-9]*__)?[A-Za-z][A-Za-z0-9_]*(?:__c|__r|__x|__mdt)?$/;

const EXCLUDED_RELATED_OBJECTS = new Set([
  "AsyncApexJob",
  "ApexLog",
  "LoginHistory",
  "SetupAuditTrail"
]);

/**
 * @param {unknown} value
 * @returns {boolean}
 */
export function isMultiHopApiName(value) {
  return typeof value === "string" && API_NAME_RE.test(value.trim());
}

/**
 * Stable option key for one child→parent lookup relationship.
 * @param {string} objectApiName
 * @param {string} lookupFieldApiName
 * @returns {string}
 */
export function multiHopRelationKey(objectApiName, lookupFieldApiName) {
  return `${String(objectApiName || "").trim()}|${String(lookupFieldApiName || "").trim()}`;
}

/**
 * @param {string} key
 * @returns {{ objectApiName: string, lookupFieldApiName: string }}
 */
export function parseMultiHopRelationKey(key) {
  const raw = String(key || "");
  const pipe = raw.indexOf("|");
  if (pipe < 0) {
    return { objectApiName: raw, lookupFieldApiName: "" };
  }
  return {
    objectApiName: raw.slice(0, pipe),
    lookupFieldApiName: raw.slice(pipe + 1)
  };
}

/**
 * Mirror TimelineConfigurationController.isValidChildObjectFast exclusions (LWC-side).
 * @param {string} apiName
 * @returns {boolean}
 */
export function shouldSkipRelatedChildObject(apiName) {
  const name = String(apiName || "");
  if (!name) {
    return true;
  }
  if (
    name.endsWith("__History") ||
    name.endsWith("__Share") ||
    name.endsWith("__Feed") ||
    name.endsWith("__Tag") ||
    name.endsWith("__Vote") ||
    name.endsWith("ChangeEvent") ||
    name.includes("__mdt") ||
    name.includes("__e")
  ) {
    return true;
  }
  return EXCLUDED_RELATED_OBJECTS.has(name);
}

/**
 * @param {string} objectApiName
 * @returns {Promise<object>}
 */
export async function fetchUiApiObjectInfo(objectApiName) {
  const name = String(objectApiName || "").trim();
  if (!name) {
    throw new Error("Object API name is required.");
  }
  const response = await fetch(
    `/services/data/v${API_VERSION}/ui-api/object-info/${encodeURIComponent(name)}`,
    { method: "GET", credentials: "same-origin" }
  );
  if (!response.ok) {
    throw new Error(`UI API object-info HTTP ${response.status}`);
  }
  return response.json();
}

/**
 * Map UI API childRelationships → one row per Lookup/MD relationship.
 * Optional childMeta (e.g. getChildObjects) enriches object label / relation type.
 * Optional fieldLabelByObject enriches lookup field labels from child object-info.fields.
 *
 * @param {object} objectInfo
 * @param {Array<{ name?: string, label?: string, relationField?: string, relationType?: string }>} [childMeta]
 * @param {Record<string, Record<string, string>>} [fieldLabelByObject] objectApiName → fieldApiName → label
 * @returns {Array<{ objectApiName: string, objectLabel: string, lookupFieldApiName: string, lookupFieldLabel: string, relationType: string, optionKey: string }>}
 */
export function relatedLookupsFromObjectInfo(
  objectInfo,
  childMeta,
  fieldLabelByObject
) {
  const rels =
    objectInfo && Array.isArray(objectInfo.childRelationships)
      ? objectInfo.childRelationships
      : [];
  const metaList = Array.isArray(childMeta) ? childMeta : [];
  const labelByName = new Map();
  const typeByKey = new Map();
  for (let i = 0; i < metaList.length; i += 1) {
    const child = metaList[i];
    if (!child || !child.name) {
      continue;
    }
    labelByName.set(child.name, child.label || child.name);
    if (child.relationField) {
      typeByKey.set(
        multiHopRelationKey(child.name, child.relationField),
        child.relationType || "Lookup"
      );
    }
  }
  const fieldLabels =
    fieldLabelByObject && typeof fieldLabelByObject === "object"
      ? fieldLabelByObject
      : {};

  const rows = [];
  const seen = new Set();
  for (let i = 0; i < rels.length; i += 1) {
    const rel = rels[i];
    const objectApiName = rel && rel.childObjectApiName;
    const lookupFieldApiName = rel && rel.fieldName;
    if (!objectApiName || !lookupFieldApiName) {
      continue;
    }
    if (shouldSkipRelatedChildObject(objectApiName)) {
      continue;
    }
    const optionKey = multiHopRelationKey(objectApiName, lookupFieldApiName);
    if (seen.has(optionKey)) {
      continue;
    }
    seen.add(optionKey);
    const perObjectLabels = fieldLabels[objectApiName] || {};
    const lookupFieldLabel =
      perObjectLabels[lookupFieldApiName] || lookupFieldApiName;
    rows.push({
      objectApiName,
      objectLabel: labelByName.get(objectApiName) || objectApiName,
      lookupFieldApiName,
      lookupFieldLabel,
      relationType: typeByKey.get(optionKey) || "Lookup",
      optionKey
    });
  }
  return rows;
}

/**
 * Discover objects with a Lookup/Master-Detail to parentObjectApiName (max depth source).
 * Uses UI API object-info — one entry per relationship (not collapsed by object).
 *
 * @param {string} parentObjectApiName
 * @param {Array<{ name?: string, label?: string, relationField?: string, relationType?: string }>} [childMeta]
 * @returns {Promise<Array<object>>}
 */
export async function fetchRelatedLookups(parentObjectApiName, childMeta) {
  const info = await fetchUiApiObjectInfo(parentObjectApiName);
  return relatedLookupsFromObjectInfo(info, childMeta);
}

/**
 * Build field-label map from a UI API object-info.fields payload.
 * @param {object} objectInfo
 * @returns {Record<string, string>}
 */
export function fieldLabelsFromObjectInfo(objectInfo) {
  const fields = objectInfo && objectInfo.fields ? objectInfo.fields : {};
  const out = {};
  const keys = Object.keys(fields);
  for (let i = 0; i < keys.length; i += 1) {
    const field = fields[keys[i]];
    if (!field) {
      continue;
    }
    const apiName = field.apiName || keys[i];
    out[apiName] = field.label || apiName;
  }
  return out;
}

/**
 * Find a field on a describe result by local API name or namespaced equivalent
 * (e.g. Configuration_Name__c ↔ MS2TECH__Configuration_Name__c).
 * @param {Array<{ name?: string }>} fields
 * @param {string} localFieldApiName
 * @returns {string|null}
 */
export function findDescribedFieldApiName(fields, localFieldApiName) {
  const local = String(localFieldApiName || "").trim();
  if (!local) {
    return null;
  }
  const list = Array.isArray(fields) ? fields : [];
  for (let i = 0; i < list.length; i += 1) {
    const name = list[i] && list[i].name;
    if (!name) {
      continue;
    }
    if (name === local || name.endsWith(`__${local}`)) {
      return name;
    }
  }
  return null;
}

/**
 * Map a sObject describe payload to multi-hop API names, or null if incomplete.
 * @param {object} describe
 * @param {string} [fallbackObjectApiName]
 * @returns {{ objectApiName: string, parentObject: string, configurationName: string, multiHopJson: string }|null}
 */
export function apiNamesFromDescribe(describe, fallbackObjectApiName) {
  if (!describe || typeof describe !== "object") {
    return null;
  }
  const objectApiName =
    describe.name || String(fallbackObjectApiName || "").trim();
  if (!objectApiName) {
    return null;
  }
  const parentObject = findDescribedFieldApiName(
    describe.fields,
    FIELD_PARENT_OBJECT
  );
  const configurationName = findDescribedFieldApiName(
    describe.fields,
    FIELD_CONFIGURATION_NAME
  );
  const multiHopJson = findDescribedFieldApiName(
    describe.fields,
    FIELD_MULTI_HOP_JSON
  );
  if (!parentObject || !configurationName || !multiHopJson) {
    return null;
  }
  return {
    objectApiName,
    parentObject,
    configurationName,
    multiHopJson
  };
}

/**
 * API names from @salesforce/schema (namespaced automatically in managed package).
 * @returns {{ objectApiName: string, parentObject: string, configurationName: string, multiHopJson: string }|null}
 */
export function apiNamesFromSchemaImports() {
  const objectApiName =
    MULTI_HOP_CONFIG_OBJECT_SCHEMA &&
    MULTI_HOP_CONFIG_OBJECT_SCHEMA.objectApiName;
  const parentObject =
    FIELD_PARENT_OBJECT_SCHEMA && FIELD_PARENT_OBJECT_SCHEMA.fieldApiName;
  const configurationName =
    FIELD_CONFIGURATION_NAME_SCHEMA &&
    FIELD_CONFIGURATION_NAME_SCHEMA.fieldApiName;
  const multiHopJson =
    FIELD_MULTI_HOP_JSON_SCHEMA && FIELD_MULTI_HOP_JSON_SCHEMA.fieldApiName;
  if (!objectApiName || !parentObject || !configurationName || !multiHopJson) {
    return null;
  }
  return {
    objectApiName,
    parentObject,
    configurationName,
    multiHopJson
  };
}

/**
 * Resolve object + field API names (package-safe).
 * Prefer schema imports; never fall back to unprefixed names when the
 * namespaced object is the one that exists in the org.
 * @returns {Promise<{ objectApiName: string, parentObject: string, configurationName: string, multiHopJson: string }>}
 */
export async function resolveMultiHopApiNames() {
  const fromSchema = apiNamesFromSchemaImports();
  if (fromSchema) {
    return fromSchema;
  }

  const candidates = [NS_OBJECT, MULTI_HOP_CONFIG_OBJECT];
  for (let i = 0; i < candidates.length; i += 1) {
    const candidate = candidates[i];
    try {
      const response = await fetch(
        `/services/data/v${API_VERSION}/sobjects/${encodeURIComponent(candidate)}/describe`,
        { method: "GET", credentials: "same-origin" }
      );
      if (!response.ok) {
        continue;
      }
      const describe = await response.json();
      const resolved = apiNamesFromDescribe(describe, candidate);
      if (resolved) {
        return resolved;
      }
    } catch {
      // try next candidate
    }
  }

  // Managed-package safe last resort (matches packaging namespace MS2TECH).
  return {
    objectApiName: NS_OBJECT,
    parentObject: "MS2TECH__Parent_Object__c",
    configurationName: "MS2TECH__Configuration_Name__c",
    multiHopJson: "MS2TECH__Multi_Hop_Sources_JSON__c"
  };
}