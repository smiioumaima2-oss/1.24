/**
 * NHBC T3.5 — group timeline rows by calendar month or day (LWC-only).
 * Uses activityDate already present on each item; no Apex date-field change.
 */

const MONTH_LABELS = [
  "Jan",
  "Feb",
  "Mar",
  "Apr",
  "May",
  "Jun",
  "Jul",
  "Aug",
  "Sep",
  "Oct",
  "Nov",
  "Dec"
];

export const GROUP_BY_PERIOD_OPTIONS = [
  { label: "Month", value: "month" },
  { label: "Day", value: "day" }
];

/**
 * @param {unknown} raw
 * @returns {"month"|"day"}
 */
export function normalizeGroupByPeriod(raw) {
  const value = raw === undefined || raw === null ? "" : String(raw).trim().toLowerCase();
  return value === "day" ? "day" : "month";
}

/**
 * @param {Date} date
 * @param {Function} stringCtor
 * @returns {string} YYYY-MM-01
 */
function monthKey(date, stringCtor) {
  const year = date.getFullYear();
  const month = date.getMonth() + 1;
  return `${year}-${stringCtor(month).padStart(2, "0")}-01`;
}

/**
 * @param {Date} date
 * @param {Function} stringCtor
 * @returns {string} YYYY-MM-DD
 */
function dayKey(date, stringCtor) {
  const year = date.getFullYear();
  const month = date.getMonth() + 1;
  const day = date.getDate();
  return `${year}-${stringCtor(month).padStart(2, "0")}-${stringCtor(day).padStart(2, "0")}`;
}

/**
 * Stable group key for month/day buckets (also used as firstOfMonth in the UI).
 * @param {Date|null|undefined} date
 * @param {unknown} periodRaw
 * @param {Function} DateCtor
 * @param {Function} stringCtor
 * @returns {string}
 */
export function buildTimelineGroupKey(date, periodRaw, DateCtor, stringCtor) {
  const period = normalizeGroupByPeriod(periodRaw);
  let safeDate = date;
  try {
    if (
      !safeDate ||
      typeof safeDate.getTime !== "function" ||
      Number.isNaN(safeDate.getTime())
    ) {
      safeDate = new DateCtor();
    }
  } catch {
    safeDate = new DateCtor();
  }
  return period === "day"
    ? dayKey(safeDate, stringCtor)
    : monthKey(safeDate, stringCtor);
}

/**
 * Header label for a group (month: "Jan • 2026", day: "Jan 15 • 2026").
 * @param {Date|null|undefined} date
 * @param {unknown} periodRaw
 * @param {Function} DateCtor
 * @returns {string}
 */
export function formatTimelineGroupLabel(date, periodRaw, DateCtor) {
  const period = normalizeGroupByPeriod(periodRaw);
  let safeDate = date;
  try {
    if (
      !safeDate ||
      typeof safeDate.getTime !== "function" ||
      Number.isNaN(safeDate.getTime())
    ) {
      safeDate = new DateCtor();
    }
  } catch {
    safeDate = new DateCtor();
  }
  const month = MONTH_LABELS[safeDate.getMonth()] || "Jan";
  const year = safeDate.getFullYear();
  if (period === "day") {
    return `${month} ${safeDate.getDate()} \u2022 ${year}`;
  }
  return `${month} \u2022 ${year}`;
}