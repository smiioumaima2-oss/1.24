/**
 * MS2 email composer tools: merge-field list, token replacement, and body insert.
 * Values come from the UI API record already loaded by the timeline. No Apex.
 */

const SKIPPED_FIELD_TYPES = new Set([
  "Address",
  "Location",
  "Base64",
  "ComplexValue",
  "AnyType"
]);

function asText(value) {
  return value === undefined || value === null ? "" : String(value);
}

export function escapeHtml(value) {
  return asText(value)
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;");
}

/** Fields the user can insert. Compound address parents are omitted. */
export function mergeFieldOptions(objectInfo) {
  const fields = objectInfo && objectInfo.fields ? objectInfo.fields : {};
  return Object.keys(fields)
    .map((key) => fields[key])
    .filter(
      (field) =>
        field && field.apiName && !SKIPPED_FIELD_TYPES.has(field.dataType)
    )
    .map((field) => ({
      label: field.label || field.apiName,
      value: field.apiName
    }))
    .sort((a, b) => a.label.localeCompare(b.label));
}

function fieldRank(apiName) {
  if (/name$/i.test(apiName)) {
    return 0;
  }
  if (/email/i.test(apiName)) {
    return 1;
  }
  if (/phone/i.test(apiName)) {
    return 2;
  }
  return 3;
}

/** UI API field paths, name and email first, capped so the wire stays small. */
export function mergeFieldPaths(objectApiName, options, limit = 100) {
  if (!objectApiName || !Array.isArray(options)) {
    return [];
  }
  const ranked = options.slice().sort((a, b) => {
    return (
      fieldRank(a.value) - fieldRank(b.value) || a.label.localeCompare(b.label)
    );
  });
  const paths = [];
  ranked.forEach((option) => {
    if (paths.length >= limit || !option || !option.value) {
      return;
    }
    paths.push(`${objectApiName}.${option.value}`);
  });
  return paths;
}

/** Display text wins. Raw values are used only when they are plain scalars. */
export function readableFieldValue(displayValue, rawValue) {
  const display = asText(displayValue).trim();
  if (display) {
    return display;
  }
  if (
    typeof rawValue === "string" ||
    typeof rawValue === "number" ||
    typeof rawValue === "boolean"
  ) {
    return asText(rawValue).trim();
  }
  return "";
}

/**
 * Replaces {!Object.Field} when that object is the record on screen.
 * Tokens for another object stay as written.
 */
export function replaceMergeTokens(text, objectApiName, valuesByField) {
  const source = asText(text);
  if (!source || !objectApiName) {
    return source;
  }
  const values = valuesByField || {};
  return source.replace(
    /\{!\s*([A-Za-z0-9_]+)\.([A-Za-z0-9_]+)\s*\}/g,
    (match, objectName, fieldName) => {
      if (objectName !== objectApiName) {
        return match;
      }
      const value = values[fieldName];
      if (
        value === undefined ||
        value === null ||
        asText(value).trim() === ""
      ) {
        return match;
      }
      return escapeHtml(value);
    }
  );
}

const FILE_ICONS = {
  csv: "doctype:csv",
  doc: "doctype:word",
  docx: "doctype:word",
  gif: "doctype:image",
  jpeg: "doctype:image",
  jpg: "doctype:image",
  pdf: "doctype:pdf",
  png: "doctype:image",
  ppt: "doctype:ppt",
  pptx: "doctype:ppt",
  txt: "doctype:txt",
  xls: "doctype:excel",
  xlsx: "doctype:excel",
  zip: "doctype:zip"
};

const CONTEXT_BY_PREFIX = {
  "001": "Account",
  "006": "Opportunity",
  500: "Case",
  800: "Contract",
  801: "Order"
};

export function formatFileSize(bytes) {
  const size = Number(bytes);
  if (!size || Number.isNaN(size)) {
    return "";
  }
  if (size < 1024) {
    return `${Math.round(size)}B`;
  }
  if (size < 1024 * 1024) {
    return `${Math.max(1, Math.round(size / 1024))}KB`;
  }
  const megabytes = size / (1024 * 1024);
  return `${megabytes >= 10 ? Math.round(megabytes) : megabytes.toFixed(1)}MB`;
}

export function formatFileDate(value) {
  const date = value ? new Date(value) : null;
  if (!date || Number.isNaN(date.getTime())) {
    return "";
  }
  return date.toLocaleDateString("en-US", {
    day: "numeric",
    month: "short",
    year: "numeric"
  });
}

