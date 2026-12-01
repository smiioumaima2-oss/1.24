/**
 * Visible-window math for the timeline counter and View More.
 * Upcoming & Overdue is filled first, then month groups in their current order.
 * A missing month offset means that month is hidden. It must not default to the
 * page size, or View More treats every small month as already shown.
 *
 * T1: pairs with server keyset lazy load (first page + View More). The footer
 * total comes from Apex COUNT; this module still slices the in-memory window.
 */

/**
 * Client corpus ceiling (SOQL governor). Pagination buttons (25/50/100) only
 * render one page at a time — e.g. 50 000 ÷ 100 = 500 pages via Next/Previous.
 */
const MAX_DISPLAY_COUNT = 50000;
const INITIAL_VISIBLE_CAP = 50;

/** Page-size choices for View More batch / App Builder. */
export const PAGE_SIZE_OPTIONS = [
  { label: "25", value: "25" },
  { label: "50", value: "50" },
  { label: "100", value: "100" }
];

const ALLOWED_PAGE_SIZES = new Set([25, 50, 100]);

function asCount(value) {
  const parsed = Number(value);
  if (!Number.isFinite(parsed)) {
    return 0;
  }
  return parsed;
}

function floorCount(value) {
  return Math.floor(asCount(value));
}

/**
 * Normalize App Builder / combobox page size to 25, 50, or 100.
 * @param {unknown} raw
 * @param {number} [fallback=50]
 * @returns {number}
 */
export function normalizePageSize(raw, fallback = 50) {
  const parsed = floorCount(raw);
  if (ALLOWED_PAGE_SIZES.has(parsed)) {
    return parsed;
  }
  const fallbackParsed = floorCount(fallback);
  return ALLOWED_PAGE_SIZES.has(fallbackParsed) ? fallbackParsed : 50;
}

/**
 * First paint never exceeds 50 activities (LWC volume rule).
 * @param {unknown} pageSizeRaw
 * @returns {number}
 */
export function initialVisibleCount(pageSizeRaw) {
  const pageSize = normalizePageSize(pageSizeRaw, 50);
  return pageSize < INITIAL_VISIBLE_CAP ? pageSize : INITIAL_VISIBLE_CAP;
}

/**
 * Cap an expanded visible window at the client safety ceiling.
 * @param {unknown} raw
 * @returns {number}
 */
export function capVisibleCount(raw) {
  const value = floorCount(raw);
  if (value < 0) {
    return 0;
  }
  return value > MAX_DISPLAY_COUNT ? MAX_DISPLAY_COUNT : value;
}

/**
 * User-facing count: displayed window vs available in the current view.
 * @param {number} shown
 * @param {number} totalLoaded
 * @returns {string}
 */
export function formatLoadedRecordsSummary(shown, totalLoaded) {
  const visible = floorCount(shown) < 0 ? 0 : floorCount(shown);
  const loaded = floorCount(totalLoaded) < 0 ? 0 : floorCount(totalLoaded);
  return `Showing ${visible} of ${loaded}`;
}

/**
 * How many records from a list fit in `offset`. Undefined offset = 0.
 * @param {number|null|undefined} offset
 * @param {number} total
 * @returns {number}
 */
export function monthTake(offset, total) {
  const size = asCount(total);
  const raw = offset === undefined || offset === null ? 0 : asCount(offset);
  const nonNegative = raw < 0 ? 0 : raw;
  return nonNegative < size ? nonNegative : size;
}

/**
 * @param {string|number|null|undefined} raw
 * @returns {number|null} integer from 1 to MAX_DISPLAY_COUNT, or null when unusable
 */
export function parseDisplayCount(raw) {
  const text = raw === undefined || raw === null ? "" : String(raw).trim();
  const parsed = Number(text);
  if (!text || !Number.isFinite(parsed) || parsed < 1) {
    return null;
  }
  const floored = floorCount(parsed);
  if (floored < 1) {
    return null;
  }
  return floored > MAX_DISPLAY_COUNT ? MAX_DISPLAY_COUNT : floored;
}

