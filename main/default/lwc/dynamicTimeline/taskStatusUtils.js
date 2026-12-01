/**
 * Task status catalog and where an open task belongs on the timeline.
 * Labels and API values come from the active Task.Status picklist.
 * Closed follows Salesforce TaskStatus.IsClosed. Nothing here is a fixed status name.
 */

function asText(value) {
  return value === undefined || value === null ? "" : String(value);
}

function isTruthyFlag(value) {
  return value === true || value === "true";
}

function closureIndex(rows) {
  const index = new Map();
  (Array.isArray(rows) ? rows : []).forEach((row) => {
    if (!row || typeof row !== "object") {
      return;
    }
    const info = {
      closed: isTruthyFlag(row.isClosed),
      isDefault: isTruthyFlag(row.isDefault)
    };
    [row.value, row.apiName, row.label].forEach((name) => {
      const key = asText(name).trim().toLowerCase();
      if (key) {
        index.set(key, info);
      }
    });
  });
  return index;
}

function knownClosure(entry, index) {
  if (!entry || !index || index.size === 0) {
    return null;
  }
  const value = asText(entry.value).trim().toLowerCase();
  const label = asText(entry.label).trim().toLowerCase();
  if (value && index.has(value)) {
    return index.get(value);
  }
  if (label && index.has(label)) {
    return index.get(label);
  }
  return null;
}

function declaredClosed(entry) {
  if (!entry) {
    return null;
  }
  const attributes = entry.attributes;
  if (
    attributes &&
    attributes.closed !== undefined &&
    attributes.closed !== null &&
    attributes.closed !== ""
  ) {
    return isTruthyFlag(attributes.closed);
  }
  if (
    entry.isClosed !== undefined &&
    entry.isClosed !== null &&
    entry.isClosed !== ""
  ) {
    return isTruthyFlag(entry.isClosed);
  }
  return null;
}

function entryIsClosed(entry, index) {
  const known = knownClosure(entry, index);
  if (known) {
    return known.closed;
  }
  return declaredClosed(entry) === true;
}

function sortOrder(row, index) {
  return typeof row.sortOrder === "number" ? row.sortOrder : index;
}

export function splitTaskStatuses(rows) {
  const source = Array.isArray(rows) ? rows : [];
  const sorted = source
    .map((row, index) => ({ row, index }))
    .sort((a, b) => sortOrder(a.row, a.index) - sortOrder(b.row, b.index));
  // Picklist order for the update dialog (PDF Figure 1). Closed/open stay grouped for the close dialog.
  const all = [];
  const open = [];
  const closed = [];
  let defaultStatus = "";
  sorted.forEach(({ row }) => {
    const value = asText(row.value || row.label).trim();
    if (!value) {
      return;
    }
    const option = { label: asText(row.label).trim() || value, value };
    all.push(option);
    if (isTruthyFlag(row.isClosed)) {
      closed.push(option);
    } else {
      open.push(option);
    }
    if (isTruthyFlag(row.isDefault)) {
      defaultStatus = value;
    }
  });
  if (!defaultStatus && open.length > 0) {
    defaultStatus = open[0].value;
  }
  return {
    all,
    closed,
    defaultStatus,
    open
  };
}

/**
 * Closed Task.Status names from TaskStatus rows (ApiName + MasterLabel).
 * Lets Upcoming/Overdue classify without Task.IsClosed on the Task query.
 */
export function closedStatusNameSet(rows) {
  const names = new Set();
  (Array.isArray(rows) ? rows : []).forEach((row) => {
    if (!row || !isTruthyFlag(row.isClosed)) {
      return;
    }
    [row.value, row.apiName, row.label].forEach((name) => {
      const key = asText(name).trim();
      if (key) {
        names.add(key);
      }
    });
  });
  return names;
}

/** True when status is in the closed TaskStatus set (value or label). */
export function statusIsClosed(status, closedNames) {
  const key = asText(status).trim();
  return Boolean(
    key &&
    closedNames &&
    typeof closedNames.has === "function" &&
    closedNames.has(key)
  );
}