export function fileIconName(extension) {
  const key = asText(extension).toLowerCase().replace(/^\./, "");
  return FILE_ICONS[key] || "doctype:unknown";
}

function recordField(record, name) {
  const field = record && record.fields ? record.fields[name] : null;
  return field ? field.value : null;
}

/** Rows for the Select Files list. Version id is what EmailService already attaches. */
export function fileRowsFromRecords(records) {
  return (Array.isArray(records) ? records : [])
    .map((record) => {
      const extension = recordField(record, "FileExtension");
      const versionId = recordField(record, "LatestPublishedVersionId");
      const created = recordField(record, "CreatedDate");
      const size = recordField(record, "ContentSize");
      return {
        contentVersionId: versionId || "",
        detail: [formatFileDate(created), formatFileSize(size), extension]
          .filter(Boolean)
          .join(" • "),
        iconName: fileIconName(extension),
        id: versionId || (record && record.id) || "",
        name: recordField(record, "Title") || "File"
      };
    })
    .filter((row) => row.id);
}

export function filterRows(rows, search, fieldName) {
  const term = asText(search).trim().toLowerCase();
  const source = Array.isArray(rows) ? rows : [];
  if (!term) {
    return source;
  }
  return source.filter((row) =>
    asText(row && row[fieldName])
      .toLowerCase()
      .includes(term)
  );
}

export function formatSelectionCount(count, max) {
  return `${count} of ${max} files selected`;
}

export function mergeContextFromId(recordId) {
  const prefix = asText(recordId).substring(0, 3);
  return CONTEXT_BY_PREFIX[prefix] || "";
}

/** Picker fields, including Address, because the standard dialog lists it. */
export function composerFieldOptions(objectInfo) {
  const fields = objectInfo && objectInfo.fields ? objectInfo.fields : {};
  return Object.keys(fields)
    .map((key) => fields[key])
    .filter((field) => field && field.apiName && field.dataType !== "Base64")
    .map((field) => ({
      label: field.label || field.apiName,
      value: field.apiName
    }))
    .sort((left, right) => left.label.localeCompare(right.label));
}

export function recipientMergeRows(contactInfo, leadInfo) {
  const byLabel = new Map();
  function add(info, badge) {
    composerFieldOptions(info).forEach((field) => {
      const current = byLabel.get(field.label) || {
        badges: [],
        label: field.label,
        value: field.value
      };
      if (!current.badges.some((item) => item.label === badge)) {
        current.badges.push({ key: `${field.label}-${badge}`, label: badge });
      }
      byLabel.set(field.label, current);
    });
  }
  add(contactInfo, "Contact");
  add(leadInfo, "Lead");
  return Array.from(byLabel.values())
    .map((row) => ({ ...row, id: `recipient-${row.value}` }))
    .sort((left, right) => left.label.localeCompare(right.label));
}

export function mergeToken(category, objectApi, fieldApi) {
  if (!fieldApi) {
    return "";
  }
  if (category === "recipient") {
    return `{!Recipient.${fieldApi}}`;
  }
  if (category === "sender") {
    return `{!Sender.${fieldApi}}`;
  }
  if (category === "organization") {
    return `{!Organization.${fieldApi}}`;
  }
  return `{!${objectApi || "Record"}.${fieldApi}}`;
}

/** Lightning email templates use UiType SFX. Classic templates stay in All and in search. */
export function isLightningTemplate(uiType) {
  const ui = asText(uiType).toLowerCase();
  return (
    ui === "sfx" ||
    ui === "sfxsample" ||
    ui === "2" ||
    ui === "3" ||
    ui.includes("lightning")
  );
}

const UNFILED_TEMPLATE_FOLDER = "Unfiled Public Email Templates";

export function salesforceIdKey(id) {
  return id ? String(id).substring(0, 15) : "";
}

function templateBodyFromRecord(record) {
  if (!record) {
    return "";
  }
  return asText(
    record.HtmlValue ||
      record.htmlValue ||
      record.htmlBody ||
      record.Body ||
      record.body ||
      record.textBody
  );
}

