/**
 * P1 multi-hop timeline sources via UI API GraphQL (leaf + nested child→parent where).
 * Opt-in only — empty config returns []. No Apex. Caps for SR / performance.
 */

import { loadPersistedMultiHopJson } from "./multiHopLdsLoad";

const GRAPHQL_API_VERSION = "68.0";
const MAX_SOURCES = 3;
const MAX_PATH_HOPS = 4;
const DEFAULT_FIRST = 50;
const MAX_FIRST = 200; // Salesforce UI API GraphQL page size ceiling
// Cap client fallback: 200 × 5 = 1000 rows max (avoid 50k heap / main-thread stalls).
const MAX_PAGES = 5;
const DEFAULT_MAX_PAGES = 5;

const API_NAME_RE =
  /^(?:[A-Za-z][A-Za-z0-9]*__)?[A-Za-z][A-Za-z0-9_]*(?:__c|__r|__x|__mdt)?$/;
const SF_ID_RE = /^[a-zA-Z0-9]{15}(?:[a-zA-Z0-9]{3})?$/;

/**
 * @param {unknown} value
 * @returns {boolean}
 */
function isApiName(value) {
  return typeof value === "string" && API_NAME_RE.test(value);
}

/**
 * @param {unknown} value
 * @returns {boolean}
 */
function isSalesforceId(value) {
  return typeof value === "string" && SF_ID_RE.test(value);
}

/**
 * @param {unknown} raw
 * @param {number} fallback
 * @param {number} max
 * @returns {number}
 */
function clampInt(raw, fallback, max) {
  const n = Number(raw);
  if (!Number.isFinite(n) || n < 1) {
    return fallback;
  }
  return Math.min(Math.floor(n), max);
}

/**
 * Parse App Builder JSON. Invalid / empty → [].
 * @param {unknown} jsonOrObject
 * @returns {{ sources: object[], defaults: { first: number, maxPages: number } }}
 */
export function parseMultiHopSources(jsonOrObject) {
  const empty = {
    sources: [],
    defaults: { first: DEFAULT_FIRST, maxPages: DEFAULT_MAX_PAGES }
  };
  if (jsonOrObject == null || jsonOrObject === "") {
    return empty;
  }
  let root = jsonOrObject;
  if (typeof jsonOrObject === "string") {
    const trimmed = jsonOrObject.trim();
    if (!trimmed) {
      return empty;
    }
    try {
      root = JSON.parse(trimmed);
    } catch {
      return empty;
    }
  }
  if (!root || typeof root !== "object") {
    return empty;
  }
  const defaultsIn = root.defaults || {};
  const defaults = {
    first: clampInt(defaultsIn.first, DEFAULT_FIRST, MAX_FIRST),
    maxPages: clampInt(defaultsIn.maxPages, DEFAULT_MAX_PAGES, MAX_PAGES)
  };
  const list = Array.isArray(root.sources)
    ? root.sources
    : Array.isArray(root)
      ? root
      : [];
  const sources = [];
  for (let i = 0; i < list.length && sources.length < MAX_SOURCES; i += 1) {
    const normalized = normalizeSource(list[i], defaults);
    if (normalized) {
      sources.push(normalized);
    }
  }
  return { sources, defaults };
}

/**
 * @param {object} raw
 * @param {{ first: number, maxPages: number }} defaults
 * @returns {object|null}
 */
