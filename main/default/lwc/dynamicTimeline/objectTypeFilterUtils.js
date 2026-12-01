/**
 * Object Type filter helpers for the timeline dropdown.
 * Email Response / Email Sent / EmailMessage / ListEmail all share API name
 * EmailMessage — expose a single "Email" option so the combobox values stay unique.
 */

const EMAIL_FILTER_TYPES = {
  Email: true,
  "Email Message": true,
  "Email Response": true,
  "Email Sent": true,
  EmailMessage: true,
  "List Email": true,
  ListEmail: true
};

/**
 * @param {string} type display / activity type
 * @param {string} [objectApiName] Salesforce API name when present
 * @returns {boolean}
 */
export function isEmailObjectTypeFilter(type, objectApiName) {
  return (
    objectApiName === "EmailMessage" ||
    (type != null && EMAIL_FILTER_TYPES[type] === true)
  );
}

/**
 * Build lightning-combobox options for the Object Type filter.
 * Collapses all email variants into one { label: "Email", value: "EmailMessage" }.
 *
 * @param {Array<{ type?: string, objectApiName?: string, callType?: string }>} timelineData
 * @returns {Array<{ label: string, value: string }>}
 */
export function buildObjectTypeFilterOptions(timelineData) {
  if (!timelineData || timelineData.length === 0) {
    return [{ label: "All", value: "All" }];
  }

  const typeToApiNameMap = new Map();
  let hasEmail = false;

  timelineData.forEach((item) => {
    if (!item || !item.type) {
      return;
    }
    if (isEmailObjectTypeFilter(item.type, item.objectApiName)) {
      hasEmail = true;
      return;
    }
    if (item.type === "LogACall") {
      return;
    }
    if (!typeToApiNameMap.has(item.type)) {
      typeToApiNameMap.set(item.type, item.objectApiName || item.type);
    }
  });

  if (hasEmail) {
    typeToApiNameMap.set("Email", "EmailMessage");
  }

  const availableTypes = [...typeToApiNameMap.keys()].sort(),
    tasksWithCallType = timelineData.filter(
      (item) =>
        item &&
        (item.type === "Task" || item.objectApiName === "Task") &&
        item.callType !== null &&
        item.callType !== undefined
    ),
    hasCalls = tasksWithCallType.length > 0;

  const options = [
    { label: "All", value: "All" },
    ...availableTypes.map((type) => ({
      label: type,
      value: typeToApiNameMap.get(type) || type
    }))
  ];

  if (hasCalls && !availableTypes.includes("Call")) {
    options.push({ label: "Call", value: "Call" });
  }

  return options;
}