/**
 * LDS / REST persistence for multi-hop JSON on Timeline_Multi_Hop_Config__c.
 * API name resolution is delegated to multiHopApiNames (package vs unpackaged).
 */

import {
  createRecord,
  updateRecord,
  deleteRecord
} from "lightning/uiRecordApi";
import {
  FIELD_CONFIGURATION_NAME,
  FIELD_MULTI_HOP_JSON,
  FIELD_PARENT_OBJECT,
  MULTI_HOP_CONFIG_OBJECT,
  resolveMultiHopApiNames
} from "./multiHopApiNames";

const API_VERSION = "68.0";

export {
  FIELD_CONFIGURATION_NAME,
  FIELD_MULTI_HOP_JSON,
  FIELD_PARENT_OBJECT,
  MULTI_HOP_CONFIG_OBJECT
};

/**
 * @param {string} soql
 * @returns {Promise<{ records: object[] }>}
 */
async function restQuery(soql) {
  const response = await fetch(
    `/services/data/v${API_VERSION}/query?q=${encodeURIComponent(soql)}`,
    { method: "GET", credentials: "same-origin" }
  );
  if (!response.ok) {
    throw new Error(`Query HTTP ${response.status}`);
  }
  return response.json();
}

/**
 * Escape SOQL string literal.
 * @param {string} value
 * @returns {string}
 */
function soqlQuote(value) {
  return `'${String(value || "").replace(/\\/g, "\\\\").replace(/'/g, "\\'")}'`;
}

/**
 * Keep a single companion row per parent + configuration name.
 * Older duplicates caused runtime to load the wrong multi-hop JSON.
 * @param {{ objectApiName: string, parentObject: string, configurationName: string }} api
 * @param {string} parentObject
 * @param {string} configurationName
 * @param {string|null} keepId
 * @returns {Promise<void>}
 */
async function deleteDuplicateCompanionRows(
  api,
  parentObject,
  configurationName,
  keepId
) {
  try {
    const soql =
      `SELECT Id FROM ${api.objectApiName} ` +
      `WHERE ${api.parentObject} = ${soqlQuote(parentObject)} ` +
      `AND ${api.configurationName} = ${soqlQuote(configurationName)} ` +
      `ORDER BY LastModifiedDate DESC LIMIT 20`;
    const result = await restQuery(soql);
    const rows = (result && result.records) || [];
    for (let i = 0; i < rows.length; i += 1) {
      const id = rows[i] && rows[i].Id;
      if (!id) {
        continue;
      }
      // keepId set → keep that row; keepId null → delete all remaining duplicates
      if (keepId && id === keepId) {
        continue;
      }
      try {
        await deleteRecord(id);
      } catch {
        // best-effort cleanup
      }
    }
  } catch {
    // best-effort cleanup
  }
}

/**
 * Union sources from duplicate companion rows (same parent + config name).
 * Newest row Id is kept for updates; older rows are cleaned on save.
 * @param {string[]} jsonPayloads
 * @returns {string}
 */