function normalizeSource(raw, defaults) {
  if (!raw || typeof raw !== "object") {
    return null;
  }
  const leafObject = raw.leafObject || raw.objectApiName || raw.object;
  if (!isApiName(leafObject)) {
    return null;
  }
  const pathRaw = Array.isArray(raw.path) ? raw.path : [];
  if (pathRaw.length < 1 || pathRaw.length > MAX_PATH_HOPS) {
    return null;
  }
  const path = [];
  for (let i = 0; i < pathRaw.length; i += 1) {
    const hop = normalizeHop(pathRaw[i], i === pathRaw.length - 1);
    if (!hop) {
      return null;
    }
    path.push(hop);
  }
  const titleField = raw.titleField || "Name";
  const dateField = raw.dateField || "CreatedDate";
  if (!isApiName(titleField) || !isApiName(dateField)) {
    return null;
  }
  const displayFields = [];
  const displayIn = Array.isArray(raw.displayFields) ? raw.displayFields : [];
  for (let i = 0; i < displayIn.length && displayFields.length < 7; i += 1) {
    const f = displayIn[i];
    if (typeof f === "string" && f && isDisplayFieldPath(f)) {
      displayFields.push(f);
    }
  }
  const keyFields = [];
  const keyIn = Array.isArray(raw.keyFields) ? raw.keyFields : [];
  for (let i = 0; i < keyIn.length && keyFields.length < 2; i += 1) {
    const f = keyIn[i];
    if (typeof f === "string" && f && isDisplayFieldPath(f) && !keyFields.includes(f)) {
      keyFields.push(f);
    }
  }
  if (keyFields.length === 0) {
    [raw.keyField1, raw.keyField2].forEach((f) => {
      if (
        typeof f === "string" &&
        f &&
        isDisplayFieldPath(f) &&
        !keyFields.includes(f) &&
        keyFields.length < 2
      ) {
        keyFields.push(f);
      }
    });
  }
  return {
    key: typeof raw.key === "string" && raw.key ? raw.key : leafObject,
    label:
      typeof raw.label === "string" && raw.label ? raw.label : leafObject,
    leafObject,
    titleField,
    dateField,
    keyField1: keyFields[0] || raw.keyField1 || "",
    keyField2: keyFields[1] || raw.keyField2 || "",
    keyFields,
    displayFields,
    iconName:
      typeof raw.iconName === "string" && raw.iconName
        ? raw.iconName
        : "standard:custom",
    maxRecords: clampInt(raw.maxRecords, defaults.first, MAX_FIRST),
    maxPages: clampInt(raw.maxPages, defaults.maxPages, MAX_PAGES),
    path
  };
}

/**
 * @param {object} hop
 * @param {boolean} isLast
 * @returns {{ relationshipName?: string, filterField?: string }|null}
 */
function normalizeHop(hop, isLast) {
  if (!hop || typeof hop !== "object") {
    return null;
  }
  const relationshipName = hop.relationshipName || hop.relationship || null;
  const filterField = hop.filterField || (isLast ? "Id" : null);
  if (relationshipName && !isApiName(relationshipName)) {
    return null;
  }
  if (filterField && !isApiName(filterField)) {
    return null;
  }
  if (!relationshipName && !filterField) {
    return null;
  }
  if (!isLast && !relationshipName) {
    return null;
  }
  const out = {};
  if (relationshipName) {
    out.relationshipName = relationshipName;
  }
  if (isLast) {
    out.filterField = filterField || "Id";
  }
  return out;
}

/**
 * Allow simple fields or one-level paths (Owner.Name).
 * @param {string} field
 * @returns {boolean}
 */
function isDisplayFieldPath(field) {
  const parts = String(field).split(".");
  if (parts.length > 2) {
    return false;
  }
  return parts.every((p) => isApiName(p));
}

/**
 * Build nested where for leaf query (child→parent).
 * @param {Array<{ relationshipName?: string, filterField?: string }>} path
 * @param {string} recordId
 * @returns {object}
 */
export function buildNestedWhere(path, recordId) {
  let node = null;
  for (let i = path.length - 1; i >= 0; i -= 1) {
    const hop = path[i];
    if (i === path.length - 1) {
      const field = hop.filterField || "Id";
      const filter = { [field]: { eq: recordId } };
      node = hop.relationshipName
        ? { [hop.relationshipName]: filter }
        : filter;
    } else {
      node = { [hop.relationshipName]: node };
    }
  }
  return node;
}

/**
 * Serialize a where object to GraphQL input syntax (values escaped).
 * @param {unknown} value
 * @returns {string}
 */
function serializeGraphQlValue(value) {
  if (value === null) {
    return "null";
  }
  if (typeof value === "boolean" || typeof value === "number") {
    return String(value);
  }
  if (typeof value === "string") {
    return `"${value.replace(/\\/g, "\\\\").replace(/"/g, '\\"')}"`;
  }
  if (Array.isArray(value)) {
    return `[${value.map(serializeGraphQlValue).join(", ")}]`;
  }
  if (typeof value === "object") {
    const parts = [];
    const keys = Object.keys(value);
    const operators = {
      eq: 1,
      ne: 1,
      in: 1,
      nin: 1,
      like: 1,
      and: 1,
      or: 1,
      gt: 1,
      lt: 1,
      gte: 1,
      lte: 1
    };
    for (let i = 0; i < keys.length; i += 1) {
      const k = keys[i];
      if (!isApiName(k) && !operators[k]) {
        continue;
      }
      parts.push(`${k}: ${serializeGraphQlValue(value[k])}`);
    }
    return `{ ${parts.join(", ")} }`;
  }
  return "null";
}

