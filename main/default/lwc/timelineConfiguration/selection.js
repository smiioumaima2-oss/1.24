/**
 * Pure helper of the configuration selection (DEF-0019, BUG-04): the configuration shown by default is the most
 * recent one, an equal date is broken by the highest Id, the same rule as the Apex query
 * (ORDER BY CreatedDate DESC, Id DESC).
 */

const NOT_BEFORE = -1;
const NOT_AFTER = 1;
const TIED = 0;

function timeOf(configuration) {
  const parsed = Date.parse(configuration && configuration.createdDate);
  return Number.isNaN(parsed) ? Number.NEGATIVE_INFINITY : parsed;
}

function idOf(configuration) {
  return String(
    (configuration && (configuration.configurationId || configuration.id)) || ""
  );
}

function compareMostRecentFirst(first, second) {
  const firstTime = timeOf(first),
    secondTime = timeOf(second);
  if (firstTime !== secondTime) {
    return firstTime > secondTime ? NOT_BEFORE : NOT_AFTER;
  }
  const firstId = idOf(first),
    secondId = idOf(second);
  if (firstId === secondId) {
    return TIED;
  }
  return firstId > secondId ? NOT_BEFORE : NOT_AFTER;
}

/**
 * Returns the configurations sorted most recent first (the input list is not modified).
 * @param {Array<{configurationId: string, createdDate: string}>} configurations Configurations of the server
 * @returns {Array} A new sorted list, empty when no list is given
 */
export function sortMostRecentFirst(configurations) {
  return Array.isArray(configurations)
    ? [...configurations].sort(compareMostRecentFirst)
    : [];
}