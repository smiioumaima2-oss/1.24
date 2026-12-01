/**
 * Icon names and access checks that stay inside the Lightning UI session.
 * No Apex, no setup-object query, and no session id reused as a REST token.
 */

/**
 * @param {string} value
 * @returns {boolean}
 */
export function isSalesforceObjectApiName(value) {
  return /^(?:[A-Za-z][A-Za-z0-9]*__)?[A-Za-z][A-Za-z0-9_]*(?:__c|__x|__mdt)?$/.test(
    String(value || "")
  );
}

/**
 * Maps a Salesforce icon URL to a Lightning icon name.
 * standard/account_120.png → standard:account
 * custom/custom57_120.png → custom:custom57
 * @param {string} iconUrl
 * @returns {string|null}
 */
export function lightningIconFromUrl(iconUrl) {
  const url = String(iconUrl || "");
  if (!url) {
    return null;
  }

  const standardMatch = url.match(/standard\/([a-z0-9_]+?)(?:_\d+)?\./i);
  if (standardMatch) {
    return "standard:" + standardMatch[1].toLowerCase();
  }

  const customMatch = url.match(/custom\/custom(\d+)/i);
  if (customMatch) {
    return "custom:custom" + customMatch[1];
  }

  return null;
}

/**
 * Lightning UI API themeInfo for one object the user can already describe.
 * @param {{ iconUrl?: string }} themeInfo
 * @returns {string|null}
 */
export function lightningIconFromTheme(themeInfo) {
  if (!themeInfo) {
    return null;
  }
  return lightningIconFromUrl(themeInfo.iconUrl);
}

/**
 * A Lightning session id sent as Authorization: Bearer is rejected at once
 * with INVALID_SESSION_ID unless the user has View All Data. That rejection
 * is a token-type restriction. It is not an expiry and not a missing
 * Timeline permission.
 * @param {string} message
 * @returns {boolean}
 */
export function isSessionTokenRejection(message) {
  const text = String(message || "").toLowerCase();
  return (
    text.includes("invalid_session_id") ||
    text.includes("invalid session") ||
    text.includes("session expired") ||
    text.includes("expired access") ||
    text.includes("expired session")
  );
}

/**
 * True only when the running user is actually blocked from the component.
 * Session-token failures are excluded so they cannot be mistaken for a
 * missing permission.
 * @param {string} message
 * @returns {boolean}
 */
export function isTimelineAccessDenied(message) {
  const text = String(message || "").toLowerCase();
  if (!text.trim() || isSessionTokenRejection(text)) {
    return false;
  }
  return (
    text.includes("you do not have access to the apex class") ||
    text.includes("insufficient privileges") ||
    text.includes("permission denied") ||
    text.includes("access denied") ||
    text.includes("you must have timeline admin") ||
    text.includes("you must have timeline user") ||
    text.includes("you do not have permission")
  );
}