/**
 * @param {object} whereObj
 * @returns {string}
 */
export function serializeWhere(whereObj) {
  return serializeGraphQlValue(whereObj);
}

/**
 * @param {string} fieldApiName
 * @returns {string}
 */
function scalarFieldSelection(fieldApiName) {
  if (fieldApiName === "Id") {
    return "Id";
  }
  return `${fieldApiName} { value }`;
}

/**
 * Build GraphQL query string for one page.
 * @param {object} source
 * @param {string} recordId
 * @param {string|null} after
 * @returns {string|null}
 */
export function buildLeafQuery(source, recordId, after) {
  if (!source || !isSalesforceId(recordId)) {
    return null;
  }
  const whereObj = buildNestedWhere(source.path, recordId);
  const whereStr = serializeWhere(whereObj);
  const fieldSet = new Set(["Id", source.titleField, source.dateField]);
  (source.displayFields || []).forEach((f) => {
    if (f && !f.includes(".")) {
      fieldSet.add(f);
    }
  });
  const selections = Array.from(fieldSet).map(scalarFieldSelection).join("\n              ");
  const afterArg = after ? `, after: ${serializeGraphQlValue(after)}` : "";
  const orderField = source.dateField;
  return `
query MultiHopLeaf {
  uiapi {
    query {
      ${source.leafObject}(
        first: ${source.maxRecords}
        ${afterArg}
        where: ${whereStr}
        orderBy: { ${orderField}: { order: DESC } }
      ) {
        edges {
          node {
              ${selections}
          }
        }
        pageInfo {
          hasNextPage
          endCursor
        }
        totalCount
      }
    }
  }
}`.replace(/\n\s*\n/g, "\n");
}

/**
 * Same-origin UI API GraphQL (session cookie). Does not read or pass sid as Bearer.
 * @param {string} query
 * @returns {Promise<{ data?: object, errors?: Array<{ message?: string }> }>}
 */
export async function executeUiApiGraphQl(query) {
  const response = await fetch(
    `/services/data/v${GRAPHQL_API_VERSION}/graphql`,
    {
      method: "POST",
      credentials: "same-origin",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ query })
    }
  );
  if (!response.ok) {
    throw new Error(`GraphQL HTTP ${response.status}`);
  }
  return response.json();
}

/**
 * @param {object} node
 * @param {string} fieldApiName
 * @returns {string|null}
 */
function readNodeField(node, fieldApiName) {
  if (!node || !fieldApiName) {
    return null;
  }
  if (fieldApiName === "Id") {
    return node.Id || null;
  }
  const entry = node[fieldApiName];
  if (entry == null) {
    return null;
  }
  if (typeof entry === "object" && "value" in entry) {
    return entry.value;
  }
  return entry;
}

/**
 * @param {object} source
 * @param {object} node
 * @returns {object}
 */
/**
 * Resolve key field API names from source config or first display fields.
 * @param {object} source
 * @returns {string[]}
 */
function resolveKeyFieldNames(source) {
  const fromConfig = [];
  const configured = Array.isArray(source.keyFields)
    ? source.keyFields
    : [source.keyField1, source.keyField2];
  configured.forEach((name) => {
    const fieldName = String(name || "").trim();
    if (fieldName && !fromConfig.includes(fieldName) && fromConfig.length < 2) {
      fromConfig.push(fieldName);
    }
  });
  if (fromConfig.length > 0) {
    return fromConfig;
  }
  const titleField = source.titleField;
  const dateField = source.dateField;
  const fallback = [];
  (source.displayFields || []).forEach((name) => {
    const fieldName = String(name || "").trim();
    if (
      !fieldName ||
      fieldName === titleField ||
      fieldName === dateField ||
      fieldName.includes(".") ||
      fallback.includes(fieldName)
    ) {
      return;
    }
    if (fallback.length < 2) {
      fallback.push(fieldName);
    }
  });
  return fallback;
}

/**
 * @param {object} source
 * @param {object} node
 * @returns {object}
 */
