/**
 * Pure JS helpers for Task caret related-list filtering.
 * No Apex. No hardcoded CRM object allowlists — naming/pattern rules only.
 */

/**
 * @param {*} value
 * @returns {string}
 */
export function normalizeToken(value) {
  return String(value || "")
    .trim()
    .toLowerCase();
}

/**
 * True when the string ends with any of the given suffixes.
 * @param {string} value
 * @param {string[]} suffixes
 * @returns {boolean}
 */
export function endsWithAny(value, suffixes) {
  const token = normalizeToken(value);
  if (!token) {
    return false;
  }
  for (let i = 0; i < (suffixes || []).length; i += 1) {
    if (token.endsWith(suffixes[i])) {
      return true;
    }
  }
  return false;
}

/**
 * True when the string contains any of the given fragments.
 * @param {string} value
 * @param {string[]} fragments
 * @returns {boolean}
 */
export function containsAny(value, fragments) {
  const token = normalizeToken(value);
  if (!token) {
    return false;
  }
  for (let i = 0; i < (fragments || []).length; i += 1) {
    if (token.indexOf(fragments[i]) !== -1) {
      return true;
    }
  }
  return false;
}

/**
 * Salesforce WhoId parents (Contact / Lead) — detected by Id prefix, not by name list.
 * @param {string} recordId
 * @returns {boolean}
 */
export function isWhoIdParentRecord(recordId) {
  if (!recordId || recordId.length < 3) {
    return false;
  }
  const prefix = recordId.substring(0, 3);
  return prefix === "003" || prefix === "00Q";
}

/**
 * Account Id prefix — used to hide Account from Contact/Lead Task caret.
 * @param {string} objectApiName
 * @param {string} [recordIdHint] unused; kept for API symmetry
 * @returns {boolean}
 */
export function isAccountObjectApi(objectApiName) {
  return normalizeToken(objectApiName) === "account";
}

/**
 * Activity / communication objects already covered by the publisher itself.
 * Detected by naming conventions (Task / Event / Email* / LogACall / User).
 * @param {string} objectApiName
 * @returns {boolean}
 */
export function isActivityPublisherObject(objectApiName) {
  const api = normalizeToken(objectApiName);
  if (!api) {
    return true;
  }
  if (
    api === "task" ||
    api === "event" ||
    api === "user" ||
    api === "logacall"
  ) {
    return true;
  }
  if (
    api === "email" ||
    api.indexOf("email") === 0 ||
    api.indexOf("emailmessage") !== -1 ||
    api === "listemail"
  ) {
    return true;
  }
  return false;
}

/**
 * Platform system object APIs (History / Share / Feed / Tag / MDT / Platform Event).
 * @param {string} objectApiName
 * @returns {boolean}
 */
export function isPlatformSystemObjectApi(objectApiName) {
  const api = normalizeToken(objectApiName);
  if (!api) {
    return true;
  }
  return (
    endsWithAny(api, [
      "__history",
      "history",
      "__share",
      "share",
      "__feed",
      "feed",
      "__tag",
      "changeevent"
    ]) ||
    api.indexOf("__mdt") !== -1 ||
    api.indexOf("__e") !== -1
  );
}

/**
 * Related-list Ids that are Activity / Files / Process chrome on the page (not Task WhatId targets).
 * @param {string} relatedListId
 * @returns {boolean}
 */
export function isActivityChromeRelatedListId(relatedListId) {
  const listId = normalizeToken(relatedListId);
  if (!listId) {
    return false;
  }
  // Exact platform related-list Ids commonly placed on layouts
  if (
    listId === "activityhistories" ||
    listId === "openactivities" ||
    listId === "activities" ||
    listId === "emails" ||
    listId === "emailmessages" ||
    listId === "combinedattachments" ||
    listId === "notesandattachments" ||
    listId === "attachedcontentdocuments" ||
    listId === "attachedcontentnotes" ||
    listId === "processsteps" ||
    listId === "processinstances" ||
    listId === "histories"
  ) {
    return true;
  }
  // Pattern fallback for custom / renamed chrome lists
  return (
    containsAny(listId, [
      "activityhistor",
      "openactivit",
      "combinedattachment",
      "notesandattachment",
      "attachedcontent",
      "processstep",
      "processinstance"
    ]) || endsWithAny(listId, ["history", "histories"])
  );
}

/**
 * Object APIs that cannot be Task WhoId/WhatId (junctions, files, relations, etc.).
 * @param {string} objectApiName
 * @returns {boolean}
 */
export function isNonTaskPolymorphicTargetApi(objectApiName) {
  const api = normalizeToken(objectApiName);
  if (!api) {
    return true;
  }
  if (api === "note" || api === "noteandattachment") {
    return true;
  }
  return (
    containsAny(api, [
      "lineitem",
      "contactrole",
      "partner",
      "teammember",
      "content",
      "attachment",
      "processinstance",
      "entitysubscription",
      "topicassignment",
      "collaborationgroup",
      "feeditem",
      "feedcomment",
      "airecordinsight"
    ]) || endsWithAny(api, ["relation"])
  );
}

/**
 * Related-list Id patterns that mirror non–Task-target objects.
 * @param {string} relatedListId
 * @returns {boolean}
 */
export function isNonTaskPolymorphicRelatedListId(relatedListId) {
  const listId = normalizeToken(relatedListId);
  if (!listId) {
    return false;
  }
  return (
    containsAny(listId, [
      "history",
      "feed",
      "share",
      "contactroles",
      "partners",
      "teammember"
    ]) || endsWithAny(listId, ["lineitems"])
  );
}

/**
 * Single entry: should this page related list / object be offered in the Task caret?
 * @param {string} objectApiName
 * @param {string} [relatedListId]
 * @returns {boolean} true when unsafe / must be excluded
 */
export function isUnsafeTaskRelatedTarget(objectApiName, relatedListId) {
  if (isActivityChromeRelatedListId(relatedListId)) {
    return true;
  }
  if (isPlatformSystemObjectApi(objectApiName)) {
    return true;
  }
  if (isNonTaskPolymorphicTargetApi(objectApiName)) {
    return true;
  }
  if (isNonTaskPolymorphicRelatedListId(relatedListId)) {
    return true;
  }
  return false;
}

/**
 * Whether a child object type should appear for the current parent context.
 * @param {string} parentObject
 * @param {string} childApiName
 * @param {string} [parentRecordId] used to detect WhoId parents by Id prefix
 * @returns {boolean}
 */
export function shouldIncludePublisherChildType(
  parentObject,
  childApiName,
  parentRecordId
) {
  if (!childApiName) {
    return false;
  }
  if (parentObject && childApiName === parentObject) {
    return false;
  }
  // On Contact/Lead pages, Account is not a useful Task Related To from the caret
  const personParent =
    isWhoIdParentRecord(parentRecordId) ||
    normalizeToken(parentObject) === "contact" ||
    normalizeToken(parentObject) === "lead";
  if (personParent && isAccountObjectApi(childApiName)) {
    return false;
  }
  return true;
}