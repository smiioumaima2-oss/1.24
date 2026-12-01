/**
 * NHBC T3.3 — hide standard OOTB activities in the LWC UI only.
 * Does not change Apex queries; Task/Event/Email may still be loaded.
 */

/**
 * App Builder / @api boolean (may arrive as string).
 * @param {unknown} value
 * @param {boolean} [defaultValue=true]
 * @returns {boolean}
 */
export function apiFlagEnabled(value, defaultValue = true) {
  if (value === undefined || value === null || value === "") {
    return defaultValue === true;
  }
  if (value === true || value === "true" || value === "True") {
    return true;
  }
  if (value === false || value === "false" || value === "False") {
    return false;
  }
  return defaultValue === true;
}

/**
 * @param {{ objectApiName?: string, type?: string } | null | undefined} item
 * @returns {"Task"|"Event"|"Email"|null}
 */
export function resolveOotbActivityKind(item) {
  if (!item) {
    return null;
  }
  const api = item.objectApiName || "";
  const type = item.type || "";

  if (
    api === "EmailMessage" ||
    api === "ListEmail" ||
    type === "EmailMessage" ||
    type === "ListEmail" ||
    type === "Email" ||
    type === "Email Sent" ||
    type === "Email Response" ||
    type === "List Email" ||
    type === "Email Message"
  ) {
    return "Email";
  }

  if (api === "Event" || type === "Event") {
    return "Event";
  }

  if (
    api === "Task" ||
    type === "Task" ||
    type === "LogACall" ||
    item.isLogCallType === true
  ) {
    return "Task";
  }

  return null;
}

/**
 * Drop OOTB activities the admin chose to hide (UI filter only).
 * @param {Array<object>} items
 * @param {{ showTasks?: unknown, showEvents?: unknown, showEmails?: unknown }} flags
 * @returns {Array<object>}
 */
export function filterOotbActivities(items, flags) {
  if (!items || !items.length) {
    return items || [];
  }
  const showTasks = apiFlagEnabled(flags && flags.showTasks, true);
  const showEvents = apiFlagEnabled(flags && flags.showEvents, true);
  const showEmails = apiFlagEnabled(flags && flags.showEmails, true);
  if (showTasks && showEvents && showEmails) {
    return items;
  }
  return items.filter((item) => {
    const kind = resolveOotbActivityKind(item);
    if (kind === "Task") {
      return showTasks;
    }
    if (kind === "Event") {
      return showEvents;
    }
    if (kind === "Email") {
      return showEmails;
    }
    return true;
  });
}