export function mergeMultiHopJsonPayloads(jsonPayloads) {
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
 * @param {string} parentObject
 * @param {string} configurationName
 * @returns {Promise<{ id: string|null, json: string }>}
 */
export async function findMultiHopConfigRecord(parentObject, configurationName) {
  const empty = { id: null, json: "" };
  if (!parentObject || !configurationName) {
    return empty;
  }
  try {
    const api = await resolveMultiHopApiNames();
    const soql =
      `SELECT Id, ${api.multiHopJson} FROM ${api.objectApiName} ` +
      `WHERE ${api.parentObject} = ${soqlQuote(parentObject)} ` +
      `AND ${api.configurationName} = ${soqlQuote(configurationName)} ` +
      `ORDER BY LastModifiedDate DESC LIMIT 20`;
    const result = await restQuery(soql);
    const rows = (result && result.records) || [];
    if (!rows.length) {
      return empty;
    }
    const merged = mergeMultiHopJsonPayloads(
      rows.map((row) => row && row[api.multiHopJson])
    );
    return {
      id: rows[0].Id || null,
      json: merged || rows[0][api.multiHopJson] || ""
    };
  } catch {
    return empty;
  }
}

/**
 * Persist multi-hop JSON on Timeline_Multi_Hop_Config__c via LDS.
 * Always re-queries the live companion Id — a stale existingId (after deletes /
 * Recycle Bin) makes updateRecord fail with a generic LDS toast.
 * @param {{ parentObject: string, configurationName: string, json: string, existingId?: string|null }} input
 * @returns {Promise<{ id: string|null }>}
 */
export async function saveMultiHopConfigRecord(input) {
  const parentObject = input && input.parentObject;
  const configurationName = input && input.configurationName;
  const json = (input && input.json) || "";
  if (!parentObject || !configurationName) {
    throw new Error("Parent object and configuration name are required.");
  }

  const api = await resolveMultiHopApiNames();
  if (
    !api ||
    !api.objectApiName ||
    !api.parentObject ||
    !api.configurationName ||
    !api.multiHopJson
  ) {
    throw new Error(
      "Timeline Multi-Hop Config fields are missing in this org. Deploy Timeline_Multi_Hop_Config__c with Parent_Object__c, Configuration_Name__c, and Multi_Hop_Sources_JSON__c (or the MS2TECH__ equivalents)."
    );
  }

  // Live lookup preferred; keep caller existingId when lookup returns empty
  // (REST miss / soft-fail) so clear/update still targets the companion row.
  const found = await findMultiHopConfigRecord(parentObject, configurationName);
  let recordId = found.id || input.existingId || null;

  const trimmedJson = String(json || "").trim();

  try {
    if (recordId) {
      if (!trimmedJson) {
        let cleared = false;
        try {
          await deleteRecord(recordId);
          cleared = true;
        } catch {
          // Delete may fail (FLS / already gone) — clear JSON in place instead
          try {
            await updateRecord({
              fields: {
                Id: recordId,
                [api.multiHopJson]: ""
              }
            });
            cleared = true;
          } catch {
            cleared = false;
          }
        }
        if (!cleared) {
          throw new Error(
            "Failed to clear multi-hop configuration for this parent/config."
          );
        }
        await deleteDuplicateCompanionRows(
          api,
          parentObject,
          configurationName,
          null
        );
        return { id: null };
      }
      try {
        await updateRecord({
          fields: {
            Id: recordId,
            [api.multiHopJson]: json
          }
        });
        await deleteDuplicateCompanionRows(
          api,
          parentObject,
          configurationName,
          recordId
        );
        return { id: recordId };
      } catch {
        // Stale / inaccessible Id — create a fresh companion row
        recordId = null;
      }
    }

    if (!trimmedJson) {
      return { id: null };
    }

    const created = await createRecord({
      apiName: api.objectApiName,
      fields: {
        [api.parentObject]: parentObject,
        [api.configurationName]: configurationName,
        [api.multiHopJson]: json
      }
    });
    await deleteDuplicateCompanionRows(
      api,
      parentObject,
      configurationName,
      created.id
    );
    return { id: created.id };
  } catch (error) {
    throw new Error(formatMultiHopLdsError(error, api));
  }
}

/**
 * Prefer LDS output.errors / errorCode over the generic uiRecordApi toast text.
 * @param {any} error
 * @param {{ objectApiName?: string, parentObject?: string, configurationName?: string, multiHopJson?: string }} api
 * @returns {string}
 */
function formatMultiHopLdsError(error, api) {
  const body = error && error.body;
  const parts = [];
  if (body && body.output) {
    const output = body.output;
    if (Array.isArray(output.errors)) {
      output.errors.forEach((e) => {
        if (e && (e.message || e.errorCode)) {
          parts.push([e.errorCode, e.message].filter(Boolean).join(": "));
        }
      });
    }
    if (output.fieldErrors && typeof output.fieldErrors === "object") {
      Object.keys(output.fieldErrors).forEach((field) => {
        const list = output.fieldErrors[field];
        if (!Array.isArray(list)) {
          return;
        }
        list.forEach((e) => {
          if (e && (e.message || e.errorCode)) {
            parts.push(
              `${field}: ${[e.errorCode, e.message].filter(Boolean).join(": ")}`
            );
          }
        });
      });
    }
  }
  let message =
    parts.join(" | ") ||
    (body && body.message) ||
    (error && error.message) ||
    String(error);

  const lower = String(message).toLowerCase();
  if (
    lower.indexOf("storage_limit_exceeded") >= 0 ||
    lower.indexOf("storage limit") >= 0 ||
    lower.indexOf("update the record") >= 0 ||
    lower.indexOf("create the record") >= 0
  ) {
    message =
      `${message} — Likely org Data Storage is full (common on Developer Edition). ` +
      `Open Setup → Storage Usage, delete unused records, Empty Recycle Bin, then retry Save.`;
  }
  if (
    message &&
    (message.indexOf("does not exist") >= 0 ||
      message.indexOf("No such column") >= 0)
  ) {
    message =
      `${message} Resolved API names: object=${api.objectApiName}, fields=${api.parentObject}, ` +
      `${api.configurationName}, ${api.multiHopJson}. Deploy the companion object fields if missing.`;
  }
  return message;
}