export function templateOptionsFromRecords(records) {
  return (Array.isArray(records) ? records : [])
    .map((record) => ({
      body: templateBodyFromRecord(record),
      description: asText(
        record && (record.Description || record.description)
      ),
      developerName: asText(
        record && (record.DeveloperName || record.developerName)
      ),
      folder: asText(
        record && (record.FolderName || record.folderName)
      ).trim(),
      label: asText(record && (record.Name || record.name)).trim() || "Template",
      lightning: isLightningTemplate(record && (record.UiType || record.uiType)),
      subject: asText(record && (record.Subject || record.subject)),
      templateType: asText(
        record && (record.TemplateType || record.templateType)
      ),
      value: record && (record.Id || record.id)
    }))
    .filter((row) => row.value)
    .sort((left, right) => left.label.localeCompare(right.label));
}

/** Folder shown in the Lightning filter. A Lightning template with no folder is Unfiled. */
export function templateFolderName(row) {
  const named = asText(row && row.folder).trim();
  if (named) {
    return named;
  }
  return row && row.lightning ? UNFILED_TEMPLATE_FOLDER : "";
}

/**
 * All, Recent, then Lightning folders.
 * When UiType is missing, named folders are still listed so the filter can be used.
 */
export function templateFolderScopes(templates) {
  const rows = (Array.isArray(templates) ? templates : []).filter(
    (row) => row && row.value
  );
  const lightning = rows.filter((row) => row.lightning);
  const source = lightning.length
    ? lightning
    : rows.filter((row) => asText(row.folder).trim());
  const folders = [];
  const seen = new Set();
  source.forEach((row) => {
    const folder = templateFolderName(row);
    if (folder && !seen.has(folder)) {
      seen.add(folder);
      folders.push(folder);
    }
  });
  folders.sort((left, right) => left.localeCompare(right));
  return [
    { label: "All", value: "all" },
    { label: "Recent", value: "recent" }
  ].concat(folders.map((folder) => ({ label: folder, value: folder })));
}

/**
 * All keeps the recent list until the user searches.
 * A Lightning folder or Recent shows that scope, and search stays inside it.
 */
export function visibleComposerTemplates(templates, scope, recentIds, search) {
  const all = (Array.isArray(templates) ? templates : []).filter(
    (template) => template && template.value
  );
  const term = asText(search).trim();
  let scoped = all;
  if (scope === "recent") {
    const order = new Map(
      (Array.isArray(recentIds) ? recentIds : []).map((id, index) => [
        id,
        index
      ])
    );
    scoped = all
      .filter((template) => order.has(template.value))
      .sort((left, right) => order.get(left.value) - order.get(right.value));
  } else if (scope && scope !== "all") {
    scoped = all.filter((template) => templateFolderName(template) === scope);
  } else if (!term) {
    const recent = new Set(Array.isArray(recentIds) ? recentIds : []);
    const preferred = all.filter((template) => recent.has(template.value));
    if (preferred.length) {
      scoped = preferred;
    }
  }
  return filterRows(scoped, search, "label");
}

const MY_QUICK_TEXT = "My Quick Text";

function quickTextFolder(row) {
  return asText(row && row.folder).trim() || MY_QUICK_TEXT;
}

/** Rows for the Quick Text picker. Category is the group when the org has no folders. */
export function quickTextRows(records) {
  return (Array.isArray(records) ? records : [])
    .map((record) => ({
      folder:
        asText(record && record.FolderName).trim() ||
        asText(record && record.Category).trim() ||
        MY_QUICK_TEXT,
      id: record && record.Id,
      message: asText(record && record.Message),
      name: asText(record && record.Name).trim() || "Quick Text"
    }))
    .filter((row) => row.id);
}

/** All and Recent stay first. Folder names follow, in alphabetical order. */
export function quickTextFolderScopes(rows) {
  const folders = [];
  const seen = new Set();
  (Array.isArray(rows) ? rows : []).forEach((row) => {
    const folder = quickTextFolder(row);
    if (!seen.has(folder)) {
      seen.add(folder);
      folders.push(folder);
    }
  });
  folders.sort((left, right) => left.localeCompare(right));
  return [
    { label: "All", value: "all" },
    { label: "Recent", value: "recent" }
  ].concat(folders.map((folder) => ({ label: folder, value: folder })));
}

/**
 * All, one folder, or the recent list. Search matches the name and the message.
 */
export function visibleQuickTexts(rows, scope, recentIds, search) {
  const source = Array.isArray(rows) ? rows : [];
  let scoped = source;
  if (scope === "recent") {
    const order = new Map(
      (Array.isArray(recentIds) ? recentIds : []).map((id, index) => [
        id,
        index
      ])
    );
    scoped = source
      .filter((row) => order.has(row.id))
      .sort((left, right) => order.get(left.id) - order.get(right.id));
  } else if (scope && scope !== "all") {
    scoped = source.filter((row) => quickTextFolder(row) === scope);
  }
  const term = asText(search).trim().toLowerCase();
  if (!term) {
    return scoped;
  }
  return scoped.filter((row) => {
    return (
      asText(row.name).toLowerCase().includes(term) ||
      asText(row.message).toLowerCase().includes(term)
    );
  });
}

