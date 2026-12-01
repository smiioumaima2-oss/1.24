/**
 * New Task LDS ready-gate helpers (submit must wait for record-edit-form onload).
 */

/**
 * Create Task stays disabled until the form is ready and no submit is in flight.
 * @param {boolean} isNewTaskFormReady
 * @param {boolean} isLoading
 * @returns {boolean}
 */
export function isCreateNewTaskDisabled(isNewTaskFormReady, isLoading) {
  return !isNewTaskFormReady || Boolean(isLoading);
}

/**
 * Block handleSaveNewTask before LDS is ready or while a submit is running.
 * @param {boolean} isNewTaskFormReady
 * @param {boolean} isLoading
 * @returns {boolean}
 */
export function shouldBlockNewTaskSubmit(isNewTaskFormReady, isLoading) {
  return !isNewTaskFormReady || Boolean(isLoading);
}

/**
 * True when a success/error callback belongs to the still-open form generation.
 * Closing or reopening bumps formGeneration so a late LDS callback is ignored.
 * @param {number|null|undefined} submitGeneration
 * @param {number} formGeneration
 * @returns {boolean}
 */
export function isCurrentNewTaskSubmit(submitGeneration, formGeneration) {
  return (
    submitGeneration != null && submitGeneration === formGeneration
  );
}

/**
 * Arm state when opening New Task.
 * Always show fields immediately. When Who/What use instant pills (no polymorphic
 * lightning-input-field), Create can enable right away — submit builds fields from
 * state. If a lookup is already mounted, Create waits for record-edit-form onload.
 * Never use the timeout to mark ready for submit.
 * @param {boolean} needsWhoLookup
 * @param {boolean} needsWhatLookup
 * @returns {{ isNewTaskFormReady: boolean, instantDisplay: boolean, useLoadTimeout: boolean }}
 */
export function resolveNewTaskArmState(needsWhoLookup, needsWhatLookup) {
  const noLookupFields = !needsWhoLookup && !needsWhatLookup;
  return {
    isNewTaskFormReady: noLookupFields,
    instantDisplay: true,
    useLoadTimeout: false
  };
}