/**
 * Refresh / navigation helpers for dynamicTimeline.
 * In-memory only (no localStorage / sessionStorage) so UI prefs survive LWC remount
 * in the same Lightning session without Security Review storage violations.
 */

const uiStateByRecordKey = new Map();
const pendingEditRefreshByRecordId = new Set();

/**
 * @param {string|null|undefined} recordId
 * @param {string|null|undefined} objectApiName
 * @returns {string}
 */
export function recordContextKey(recordId, objectApiName) {
  return `${recordId || ""}|${objectApiName || ""}`;
}

/**
 * Keep the user-chosen visible count across filter apply / refresh.
 * @param {unknown} requested
 * @param {unknown} itemsPerPage
 * @returns {number}
 */
export function preserveRequestedVisibleCount(requested, itemsPerPage) {
  const fallbackRaw = Number(itemsPerPage);
  const fallback =
    Number.isFinite(fallbackRaw) && fallbackRaw > 0
      ? Math.floor(fallbackRaw)
      : 25;
  const n = Number(requested);
  if (!Number.isFinite(n) || n < 1) {
    return fallback;
  }
  return Math.floor(n);
}

/**
 * @param {{ hasRecordContext: boolean, contextChanged: boolean, isInitialContextLoad: boolean }} input
 * @returns {boolean}
 */
export function shouldLoadRecordDataOnPageReference(input) {
  const state = input || {};
  if (!state.hasRecordContext) {
    return false;
  }
  return Boolean(state.isInitialContextLoad || state.contextChanged);
}

/**
 * Refresh when leaving a standard edit page (flag and/or pending remount marker).
 * @param {{
 *   navigatedToRecordEdit?: boolean,
 *   lastActionName?: string|null,
 *   nextActionName?: string|null,
 *   pendingEditForRecord?: boolean
 * }} input
 * @returns {boolean}
 */
export function shouldRefreshAfterLeavingEdit(input) {
  const state = input || {};
  const leftEdit =
    state.lastActionName === "edit" &&
    Boolean(state.nextActionName) &&
    state.nextActionName !== "edit";
  if (!leftEdit) {
    return false;
  }
  return Boolean(state.navigatedToRecordEdit || state.pendingEditForRecord);
}

/**
 * @param {string|null|undefined} recordId
 */
export function markPendingEditRefresh(recordId) {
  if (recordId) {
    pendingEditRefreshByRecordId.add(recordId);
  }
}

/**
 * @param {string|null|undefined} recordId
 * @returns {boolean}
 */
export function hasPendingEditRefresh(recordId) {
  return Boolean(recordId && pendingEditRefreshByRecordId.has(recordId));
}

/**
 * @param {string|null|undefined} recordId
 * @returns {boolean}
 */
export function consumePendingEditRefresh(recordId) {
  if (!recordId || !pendingEditRefreshByRecordId.has(recordId)) {
    return false;
  }
  pendingEditRefreshByRecordId.delete(recordId);
  return true;
}

/**
 * @param {string} key
 * @param {object} state
 */
export function saveTimelineUiState(key, state) {
  if (!key || !state) {
    return;
  }
  uiStateByRecordKey.set(key, {
    searchTerm: state.searchTerm || "",
    selectedObjectType: state.selectedObjectType || "All",
    dateFilter: state.dateFilter || "All",
    ownerSearch: state.ownerSearch || "",
    selectedActivityTypes: Array.isArray(state.selectedActivityTypes)
      ? [...state.selectedActivityTypes]
      : ["All Types"],
    sortFilter: state.sortFilter || "Newest dates first",
    activitiesScope: state.activitiesScope || "All",
    groupByPeriod:
      state.groupByPeriod === "day" || state.groupByPeriod === "month"
        ? state.groupByPeriod
        : "month",
    activeCustomFilters: Array.isArray(state.activeCustomFilters)
      ? state.activeCustomFilters.map((filter) => ({ ...filter }))
      : [],
    showFilters: Boolean(state.showFilters),
    showCustomFilter: Boolean(state.showCustomFilter),
    itemsPerPage: preserveRequestedVisibleCount(
      state.itemsPerPage,
      state.itemsPerPage || 50
    ),
    requestedVisibleCount: preserveRequestedVisibleCount(
      state.requestedVisibleCount,
      state.itemsPerPage || 50
    )
  });
}

/**
 * @param {string} key
 * @returns {object|null}
 */
export function loadTimelineUiState(key) {
  if (!key || !uiStateByRecordKey.has(key)) {
    return null;
  }
  const state = uiStateByRecordKey.get(key);
  return {
    ...state,
    selectedActivityTypes: [...(state.selectedActivityTypes || ["All Types"])],
    activeCustomFilters: (state.activeCustomFilters || []).map((filter) => ({
      ...filter
    }))
  };
}

/**
 * @param {string} key
 */
export function clearTimelineUiState(key) {
  if (key) {
    uiStateByRecordKey.delete(key);
  }
}

/** Test helper — clears module caches between Jest cases. */
export function __resetTimelineRefreshUtilsForTests() {
  uiStateByRecordKey.clear();
  pendingEditRefreshByRecordId.clear();
}