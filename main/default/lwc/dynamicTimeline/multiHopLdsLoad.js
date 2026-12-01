/**
 * Load persisted multi-hop JSON from Timeline_Multi_Hop_Config__c (REST).
 * Used when App Builder multiHopSources is empty.
 * Prefers @salesforce/schema so managed-package namespace is correct.
 */

import MULTI_HOP_CONFIG_OBJECT_SCHEMA from "@salesforce/schema/Timeline_Multi_Hop_Config__c";
import FIELD_PARENT_OBJECT_SCHEMA from "@salesforce/schema/Timeline_Multi_Hop_Config__c.Parent_Object__c";
import FIELD_CONFIGURATION_NAME_SCHEMA from "@salesforce/schema/Timeline_Multi_Hop_Config__c.Configuration_Name__c";
import FIELD_MULTI_HOP_JSON_SCHEMA from "@salesforce/schema/Timeline_Multi_Hop_Config__c.Multi_Hop_Sources_JSON__c";

const API_VERSION = "68.0";

const LOCAL = {
  objectApiName: "Timeline_Multi_Hop_Config__c",
  parentObject: "Parent_Object__c",
  configurationName: "Configuration_Name__c",
  multiHopJson: "Multi_Hop_Sources_JSON__c"
};

const NS = {
  objectApiName: "MS2TECH__Timeline_Multi_Hop_Config__c",
  parentObject: "MS2TECH__Parent_Object__c",
  configurationName: "MS2TECH__Configuration_Name__c",
  multiHopJson: "MS2TECH__Multi_Hop_Sources_JSON__c"
};

/**
 * @returns {{ objectApiName: string, parentObject: string, configurationName: string, multiHopJson: string }|null}
 */
function apiNamesFromSchema() {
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
 * @param {string} value
 * @returns {string}
 */
function soqlQuote(value) {
  return `'${String(value || "").replace(/\\/g, "\\\\").replace(/'/g, "\\'")}'`;
}

/**
 * Union sources when duplicate companion rows exist for the same config key.
 * @param {string[]} jsonPayloads
 * @returns {string}
 */
function mergeMultiHopJsonPayloads(jsonPayloads) {
  const sources = [];
  const seen = new Set();
  let defaults = { first: 50, maxPages: 2 };
  const list = Array.isArray(jsonPayloads) ? jsonPayloads : [];
  for (let i = 0; i < list.length; i += 1) {
    const raw = list[i];
    if (raw == null || !String(raw).trim()) {
      continue;
    }
    let root;
    try {
      root = typeof raw === "string" ? JSON.parse(raw) : raw;
    } catch {
      continue;
    }
    if (!root || typeof root !== "object") {
      continue;
    }
    if (root.defaults && typeof root.defaults === "object") {
      defaults = { ...defaults, ...root.defaults };
    }
    const srcList = Array.isArray(root.sources) ? root.sources : [];
    for (let j = 0; j < srcList.length && sources.length < 3; j += 1) {
      const src = srcList[j];
      if (!src || typeof src !== "object") {
        continue;
      }
      const key =
        src.key ||
        `${src.leafObject || ""}|${src.viaObject || ""}|${src.leafToViaLookupField || src.directLookupField || ""}`;
      if (!key || seen.has(key)) {
        continue;
      }
      seen.add(key);
      sources.push(src);
    }
  }
  if (!sources.length) {
    return "";
  }
  return JSON.stringify({ sources, defaults });
}

/**
 * @param {{ objectApiName: string, parentObject: string, configurationName: string, multiHopJson: string }} api
 * @param {string} parentObject
 * @param {string} configurationName
 * @returns {Promise<string>}
 */
async function queryJson(api, parentObject, configurationName) {
  const soql =
    `SELECT ${api.multiHopJson} FROM ${api.objectApiName} ` +
    `WHERE ${api.parentObject} = ${soqlQuote(parentObject)} ` +
    `AND ${api.configurationName} = ${soqlQuote(configurationName)} ` +
    `ORDER BY LastModifiedDate DESC LIMIT 20`;
  const response = await fetch(
    `/services/data/v${API_VERSION}/query?q=${encodeURIComponent(soql)}`,
    { method: "GET", credentials: "same-origin" }
  );
  if (!response.ok) {
    return "";
  }
  const result = await response.json();
  const rows = (result && result.records) || [];
  if (!rows.length) {
    return "";
  }
  const merged = mergeMultiHopJsonPayloads(
    rows.map((row) => row && row[api.multiHopJson])
  );
  return merged || (rows[0] && rows[0][api.multiHopJson]) || "";
}

/**
 * @param {string} parentObject
 * @param {string} configurationName
 * @returns {Promise<string>}
 */
export async function loadPersistedMultiHopJson(
  parentObject,
  configurationName
) {
  if (!parentObject || !configurationName) {
    return "";
  }
  try {
    const fromSchema = apiNamesFromSchema();
    if (fromSchema) {
      const json = await queryJson(fromSchema, parentObject, configurationName);
      if (json) {
        return json;
      }
    }
    const namespaced = await queryJson(NS, parentObject, configurationName);
    if (namespaced) {
      return namespaced;
    }
    return await queryJson(LOCAL, parentObject, configurationName);
  } catch {
    return "";
  }
}