/**
 * Plain-text merge for Quick Text. The rich text editor escapes the result.
 * Tokens for another object stay as written.
 */
export function resolveQuickTextMessage(text, objectApiName, valuesByField) {
  const source = asText(text);
  if (!source || !objectApiName) {
    return source;
  }
  const values = valuesByField || {};
  return source.replace(
    /\{!\s*([A-Za-z0-9_]+)\.([A-Za-z0-9_]+)\s*\}/g,
    (match, objectName, fieldName) => {
      if (objectName !== objectApiName) {
        return match;
      }
      const value = values[fieldName];
      if (
        value === undefined ||
        value === null ||
        asText(value).trim() === ""
      ) {
        return match;
      }
      return asText(value);
    }
  );
}

function graphField(node, name) {
  const field = node && node[name];
  if (field && typeof field === "object" && "value" in field) {
    return field.value;
  }
  return field == null ? "" : field;
}

function graphConnection(data, objectName) {
  const query = data && data.uiapi && data.uiapi.query;
  return query && query[objectName] ? query[objectName] : null;
}

function graphPage(connection, records) {
  const pageInfo = connection.pageInfo || {};
  return {
    endCursor: pageInfo.endCursor || "",
    hasNextPage: Boolean(pageInfo.hasNextPage),
    records
  };
}

/** Active email templates from the UI API, including FolderName and Lightning UiType. */
export function templatePageFromGraph(data) {
  const connection = graphConnection(data, "EmailTemplate");
  if (!connection) {
    return null;
  }
  const edges = Array.isArray(connection.edges) ? connection.edges : [];
  const records = edges
    .map((edge) => {
      const node = (edge && edge.node) || {};
      return {
        Body: graphField(node, "Body"),
        Description: graphField(node, "Description"),
        DeveloperName: graphField(node, "DeveloperName"),
        FolderName: graphField(node, "FolderName"),
        HtmlValue: graphField(node, "HtmlValue"),
        Id: node.Id,
        Name: graphField(node, "Name"),
        Subject: graphField(node, "Subject"),
        TemplateType: graphField(node, "TemplateType"),
        UiType: graphField(node, "UiType")
      };
    })
    .filter((record) => record.Id);
  return graphPage(connection, records);
}

/** Blank channel is available on every channel. Email must be one of the selected channels. */
export function allowsEmailChannel(channel) {
  if (
    channel === undefined ||
    channel === null ||
    asText(channel).trim() === ""
  ) {
    return true;
  }
  const parts = Array.isArray(channel) ? channel : asText(channel).split(";");
  return parts.some((part) => asText(part).trim().toLowerCase() === "email");
}

/** Quick Text from the UI API. FolderName is the Salesforce folder; Category remains the fallback. */
export function quickTextPageFromGraph(data) {
  const connection = graphConnection(data, "QuickText");
  if (!connection) {
    return null;
  }
  const edges = Array.isArray(connection.edges) ? connection.edges : [];
  const records = edges
    .map((edge) => {
      const node = (edge && edge.node) || {};
      return {
        Category: graphField(node, "Category"),
        Channel: graphField(node, "Channel"),
        FolderName: graphField(node, "FolderName"),
        Id: node.Id,
        Message: graphField(node, "Message"),
        Name: graphField(node, "Name")
      };
    })
    .filter((record) => record.Id && allowsEmailChannel(record.Channel));
  return graphPage(connection, records);
}

export function pageFingerprint(page) {
  if (!page) {
    return "";
  }
  const ids = (page.records || []).map((record) => record.Id).join(",");
  return `${ids}|${page.endCursor}|${page.hasNextPage ? "1" : "0"}`;
}

/** 15-char and 18-char Salesforce Ids for the same row compare equal. */
export function sameSalesforceId(left, right) {
  if (!left || !right) {
    return false;
  }
  const a = String(left);
  const b = String(right);
  return a === b || a.substring(0, 15) === b.substring(0, 15);
}

/**
 * Maps lightning/uiRecordApi getRecord data to the shape expected by
 * templateOptionsFromRecords.
 */