/**
 * Endress PDF — two status dialogs, one modal shell:
 * - 'closed' / true  → close confirmation (Figure 2): Completed, Obsolete, …
 * - 'all'            → update / reopen (Figure 1): full Task.Status picklist order
 * - 'open' / false   → open statuses only (legacy callers)
 * Labels stay in catalog order. Nothing is invented when the list is empty.
 */
export function statusChoices(catalog, mode) {
  const source = catalog || {};
  let list;
  if (mode === true || mode === "closed") {
    list = source.closed;
  } else if (mode === "all") {
    list = source.all;
  } else {
    list = source.open;
  }
  if (!Array.isArray(list)) {
    return [];
  }
  return list.filter((option) => option && asText(option.value).trim());
}

/** Save stays disabled until a real status value is selected. */
export function isStatusChoicePending(selected) {
  return !asText(selected).trim();
}

/**
 * Close/reopen always opens Choose Status when any option exists (PDF Figures 1–2).
 * One option still opens the modal (no silent Completed). Zero options → caller error.
 */
export function completionStatusChoice(options) {
  const list = Array.isArray(options) ? options : [];
  const usable = list.filter((option) => option && asText(option.value).trim());
  if (usable.length >= 1) {
    return { needsChoice: true, status: null };
  }
  return { needsChoice: false, status: null };
}

/**
 * Picklist order and labels stay as returned by the org.
 * TaskStatus.IsClosed decides which active values are closed.
 * A picklist closed flag is used only when that value is absent from TaskStatus.
 * Values absent from the active picklist are ignored.
 * @param {{ values?: Array<{label: string, value: string, attributes?: {closed?: boolean|string}|null, isClosed?: boolean}>, defaultValue?: {value: string}|null }} data
 * @param {Array<{value?: string, apiName?: string, label?: string, isClosed?: boolean, isDefault?: boolean}>} [closureRows]
 */
export function catalogFromPicklist(data, closureRows) {
  const values = data && Array.isArray(data.values) ? data.values : [];
  const index = closureIndex(closureRows);
  const defaultValue =
    data && data.defaultValue ? asText(data.defaultValue.value) : "";
  const rows = values.map((entry, sortIndex) => {
    const known = knownClosure(entry, index);
    return {
      isClosed: entryIsClosed(entry, index),
      isDefault: defaultValue
        ? asText(entry && entry.value) === defaultValue
        : Boolean(known && known.isDefault),
      label: entry && entry.label,
      sortOrder: sortIndex,
      value: entry && entry.value
    };
  });
  return splitTaskStatuses(rows);
}

export function calendarToday(date) {
  const month = String(date.getMonth() + 1).padStart(2, "0");
  const day = String(date.getDate()).padStart(2, "0");
  return `${date.getFullYear()}-${month}-${day}`;
}

export function dueDateKey(activityDateRaw, activityDate) {
  const raw = asText(activityDateRaw);
  if (/^\d{4}-\d{2}-\d{2}$/.test(raw)) {
    return raw;
  }
  const match = asText(activityDate).match(/^(\d{4}-\d{2}-\d{2})/);
  return match ? match[1] : "";
}

/**
 * Open tasks follow the standard Activity Timeline: no due date, today, and any
 * future due date stay in Upcoming. Only a due date before today is Overdue.
 * Closed tasks (Completed, Obsolete when TaskStatus.IsClosed, etc.) stay in month history.
 * @returns {'upcoming'|'overdue'|'history'}
 */
export function openTaskPlacement(item, todayKey, closedNames) {
  if (
    !item ||
    item.isClosed === true ||
    statusIsClosed(item.status, closedNames)
  ) {
    return "history";
  }
  if (item.activityDateType !== "Date") {
    return "upcoming";
  }
  const due = dueDateKey(item.activityDateRaw, item.activityDate);
  if (!due || due >= todayKey) {
    return "upcoming";
  }
  return "overdue";
}

export function isEmailDuplicateTask(task) {
  if (!task || task.Type === "Email") {
    return task ? task.Type === "Email" : false;
  }
  const subject = asText(task.Subject).trim().toLowerCase();
  if (/^(re|fw|fwd)\s*:/.test(subject)) {
    return true;
  }
  const description = asText(task.Description).toLowerCase();
  return /(^|\n)\s*(from|to|cc|bcc|subject)\s*:/.test(description);
}