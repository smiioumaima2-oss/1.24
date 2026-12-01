/**
 * Activity Type filter helpers for the Filter Activities panel.
 * Mirrors Salesforce native ACTIVITY TYPE checkboxes (incl. Web).
 */

/**
 * Object type → activity type filter value.
 * Keys sorted alphabetically for ESLint sort-keys compliance.
 */
const OBJECT_TO_ACTIVITY_TYPE = {
  Account: "Other",
  Call: "Logged Calls",
  Case: "Other",
  Contact: "Other",
  Email: "Email",
  "Email Response": "Email",
  "Email Sent": "Email",
  EmailMessage: "Email",
  Event: "Events",
  Lead: "Other",
  ListEmail: "List Email",
  LogACall: "Logged Calls",
  Opportunity: "Other",
  Phone: "Logged Calls",
  Task: "Tasks",
  VideoCall: "Video Calls",
  VoiceCall: "Voice Calls",
  Web: "Web",
  Website: "Web"
};

const LEFT_ACTIVITY_TYPE_OPTIONS = [
  { label: "All types", value: "All Types" },
  { label: "Email", value: "Email" },
  { label: "Events", value: "Events" },
  { label: "List email", value: "List Email" },
  { label: "Logged calls", value: "Logged Calls" }
];

const RIGHT_ACTIVITY_TYPE_OPTIONS = [
  { label: "Tasks", value: "Tasks" },
  { label: "Video Calls", value: "Video Calls" },
  { label: "Voice Calls", value: "Voice Calls" },
  { label: "Web", value: "Web" }
];

/**
 * Map a timeline item's object/display type to an ACTIVITY TYPE filter value.
 *
 * @param {string} objectType display / activity type
 * @param {{ callType?: string, objectApiName?: string } | null} [item]
 * @returns {string}
 */
export function mapObjectTypeToActivityType(objectType, item = null) {
  if (
    objectType === "Task" &&
    item &&
    item.callType &&
    String(item.callType).trim() !== ""
  ) {
    return "Logged Calls";
  }

  if (objectType && String(objectType).endsWith("__c")) {
    return "Other";
  }

  const apiName = item && item.objectApiName;
  return (
    OBJECT_TO_ACTIVITY_TYPE[objectType] ||
    (apiName && OBJECT_TO_ACTIVITY_TYPE[apiName]) ||
    "Other"
  );
}

/**
 * @param {string[]} selectedActivityTypes
 * @returns {Array<{ checked: boolean, label: string, value: string }>}
 */
export function buildLeftActivityTypeOptions(selectedActivityTypes) {
  const selected = selectedActivityTypes || [];
  return LEFT_ACTIVITY_TYPE_OPTIONS.map((option) => ({
    ...option,
    checked: selected.includes(option.value)
  }));
}

/**
 * @param {string[]} selectedActivityTypes
 * @returns {Array<{ checked: boolean, label: string, value: string }>}
 */
export function buildRightActivityTypeOptions(selectedActivityTypes) {
  const selected = selectedActivityTypes || [];
  return RIGHT_ACTIVITY_TYPE_OPTIONS.map((option) => ({
    ...option,
    checked: selected.includes(option.value)
  }));
}