export function templateRecordFromUiApi(data) {
  if (!data || !data.id) {
    return null;
  }
  const fields = data.fields || {};
  const valueOf = (apiName) => {
    const field = fields[apiName];
    if (!field || field.value === undefined || field.value === null) {
      return "";
    }
    return field.value;
  };
  return {
    Body: valueOf("Body"),
    HtmlValue: valueOf("HtmlValue"),
    Id: data.id,
    Name: valueOf("Name"),
    Subject: valueOf("Subject")
  };
}

/** Normalizes sObject, SOQL, or Connect email-template payloads. */
export function normalizeEmailTemplatePayload(payload) {
  if (!payload) {
    return null;
  }
  if (Array.isArray(payload.records) && payload.records.length) {
    return normalizeEmailTemplatePayload(payload.records[0]);
  }
  const id = payload.Id || payload.id;
  if (!id) {
    return null;
  }
  return {
    Body: payload.Body || payload.body || payload.textBody || "",
    Description: payload.Description || payload.description || "",
    DeveloperName: payload.DeveloperName || payload.developerName || "",
    FolderName: payload.FolderName || payload.folderName || "",
    HtmlValue:
      payload.HtmlValue ||
      payload.htmlValue ||
      payload.htmlBody ||
      payload.body ||
      "",
    Id: id,
    Name: payload.Name || payload.name || "",
    Subject: payload.Subject || payload.subject || "",
    TemplateType: payload.TemplateType || payload.templateType || "",
    UiType: payload.UiType || payload.uiType || ""
  };
}

function emailTemplateApiRoots(origin) {
  const roots = [""];
  const resolved =
    origin ||
    (typeof window !== "undefined" &&
    window.location &&
    window.location.origin
      ? window.location.origin
      : "");
  if (!resolved) {
    return roots;
  }
  roots.push(resolved);
  if (resolved.indexOf(".lightning.force.com") >= 0) {
    roots.push(resolved.replace(".lightning.force.com", ".my.salesforce.com"));
  }
  return roots;
}

function emailTemplateApiPaths(templateId, version) {
  const encodedId = encodeURIComponent(String(templateId));
  const fields =
    "Id,Name,Subject,Body,HtmlValue,DeveloperName,Description,TemplateType";
  const soql = `SELECT Id, Name, Subject, Body, HtmlValue, DeveloperName, Description, TemplateType FROM EmailTemplate WHERE Id = '${String(
    templateId
  ).replace(/'/g, "\\'")}'`;
  return [
    `/services/data/v${version}/sobjects/EmailTemplate/${encodedId}?fields=${fields}`,
    `/services/data/v${version}/query?q=${encodeURIComponent(soql)}`,
    `/services/data/v${version}/connect/email-templates/${encodedId}`
  ];
}

/**
 * Loads one EmailTemplate by Id with the user session (no Apex).
 * Tries sObject, SOQL, and Connect URLs — mobile WebViews often need the org origin.
 */
export async function fetchEmailTemplateRecord(
  templateId,
  apiVersion,
  fetchImpl,
  origin
) {
  if (!templateId || !/^[a-zA-Z0-9]{15,18}$/.test(String(templateId))) {
    return null;
  }
  const version = String(apiVersion || "67.0").replace(/^v/i, "");
  const transport = fetchImpl || fetch;
  const request = {
    credentials: "same-origin",
    headers: { Accept: "application/json" },
    method: "GET"
  };
  const roots = emailTemplateApiRoots(origin);
  const paths = emailTemplateApiPaths(templateId, version);
  for (let r = 0; r < roots.length; r += 1) {
    for (let p = 0; p < paths.length; p += 1) {
      try {
        const response = await transport(`${roots[r]}${paths[p]}`, request);
        if (!response || !response.ok) {
          continue;
        }
        const payload = await response.json();
        const record = normalizeEmailTemplatePayload(payload);
        if (templateHasBody(record)) {
          return record;
        }
      } catch {
        // Try the next URL — mobile hosts differ.
      }
    }
  }
  return null;
}

export function templateHasBody(record) {
  return Boolean(templateBodyFromRecord(record).trim());
}

/** Adds a plain value to the rich-text body without interpreting it as HTML. */
export function appendHtml(body, snippet) {
  const piece = escapeHtml(snippet).replace(/\n/g, "<br>");
  if (!piece) {
    return body || "";
  }
  const block = `<p>${piece}</p>`;
  if (!body) {
    return block;
  }
  return `${body}${block}`;
}