function monthTotal(month) {
  return month && month.timelineItems ? month.timelineItems.length : 0;
}

/**
 * @param {{ upcomingItems?: Array, months?: Array }} model
 * @param {{ offsets?: Object, upcomingOffset?: number }} windowState
 * @returns {number}
 */
export function displayedActivityCount(model, windowState) {
  const upcoming = model && model.upcomingItems ? model.upcomingItems : [];
  const state = windowState || {};
  let shown = monthTake(state.upcomingOffset, upcoming.length);
  const months = model && model.months ? model.months : [];
  const offsets = state.offsets || {};
  for (let i = 0; i < months.length; i++) {
    shown += monthTake(offsets[months[i].firstOfMonth], monthTotal(months[i]));
  }
  return shown;
}

/**
 * @param {{ upcomingItems?: Array, months?: Array }} model
 * @returns {number}
 */
export function totalActivityCount(model) {
  const upcoming = model && model.upcomingItems ? model.upcomingItems : [];
  const months = model && model.months ? model.months : [];
  let total = upcoming.length;
  for (let i = 0; i < months.length; i++) {
    total += monthTotal(months[i]);
  }
  return total;
}

/**
 * @param {{ upcomingItems?: Array, months?: Array }} model
 * @param {number} requestedCount
 * @returns {{ upcomingOffset: number, offsets: Object, requested: number, displayed: number }}
 */
export function allocateActivityWindow(model, requestedCount) {
  const requested = capVisibleCount(requestedCount);
  const upcoming = model && model.upcomingItems ? model.upcomingItems : [];
  const upcomingOffset = monthTake(requested, upcoming.length);
  let remaining = requested - upcomingOffset;
  const months = model && model.months ? model.months : [];
  const offsets = {};
  for (let i = 0; i < months.length; i++) {
    const total = monthTotal(months[i]);
    const take = remaining > 0 ? monthTake(remaining, total) : 0;
    offsets[months[i].firstOfMonth] = take;
    remaining -= take;
  }
  const windowState = { offsets, upcomingOffset };
  return {
    upcomingOffset,
    offsets,
    requested,
    displayed: displayedActivityCount(model, windowState)
  };
}

/**
 * Build the initial window, or keep one that already matches the request.
 * Rebuilds when a month has no offset, or when the seeded offsets show more
 * records than the user asked for.
 * @param {{ upcomingItems?: Array, months?: Array }} model
 * @param {{ offsets?: Object, upcomingOffset?: number, requested?: number, visibleItemCount?: number, itemsPerPage?: number }} windowState
 */
export function reconcileActivityWindow(model, windowState) {
  const state = windowState || {};
  const months = model && model.months ? model.months : [];
  const preserved = { ...(state.offsets || {}) };
  let missingOffset = months.length === 0;
  for (let i = 0; i < months.length; i++) {
    const key = months[i].firstOfMonth;
    if (preserved[key] === undefined || preserved[key] === null) {
      missingOffset = true;
      break;
    }
  }
  const requested = capVisibleCount(
    state.requested ||
      state.visibleItemCount ||
      state.itemsPerPage ||
      INITIAL_VISIBLE_CAP
  );
  const displayed = displayedActivityCount(model, {
    offsets: preserved,
    upcomingOffset: state.upcomingOffset
  });
  if (missingOffset || displayed > requested) {
    return allocateActivityWindow(model, requested);
  }
  const offsets = {};
  for (let i = 0; i < months.length; i++) {
    offsets[months[i].firstOfMonth] = monthTake(
      preserved[months[i].firstOfMonth],
      monthTotal(months[i])
    );
  }
  const nextState = {
    offsets,
    upcomingOffset: state.upcomingOffset
  };
  return {
    upcomingOffset: state.upcomingOffset,
    offsets,
    requested,
    displayed: displayedActivityCount(model, nextState)
  };
}

/**
 * Next requested window after Load More, or null when everything is already shown
 * (or the client safety ceiling is reached).
 * @param {{ upcomingItems?: Array, months?: Array }} model
 * @param {{ offsets?: Object, upcomingOffset?: number }} windowState
 * @param {number} step
 * @returns {number|null}
 */
