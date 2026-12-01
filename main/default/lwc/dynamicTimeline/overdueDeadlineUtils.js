/**
 * Overdue deadline resolution — independent of the timeline key/date field.
 * Quote overdue uses ExpirationDate (already on displayFields from Apex).
 */

import { calendarToday, dueDateKey } from "./taskStatusUtils";

function asText(value) {
  return value === undefined || value === null ? "" : String(value);
}

/**
 * @param {object} item Timeline item
 * @returns {boolean}
 */
export function isQuoteItem(item) {
  if (!item || typeof item !== "object") {
    return false;
  }
  return item.objectApiName === "Quote" || item.type === "Quote";
}

/**
 * Read a displayFields entry by API name (case-insensitive key).
 * Apex injects { value, label }; some paths may store a raw string.
 * @param {object} displayFields
 * @param {string} apiName
 * @returns {string}
 */
export function readDisplayFieldValue(displayFields, apiName) {
  if (!displayFields || typeof displayFields !== "object" || !apiName) {
    return "";
  }
  let field = displayFields[apiName];
  if (field === undefined) {
    const target = apiName.toLowerCase();
    const key = Object.keys(displayFields).find(
      (k) => k && k.toLowerCase() === target
    );
    field = key ? displayFields[key] : undefined;
  }
  if (field === undefined || field === null) {
    return "";
  }
  if (typeof field === "string" || typeof field === "number") {
    return asText(field).trim();
  }
  if (typeof field === "object") {
    if (field.value !== undefined && field.value !== null) {
      return asText(field.value).trim();
    }
  }
  return "";
}

/**
 * YYYY-MM-DD key for Quote.ExpirationDate from displayFields.
 * @param {object} item
 * @returns {string} empty when missing/unparseable
 */
export function resolveQuoteExpirationKey(item) {
  const raw = readDisplayFieldValue(item && item.displayFields, "ExpirationDate");
  if (!raw) {
    return "";
  }
  return dueDateKey(raw, raw);
}

/**
 * Quote is overdue only when ExpirationDate is before today (date-only).
 * Never uses activityDate / timeline key field.
 * @param {object} item
 * @param {Date} [now]
 * @returns {boolean}
 */
export function isQuoteOverdue(item, now = new Date()) {
  if (!isQuoteItem(item) || !(now instanceof Date) || Number.isNaN(now.getTime())) {
    return false;
  }
  const expirationKey = resolveQuoteExpirationKey(item);
  if (!expirationKey) {
    return false;
  }
  return expirationKey < calendarToday(now);
}