export function mapNodeToTimelineItem(source, node) {
  const id = readNodeField(node, "Id");
  const title =
    readNodeField(node, source.titleField) ||
    `${source.label} (${id || ""})`;
  const activityDate =
    readNodeField(node, source.dateField) || new Date().toISOString();
  // Same shape as Apex TimelineItem.displayFields (fieldName → { label, value })
  const displayFields = {};
  (source.displayFields || []).forEach((fieldName) => {
    if (
      !fieldName ||
      fieldName === source.dateField ||
      fieldName === "Id" ||
      fieldName === "SystemModstamp" ||
      fieldName === "LastActivityDate"
    ) {
      return;
    }
    const raw = readNodeField(node, fieldName);
    displayFields[fieldName] = {
      label: fieldName,
      value: raw == null ? "" : String(raw)
    };
  });
  const keyFields = {};
  resolveKeyFieldNames(source).forEach((fieldName, index) => {
    if (index >= 2) {
      return;
    }
    const raw = readNodeField(node, fieldName);
    keyFields[`field${index + 1}`] = {
      apiName: fieldName,
      label: fieldName,
      value: raw == null ? "" : String(raw)
    };
  });
  return {
    id,
    title,
    type: source.label,
    objectApiName: source.leafObject,
    activityDate,
    activityDateRaw: activityDate,
    date: activityDate,
    lastModified: activityDate,
    recordUrl: id
      ? `/lightning/r/${source.leafObject}/${id}/view`
      : null,
    icon: source.iconName,
    isSampleData: false,
    description: "",
    keyFields,
    displayFields,
    multiHopKey: source.key
  };
}

/**
 * Fetch one source with pagination caps. Soft-fail → [].
 * @param {object} source
 * @param {string} recordId
 * @returns {Promise<object[]>}
 */
export async function fetchMultiHopSource(source, recordId) {
  const items = [];
  if (!source || !isSalesforceId(recordId)) {
    return items;
  }
  let after = null;
  for (let page = 0; page < source.maxPages; page += 1) {
    const query = buildLeafQuery(source, recordId, after);
    if (!query) {
      break;
    }
    let payload;
    try {
      payload = await executeUiApiGraphQl(query);
    } catch {
      break;
    }
    if (payload.errors && payload.errors.length) {
      break;
    }
    const connection =
      payload.data &&
      payload.data.uiapi &&
      payload.data.uiapi.query &&
      payload.data.uiapi.query[source.leafObject];
    if (!connection || !Array.isArray(connection.edges)) {
      break;
    }
    for (let i = 0; i < connection.edges.length; i += 1) {
      const edge = connection.edges[i];
      if (!edge || !edge.node) {
        continue;
      }
      const item = mapNodeToTimelineItem(source, edge.node);
      if (item.id) {
        items.push(item);
      }
      if (items.length >= source.maxRecords * source.maxPages) {
        return items;
      }
    }
    const pageInfo = connection.pageInfo || {};
    if (!pageInfo.hasNextPage || !pageInfo.endCursor) {
      break;
    }
    after = pageInfo.endCursor;
  }
  return items;
}

/**
 * Resolve multi-hop JSON: App Builder override wins; else companion record.
 * @param {{
 *   multiHopSourcesJson?: unknown,
 *   parentObjectApiName?: string,
 *   configurationName?: string
 * }} input
 * @returns {Promise<string>}
 */
export async function resolveMultiHopSourcesJson(input) {
  const fromApi =
    input && input.multiHopSourcesJson != null
      ? String(input.multiHopSourcesJson).trim()
      : "";
  if (fromApi) {
    return fromApi;
  }
  const parentObject = input && input.parentObjectApiName;
  const configurationName = input && input.configurationName;
  if (!parentObject || !configurationName) {
    return "";
  }
  try {
    return await loadPersistedMultiHopJson(parentObject, configurationName);
  } catch {
    return "";
  }
}

/**
 * Load all configured multi-hop sources for a parent record.
 * @param {{ multiHopSourcesJson: unknown, recordId: string }} input
 * @returns {Promise<object[]>}
 */
export async function loadMultiHopTimelineItems(input) {
  const cfg = parseMultiHopSources(input && input.multiHopSourcesJson);
  const recordId = input && input.recordId;
  if (!cfg.sources.length || !isSalesforceId(recordId)) {
    return [];
  }
  const all = [];
  const seen = new Set();
  for (let i = 0; i < cfg.sources.length; i += 1) {
    const batch = await fetchMultiHopSource(cfg.sources[i], recordId);
    for (let j = 0; j < batch.length; j += 1) {
      const item = batch[j];
      if (!item.id || seen.has(item.id)) {
        continue;
      }
      seen.add(item.id);
      all.push(item);
    }
  }
  return all;
}