export function nextViewMoreRequest(model, windowState, step) {
  const shown = displayedActivityCount(model, windowState);
  const total = totalActivityCount(model);
  if (shown >= total || shown >= MAX_DISPLAY_COUNT) {
    return null;
  }
  const batch = asCount(step) > 0 ? asCount(step) : 50;
  const next = capVisibleCount(shown + batch);
  if (next <= shown) {
    return null;
  }
  return next < total ? next : total > MAX_DISPLAY_COUNT ? MAX_DISPLAY_COUNT : total;
}

/**
 * @param {number} groupStart
 * @param {number} groupLen
 * @param {number} rangeStart
 * @param {number} rangeEnd
 * @returns {{ start: number, count: number }}
 */
function intersectGroupRange(groupStart, groupLen, rangeStart, rangeEnd) {
  const groupEnd = groupStart + groupLen;
  const startAbs = Math.max(groupStart, rangeStart);
  const endAbs = Math.min(groupEnd, rangeEnd);
  if (endAbs <= startAbs) {
    return { start: 0, count: 0 };
  }
  return { start: startAbs - groupStart, count: endAbs - startAbs };
}

/**
 * @param {{ upcomingItems?: Array, months?: Array }} model
 * @param {unknown} pageSizeRaw
 * @returns {number}
 */
export function totalPagesFor(model, pageSizeRaw) {
  const pageSize = normalizePageSize(pageSizeRaw, 50);
  const total = totalActivityCount(model);
  if (total <= 0) {
    return 1;
  }
  return Math.max(1, Math.ceil(total / pageSize));
}

/**
 * @param {unknown} raw
 * @param {number} totalPages
 * @returns {number}
 */
export function normalizePageNumber(raw, totalPages) {
  let page = floorCount(raw);
  if (page < 1) {
    page = 1;
  }
  const max = floorCount(totalPages) < 1 ? 1 : floorCount(totalPages);
  if (page > max) {
    page = max;
  }
  return page;
}

/**
 * Page window over flattened timeline (upcoming, then months).
 * @param {{ upcomingItems?: Array, months?: Array }} model
 * @param {unknown} pageSizeRaw
 * @param {unknown} pageRaw
 */
export function allocateActivityPage(model, pageSizeRaw, pageRaw) {
  const pageSize = normalizePageSize(pageSizeRaw, 50);
  const total = totalActivityCount(model);
  const totalPages = total <= 0 ? 1 : Math.max(1, Math.ceil(total / pageSize));
  const page = normalizePageNumber(pageRaw, totalPages);
  const rangeStart = (page - 1) * pageSize;
  const rangeEnd = rangeStart + pageSize;

  let cursor = 0;
  const upcoming = model && model.upcomingItems ? model.upcomingItems : [];
  const upcomingSlice = intersectGroupRange(
    cursor,
    upcoming.length,
    rangeStart,
    rangeEnd
  );
  cursor += upcoming.length;

  const months = model && model.months ? model.months : [];
  const offsets = {};
  const slices = {};
  for (let i = 0; i < months.length; i++) {
    const key = months[i].firstOfMonth;
    const len = monthTotal(months[i]);
    const slice = intersectGroupRange(cursor, len, rangeStart, rangeEnd);
    slices[key] = slice;
    offsets[key] = slice.count;
    cursor += len;
  }

  let displayed = upcomingSlice.count;
  const offsetKeys = Object.keys(offsets);
  for (let i = 0; i < offsetKeys.length; i++) {
    displayed += offsets[offsetKeys[i]] || 0;
  }

  return {
    page,
    pageSize,
    totalPages,
    total,
    displayed,
    upcomingStart: upcomingSlice.start,
    upcomingCount: upcomingSlice.count,
    upcomingOffset: upcomingSlice.count,
    offsets,
    slices
  };
}

export { MAX_DISPLAY_COUNT, INITIAL_VISIBLE_CAP };