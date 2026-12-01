/**
 * Field selection limits for Step 3 configuration.
 * Total includes key fields and grid display fields.
 */
import { getMaxSelectedFields } from "./constants";

/**
 * @param {number} totalSelectedFieldsCount Key fields + grid fields already selected
 * @returns {boolean} True when another grid field may be checked
 */
export function canAddSelectedField(totalSelectedFieldsCount) {
  return (totalSelectedFieldsCount || 0) < getMaxSelectedFields();
}

/**
 * @param {string} objectLabel Child object label shown in the error
 * @returns {string} User-facing max-fields error message
 */
export function buildMaxSelectedFieldsError(objectLabel) {
  return `Maximum ${getMaxSelectedFields()} fields can be selected for ${objectLabel}`;
}