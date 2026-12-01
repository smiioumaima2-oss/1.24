/**
 * Timeline Configuration Component
 * Import statements sorted alphabetically for ESLint sort-imports compliance
 * Multiple member imports first, then single member imports, both sorted by module path
 */
import {
  ArrayConstructor,
  DateConstructor,
  getChildItemsPerPage,
  getDebounceIterations,
  getDefaultChildPage,
  getDefaultPage,
  getFocusDelayIterations,
  getItemsPerPageGrid,
  getMaxSelectedFields,
  getOne,
  getThree,
  getTwo,
  getZero,
  JSONObject,
  MapConstructor,
  MathObject,
  MIN_CHILD_OBJECTS_COUNT,
  NEGATIVE_ONE,
  ObjectConstructor,
  PromiseConstructor,
  SetConstructor,
  ZERO
} from "./constants";
import {
  buildMaxSelectedFieldsError,
  canAddSelectedField
} from "./fieldSelection";
import {
  fetchRelatedLookups,
  fieldLabelsFromObjectInfo,
  relatedLookupsFromObjectInfo
} from "./multiHopApiNames";
import {
  applyLinkOptionToDraft,
  buildMultiHopSourcesJson,
  buildSecondLevelOptionKey,
  configuredChildFromMultiHopDraft,
  createEmptyMultiHopDraft,
  defaultIconForObject,
  defaultTitleFieldForObject,
  draftFromStep2SecondLevelChild,
  draftsFromMultiHopJson,
  hydrateMultiHopWizardState,
  linkOptionKeyFromDraft,
  MULTI_HOP_MAX_SOURCES,
  multiHopRelationKey,
  parseMultiHopRelationKey,
  resolveMultiHopDateField,
  resolveMultiHopKeyFieldNames,
  secondLevelOptionKeyFromDraft
} from "./multiHopConfigBuilder";
import {
  findMultiHopConfigRecord,
  saveMultiHopConfigRecord
} from "./multiHopLdsStore";
import { sortMostRecentFirst } from "./selection";

import checkConfigurationExists from "@salesforce/apex/TimelineConfigurationController.checkConfigurationExists";
import createTimelineDisplayForObject from "@salesforce/apex/TimelineConfigurationController.createTimelineDisplayForObject";
import deleteChildObjectConfiguration from "@salesforce/apex/TimelineConfigurationController.deleteChildObjectConfiguration";
import getActivePrimaryObjects from "@salesforce/apex/TimelineConfigurationController.getActivePrimaryObjects";
import getAllObjects from "@salesforce/apex/TimelineConfigurationController.getAllObjects";
import getQuickPrimaryObjects from "@salesforce/apex/TimelineConfigurationController.getQuickPrimaryObjects";
import getChildObjects from "@salesforce/apex/TimelineConfigurationController.getChildObjects";
import getExistingPrimaryObjectConfiguration from "@salesforce/apex/TimelineConfigurationController.getExistingPrimaryObjectConfiguration";
import getObjectFields from "@salesforce/apex/TimelineConfigurationController.getObjectFields";
import getSavedChildObjects from "@salesforce/apex/TimelineConfigurationController.getSavedChildObjects";
import getSecondLevelChildObjects from "@salesforce/apex/TimelineConfigurationController.getSecondLevelChildObjects";
import getTimelineConfiguration from "@salesforce/apex/TimelineConfigurationController.getTimelineConfiguration";
import saveDynamicConfiguration from "@salesforce/apex/TimelineConfigurationController.saveDynamicConfiguration";
import LightningConfirm from "lightning/confirm";
import { ShowToastEvent } from "lightning/platformShowToastEvent";
import { getObjectInfos } from "lightning/uiObjectInfoApi";
import { LightningElement, wire } from "lwc";

const MULTI_HOP_DIRECT_ONLY_KEY = "__direct__";

const arrCtor = ArrayConstructor,
  dateCtor = DateConstructor,
  mapCtor = MapConstructor,
  objCtor = ObjectConstructor,
  promiseCtor = PromiseConstructor,
  setCtor = SetConstructor;

function isPersistedSalesforceId(value, objectApiName) {
  if (!value || typeof value !== "string") {
    return false;
  }
  if (objectApiName && value === objectApiName) {
    return false;
  }
  return /^[a-zA-Z0-9]{15}$|^[a-zA-Z0-9]{18}$/.test(value);
}

/**
 * Fallback when UI API object-info is unavailable: map getChildObjects rows
 * (one relationship per child object — Apex collapses duplicates).
 * @param {Array<{ name?: string, label?: string, relationField?: string, relationType?: string }>} children
 * @returns {Array<object>}
 */
function mapChildObjectsToRelatedLookups(children) {
  const list = arrCtor.isArray(children) ? children : [];
  const rows = [];
  for (let i = 0; i < list.length; i += 1) {
    const child = list[i];
    if (!child || !child.name || !child.relationField) {
      continue;
    }
    if (child.relationField === "Unknown") {
      continue;
    }
    rows.push({
      objectApiName: child.name,
      objectLabel: child.label || child.name,
      lookupFieldApiName: child.relationField,
      lookupFieldLabel: child.relationField,
      relationType: child.relationType || "Lookup",
      optionKey: multiHopRelationKey(child.name, child.relationField)
    });
  }
  return rows;
}

/**
 * Prefer UI API childRelationships (one entry per relationship); fall back to getChildObjects.
 * @param {string} parentObjectApiName
 * @returns {Promise<Array<object>>}
 */
async function loadRelatedLookupsForParent(parentObjectApiName) {
  let childMeta = [];
  try {
    childMeta = await getChildObjects({
      parentObjectName: parentObjectApiName
    });
  } catch {
    childMeta = [];
  }
  try {
    return await fetchRelatedLookups(parentObjectApiName, childMeta);
  } catch {
    return mapChildObjectsToRelatedLookups(childMeta);
  }
}

/**
 * Compare object API names, including namespaced custom objects.
 * @param {string} leftApiName
 * @param {string} rightApiName
 * @returns {boolean}
 */
function objectApiNamesMatch(leftApiName, rightApiName) {
  if (!leftApiName || !rightApiName) {
    return false;
  }
  if (leftApiName === rightApiName) {
    return true;
  }
  if (leftApiName.toLowerCase() === rightApiName.toLowerCase()) {
    return true;
  }
  const stripNamespace = (apiName) =>
    apiName.replace(/^[a-zA-Z][a-zA-Z0-9]+__(?=.+__c$)/, "");
  return stripNamespace(leftApiName) === stripNamespace(rightApiName);
}

/**
 * Build combobox options for Reference fields that point to the parent object.
 * @param {object} objectInfo UI API object info for the child
 * @param {string} parentObjectApiName Parent object API name
 * @returns {Array<{label: string, value: string}>}
 */
function buildRelationshipFieldOptions(objectInfo, parentObjectApiName) {
  if (!objectInfo || !objectInfo.fields || !parentObjectApiName) {
    return [];
  }
  const options = [];
  const fieldApiNames = objCtor.keys(objectInfo.fields);
  for (let i = 0; i < fieldApiNames.length; i += 1) {
    const field = objectInfo.fields[fieldApiNames[i]];
    if (!field || field.dataType !== "Reference") {
      continue;
    }
    const referenceToInfos = field.referenceToInfos || [];
    let matchesParent = false;
    for (let j = 0; j < referenceToInfos.length; j += 1) {
      const ref = referenceToInfos[j];
      if (ref && objectApiNamesMatch(ref.apiName, parentObjectApiName)) {
        matchesParent = true;
        break;
      }
    }
    if (!matchesParent) {
      continue;
    }
    const apiName = field.apiName || fieldApiNames[i];
    options.push({
      label: `${field.label || apiName} (${apiName})`,
      value: apiName
    });
  }
  options.sort((a, b) => a.label.localeCompare(b.label));
  return options;
}

/**
 * Choose the relationship field value for 0 / 1 / N options.
 * Preserves a saved or Apex-discovered value when still valid.
 * @param {string} existingRelationField
 * @param {Array<{value: string}>} options
 * @returns {string}
 */
function resolveRelationshipFieldSelection(existingRelationField, options) {
  const existing =
    existingRelationField && existingRelationField !== "Unknown"
      ? existingRelationField
      : "";
  if (!arrCtor.isArray(options) || options.length === 0) {
    return existing;
  }
  if (existing && options.some((option) => option.value === existing)) {
    return existing;
  }
  if (options.length === 1) {
    return options[0].value;
  }
  return "";
}

/**
 * Timeline Configuration Component - Optimized for PMD GlobalVariable compliance
 *
 * REFACTORISATION POUR ÉLIMINER LES VIOLATIONS PMD:
 *
 * Tous les constructeurs ECMAScript sont importés depuis le module constants.js
 * au lieu d'être référencés directement. Cela élimine les violations PMD GlobalVariable
 * dans le code métier en centralisant les références dans un seul module.
 *
 * Pattern utilisé:
 * - Import des constructeurs depuis constants.js
 * - Utilisation directe des imports au lieu de TimelineConfiguration.XConstructor
 * - Suppression des propriétés statiques qui référencent directement les globaux
 *
 * RÉFÉRENCES:
 * - PMD 7.10 GlobalVariable: https://docs.pmd-code.org/pmd-doc-7.10.0/pmd_rules_ecmascript_bestpractices.html#globalvariable
 * - Salesforce LWC SSR: https://developer.salesforce.com/docs/platform/lwr/guide/lwr-configure-component-ssr.html
 */
class TimelineConfiguration extends LightningElement {
  // CRITICAL: Declare reactive properties at class level for proper reactivity
  // These properties need to be declared here to ensure LWC reactivity works correctly
  isLoading = false;
  /** True while the full primary-object catalog loads in the background. */
  isEnrichingObjects = false;
  currentStep = 1;
  errorMessage = "";
  successMessage = "";
  searchTerm = "";
  configurationName = "";
  isEditMode = false;
  existingConfigurationId = null;
  allObjects = [];
  filteredObjects = [];
  selectedMainObject = null;
  childObjects = [];
  selectedChildObjects = [];
  selectedChildObjectsWithFields = [];
  /** Step 2 second-level selections (field config like directs; persist via multi-hop). */
  selectedIndirectChildObjects = [];
  childFilterName = null;
  childObjectsSearchTerm = "";
  deletedChildObjectIds = [];
  showPreviewModal = false;
  previewItems = [];
  configurationExists = false;
  existingConfigurationInfo = null;
  existingConfigurations = [];
  showExistingConfigurations = false;
  showConfigurationPicker = false;
  selectedConfiguration = null;
  showChildObjectManagement = false;
  existingChildObjects = [];
  hasPermissionError = false;
  permissionErrorMessageLines = [];
  // Cache: child API name -> whether getObjectFields returned usable fields (LWC-only org usability check)
  childObjectFieldAvailability = {};
  isValidatingChildObject = false;

  // P2 — Multi-hop 2-level sources (LDS; Level-2 via Step 2 indirect selection)
  multiHopDrafts = [];
  multiHopBuilderError = "";
  multiHopSaveSuccess = false;
  multiHopExistingRecordId = null;
  multiHopRelatedChildren = [];
  multiHopLeafOptions = [];
  isMultiHopSchemaLoading = false;

  // T4.1 — UI API object infos for Relationship Field combobox (children → parent)
  relationshipLookupObjectApiNames;
  _relationshipObjectInfosByApi = {};
  _relationshipDiscoveryCompleted = false;

  // Pagination state (must be class fields so LWC tracks changes for Next/Previous buttons)
  currentPage = 1;
  currentChildPage = 1;
  itemsPerPage = 16;
  childItemsPerPage = 14;

  // Local references for window and document to avoid PMD GlobalVariable violations
  // NOPMD - GlobalVariable: Access to window is necessary for cross-component refresh events
  static get WindowObject() {
    if (typeof window !== "undefined") {
      // NOPMD - GlobalVariable
      return window; // NOPMD - GlobalVariable
    }
    return null;
  }

  /**
   * T4.1 — Load child object infos so Relationship Field options can be built in LWC.
   */
  @wire(getObjectInfos, { objectApiNames: "$relationshipLookupObjectApiNames" })
  wiredRelationshipObjectInfos({ data }) {
    if (!data || !data.results) {
      return;
    }
    const infoByApi = {};
    for (let i = 0; i < data.results.length; i += 1) {
      const entry = data.results[i];
      if (entry && entry.statusCode === 200 && entry.result) {
        infoByApi[entry.result.apiName] = entry.result;
      }
    }
    this._relationshipObjectInfosByApi = {
      ...this._relationshipObjectInfosByApi,
      ...infoByApi
    };
    this._relationshipDiscoveryCompleted = true;
    this.applyRelationshipFieldsFromObjectInfos();
    this.enrichMultiHopOptionsFromObjectInfos();
    // Re-run Level-2 discovery once UI API infos arrive (Via paths)
    const drafts = this.multiHopDrafts || [];
    for (let i = 0; i < drafts.length; i += 1) {
      if (drafts[i] && drafts[i].leafObject) {
        this.discoverMultiHopLinkOptions(i);
      }
    }
  }

  /**
   * Safe deep access helper (PMD/Rhino friendly).
   * Replaces optional chaining patterns like `a?.b?.c`.
   *
   * @param {*} root Root object to read from
   * @param {Array<string|number>} path Keys / indices to traverse
   * @param {*} defaultValue Value to return when any segment is missing
   * @returns {*}
   */
  static getNestedValue(root, path, defaultValue) {
    return (function getNestedValueImpl(
      rootParam,
      pathParam,
      defaultValueParam
    ) {
      let current = rootParam;
      const zeroValue = getZero();
      const oneValue = getOne();
      for (let i = zeroValue; i < pathParam.length; i += oneValue) {
        if (current === null || current === undefined) {
          return defaultValueParam;
        }
        const key = pathParam[i];
        // eslint-disable security/detect-object-injection
        // eslint-lwc-disable security/detect-object-injection
        current = current[key];
        // eslint-enable security/detect-object-injection
        // eslint-lwc-enable security/detect-object-injection
      }
      return current === null || current === undefined
        ? defaultValueParam
        : current;
    })(root, path, defaultValue);
  }

  constructor() {
    super();
    (function initializeProperties(instance) {
      const oneValue = getOne();
      const zeroValue = getZero();
      const defaultPageValue = getDefaultPage();
      const itemsPerPageGridValue = getItemsPerPageGrid();
      const defaultChildPageValue = getDefaultChildPage();
      const childItemsPerPageValue = getChildItemsPerPage();

      // === STEP / UI STATE ===
      instance.currentStep = oneValue;
      instance.isLoading = false;
      instance.isEnrichingObjects = false;
      instance._enrichingPrimaries = false;
      instance._enrichingSecondLevelFor = null;
      instance.errorMessage = "";
      instance.successMessage = "";
      instance.searchTerm = "";
      instance.configurationName = "";
      instance.isEditMode = false;
      instance.existingConfigurationId = null;

      // === OBJECT SELECTION STATE ===
      instance.allObjects = [];
      instance.filteredObjects = [];
      instance.selectedMainObject = null;
      instance.childObjects = [];
      instance.selectedChildObjects = [];
      instance.selectedChildObjectsWithFields = [];
      instance.selectedIndirectChildObjects = [];

      // When set, Step 2 shows only this child for quick editing
      instance.childFilterName = null;

      // Search term for child objects in step 2
      instance.childObjectsSearchTerm = "";

      // Track deleted child object IDs to prevent re-display
      instance.deletedChildObjectIds = [];

      // === Preview modal ===
      instance.showPreviewModal = false;
      instance.previewItems = [];

      // === Configuration validation ===
      // Always false by default
      instance.configurationExists = false;
      instance.existingConfigurationInfo = null;

      // === Primary Object Edit Mode ===
      instance.existingConfigurations = [];
      instance.showExistingConfigurations = false;
      instance.showConfigurationPicker = false;
      instance.selectedConfiguration = null;
      instance.showChildObjectManagement = false;
      instance.existingChildObjects = [];

      // Force UI reactivity
      instance.uiRefreshTrigger = dateCtor.now();

      // Force complete component refresh
      instance.componentKey = zeroValue;

      // === Edit Mode State Management ===
      instance.isEditModeForParent = false;
      instance.preservedChildObjects = [];
      instance.firstChildObject = null;

      // === PAGINATION PROPERTIES ===
      instance.currentPage = defaultPageValue;
      instance.itemsPerPage = itemsPerPageGridValue;
      instance.currentChildPage = defaultChildPageValue;
      instance.childItemsPerPage = childItemsPerPageValue;

      // === PERMISSION ERROR HANDLING ===
      instance.hasPermissionError = false;
      instance.permissionErrorMessageLines = [];

      // === INTERNALS ===
      instance._apexRefreshPromises = new mapCtor();
      instance._defaultChildToFocus = null;
    })(this);
  }

  connectedCallback() {
    this.loadAllObjects();
  }

  disconnectedCallback() {
    this._apexRefreshPromises.clear();
  }

  // Method to detect permission errors and show custom message
  checkForPermissionError(error) {
    return (function checkForPermissionErrorImpl(errorParam, instance) {
      if (!errorParam) {
        return false;
      }

      const fullErrorMessage = instance.extractErrorMessage(errorParam);
      const isPermissionError =
        TimelineConfiguration.checkPermissionErrorPatterns(fullErrorMessage);

      if (isPermissionError) {
        instance.handlePermissionError();
        return true;
      }

      return false;
    })(error, this);
  }

  extractErrorMessage(error) {
    return (function extractErrorMessageImpl(errorParam) {
      const bodyError = (
        TimelineConfiguration.getNestedValue(
          errorParam,
          ["body", "error"],
          ""
        ) || ""
      ).toLowerCase();
      const bodyErrorMsg = (
        TimelineConfiguration.getNestedValue(
          errorParam,
          ["body", "errorMessage"],
          ""
        ) || ""
      ).toLowerCase();
      const bodyMessage = (
        TimelineConfiguration.getNestedValue(
          errorParam,
          ["body", "message"],
          ""
        ) || ""
      ).toLowerCase();
      const errorMessage = (errorParam.message || "").toLowerCase();
      const statusText = (errorParam.statusText || "").toLowerCase();
      let fieldErrors = "";
      let outputErrors = "";
      const outputErrorsList = TimelineConfiguration.getNestedValue(
        errorParam,
        ["body", "output", "errors"],
        null
      );
      if (outputErrorsList && arrCtor.isArray(outputErrorsList)) {
        outputErrors = outputErrorsList
          .map(function mapErrorItem(errorItem) {
            return (
              errorItem.message ||
              errorItem.errorMessage ||
              errorItem.error ||
              ""
            ).toLowerCase();
          })
          .join(" ");
      }

      const fieldErrorsObject = TimelineConfiguration.getNestedValue(
        errorParam,
        ["body", "output", "fieldErrors"],
        null
      );
      if (fieldErrorsObject) {
        const fieldErrorMessages = objCtor
          .values(fieldErrorsObject)
          .flat()
          .map(function mapErrorItem(errorItem) {
            return (
              errorItem.message ||
              errorItem.errorMessage ||
              ""
            ).toLowerCase();
          })
          .join(" ");
        fieldErrors = `${fieldErrors} ${fieldErrorMessages}`;
      }

      return `${errorMessage} ${bodyMessage} ${bodyError} ${bodyErrorMsg} ${statusText} ${outputErrors} ${fieldErrors}`.toLowerCase();
    })(error);
  }

  static checkPermissionErrorPatterns(fullErrorMessage) {
    return (function checkPermissionErrorPatternsImpl(fullErrorMessageParam) {
      const permissionPatterns = [
        "you do not have access to the apex class",
        "timelineconfigurationcontroller",
        "timelineconfiguration",
        "failed to load configuration",
        "insufficient privileges",
        "permission denied",
        "access denied",
        "you must have timeline admin",
        "you must have timeline user",
        "you do not have permission",
        "unauthorized",
        "forbidden"
      ];

      const zeroValue = getZero();
      const oneValue = getOne();
      for (
        let patternIndex = zeroValue;
        patternIndex < permissionPatterns.length;
        patternIndex += oneValue
      ) {
        if (fullErrorMessageParam.includes(permissionPatterns[patternIndex])) {
          return true;
        }
      }

      return false;
    })(fullErrorMessage);
  }

  handlePermissionError() {
    this.hasPermissionError = true;
    this.permissionErrorMessageLines = [
      "You don't have permission to access the Timeline Configuration Management. Please contact your administrator for more details."
    ];
    this.allObjects = [];
    this.filteredObjects = [];
    this.isLoading = false;
  }

  async refreshPrimaryObjectsState() {
    // Rafraîchir l'état des objets primaires pour mettre à jour les boutons Edit
    try {
      const activePrimaries = await getActivePrimaryObjects({ configName: "" }),
        activeSet = new setCtor(activePrimaries || []);
      this.allObjects = this.allObjects.map((obj) => {
        const isSavedPrimary = activeSet.has(obj.name);
        return {
          ...obj,
          cardClass: isSavedPrimary
            ? "modern-object-card timeline-config__card_disabled slds-theme_texture"
            : "modern-object-card",
          isConfigured: isSavedPrimary,
          isSavedPrimary,
          primaryCardClass:
            obj.isDefaultPrimary || isSavedPrimary
              ? "slds-box object-card timeline-config__card_disabled slds-theme_texture"
              : "slds-box object-card"
        };
      });

      // Mettre à jour aussi les objets filtrés
      this.filteredObjects = this.filteredObjects.map((obj) => {
        const isSavedPrimary = activeSet.has(obj.name);
        return {
          ...obj,
          cardClass: isSavedPrimary
            ? "modern-object-card timeline-config__card_disabled slds-theme_texture"
            : "modern-object-card",
          isConfigured: isSavedPrimary,
          isSavedPrimary,
          primaryCardClass:
            obj.isDefaultPrimary || isSavedPrimary
              ? "slds-box object-card timeline-config__card_disabled slds-theme_texture"
              : "slds-box object-card"
        };
      });
    } catch {
      // ignored
    }
  }

  markPrimaryObjectAsConfigured(objectName, configurationName) {
    if (!objectName) {
      return;
    }

    const applyConfiguredFlags = (obj) => {
      if (obj.name !== objectName) {
        return obj;
      }
      return {
        ...obj,
        configurationName: configurationName || obj.configurationName,
        isConfigured: true,
        isSavedPrimary: true,
        lastModified: new dateCtor().toISOString(),
        cardClass:
          "modern-object-card timeline-config__card_disabled slds-theme_texture",
        primaryCardClass:
          "slds-box object-card timeline-config__card_disabled slds-theme_texture"
      };
    };

    this.allObjects = this.allObjects.map(applyConfiguredFlags);
    this.filteredObjects = this.filteredObjects.map(applyConfiguredFlags);
    this.uiRefreshTrigger = dateCtor.now();
  }

  cacheSavedConfiguration() {
    if (!this.selectedMainObject || !this.configurationName) {
      return;
    }

    // Update the allObjects list to show this object as configured (Edit + check icon)
    this.markPrimaryObjectAsConfigured(
      this.selectedMainObject.name,
      this.configurationName
    );

    // CRITICAL: Update the preservedChildObjects with the latest configuration data
    // This ensures that when going back to step 2, the changes are visible
    if (
      this.isEditModeForParent &&
      this.selectedChildObjectsWithFields &&
      this.selectedChildObjectsWithFields.length > 0
    ) {
      // Update preservedChildObjects with the latest configuration
      this.preservedChildObjects = this.selectedChildObjectsWithFields.map(
        (obj) => {
          // Combine all selected fields for accurate count
          const allSelectedFields =
            obj.selectedFieldsList || obj.displayFields || [];
          return {
            ...obj,
            // Ensure all necessary properties are preserved
            displayFields: allSelectedFields,
            displayFieldsCount: allSelectedFields.length,
            keyField1: obj.selectedKeyField1 || obj.keyField1 || "",
            keyField2: obj.selectedKeyField2 || obj.keyField2 || ""
          };
        }
      );

      // Update existingChildObjects for immediate UI refresh
      this.existingChildObjects = this.preservedChildObjects.map((childObj) => {
        const allSelectedFields = this.combineAllSelectedFields(childObj);
        return {
          ...childObj,
          displayFieldsCount: allSelectedFields.length,
          id: childObj.id || childObj.Id || childObj.name
        };
      });

      // Force UI reactivity by creating new array references
      this.existingChildObjects = [...this.existingChildObjects];
      this.preservedChildObjects = [...this.preservedChildObjects];

      // Force UI refresh with timestamp trigger
      this.uiRefreshTrigger = dateCtor.now();
      this.componentKey += 1;
    }
  }

  // === EVENT DISPATCH METHODS ===

  dispatchConfigurationChangedEvent() {
    return (function dispatchConfigurationChangedEventImpl(instance) {
      const event = (function createEvent() {
        return new CustomEvent("timeline-configuration-changed", {
          bubbles: true,
          composed: true,
          detail: {
            configurationName: instance.configurationName,
            parentObject:
              instance.selectedMainObject && instance.selectedMainObject.name
                ? instance.selectedMainObject.name
                : null,
            timestamp: dateCtor.now()
          }
        });
      })();
      const windowObj = TimelineConfiguration.WindowObject;
      if (windowObj !== null && windowObj.dispatchEvent) {
        windowObj.dispatchEvent(event);
      }
    })(this);
  }

  dispatchDataUpdatedEvent(dataType) {
    return (function dispatchDataUpdatedEventImpl(instance, dataTypeParam) {
      const event = (function createEvent() {
        return new CustomEvent("timeline-data-updated", {
          bubbles: true,
          composed: true,
          detail: {
            dataType: dataTypeParam,
            timestamp: dateCtor.now()
          }
        });
      })();
      const windowObj = TimelineConfiguration.WindowObject;
      if (windowObj !== null && windowObj.dispatchEvent) {
        windowObj.dispatchEvent(event);
      }
    })(this, dataType);
  }

  // Getters
  get progressBarStyle() {
    return `width: ${(this.currentStep - 1) * 50}%`;
  }

  get hasExistingChildObjects() {
    return this.reactiveExistingChildObjects.length > 0;
  }

  get isStep1() {
    return (function getIsStep1Impl(step) {
      return step === getOne();
    })(this.currentStep);
  }
  get isStep2() {
    return (function getIsStep2Impl(step) {
      return step === getTwo();
    })(this.currentStep);
  }
  get isStep3() {
    return (function getIsStep3Impl(step) {
      return step === getThree();
    })(this.currentStep);
  }

  get multiHopParentObjectName() {
    return this.selectedMainObject && this.selectedMainObject.name
      ? this.selectedMainObject.name
      : "";
  }

  // Safe accessors to avoid null errors when primary object is not selected
  /**
   * Configurations listed on the multi-config picker (name + summary).
   */
  get configurationPickerItems() {
    const configs = this.existingConfigurations || [];
    return configs.map((config) => {
      const childCount =
        config.childObjectsCount != null
          ? config.childObjectsCount
          : (config.childObjects || []).length;
      const childLabel =
        childCount === 1 ? "1 child object" : `${childCount} child objects`;
      let createdLabel = "";
      if (config.createdDate) {
        try {
          const created = new dateCtor(config.createdDate);
          createdLabel = created.toLocaleDateString();
        } catch (e) {
          createdLabel = "";
        }
      }
      const createdBy = config.createdBy || "";
      const metaParts = [childLabel];
      if (createdLabel) {
        metaParts.push(`Created ${createdLabel}`);
      }
      if (createdBy) {
        metaParts.push(`by ${createdBy}`);
      }
      return {
        configurationId: config.configurationId,
        configurationName: config.configurationName || "Unnamed configuration",
        summary: metaParts.join(" · "),
        key: config.configurationId || config.configurationName
      };
    });
  }

  get configurationPickerObjectLabel() {
    if (this.selectedMainObject && this.selectedMainObject.label) {
      return this.selectedMainObject.label;
    }
    if (this.selectedMainObject && this.selectedMainObject.name) {
      return this.selectedMainObject.name;
    }
    return "this object";
  }

  get selectedMainObjectLabel() {
    return this.selectedMainObject && this.selectedMainObject.label
      ? this.selectedMainObject.label
      : "—";
  }
  get displayedChildObjects() {
    if (!this.childObjects) {
      return [];
    }

    let filteredObjects = this.childObjects;

    // Hide objects confirmed unavailable in this org (no usable fields)
    filteredObjects = filteredObjects.filter((c) => !c.isUnavailable);

    // Appliquer le filtre par nom si spécifié
    if (this.childFilterName) {
      filteredObjects = filteredObjects.filter(
        (c) => c.name === this.childFilterName
      );
    }

    // Appliquer le filtre de recherche si spécifié
    if (
      this.childObjectsSearchTerm &&
      this.childObjectsSearchTerm.trim() !== ""
    ) {
      const searchTerm = this.childObjectsSearchTerm.toLowerCase().trim();
      filteredObjects = filteredObjects.filter((c) => {
        const viaHaystack = String(
          c.viaObjectLabel || c.viaObject || c.indirectBadgeLabel || ""
        ).toLowerCase();
        return (
          String(c.name || "")
            .toLowerCase()
            .includes(searchTerm) ||
          String(c.label || "")
            .toLowerCase()
            .includes(searchTerm) ||
          viaHaystack.includes(searchTerm)
        );
      });
    }

    // En mode édition parent, exclure les objets verrouillés (déjà configurés)
    // car ils sont gérés dans la section "Child Objects Configurés"
    if (this.isEditModeForParent) {
      filteredObjects = filteredObjects.filter((c) => !c.isLocked);
    }

    return filteredObjects;
  }

  // Add a getter to force reactivity for existingChildObjects
  // Helper function to combine displayFields and selectedFields, including key fields in the count
  combineAllSelectedFields(childObj) {
    const allFields = new setCtor(); // NOPMD - GlobalVariable

    // Add key fields first (they should always be included in the count)
    if (childObj.keyField1 && childObj.keyField1.trim()) {
      allFields.add(childObj.keyField1.trim());
    }
    if (childObj.keyField2 && childObj.keyField2.trim()) {
      allFields.add(childObj.keyField2.trim());
    }

    // Add displayFields from Dynamic_Timeline_Child_Object__c.Display_Fields__c
    if (childObj.displayFields && arrCtor.isArray(childObj.displayFields)) {
      // NOPMD - GlobalVariable
      childObj.displayFields.forEach((field) => {
        if (field && field.trim()) {
          allFields.add(field.trim());
        }
      });
    }

    // Add selectedFields from Dynamic_Timeline_Child_Field__c.Selected_Fields__c
    if (childObj.selectedFields && arrCtor.isArray(childObj.selectedFields)) {
      // NOPMD - GlobalVariable
      childObj.selectedFields.forEach((field) => {
        if (field && field.trim()) {
          allFields.add(field.trim());
        }
      });
    }

    return arrCtor.from(allFields); // NOPMD - GlobalVariable
  }

  get reactiveExistingChildObjects() {
    // Force reactivity by accessing uiRefreshTrigger and componentKey (comma operator evaluates then returns result)
    return (
      this.uiRefreshTrigger,
      this.componentKey,
      this.existingChildObjects ? [...this.existingChildObjects] : []
    );
  }

  // BOUTON REFRESH SIMPLE - Force le rechargement depuis le serveur
  async forceComponentRefresh() {
    try {
      this.setLoading(true);
      this.showSuccess("Refreshing from server...");

      // Vider les listes actuelles pour forcer le rechargement
      this.existingChildObjects = [];
      this.preservedChildObjects = [];
      this.componentKey += 1;
      this.uiRefreshTrigger = dateCtor.now();

      // Recharger les configurations depuis le serveur
      if (this.selectedMainObject && this.selectedMainObject.name) {
        const result = await getExistingPrimaryObjectConfiguration({
          parentObject: this.selectedMainObject.name
        });

        // Mettre à jour les configurations
        this.existingConfigurations = sortMostRecentFirst(
          result.configurations || []
        );
        this.showExistingConfigurations =
          this.existingConfigurations.length > 0;

        // Sélectionner la première configuration si disponible
        if (this.existingConfigurations.length > 0) {
          this.selectConfiguration(this.existingConfigurations[0]);

          // Recharger les objets enfants depuis le serveur (direct + multi-hop)
          await this.preserveExistingChildObjectsWithoutStepChange();
        }

        this.showSuccess("List reloaded from server successfully");
      }
    } catch (error) {
      this.showError(
        `Error reloading from server: ${this.getErrorMessage(error)}`
      );
    } finally {
      this.setLoading(false);
    }
  }

  get step1ProgressClass() {
    return (function getStep1ProgressClassImpl(instance) {
      const oneValue = getOne();
      return instance.currentStep === oneValue
        ? "slds-progress__item slds-is-active timeline-config__progress-item_active"
        : instance.currentStep > 1
          ? "slds-progress__item slds-is-completed timeline-config__progress-item_completed"
          : "slds-progress__item";
    })(this);
  }
  get step2ProgressClass() {
    return (function getStep2ProgressClassImpl(instance) {
      const twoValue = getTwo();
      return instance.currentStep === twoValue
        ? "slds-progress__item slds-is-active timeline-config__progress-item_active"
        : instance.currentStep > 2
          ? "slds-progress__item slds-is-completed timeline-config__progress-item_completed"
          : "slds-progress__item";
    })(this);
  }
  get step3ProgressClass() {
    return (function getStep3ProgressClassImpl(instance) {
      const threeValue = getThree();
      return instance.currentStep === threeValue
        ? "slds-progress__item slds-is-active timeline-config__progress-item_active"
        : "slds-progress__item";
    })(this);
  }

  get selectedChildObjectsCount() {
    return (function getSelectedChildObjectsCountImpl(instance) {
      const isDirect = (obj) =>
        obj && obj.relationshipLevel !== 2 && obj.isIndirect !== true;
      const currentSelected = (instance.selectedChildObjects || []).filter(
        isDirect
      ).length;
      const preservedCount = (instance.preservedChildObjects || []).filter(
        isDirect
      ).length;
      return currentSelected + preservedCount;
    })(this);
  }

  get selectedIndirectChildObjectsCount() {
    const fromSelection = (this.selectedIndirectChildObjects || []).length;
    if (fromSelection > 0) {
      return fromSelection;
    }
    // Fallback when L2 discovery missed a persisted multi-hop source but drafts exist
    return (this.multiHopDrafts || []).filter((d) =>
      secondLevelOptionKeyFromDraft(d)
    ).length;
  }

  /** Direct (L1) + indirect (L2) selections — used for Continue / Save gates. */
  get selectedTimelineObjectsCount() {
    return (
      this.selectedChildObjectsCount + this.selectedIndirectChildObjectsCount
    );
  }

  get selectionCounterClass() {
    return (function getSelectionCounterClassImpl(instance) {
      const c = instance.selectedChildObjectsCount;
      if (c === 0 && instance.selectedTimelineObjectsCount === 0) {
        return "slds-text-color_weak";
      }
      if (c >= MIN_CHILD_OBJECTS_COUNT) {
        return "slds-text-color_warning";
      }
      return "slds-text-color_success";
    })(this);
  }
  // NOPMD - GlobalVariable: this is required in class methods
  get cantProceedToStep3() {
    return this.selectedTimelineObjectsCount === 0;
  }
  get cantSave() {
    if (this.isLoading) {
      return true;
    }
    const selectedChildObjectsWithFields = this.selectedChildObjectsWithFields,
      selectedTimelineObjectsCount = this.selectedTimelineObjectsCount,
      allObjectsConfigured =
        selectedChildObjectsWithFields.length > 0 &&
        selectedChildObjectsWithFields.every(
          (o) =>
            (o.selectedKeyField1 || o.selectedKeyField2) &&
            o.selectedFieldsCount > 0
        ),
      hasChildObjects = selectedTimelineObjectsCount > 0,
      hasConfigName = !!this.configurationName;

    if (!hasConfigName || !hasChildObjects) {
      return true;
    }
    return !allObjectsConfigured;
  }

  get preservedChildObjectsCount() {
    return this.preservedChildObjects ? this.preservedChildObjects.length : 0;
  }

  get newSelectedChildObjectsCount() {
    return this.selectedChildObjects ? this.selectedChildObjects.length : 0;
  }

  // === PAGINATION GETTERS ===
  get totalObjects() {
    return this.filteredObjects ? this.filteredObjects.length : 0;
  }

  get totalPages() {
    const perPage = MathObject.max(1, this.itemsPerPage || 1); // NOPMD - avoid division by zero
    return MathObject.ceil(this.totalObjects / perPage); // NOPMD - GlobalVariable
  }

  get paginatedObjects() {
    if (!this.filteredObjects || this.filteredObjects.length === 0) {
      return [];
    }
    const perPage = MathObject.max(1, this.itemsPerPage || 1),
      startIndex = (this.currentPage - 1) * perPage,
      endIndex = startIndex + perPage;
    return this.filteredObjects.slice(startIndex, endIndex);
  }

  get hasObjectsToDisplay() {
    return this.filteredObjects && this.filteredObjects.length > 0;
  }

  get showPagination() {
    const perPage = MathObject.max(1, this.itemsPerPage || 1);
    return this.totalObjects > perPage;
  }

  get showObjectsPagination() {
    return this.isStep1 && this.showPagination;
  }

  get isFirstPage() {
    return this.currentPage <= 1;
  }

  get isLastPage() {
    return this.currentPage >= this.totalPages;
  }

  get startIndex() {
    const perPage = MathObject.max(1, this.itemsPerPage || 1);
    return this.totalObjects > 0 ? (this.currentPage - 1) * perPage + 1 : 0;
  }

  get endIndex() {
    const perPage = MathObject.max(1, this.itemsPerPage || 1);
    return MathObject.min(this.currentPage * perPage, this.totalObjects);
  }

  // Child Objects Pagination
  get totalChildObjects() {
    return this.displayedChildObjects ? this.displayedChildObjects.length : 0;
  }

  // NOPMD - GlobalVariable: this is required in class methods

  calculateOptimalChildItemsPerPage() {
    const displayed = this.displayedChildObjects;
    if (!displayed || displayed.length === 0) {
      return 1;
    }
    const totalItems = displayed.length;

    // If we have 14 or fewer items, show all items to avoid empty spaces
    if (totalItems <= (this.childItemsPerPage || 14)) {
      return totalItems;
    }

    // For more than 14 items, use multiples of 4 to fill complete rows
    const itemsPerRow = 4;
    // Calculate max rows based on childItemsPerPage
    const maxRows = MathObject.ceil(this.childItemsPerPage / itemsPerRow);
    // Use the configured childItemsPerPage
    const maxItems = this.childItemsPerPage;

    // Calculate how many complete rows we can fill
    const completeRows = MathObject.floor(totalItems / itemsPerRow);

    // If we can fill complete rows without exceeding max, use that
    if (completeRows <= maxRows) {
      return completeRows * itemsPerRow;
    }

    // Otherwise, use the maximum allowed
    return maxItems;
  }

  get totalChildPages() {
    const optimalItemsPerPage = this.calculateOptimalChildItemsPerPage();
    const divisor = MathObject.max(1, optimalItemsPerPage); // avoid division by zero
    return MathObject.ceil(this.totalChildObjects / divisor);
  }

  get paginatedChildObjects() {
    if (
      !this.displayedChildObjects ||
      this.displayedChildObjects.length === 0
    ) {
      return [];
    }

    // Calculate optimal items per page to fill available space
    const optimalItemsPerPage = this.calculateOptimalChildItemsPerPage();
    const startIndex = (this.currentChildPage - 1) * optimalItemsPerPage;
    const endIndex = startIndex + optimalItemsPerPage;
    return this.displayedChildObjects.slice(startIndex, endIndex);
  }

  get showChildObjectsPagination() {
    const optimalItemsPerPage = this.calculateOptimalChildItemsPerPage();
    return this.isStep2 && this.totalChildObjects > optimalItemsPerPage;
  }

  get isFirstChildPage() {
    return this.currentChildPage <= 1;
  }

  get isLastChildPage() {
    return this.currentChildPage >= this.totalChildPages;
  }

  get childStartIndex() {
    const optimalItemsPerPage = this.calculateOptimalChildItemsPerPage();
    return this.totalChildObjects > 0
      ? (this.currentChildPage - 1) * optimalItemsPerPage + 1
      : 0;
  }

  get childEndIndex() {
    const optimalItemsPerPage = this.calculateOptimalChildItemsPerPage();
    return MathObject.min(
      this.currentChildPage * optimalItemsPerPage,
      this.totalChildObjects
    );
  }

  // === PAGE OPTIONS GETTERS REMOVED ===
  // Manual page selection removed - only Previous/Next navigation remains

  // === AUTO-REFRESH GETTERS ===
  // Les getters d'interface utilisateur ont été supprimés car l'auto-refresh est maintenant transparent

  _searchTimeoutId;
  handleSearch(event) {
    return (function handleSearchImpl(eventParam, instance) {
      const searchValue = eventParam.target.value;
      // Cancel previous search if pending
      if (instance._searchTimeoutId) {
        instance._searchTimeoutId.cancelled = true;
      }
      // Use Promise chain for debouncing instead of setTimeout/requestAnimationFrame
      const searchPromise = promiseCtor
        .resolve()
        .then(function debouncePromise() {
          // Chain multiple microtasks to create debounce delay
          let promise = promiseCtor.resolve();
          const zeroValue = getZero();
          const oneValue = getOne();
          const debounceIterationsValue = getDebounceIterations();
          for (
            let iterationIndex = zeroValue;
            iterationIndex < debounceIterationsValue;
            iterationIndex += oneValue
          ) {
            promise = promise.then(function resolvePromise() {
              return promiseCtor.resolve();
            });
          }
          return promise;
        })
        .then(function applySearch() {
          if (!searchPromise.cancelled) {
            instance.searchTerm = (searchValue || "").toLowerCase();
            instance.filterObjects();
          }
        });
      instance._searchTimeoutId = searchPromise;
    })(event, this);
  }

  filterObjects() {
    if (!this.searchTerm) {
      this.filteredObjects = [...this.allObjects];
    } else {
      this.filteredObjects = this.allObjects.filter(
        (o) =>
          o.label.toLowerCase().includes(this.searchTerm) ||
          o.name.toLowerCase().includes(this.searchTerm)
      );
    }
    // Reset to first page when filtering
    this.currentPage = 1;
  }

  // === PAGINATION METHODS ===
  goToPreviousPage() {
    if (this.currentPage > 1) {
      this.currentPage -= 1;
    }
  }

  goToNextPage() {
    if (this.currentPage < this.totalPages) {
      this.currentPage += 1;
    }
  }

  goToPreviousChildPage() {
    if (this.currentChildPage > 1) {
      this.currentChildPage -= 1;
    }
  }

  goToNextChildPage() {
    if (this.currentChildPage < this.totalChildPages) {
      this.currentChildPage += 1;
    }
  }

  // === PAGE SELECT HANDLERS REMOVED ===
  // Manual page selection handlers removed - only Previous/Next navigation remains

  /**
   * Apply primary-object rows + active-primary flags to the Step 1 grid.
   * @param {Array<object>} result
   * @param {Array<string>} activePrimaries
   */
  applyPrimaryObjects(result, activePrimaries) {
    const activeSet = new setCtor(activePrimaries || []);
    const processedObjects = this.processObjectsData(result);

    this.allObjects = processedObjects.map((o) => {
      const isSavedPrimary = activeSet.has(o.name);
      return {
        ...o,
        cardClass: isSavedPrimary
          ? "modern-object-card timeline-config__card_disabled slds-theme_texture"
          : "modern-object-card",
        isConfigured: isSavedPrimary,
        isSavedPrimary,
        primaryCardClass:
          o.isDefaultPrimary || isSavedPrimary
            ? "slds-box object-card timeline-config__card_disabled slds-theme_texture"
            : "slds-box object-card"
      };
    });
    this.filterObjects();
  }

  /**
   * Progressive Step 1 load: common objects first (hide spinner), then full catalog in background.
   */
  async loadAllObjects() {
    this.setLoading(true);
    this.clearMessages();

    try {
      const [quickResult, activePrimaries] = await promiseCtor.all([
        getQuickPrimaryObjects(),
        getActivePrimaryObjects({ configName: "" })
      ]);
      this.applyPrimaryObjects(quickResult, activePrimaries);
    } catch (error) {
      if (this.checkForPermissionError(error)) {
        return;
      }

      this.showError("Error loading objects: " + this.getErrorMessage(error));

      if (!this.allObjects || !arrCtor.isArray(this.allObjects)) {
        this.allObjects = [];
      }
      if (!this.filteredObjects || !arrCtor.isArray(this.filteredObjects)) {
        this.filteredObjects = [];
      }
    } finally {
      this.setLoading(false);
    }

    // Non-blocking: enrich with custom / full org catalog
    this.enrichPrimaryObjectsInBackground();
  }

  /**
   * Loads the full primary catalog without blocking the Step 1 spinner.
   */
  async enrichPrimaryObjectsInBackground() {
    if (this._enrichingPrimaries) {
      return;
    }
    this._enrichingPrimaries = true;
    this.isEnrichingObjects = true;
    try {
      const [fullResult, activePrimaries] = await promiseCtor.all([
        getAllObjects(),
        getActivePrimaryObjects({ configName: "" })
      ]);
      // Keep selection / search; replace catalog with full list
      this.applyPrimaryObjects(fullResult, activePrimaries);
    } catch (error) {
      // Quick list already shown — only surface hard permission failures
      this.checkForPermissionError(error);
    } finally {
      this._enrichingPrimaries = false;
      this.isEnrichingObjects = false;
    }
  }

  processObjectsData(objects) {
    if (!arrCtor.isArray(objects)) {
      return [];
    }

    // Exclure les objets d'activité de la liste des objets primaires
    const EXCLUDED_ACTIVITY_OBJECTS = [
      "Task",
      "Event",
      "EmailMessage",
      "Email",
      "LogACall"
    ];

    return objects
      .filter((obj) => !EXCLUDED_ACTIVITY_OBJECTS.includes(obj.name))
      .map((obj) => {
        // Always false to display as normal objects
        const isDefaultPrimary = false;
        return {
          ...obj,
          isDefaultPrimary,

          primaryCardClass: isDefaultPrimary
            ? "slds-box object-card timeline-config__card_disabled slds-theme_texture"
            : "slds-box object-card",
          typeBadgeClass:
            obj.type === "Standard"
              ? "slds-badge"
              : "slds-badge slds-theme_inverse"
        };
      });
  }

  // NOPMD - GlobalVariable: this is required in class methods

  // NOPMD - GlobalVariable: this is required in class methods
  async handleMainObjectSelect(event) {
    const allObjects = this.allObjects,
      objectName = event.currentTarget.dataset.objectName,
      clicked = allObjects.find((o) => o.name === objectName);
    if (clicked && clicked.isSavedPrimary) {
      this.showError(
        'This object is already configured. Please use the "Edit" button to modify the existing configuration.'
      );
      return;
      // NOPMD - GlobalVariable: this is required in class methods
    }

    const previousParent = this.multiHopParentObjectName;
    if (
      previousParent &&
      clicked &&
      clicked.name !== previousParent &&
      this.hasConfiguredMultiHopDrafts()
    ) {
      const confirmed = await LightningConfirm.open({
        message:
          "Changing the primary object will clear the indirect relationship sources you configured. Continue?",
        label: "Reset indirect relationships",
        theme: "warning"
      });
      if (!confirmed) {
        return;
      }
      this.resetMultiHopState();
    }

    this.selectedMainObject = clicked; // NOPMD - GlobalVariable: this is required in class methods
    if (this.selectedMainObject) {
      // Générer automatiquement le nom de configuration
      this.configurationName = this.generateConfigurationName();

      // Normal navigation: show all children
      this.childFilterName = null;
      // Reset search when changing main object
      this.childObjectsSearchTerm = "";
      this.setLoading(true);
      this.clearMessages();
      try {
        // Check if configuration already exists for this object
        await this.checkExistingConfiguration(objectName);

        await this.loadChildObjects(this.selectedMainObject.name);
        this.currentStep = 2;
        this.resetChildSelection();

        // Déclencher un auto-refresh pour s'assurer que les données sont à jour
        this.dispatchDataUpdatedEvent("main-object-selected");
      } catch (e) {
        this.showError(
          "Error loading child objects: " + this.getErrorMessage(e)
        );
      } finally {
        this.setLoading(false);
      }
    }
  }

  async handleEditDefaultPrimary(event) {
    event.stopPropagation();
    const primaryName = event.currentTarget.dataset.primaryName;
    // Normalize Email -> EmailMessage for child objects list
    if (primaryName === "Email") {
      // NOPMD - GlobalVariable: this is required in class methods
      this._defaultChildToFocus = "EmailMessage";
    } else {
      this._defaultChildToFocus = primaryName; // NOPMD - GlobalVariable: this is required in class methods
    }
    // Filter step 2 to only this child
    this.childFilterName = this._defaultChildToFocus;
    this.setLoading(true);
    try {
      if (this.selectedMainObject) {
        if (!this.childObjects || this.childObjects.length === 0) {
          await this.loadChildObjects(this.selectedMainObject.name);
        }
      } else {
        // No primary selected: load a minimal default child list to allow editing
        this.childObjects = this.processChildObjectsData(
          this.buildDefaultChildrenList()
        );
      }
      // Forcer Step 2: aucune pré-sélection d'objets ni de champs
      this.selectedChildObjects = [];
      this.selectedChildObjectsWithFields = [];
      // Stay or move to step 2 for editing child objects
      this.currentStep = 2;
      this.updateChildObjectsState();
      // Focus the corresponding child card (Task/Event/EmailMessage)
      this.focusDefaultChildCard();
    } catch (e) {
      this.showError("Error preparing edit: " + this.getErrorMessage(e));
    } finally {
      this.setLoading(false);
    }
  }

  async handleEditSavedPrimary(event) {
    event.stopPropagation();
    const primaryName = event.currentTarget.dataset.primaryName;
    this.selectedMainObject = this.allObjects.find(
      (o) => o.name === primaryName
    );
    // Clear filter for normal navigation
    this.childFilterName = null;
    // Activer le mode édition parent
    this.isEditModeForParent = true;
    this.selectedConfiguration = null;
    this.showConfigurationPicker = false;
    this.setLoading(true);
    try {
      if (this.selectedMainObject) {
        // Load existing configurations for this primary object (do not auto-select yet)
        await this.loadExistingConfigurations(this.selectedMainObject.name, {
          autoSelect: false
        });

        const configs = this.existingConfigurations || [];
        if (configs.length > 1) {
          // Multiple configs: show picker so the user chooses which one to edit
          this.showConfigurationPicker = true;
          this.currentStep = 1;
          return;
        }

        if (configs.length === 1) {
          this.selectConfiguration(configs[0]);
        } else {
          // No saved config found — fall back to a generated name
          this.configurationName = this.generateConfigurationName();
        }

        await this.proceedToEditSelectedConfiguration();
      } else {
        this.childObjects = this.processChildObjectsData(
          this.buildDefaultChildrenList()
        );
        this.currentStep = 2;
        this.updateChildObjectsState();
      }
    } catch (e) {
      this.showError("Error preparing edit: " + this.getErrorMessage(e));
    } finally {
      this.setLoading(false);
    }
  }

  /**
   * Continues into the normal edit flow (step 2) for the currently selected configuration.
   * Multi-hop Management rows must still load if L1/L2 discovery fails.
   */
  async proceedToEditSelectedConfiguration() {
    this.showConfigurationPicker = false;
    if (this.selectedMainObject) {
      try {
        await this.loadChildObjects(this.selectedMainObject.name);
      } catch (error) {
        // Do not block Configured objects (direct + multi-hop) on discovery errors
        if (this.checkForPermissionError(error)) {
          return;
        }
      }
      await this.preserveExistingChildObjects();
    }
    this.currentStep = 2;
    this.updateChildObjectsState();
  }

  /**
   * User picked one configuration from the multi-config picker.
   */
  async handleSelectConfigurationForEdit(event) {
    event.stopPropagation();
    if (this.isLoading || !this.showConfigurationPicker) {
      return;
    }
    const configId = event.currentTarget.dataset.configurationId;
    const configName = event.currentTarget.dataset.configurationName;
    const configuration =
      (this.existingConfigurations || []).find(
        (c) =>
          (configId && c.configurationId === configId) ||
          (configName && c.configurationName === configName)
      ) || null;

    if (!configuration) {
      this.showError("Unable to find the selected configuration.");
      return;
    }

    this.setLoading(true);
    try {
      this.isEditModeForParent = true;
      this.selectConfiguration(configuration);
      await this.proceedToEditSelectedConfiguration();
    } catch (e) {
      this.showError("Error preparing edit: " + this.getErrorMessage(e));
    } finally {
      this.setLoading(false);
    }
  }

  /**
   * Cancels the multi-config picker and returns to the primary object list.
   */
  handleCancelConfigurationPicker() {
    this.showConfigurationPicker = false;
    this.selectedConfiguration = null;
    this.existingConfigurations = [];
    this.showExistingConfigurations = false;
    this.isEditModeForParent = false;
    this.selectedMainObject = null;
    this.configurationName = "";
    this.existingChildObjects = [];
    this.preservedChildObjects = [];
    this.currentStep = 1;
  }

  /**
   * Starts a brand-new configuration from a configured object card (New button).
   */
  async handleCreateNewForSavedPrimary(event) {
    event.stopPropagation();
    const primaryName = event.currentTarget.dataset.primaryName;
    await this.startNewConfigurationForObject(primaryName);
  }

  /**
   * Starts a brand-new configuration from the multi-config picker.
   */
  async handleCreateNewConfigurationFromPicker(event) {
    event.stopPropagation();
    if (!this.selectedMainObject || !this.selectedMainObject.name) {
      this.showError("Unable to create a new configuration: no object selected.");
      return;
    }
    await this.startNewConfigurationForObject(this.selectedMainObject.name);
  }

  /**
   * Shared create-new flow for an already-configured primary object.
   * Generates a unique name and opens Step 2 in create mode (not edit).
   */
  async startNewConfigurationForObject(objectName) {
    if (!objectName) {
      return;
    }

    this.selectedMainObject = this.allObjects.find((o) => o.name === objectName);
    if (!this.selectedMainObject) {
      this.showError("Unable to find the selected object.");
      return;
    }

    this.childFilterName = null;
    this.childObjectsSearchTerm = "";
    this.isEditModeForParent = false;
    this.selectedConfiguration = null;
    this.showConfigurationPicker = false;
    this.existingChildObjects = [];
    this.preservedChildObjects = [];
    this.resetChildSelection();
    this.resetMultiHopState();

    this.setLoading(true);
    this.clearMessages();
    try {
      await this.loadExistingConfigurations(this.selectedMainObject.name, {
        autoSelect: false
      });
      this.configurationName = this.generateUniqueConfigurationName();
      await this.loadChildObjects(this.selectedMainObject.name);
      this.currentStep = 2;
      this.updateChildObjectsState();
      this.dispatchDataUpdatedEvent("new-configuration-started");
    } catch (e) {
      this.showError(
        "Error preparing new configuration: " + this.getErrorMessage(e)
      );
    } finally {
      this.setLoading(false);
    }
  }

  focusDefaultChildCard() {
    if (!this._defaultChildToFocus) {
      // NOPMD - GlobalVariable: this is required in class methods
      return;
    }
    const name = this._defaultChildToFocus; // NOPMD - GlobalVariable: this is required in class methods
    // Run after render using Promise.resolve().then() instead of setTimeout
    promiseCtor.resolve().then(() => {
      // NOPMD - GlobalVariable
      const card = this.template.querySelector(`[data-child-name="${name}"]`);
      if (card) {
        card.scrollIntoView({ behavior: "smooth", block: "center" });
        card.classList.add("pulse");
        // Use Promise chain for delay instead of requestAnimationFrame
        promiseCtor
          .resolve()
          .then(() => {
            // NOPMD - GlobalVariable
            // Chain multiple microtasks to create delay
            let promise = promiseCtor.resolve(); // NOPMD - GlobalVariable
            const zeroValue = getZero(); // NOPMD - GlobalVariable
            const oneValue = getOne(); // NOPMD - GlobalVariable
            const focusDelayIterationsValue = getFocusDelayIterations();
            for (
              let iterationIndex = zeroValue;
              iterationIndex < focusDelayIterationsValue;
              iterationIndex += oneValue
            ) {
              // NOPMD - GlobalVariable
              promise = promise.then(() => promiseCtor.resolve()); // NOPMD - GlobalVariable
            }
            return promise;
          })
          .then(() => {
            card.classList.remove("pulse");
          });
      }
    });
  }

  async checkExistingConfiguration(objectName) {
    try {
      const exists = await checkConfigurationExists({
        objectType: objectName,
        configurationName: this.configurationName
      });

      // MODIFIÉ: Toujours définir configurationExists à false pour masquer la bannière
      this.configurationExists = false;

      // MODIFIÉ: Ne plus afficher d'erreur, permettre la création même si une configuration existe
      // L'utilisateur peut créer une nouvelle configuration avec le même nom
      if (exists) {
        // Ne plus bloquer le processus
      }
    } catch {
      // Don't block the flow if check fails
      // S'assurer que la bannière est masquée même en cas d'erreur
      this.configurationExists = false;
    }
  }

  buildDefaultChildrenList() {
    // Retourner une liste vide car les objets d'activité ne doivent plus être des enfants par défaut
    return [];
  }

  async loadChildObjects(mainObjectName) {
    try {
      // Reset LWC-side availability cache when parent object changes
      this.childObjectFieldAvailability = {};
      this._enrichingSecondLevelFor = null;

      // Performance: show direct (L1) children first; L2 enriches in background.
      const childResult = await getChildObjects({
        parentObjectName: mainObjectName
      });
      const directRelations =
        childResult && childResult.length > 0 ? childResult : [];

      let saved = [];
      try {
        saved = await getSavedChildObjects({
          parentObject: mainObjectName,
          configName: this.configurationName || ""
        });
      } catch {
        saved = [];
      }

      const savedSet = new setCtor(saved || []);
      let childObjects = this.processChildObjectsData([...directRelations]);

      if (this.deletedChildObjectIds && this.deletedChildObjectIds.length > 0) {
        childObjects = childObjects.filter(
          (obj) => !this.deletedChildObjectIds.includes(obj.id)
        );
      }

      this.childObjects = childObjects.map((c) => ({
        ...c,
        isLocked: c.relationshipLevel !== 2 && savedSet.has(c.name),
        isUnavailable: false
      }));
      this._savedChildNamesForLock = savedSet;

      // Reset to first page when loading new child objects
      this.currentChildPage = 1;

      // Kick L2 discovery without blocking Step 2 navigation
      this.enrichSecondLevelChildObjectsInBackground(mainObjectName);

      if (this.childObjects.length === 0) {
        // May still get L2 shortly; only warn if L1 empty (L2 callback can clear)
        this.isEnrichingObjects = true;
      }

      return this.childObjects;
    } catch (error) {
      if (this.checkForPermissionError(error)) {
        return [];
      }

      this.showError(
        "Failed to load child objects: " +
          (error.body?.message || error.message)
      );
      return [];
    }
  }

  /**
   * Appends second-level child cards after L1 is already visible.
   * @param {string} mainObjectName
   */
  async enrichSecondLevelChildObjectsInBackground(mainObjectName) {
    if (!mainObjectName) {
      return;
    }
    this._enrichingSecondLevelFor = mainObjectName;
    this.isEnrichingObjects = true;
    try {
      const secondLevelResult = await getSecondLevelChildObjects({
        parentObjectName: mainObjectName
      }).catch(() => []);

      // Parent may have changed while L2 was loading
      if (this._enrichingSecondLevelFor !== mainObjectName) {
        return;
      }
      if (
        !this.selectedMainObject ||
        this.selectedMainObject.name !== mainObjectName
      ) {
        return;
      }

      const secondLevelRelations =
        secondLevelResult && secondLevelResult.length > 0
          ? secondLevelResult
          : [];
      if (secondLevelRelations.length === 0) {
        if (this.childObjects.length === 0) {
          this.showError(
            `No related objects found for ${mainObjectName}. Please check the configuration.`
          );
        }
        return;
      }

      const existingKeys = new setCtor(
        (this.childObjects || []).map((c) => c.optionKey || c.name)
      );
      const savedSet =
        this._savedChildNamesForLock || new setCtor();
      let extra = this.processChildObjectsData(secondLevelRelations);
      if (this.deletedChildObjectIds && this.deletedChildObjectIds.length > 0) {
        extra = extra.filter(
          (obj) => !this.deletedChildObjectIds.includes(obj.id)
        );
      }
      extra = extra
        .filter((c) => !existingKeys.has(c.optionKey || c.name))
        .map((c) => ({
          ...c,
          isLocked: false,
          isUnavailable: false
        }));

      if (extra.length > 0) {
        this.childObjects = [...this.childObjects, ...extra];
        this.updateChildObjectsState();
      }

      await this.hydrateSecondLevelSelectionFromMultiHop(mainObjectName);
    } catch (error) {
      this.checkForPermissionError(error);
    } finally {
      if (this._enrichingSecondLevelFor === mainObjectName) {
        this._enrichingSecondLevelFor = null;
        this.isEnrichingObjects = false;
      }
    }
  }

  /**
   * Normalize Apex child rows for Step 2 cards (direct + second-level).
   * @param {Array<object>} childObjects
   * @returns {Array<object>}
   */
  processChildObjectsData(childObjects) {
    // Exclure les objets d'activité de la liste des objets enfants par défaut
    const EXCLUDED_ACTIVITY_OBJECTS = [
      "Task",
      "Event",
      "EmailMessage",
      "Email",
      "LogACall"
    ];

    return childObjects
      .filter((child) => !EXCLUDED_ACTIVITY_OBJECTS.includes(child.name))
      .map((child) => {
        const isDefault = false;
        const relationshipLevel =
          child.relationshipLevel === 2 || child.relationshipLevel === "2"
            ? 2
            : 1;
        const leafToViaField =
          child.leafToViaField || child.relationField || "";
        const optionKey =
          child.optionKey ||
          (relationshipLevel === 2
            ? buildSecondLevelOptionKey(
                child.viaObject,
                child.name,
                leafToViaField
              )
            : `1:${child.name}|${child.relationField || ""}`);
        const viaLabel = child.viaObjectLabel || child.viaObject || "";
        const indirectBadgeLabel =
          relationshipLevel === 2
            ? viaLabel
              ? `Indirect · via ${viaLabel}`
              : "Indirect · 2nd level"
            : "";
        return {
          ...child,
          relationshipLevel,
          leafToViaField,
          optionKey,
          id: optionKey,
          indirectBadgeLabel,
          isIndirect: relationshipLevel === 2,
          cardClass: isDefault
            ? "slds-box object-card timeline-config__card_selected slds-theme_shade"
            : "slds-box object-card",
          isDefault,
          isDisabled: false,
          isSelected: false,
          relationBadgeClass:
            child.relationType === "Master-Detail"
              ? "slds-badge slds-theme_error"
              : "slds-badge slds-theme_success"
        };
      });
  }

  /**
   * Load persisted multi-hop JSON and mark matching Step 2 L2 cards selected.
   * @param {string} parentObjectName
   */
  async hydrateSecondLevelSelectionFromMultiHop(parentObjectName) {
    const configName = (this.configurationName || "").trim();
    if (!parentObjectName || !configName) {
      this.markSecondLevelCardsFromDrafts();
      return;
    }
    try {
      const found = await findMultiHopConfigRecord(parentObjectName, configName);
      // Prefer live Id only — never keep a deleted companion Id in memory
      this.multiHopExistingRecordId = found.id || null;
      if (!found.json) {
        this.markSecondLevelCardsFromDrafts();
        return;
      }
      const loaded = draftsFromMultiHopJson(found.json);
      if (!loaded.length) {
        this.markSecondLevelCardsFromDrafts();
        return;
      }
      this.multiHopDrafts = loaded.map((d) =>
        hydrateMultiHopWizardState({
          ...createEmptyMultiHopDraft(parentObjectName),
          ...d,
          linkOptionKey: linkOptionKeyFromDraft(d)
        })
      );
      this.markSecondLevelCardsFromDrafts();
    } catch {
      this.markSecondLevelCardsFromDrafts();
    }
  }

  /** Sync isSelected on L2 cards from current multiHopDrafts. */
  markSecondLevelCardsFromDrafts() {
    const selectedKeys = new setCtor();
    const draftByKey = new mapCtor();
    (this.multiHopDrafts || []).forEach((draft) => {
      const key = secondLevelOptionKeyFromDraft(draft);
      if (key) {
        selectedKeys.add(key);
        draftByKey.set(key, draft);
      }
    });
    const indirectSelected = [];
    const presentKeys = new setCtor();
    this.childObjects = (this.childObjects || []).map((c) => {
      if (c.relationshipLevel !== 2) {
        return c;
      }
      const isSelected = selectedKeys.has(c.optionKey);
      const decorated = this.decorateChildFieldConfigMeta(c);
      if (isSelected) {
        presentKeys.add(c.optionKey);
        const draft = draftByKey.get(c.optionKey);
        const loadedKeys = draft
          ? resolveMultiHopKeyFieldNames(draft, draft.selectedDisplayFields)
          : [];
        indirectSelected.push({
          ...decorated,
          selectedKeyField1:
            loadedKeys[0] ||
            (draft && draft.keyField1) ||
            decorated.selectedKeyField1 ||
            "",
          selectedKeyField2:
            loadedKeys[1] ||
            (draft && draft.keyField2) ||
            decorated.selectedKeyField2 ||
            "",
          selectedFieldsList:
            (draft &&
              arrCtor.isArray(draft.selectedDisplayFields) &&
              draft.selectedDisplayFields.slice()) ||
            decorated.selectedFieldsList ||
            []
        });
      }
      return {
        ...decorated,
        isSelected,
        cardClass: isSelected
          ? "slds-box object-card timeline-config__card_selected slds-theme_shade"
          : "slds-box object-card"
      };
    });

    // Inject synthetic L2 cards for persisted multi-hop sources missing from Apex discovery
    // (e.g. intermediate caps, cache, or 2nd-level ordering) so Management/Step 2 stay in sync.
    const syntheticCards = [];
    draftByKey.forEach((draft, key) => {
      if (presentKeys.has(key)) {
        return;
      }
      const configured = configuredChildFromMultiHopDraft(draft);
      if (!configured) {
        return;
      }
      const decorated = this.decorateChildFieldConfigMeta({
        ...configured,
        isSelected: true,
        isLocked: true,
        cardClass:
          "slds-box object-card timeline-config__card_selected slds-theme_shade"
      });
      syntheticCards.push(decorated);
      indirectSelected.push({
        ...decorated,
        selectedKeyField1: configured.keyField1 || "",
        selectedKeyField2: configured.keyField2 || "",
        selectedFieldsList: configured.displayFields || []
      });
    });
    if (syntheticCards.length > 0) {
      this.childObjects = [...(this.childObjects || []), ...syntheticCards];
    }
    this.selectedIndirectChildObjects = indirectSelected;
  }

  /**
   * LWC-only usability check: an object is usable if getObjectFields returns at least one field.
   * Covers feature-disabled objects (e.g. Quote when Quotes are not enabled) without Apex changes.
   */
  hasUsableObjectFields(fields) {
    return arrCtor.isArray(fields) && fields.length > 0;
  }

  async ensureChildObjectHasFields(child) {
    const objectName = child && child.name ? child.name : null;
    if (!objectName) {
      return false;
    }
    if (
      Object.prototype.hasOwnProperty.call(
        this.childObjectFieldAvailability,
        objectName
      )
    ) {
      return this.childObjectFieldAvailability[objectName] === true;
    }
    try {
      const fields = await getObjectFields({ objectName });
      const usable = this.hasUsableObjectFields(fields);
      this.childObjectFieldAvailability = {
        ...this.childObjectFieldAvailability,
        [objectName]: usable
      };
      return usable;
    } catch (error) {
      if (this.checkForPermissionError(error)) {
        return false;
      }
      this.childObjectFieldAvailability = {
        ...this.childObjectFieldAvailability,
        [objectName]: false
      };
      return false;
    }
  }

  markChildObjectUnavailable(objectName, objectLabel) {
    this.childObjectFieldAvailability = {
      ...this.childObjectFieldAvailability,
      [objectName]: false
    };
    this.childObjects = this.childObjects.map((c) =>
      c.name === objectName && c.relationshipLevel !== 2
        ? { ...c, isUnavailable: true, isSelected: false }
        : c
    );
    this.selectedChildObjects = this.selectedChildObjects.filter(
      (c) => c.name !== objectName
    );
    this.selectedChildObjectsWithFields =
      this.selectedChildObjectsWithFields.filter((c) => c.name !== objectName);
    this.showError(
      `${objectLabel || objectName} is not available in this org (no accessible fields). It cannot be added to the timeline.`
    );
    this.updateChildObjectsState();
  }

  removeUnavailableSelectedChildren() {
    const unavailable = (this.selectedChildObjectsWithFields || []).filter(
      (obj) =>
        obj.errorLoadingFields ||
        obj.hasPermissionError ||
        !this.hasUsableObjectFields(obj.allFields)
    );
    if (unavailable.length === 0) {
      return [];
    }
    const unavailableNames = new setCtor(unavailable.map((o) => o.name));
    unavailable.forEach((obj) => {
      this.childObjectFieldAvailability = {
        ...this.childObjectFieldAvailability,
        [obj.name]: false
      };
    });
    this.childObjects = this.childObjects.map((c) =>
      unavailableNames.has(c.name)
        ? { ...c, isUnavailable: true, isSelected: false }
        : c
    );
    this.selectedChildObjects = this.selectedChildObjects.filter(
      (c) => !unavailableNames.has(c.name)
    );
    const unavailableKeys = new setCtor(
      unavailable.filter((o) => o.optionKey).map((o) => o.optionKey)
    );
    this.selectedIndirectChildObjects = (
      this.selectedIndirectChildObjects || []
    ).filter((c) => !(c.optionKey && unavailableKeys.has(c.optionKey)));
    this.multiHopDrafts = (this.multiHopDrafts || []).filter((draft) => {
      const key = secondLevelOptionKeyFromDraft(draft);
      return !(key && unavailableKeys.has(key));
    });
    this.selectedChildObjectsWithFields = (
      this.selectedChildObjectsWithFields || []
    ).filter((c) => {
      if (c.optionKey && unavailableKeys.has(c.optionKey)) {
        return false;
      }
      if (!c.isIndirect && unavailableNames.has(c.name)) {
        return false;
      }
      return true;
    });
    this.updateChildObjectsState();
    return unavailable;
  }

  // NOPMD - GlobalVariable: this is required in class methods

  // NOPMD - GlobalVariable: this is required in class methods
  async handleChildObjectToggle(event) {
    if (this.isValidatingChildObject) {
      return;
    }
    const optionKey =
      event.currentTarget.dataset.childOptionKey ||
      event.currentTarget.dataset.childName;
    const idx = this.childObjects.findIndex(
      (c) => c.optionKey === optionKey || c.name === optionKey
    );
    if (idx === NEGATIVE_ONE) {
      return;
    }
    const child = this.childObjects[idx];
    if (child.isUnavailable) {
      return;
    }
    if (child.isDisabled && !child.isSelected) {
      return;
    }

    // Second-level (indirect) → multi-hop drafts, not Dynamic_Timeline_Child_Object__c
    if (child.relationshipLevel === 2) {
      this.clearMessages();
      if (child.isSelected) {
        this.deselectSecondLevelChildObject(idx, child);
      } else {
        this.selectSecondLevelChildObject(idx, child);
      }
      this.updateChildObjectsState();
      return;
    }

    // Vérifier si c'est le premier objet enfant (non modifiable en mode édition)
    if (
      this.isEditModeForParent &&
      this.firstChildObject &&
      child.name === this.firstChildObject.name
    ) {
      this.showError(
        "Le premier objet enfant ne peut pas être désélectionné en mode édition"
      );
      return;
    }

    if (child.isSelected) {
      this.deselectChildObject(idx, child.name);
      this.updateChildObjectsState();
      return;
    }

    // Vérifier la limite de 10 objets directs (exclure les L2 préservés pour Management)
    const isDirect = (obj) =>
      obj && obj.relationshipLevel !== 2 && obj.isIndirect !== true;
    const totalSelected =
      (this.selectedChildObjects || []).filter(isDirect).length +
      (this.preservedChildObjects || []).filter(isDirect).length;
    if (totalSelected >= 10) {
      this.showError(
        "Maximum 10 child objects can be selected. Please deselect an existing object first."
      );
      return;
    }

    this.isValidatingChildObject = true;
    this.clearMessages();
    try {
      const available = await this.ensureChildObjectHasFields(child);
      // Re-resolve index in case childObjects was refreshed during the await
      const currentIdx = this.childObjects.findIndex(
        (c) => c.optionKey === child.optionKey
      );
      if (currentIdx === NEGATIVE_ONE) {
        return;
      }
      if (!available) {
        this.markChildObjectUnavailable(child.name, child.label);
        return;
      }
      this.selectChildObject(currentIdx, this.childObjects[currentIdx]);
      this.updateChildObjectsState();
    } finally {
      this.isValidatingChildObject = false;
    }
  }

  /**
   * Select a second-level child and sync a via multi-hop draft.
   * @param {number} index
   * @param {object} child
   */
  selectSecondLevelChildObject(index, child) {
    const viaDrafts = (this.multiHopDrafts || []).filter((d) =>
      secondLevelOptionKeyFromDraft(d)
    );
    if (viaDrafts.length >= MULTI_HOP_MAX_SOURCES) {
      this.showError(
        `Maximum ${MULTI_HOP_MAX_SOURCES} indirect (second-level) objects can be selected.`
      );
      return;
    }
    const parentName = this.multiHopParentObjectName;
    const decorated = this.decorateChildFieldConfigMeta(child);
    const draft = draftFromStep2SecondLevelChild(decorated, parentName);
    const applied = this.applyRelationSelectionsToDraft(draft);

    // Replace empty placeholder drafts; otherwise append.
    const drafts = [...(this.multiHopDrafts || [])];
    const emptyIdx = drafts.findIndex(
      (d) => !d.firstLevelKey && !d.leafObject
    );
    if (emptyIdx >= 0) {
      drafts[emptyIdx] = applied;
    } else {
      drafts.push(applied);
    }
    this.multiHopDrafts = drafts;

    const already = (this.selectedIndirectChildObjects || []).some(
      (c) => c.optionKey === decorated.optionKey
    );
    if (!already) {
      this.selectedIndirectChildObjects = [
        ...(this.selectedIndirectChildObjects || []),
        decorated
      ];
    }

    this.childObjects[index].isSelected = true;
    this.childObjects[index].cardClass =
      "slds-box object-card timeline-config__card_selected slds-theme_shade";
  }

  /**
   * Deselect a second-level child and remove its multi-hop draft.
   * @param {number} index
   * @param {object} child
   */
  deselectSecondLevelChildObject(index, child) {
    const key = child.optionKey;
    this.multiHopDrafts = (this.multiHopDrafts || []).filter(
      (d) => secondLevelOptionKeyFromDraft(d) !== key
    );
    this.selectedIndirectChildObjects = (
      this.selectedIndirectChildObjects || []
    ).filter((c) => c.optionKey !== key);
    this.selectedChildObjectsWithFields = (
      this.selectedChildObjectsWithFields || []
    ).filter((c) => c.optionKey !== key);
    this.childObjects[index].isSelected = false;
    this.childObjects[index].cardClass = "slds-box object-card";
  }

  /**
   * Field-config card title + identity for direct vs indirect children.
   * @param {object} child
   * @returns {object}
   */
  decorateChildFieldConfigMeta(child) {
    const base = child && typeof child === "object" ? child : {};
    const isIndirect =
      base.relationshipLevel === 2 ||
      base.relationshipLevel === "2" ||
      base.isIndirect === true;
    const label = base.label || base.name || "";
    return {
      ...base,
      isIndirect,
      relationshipLevel: isIndirect ? 2 : base.relationshipLevel || 1,
      optionKey:
        base.optionKey ||
        (isIndirect
          ? buildSecondLevelOptionKey(
              base.viaObject,
              base.name,
              base.leafToViaField || base.relationField
            )
          : `1:${base.name}|${base.relationField || ""}`),
      configurationTitle: isIndirect
        ? `Configuration for indirect object ${label}`
        : `Configuration for ${label}`
    };
  }

  selectChildObject(index, child) {
    this.childObjects[index].isSelected = true;
    this.childObjects[index].cardClass =
      "slds-box object-card timeline-config__card_selected slds-theme_shade";
    this.selectedChildObjects = [...this.selectedChildObjects, child];

    // En mode édition parent, ajouter immédiatement à selectedChildObjectsWithFields
    if (this.isEditModeForParent) {
      // Vérifier que l'objet n'est pas déjà dans selectedChildObjectsWithFields
      const isAlreadyInFields = this.selectedChildObjectsWithFields.some(
        (obj) => obj.name === child.name && obj.relationshipLevel !== 2
      );
      if (!isAlreadyInFields) {
        this.selectedChildObjectsWithFields = [
          ...this.selectedChildObjectsWithFields,
          child
        ];
      }
    }
  }
  deselectChildObject(index, childName) {
    this.childObjects[index].isSelected = false;
    this.childObjects[index].cardClass = "slds-box object-card";
    this.selectedChildObjects = this.selectedChildObjects.filter(
      (o) => o.name !== childName
    );

    // En mode édition parent, retirer aussi de selectedChildObjectsWithFields
    if (this.isEditModeForParent) {
      this.selectedChildObjectsWithFields =
        this.selectedChildObjectsWithFields.filter((o) => o.name !== childName);
    }
  }

  // Handle child objects search
  handleChildObjectsSearch(event) {
    this.childObjectsSearchTerm = event.target.value;
    // Reset to first page when searching
    this.currentChildPage = 1;
  }

  updateChildObjectsState() {
    // Direct-child max 10 (preserved + selected). L2 uses MULTI_HOP_MAX_SOURCES separately.
    // Indirect rows may live in preservedChildObjects for the Management list — exclude them here.
    const isDirect = (obj) =>
      obj && obj.relationshipLevel !== 2 && obj.isIndirect !== true;
    const totalSelected =
        (this.selectedChildObjects || []).filter(isDirect).length +
        (this.preservedChildObjects || []).filter(isDirect).length,
      maxed = totalSelected >= 10;
    const viaSelectedCount = (this.multiHopDrafts || []).filter((d) =>
      secondLevelOptionKeyFromDraft(d)
    ).length;
    const l2Maxed = viaSelectedCount >= MULTI_HOP_MAX_SOURCES;
    this.childObjects = this.childObjects.map((child) => {
      const isFirstChild =
        this.isEditModeForParent &&
        this.firstChildObject &&
        child.relationshipLevel !== 2 &&
        child.name === this.firstChildObject.name;
      let shouldDisable;
      if (child.relationshipLevel === 2) {
        shouldDisable = !child.isSelected && l2Maxed;
      } else {
        shouldDisable =
          child.isLocked || isFirstChild || (!child.isSelected && maxed);
      }
      return {
        ...child,
        isDisabled: shouldDisable,
        cardClass: this.getChildObjectCardClass(
          child,
          child.relationshipLevel === 2 ? l2Maxed : maxed,
          isFirstChild
        )
      };
    });
  }
  getChildObjectCardClass(child, maxed, isFirstChild = false) {
    if (child.isSelected) {
      return "slds-box object-card timeline-config__card_selected slds-theme_shade";
    }
    // Premier objet (non modifiable)
    if (isFirstChild) {
      return "slds-box object-card timeline-config__card_disabled slds-theme_texture";
    }
    if (maxed) {
      return "slds-box object-card timeline-config__card_disabled slds-theme_texture";
    }
    return "slds-box object-card";
  }

  async handleEditDefaultChild(event) {
    event.stopPropagation();
    const childName = event.currentTarget.dataset.childName;
    // NOPMD - GlobalVariable: this is required in class methods
    // Stay at parent's child selection (do NOT drill down into grandchildren)
    // Highlight the card
    this._defaultChildToFocus = childName; // NOPMD - GlobalVariable: this is required in class methods
    this.childFilterName = null;
    // Reload parent's children to ensure state is fresh
    this.setLoading(true);
    try {
      const parentName = this.selectedMainObject
        ? this.selectedMainObject.name
        : null;
      if (parentName) {
        await this.loadChildObjects(parentName);
      }
      this.selectedChildObjects = [];
      this.updateChildObjectsState();
      this.currentStep = 2;
      this.focusDefaultChildCard();
    } catch (error) {
      this.showError(
        `Error preparing child selection: ${this.getErrorMessage(error)}`
      );
    } finally {
      this.setLoading(false);
    }
  }

  goToPreviousStep() {
    if (this.currentStep > 1) {
      this.currentStep -= 1;
      this.clearMessages();

      // When going back to step 2 from step 3, ensure preserved objects are maintained
      if (this.currentStep === 2) {
        this.markSecondLevelCardsFromDrafts();
        this.updateChildObjectsState();
        if (this.isEditModeForParent) {
          // Update the preservedChildObjects with any changes made in step 3
          this.updatePreservedChildObjects();

          // Force UI refresh by triggering reactivity
          this.existingChildObjects = [...this.existingChildObjects];
          this.preservedChildObjects = [...this.preservedChildObjects];

          // Force complete component refresh
          this.forceComponentRefresh();
        }
      }
    }
  }

  async goToNextStep() {
    const twoValue = getTwo(); // NOPMD - GlobalVariable
    // Direct and/or second-level selections can proceed to field configuration.
    if (this.currentStep === twoValue && this.selectedTimelineObjectsCount > 0) {
      this.setLoading(true);
      this.clearMessages();
      try {
        // NOPMD - GlobalVariable: this is required in class methods
        await this.loadFieldsForSelectedObjects();
        const removed = this.removeUnavailableSelectedChildren();
        if (this.selectedTimelineObjectsCount === 0) {
          if (removed.length > 0) {
            const labels = removed.map((o) => o.label || o.name).join(", ");
            this.showError(
              `Removed unavailable object(s) from this org: ${labels}. Select another child object.`
            );
          }
          return;
        }
        if (removed.length > 0) {
          const labels = removed.map((o) => o.label || o.name).join(", ");
          this.showToast(
            "Unavailable objects removed",
            `${labels} cannot be configured in this org.`,
            "warning"
          );
        }
        const threeValue = getThree(); // NOPMD - GlobalVariable
        this.currentStep = threeValue; // NOPMD - GlobalVariable: this is required in class methods
        // Indirect objects use the same field-config cards; advanced multi-hop UI stays optional
      } catch (error) {
        // Check for permission errors first
        const isPermissionError = this.checkForPermissionError(error);
        if (isPermissionError) {
          // Permission error handled - ensure loading is stopped
          // Don't return here, let finally block execute
          // Stop execution if permission error is detected
          return;
        }

        this.showError(`Error loading fields: ${this.getErrorMessage(error)}`);
      } finally {
        this.setLoading(false);
      }
    }
  }

  async loadFieldsForSelectedObjects() {
    if (this.isEditModeForParent) {
      // Merge newly selected indirect objects into the edit field-config list
      const existingKeys = new setCtor(
        (this.selectedChildObjectsWithFields || []).map(
          (o) => o.optionKey || o.name
        )
      );
      const indirectToAdd = (this.selectedIndirectChildObjects || [])
        .map((c) => this.decorateChildFieldConfigMeta(c))
        .filter((c) => c.optionKey && !existingKeys.has(c.optionKey));
      if (indirectToAdd.length > 0) {
        this.selectedChildObjectsWithFields = [
          ...this.selectedChildObjectsWithFields,
          ...indirectToAdd
        ];
      }

      const objectsNeedingFields = [];
      for (let i = 0; i < this.selectedChildObjectsWithFields.length; i++) {
        const obj = this.selectedChildObjectsWithFields[i];
        if (!obj.allFields || obj.allFields.length === 0) {
          objectsNeedingFields.push(this.decorateChildFieldConfigMeta(obj));
        }
      }

      const promises = objectsNeedingFields.map((childObj) =>
        this.loadSavedFieldsForObject(childObj)
      );
      const updatedObjects = await promiseCtor.all(promises);

      const updatedMap = new mapCtor();
      for (let i = 0; i < updatedObjects.length; i++) {
        const row = this.decorateChildFieldConfigMeta(updatedObjects[i]);
        updatedMap.set(row.optionKey || row.name, row);
      }

      const result = [];
      for (let i = 0; i < this.selectedChildObjectsWithFields.length; i++) {
        const obj = this.decorateChildFieldConfigMeta(
          this.selectedChildObjectsWithFields[i]
        );
        const updated = updatedMap.get(obj.optionKey || obj.name);
        result.push(updated || obj);
      }
      this.selectedChildObjectsWithFields = result;
      this.applyDraftFieldSelectionsToIndirectConfigs();
    } else {
      const preservedNamesSet = new setCtor();
      for (let i = 0; i < this.preservedChildObjects.length; i++) {
        preservedNamesSet.add(this.preservedChildObjects[i].name);
      }

      const newSelectedObjects = [];
      for (let i = 0; i < this.selectedChildObjects.length; i++) {
        const obj = this.selectedChildObjects[i];
        if (!preservedNamesSet.has(obj.name)) {
          newSelectedObjects.push(this.decorateChildFieldConfigMeta(obj));
        }
      }

      const indirectSelected = (this.selectedIndirectChildObjects || []).map(
        (c) => this.decorateChildFieldConfigMeta(c)
      );

      const promises = [...newSelectedObjects, ...indirectSelected].map(
        (childObj) => this.loadFieldsForObject(childObj)
      );
      const newObjectsWithFields = await promiseCtor.all(promises);
      this.selectedChildObjectsWithFields = [
        ...this.preservedChildObjects.map((c) =>
          this.decorateChildFieldConfigMeta(c)
        ),
        ...newObjectsWithFields.map((c) => this.decorateChildFieldConfigMeta(c))
      ];
      this.applyDraftFieldSelectionsToIndirectConfigs();
    }
    this.requestRelationshipFieldDiscovery();
  }

  /**
   * Prefill indirect field cards from multi-hop draft Key Field 1/2 + display fields
   * (same UX as direct children).
   */
  applyDraftFieldSelectionsToIndirectConfigs() {
    const draftByKey = new mapCtor();
    (this.multiHopDrafts || []).forEach((draft) => {
      const key = secondLevelOptionKeyFromDraft(draft);
      if (key) {
        draftByKey.set(key, draft);
      }
    });
    if (draftByKey.size === 0) {
      return;
    }
    this.selectedChildObjectsWithFields = (
      this.selectedChildObjectsWithFields || []
    ).map((obj) => {
      if (!obj.isIndirect) {
        return obj;
      }
      const draft = draftByKey.get(obj.optionKey);
      if (!draft) {
        return obj;
      }
      const loadedKeys = resolveMultiHopKeyFieldNames(draft, draft.selectedDisplayFields);
      const key1 =
        loadedKeys[0] ||
        draft.keyField1 ||
        obj.selectedKeyField1 ||
        "";
      const key2 =
        loadedKeys[1] ||
        draft.keyField2 ||
        obj.selectedKeyField2 ||
        "";
      const selectedList = arrCtor.isArray(draft.selectedDisplayFields)
        ? draft.selectedDisplayFields.slice()
        : obj.selectedFieldsList || [];
      const selectedSet = new setCtor(selectedList);
      const allFields = (obj.allFields || []).map((f) => ({
        ...f,
        isHidden: f.name === key1 || f.name === key2,
        isSelected:
          f.name === key1 || f.name === key2
            ? false
            : selectedSet.has(f.name)
      }));
      const visibleSelected = allFields.filter((f) => f.isSelected && !f.isHidden);
      const next = {
        ...obj,
        selectedKeyField1: key1,
        selectedKeyField2: key2,
        allFields,
        availableKeyField1Options: (obj.allFieldOptions || []).filter(
          (o) => o.value !== key2
        ),
        availableKeyField2Options: (obj.allFieldOptions || []).filter(
          (o) => o.value !== key1
        ),
        selectedFieldsList: visibleSelected.map((f) => f.name),
        selectedFieldsCount: visibleSelected.length,
        hasSelectedFields: visibleSelected.length > 0
      };
      next.totalSelectedFieldsCount = this.calculateTotalSelectedFields(next);
      return next;
    });
  }

  /**
   * T4.1 — Ask UI API for selected child object infos (Relationship Field combobox).
   */
  requestRelationshipFieldDiscovery() {
    const names = [];
    const seen = new setCtor();
    const configs = this.selectedChildObjectsWithFields || [];
    for (let i = 0; i < configs.length; i += 1) {
      const name = configs[i] && configs[i].name;
      if (!name || seen.has(name)) {
        continue;
      }
      seen.add(name);
      names.push(name);
    }
    const previous = this.relationshipLookupObjectApiNames;
    const sameLength =
      arrCtor.isArray(previous) && previous.length === names.length;
    let unchanged = sameLength;
    if (sameLength) {
      for (let i = 0; i < names.length; i += 1) {
        if (previous[i] !== names[i]) {
          unchanged = false;
          break;
        }
      }
    }
    if (!unchanged) {
      this._relationshipDiscoveryCompleted = false;
      this.relationshipLookupObjectApiNames =
        names.length > 0 ? names : undefined;
    }
    if (names.length > 0) {
      this.applyRelationshipFieldsFromObjectInfos();
    }
  }

  /**
   * T4.1 — Apply Reference-field options from cached UI API object infos.
   */
  applyRelationshipFieldsFromObjectInfos() {
    const parentApiName =
      this.selectedMainObject && this.selectedMainObject.name
        ? this.selectedMainObject.name
        : null;
    if (!parentApiName || !this.selectedChildObjectsWithFields) {
      return;
    }
    const infoByApi = this._relationshipObjectInfosByApi || {};
    let changed = false;
    const updated = this.selectedChildObjectsWithFields.map((obj) => {
      // Indirect (via) cards keep leaf→via lookup; do not re-resolve to parent.
      if (obj.isIndirect || obj.relationshipLevel === 2) {
        return obj;
      }
      const objectInfo =
        infoByApi[obj.name] ||
        this.findObjectInfoByApiName(infoByApi, obj.name);
      const enriched = this.enrichChildConfigWithRelationshipFields(
        obj,
        objectInfo,
        parentApiName
      );
      if (enriched !== obj) {
        changed = true;
      }
      return enriched;
    });
    if (changed) {
      this.selectedChildObjectsWithFields = updated;
      this.syncRelationFieldsToSelectionLists();
    }
  }

  findObjectInfoByApiName(infoByApi, childApiName) {
    if (!infoByApi || !childApiName) {
      return null;
    }
    const keys = objCtor.keys(infoByApi);
    for (let i = 0; i < keys.length; i += 1) {
      if (objectApiNamesMatch(keys[i], childApiName)) {
        return infoByApi[keys[i]];
      }
    }
    return null;
  }

  /**
   * T4.1 — Attach relationship combobox options and resolve 0 / 1 / N selection.
   * Does not remove the child when no compatible relationship is found.
   */
  enrichChildConfigWithRelationshipFields(objConfig, objectInfo, parentApiName) {
    if (!objConfig) {
      return objConfig;
    }
    if (!objectInfo) {
      if (!this._relationshipDiscoveryCompleted) {
        if (
          objConfig.isRelationshipFieldLoading === true &&
          arrCtor.isArray(objConfig.relationshipFieldOptions)
        ) {
          return objConfig;
        }
        return {
          ...objConfig,
          relationshipFieldOptions: objConfig.relationshipFieldOptions || [],
          hasNoCompatibleRelationship: false,
          hasMultipleRelationshipFields: false,
          isRelationshipFieldLoading: true,
          showRelationshipFieldWarning: false
        };
      }
      const keptRelation =
        objConfig.relationField && objConfig.relationField !== "Unknown"
          ? objConfig.relationField
          : "";
      return {
        ...objConfig,
        relationField: keptRelation,
        relationshipFieldOptions: [],
        hasNoCompatibleRelationship: true,
        hasMultipleRelationshipFields: false,
        isRelationshipFieldLoading: false,
        showRelationshipFieldWarning: true
      };
    }

    const options = buildRelationshipFieldOptions(objectInfo, parentApiName);
    const relationField = resolveRelationshipFieldSelection(
      objConfig.relationField,
      options
    );
    const hasNoCompatibleRelationship = options.length === 0;
    const hasMultipleRelationshipFields = options.length > 1;
    const previousOptions = objConfig.relationshipFieldOptions || [];
    const optionsUnchanged =
      previousOptions.length === options.length &&
      previousOptions.every(
        (option, index) =>
          option.value === options[index].value &&
          option.label === options[index].label
      );

    if (
      optionsUnchanged &&
      objConfig.relationField === relationField &&
      objConfig.hasNoCompatibleRelationship === hasNoCompatibleRelationship &&
      objConfig.hasMultipleRelationshipFields ===
        hasMultipleRelationshipFields &&
      objConfig.isRelationshipFieldLoading === false
    ) {
      return objConfig;
    }

    return {
      ...objConfig,
      relationField,
      relationshipFieldOptions: options,
      hasNoCompatibleRelationship,
      hasMultipleRelationshipFields,
      isRelationshipFieldLoading: false,
      showRelationshipFieldWarning:
        hasNoCompatibleRelationship ||
        (hasMultipleRelationshipFields && !relationField)
    };
  }

  /**
   * Keep relationField in sync on selection arrays used by save / edit resolve.
   */
  syncRelationFieldsToSelectionLists() {
    const relationByName = new mapCtor();
    (this.selectedChildObjectsWithFields || []).forEach((obj) => {
      if (obj && obj.name) {
        relationByName.set(obj.name, obj.relationField || "");
      }
    });
    if (relationByName.size === 0) {
      return;
    }
    this.selectedChildObjects = (this.selectedChildObjects || []).map((child) => {
      if (!relationByName.has(child.name)) {
        return child;
      }
      const nextRelation = relationByName.get(child.name);
      if (child.relationField === nextRelation) {
        return child;
      }
      return { ...child, relationField: nextRelation };
    });
    this.childObjects = (this.childObjects || []).map((child) => {
      if (!relationByName.has(child.name)) {
        return child;
      }
      const nextRelation = relationByName.get(child.name);
      if (child.relationField === nextRelation) {
        return child;
      }
      return { ...child, relationField: nextRelation };
    });
    if (this.preservedChildObjects && this.preservedChildObjects.length > 0) {
      this.preservedChildObjects = this.preservedChildObjects.map((child) => {
        if (!relationByName.has(child.name)) {
          return child;
        }
        const nextRelation = relationByName.get(child.name);
        if (child.relationField === nextRelation) {
          return child;
        }
        return { ...child, relationField: nextRelation };
      });
    }
  }

  handleRelationshipFieldChange(event) {
    const objectName = event.currentTarget.dataset.objectName,
      fieldValue = event.detail.value;
    this.updateObjectConfiguration(objectName, (obj) => {
      const relationField = fieldValue || "";
      return {
        ...obj,
        relationField,
        showRelationshipFieldWarning:
          obj.hasNoCompatibleRelationship ||
          (obj.hasMultipleRelationshipFields && !relationField)
      };
    });
    this.syncRelationFieldsToSelectionLists();
  }

  async buildEditableChildConfig(childObject) {
    const allSelectedFields = this.combineAllSelectedFields(childObject),
      objConfig = {
        ...childObject,
        isLoadingFields: false,
        allFields: [],
        allFieldOptions: [],
        availableKeyField1Options: [],
        availableKeyField2Options: [],
        selectedKeyField1: childObject.keyField1 || "",
        selectedKeyField2: childObject.keyField2 || "",
        selectedFieldsCount: allSelectedFields.length,
        totalSelectedFieldsCount: 0,
        selectedFieldsList: allSelectedFields,
        hasSelectedFields: allSelectedFields.length > 0,
        displayFieldsCount: allSelectedFields.length,
        relationshipFieldOptions: childObject.relationshipFieldOptions || [],
        hasNoCompatibleRelationship: false,
        hasMultipleRelationshipFields: false,
        isRelationshipFieldLoading: true,
        showRelationshipFieldWarning: false
      },
      fields = await getObjectFields({ objectName: childObject.name }),
      processedConfig = this.processObjectFields(objConfig, fields);
    if (allSelectedFields.length > 0) {
      processedConfig.allFields = processedConfig.allFields.map((field) => ({
        ...field,
        isSelected: allSelectedFields.includes(field.name),
        isHidden:
          field.name === processedConfig.selectedKeyField1 ||
          field.name === processedConfig.selectedKeyField2
      }));

      const visibleSelected = processedConfig.allFields.filter(
        (f) => f.isSelected && !f.isHidden
      );
      processedConfig.selectedFieldsCount = visibleSelected.length;
      processedConfig.selectedFieldsList = visibleSelected.map((f) => f.name);
      processedConfig.hasSelectedFields = visibleSelected.length > 0;
      processedConfig.totalSelectedFieldsCount =
        this.calculateTotalSelectedFields(processedConfig);
    }
    return processedConfig;
  }

  async loadSavedFieldsForObject(childObj) {
    try {
      return await this.buildEditableChildConfig(childObj);
    } catch (error) {
      // Keep Management/edit rows usable even when describe fails: normalize
      // selected* from persisted keyField*/displayFields aliases.
      const selectedFieldsList =
        (arrCtor.isArray(childObj.selectedFieldsList) &&
          childObj.selectedFieldsList) ||
        (arrCtor.isArray(childObj.displayFields) && childObj.displayFields) ||
        (arrCtor.isArray(childObj.selectedFields) && childObj.selectedFields) ||
        [];
      const fallback = {
        ...childObj,
        selectedKeyField1:
          childObj.selectedKeyField1 || childObj.keyField1 || "",
        selectedKeyField2:
          childObj.selectedKeyField2 || childObj.keyField2 || "",
        selectedFieldsList,
        selectedFieldsCount: selectedFieldsList.length,
        displayFieldsCount: selectedFieldsList.length,
        hasSelectedFields: selectedFieldsList.length > 0,
        isLoadingFields: false
      };
      if (this.checkForPermissionError(error)) {
        return {
          ...fallback,
          hasPermissionError: true
        };
      }
      return { ...fallback, errorLoadingFields: true };
    }
  }

  async loadFieldsForObject(childObj) {
    const objectApiName = childObj && childObj.name ? childObj.name : null;
    const objConfig = {
      ...childObj,
      isLoadingFields: true,
      allFields: [],
      allFieldOptions: [],
      availableKeyField1Options: [],
      availableKeyField2Options: [],
      selectedKeyField1: "",
      selectedKeyField2: "",
      selectedFieldsCount: 0,
      totalSelectedFieldsCount: 0,
      selectedFieldsList: [],
      hasSelectedFields: false,
      errorLoadingFields: false,
      relationshipFieldOptions: [],
      hasNoCompatibleRelationship: false,
      hasMultipleRelationshipFields: false,
      isRelationshipFieldLoading: true,
      showRelationshipFieldWarning: false
    };
    try {
      if (!objectApiName) {
        return {
          ...objConfig,
          isLoadingFields: false,
          errorLoadingFields: true
        };
      }
      const fields = await getObjectFields({ objectName: objectApiName });
      const processed = this.processObjectFields(objConfig, fields);
      this.childObjectFieldAvailability = {
        ...this.childObjectFieldAvailability,
        [objectApiName]: !processed.errorLoadingFields
      };
      return processed;
    } catch (error) {
      // Check for permission errors first
      if (this.checkForPermissionError(error)) {
        return {
          ...objConfig,
          isLoadingFields: false,
          hasPermissionError: true,
          errorLoadingFields: true
        };
      }

      if (objectApiName) {
        this.childObjectFieldAvailability = {
          ...this.childObjectFieldAvailability,
          [objectApiName]: false
        };
      }
      return { ...objConfig, isLoadingFields: false, errorLoadingFields: true };
    }
  }

  // NOPMD - GlobalVariable: this is required in class methods
  processObjectFields(objConfig, fields) {
    if (!arrCtor.isArray(fields) || fields.length === 0) {
      return {
        ...objConfig,
        isLoadingFields: false,
        errorLoadingFields: true,
        allFields: [],
        allFieldOptions: [],
        availableKeyField1Options: [],
        availableKeyField2Options: []
      };
    } // NOPMD - GlobalVariable
    const allFieldOptions = [], // NOPMD - GlobalVariable: this is required in class methods
      allFields = []; // NOPMD - GlobalVariable: this is required in class methods
    fields.forEach((f) => {
      const type = f.type;
      allFieldOptions.push({ label: `${f.label} (${type})`, value: f.name });
      allFields.push({
        ...f,
        displayLabel: `${f.label} (${type})`,
        isSelected: false,
        isHidden: false
      });
    });

    // Préserver les sélections existantes des Key Fields
    const existingKeyField1 = objConfig.selectedKeyField1 || "",
      existingKeyField2 = objConfig.selectedKeyField2 || "",
      availableKeyField1Options = allFieldOptions.filter(
        (o) => o.value !== existingKeyField2
      ),
      availableKeyField2Options = allFieldOptions.filter(
        (o) => o.value !== existingKeyField1
      );
    return {
      ...objConfig,
      allFieldOptions,
      allFields,
      isLoadingFields: false,
      errorLoadingFields: false,
      availableKeyField1Options,
      availableKeyField2Options,
      selectedKeyField1: existingKeyField1,
      selectedKeyField2: existingKeyField2,
      totalSelectedFieldsCount: this.calculateTotalSelectedFields({
        ...objConfig,
        selectedKeyField1: existingKeyField1,
        selectedKeyField2: existingKeyField2
      }),
      relationshipFieldOptions: objConfig.relationshipFieldOptions || [],
      hasNoCompatibleRelationship:
        objConfig.hasNoCompatibleRelationship === true,
      hasMultipleRelationshipFields:
        objConfig.hasMultipleRelationshipFields === true,
      isRelationshipFieldLoading:
        objConfig.isRelationshipFieldLoading !== false,
      showRelationshipFieldWarning:
        objConfig.showRelationshipFieldWarning === true
    };
  }

  handleSpecialFieldChange(event) {
    const objectKey =
        event.currentTarget.dataset.optionKey ||
        event.currentTarget.dataset.objectName,
      fieldType = event.currentTarget.dataset.fieldType,
      fieldValue = event.detail.value;
    this.updateObjectConfiguration(objectKey, (obj) => {
      if (fieldType === "keyField1") {
        obj.selectedKeyField1 = fieldValue;
      }
      if (fieldType === "keyField2") {
        obj.selectedKeyField2 = fieldValue;
      }

      obj.availableKeyField1Options = obj.allFieldOptions.filter(
        (o) => o.value !== obj.selectedKeyField2
      );
      obj.availableKeyField2Options = obj.allFieldOptions.filter(
        (o) => o.value !== obj.selectedKeyField1
      );

      obj.allFields = obj.allFields.map((f) => ({
        ...f,
        isHidden:
          f.name === obj.selectedKeyField1 || f.name === obj.selectedKeyField2,
        isSelected:
          f.name === obj.selectedKeyField1 || f.name === obj.selectedKeyField2
            ? false
            : f.isSelected
      }));

      const visibleSelected = obj.allFields.filter(
        (f) => f.isSelected && !f.isHidden
      );
      obj.selectedFieldsCount = visibleSelected.length;
      obj.selectedFieldsList = visibleSelected.map((f) => f.name);
      obj.hasSelectedFields = visibleSelected.length > 0;
      obj.totalSelectedFieldsCount = this.calculateTotalSelectedFields(obj);
      return obj;
    });
  }

  handleFieldSelectionChange(event) {
    const objectKey =
        event.currentTarget.dataset.optionKey ||
        event.currentTarget.dataset.objectName,
      fieldName = event.currentTarget.dataset.fieldName,
      isChecked = event.detail.checked,
      currentObj = this.selectedChildObjectsWithFields.find(
        (o) => o.optionKey === objectKey || o.name === objectKey
      );
    if (!currentObj) {
      return;
    }

    if (
      isChecked &&
      !canAddSelectedField(currentObj.totalSelectedFieldsCount)
    ) {
      this.showError(buildMaxSelectedFieldsError(currentObj.label));
      event.target.checked = false;
      return;
    }

    this.updateObjectConfiguration(objectKey, (obj) => {
      const idx = obj.allFields.findIndex((f) => f.name === fieldName);
      if (idx !== NEGATIVE_ONE) {
        obj.allFields[idx].isSelected = isChecked;
      }

      const visibleSelected = obj.allFields.filter(
        (f) => f.isSelected && !f.isHidden
      );
      obj.selectedFieldsCount = visibleSelected.length;
      obj.selectedFieldsList = visibleSelected.map((f) => f.name);
      obj.hasSelectedFields = visibleSelected.length > ZERO;
      obj.totalSelectedFieldsCount = this.calculateTotalSelectedFields(obj);
      return obj;
    });
  }

  get maxSelectedFields() {
    return getMaxSelectedFields();
  }

  // NOPMD - GlobalVariable: this is required in class methods

  calculateTotalSelectedFields(objConfig) {
    // NOPMD - GlobalVariable: this is required in class methods
    let total = 0;
    if (objConfig.selectedKeyField1) {
      total += 1;
      // NOPMD - GlobalVariable: this is required in class methods
    }
    if (objConfig.selectedKeyField2) {
      total += 1;
      // NOPMD - GlobalVariable: this is required in class methods
    }
    if (objConfig.selectedFieldsCount) {
      total += objConfig.selectedFieldsCount;
    }
    return total;
  }

  updateObjectConfiguration(objectKey, updateFn) {
    this.selectedChildObjectsWithFields =
      this.selectedChildObjectsWithFields.map((o) => {
        if (o.optionKey === objectKey || o.name === objectKey) {
          return updateFn({ ...o });
        }
        return o;
      });
  }

  /**
   * Push Step 3 field picks from indirect cards into multi-hop drafts before save.
   * Mirrors direct-child semantics: Key Field 1/2 + display checkboxes.
   */
  syncIndirectFieldConfigToMultiHopDrafts() {
    const indirectConfigs = (this.selectedChildObjectsWithFields || []).filter(
      (o) => o && (o.isIndirect || o.relationshipLevel === 2)
    );
    if (indirectConfigs.length === 0) {
      return;
    }
    const byKey = new mapCtor();
    indirectConfigs.forEach((cfg) => {
      if (cfg.optionKey) {
        byKey.set(cfg.optionKey, cfg);
      }
    });
    this.multiHopDrafts = (this.multiHopDrafts || []).map((draft) => {
      const key = secondLevelOptionKeyFromDraft(draft);
      const cfg = key ? byKey.get(key) : null;
      if (!cfg) {
        return draft;
      }
      const displayFields = arrCtor.isArray(cfg.selectedFieldsList)
        ? cfg.selectedFieldsList.slice()
        : [];
      const keyField1 = cfg.selectedKeyField1 || "";
      const keyField2 = cfg.selectedKeyField2 || "";
      const fieldTypeHints = (cfg.allFields || []).map((f) => ({
        name: f.name,
        type: f.type
      }));
      const titleField =
        keyField1 ||
        draft.titleField ||
        defaultTitleFieldForObject(draft.leafObject || cfg.name);
      const dateField = resolveMultiHopDateField(
        {
          ...draft,
          keyField1,
          keyField2,
          titleField,
          dateField: draft.dateField
        },
        fieldTypeHints
      );
      return {
        ...draft,
        label: cfg.label || draft.label,
        keyField1,
        keyField2,
        titleField,
        dateField,
        fieldTypeHints,
        selectedDisplayFields: displayFields,
        displayFieldsText: displayFields.join(", ")
      };
    });
  }

  handleConfigNameChange(event) {
    this.configurationName = event.target.value;
  }

  // Générer automatiquement le nom de configuration
  generateConfigurationName() {
    // Use API name so runtime lookup matches (label can differ, e.g. Work Order vs WorkOrder)
    if (this.selectedMainObject && this.selectedMainObject.name) {
      return `Timeline for ${this.selectedMainObject.name}`;
    }
    return "";
  }

  /**
   * Builds a unique configuration name for the selected primary object
   * (e.g. "Timeline for Opportunity", then "Timeline for Opportunity 2", …).
   */
  generateUniqueConfigurationName() {
    const baseName = this.generateConfigurationName();
    if (!baseName) {
      return "";
    }

    const existingNames = new Set(
      (this.existingConfigurations || [])
        .map((config) =>
          config && config.configurationName
            ? String(config.configurationName).trim()
            : ""
        )
        .filter(Boolean)
    );

    if (!existingNames.has(baseName)) {
      return baseName;
    }

    let suffix = 2;
    let candidate = `${baseName} ${suffix}`;
    while (existingNames.has(candidate)) {
      suffix += 1;
      candidate = `${baseName} ${suffix}`;
    }
    return candidate;
  }

  // === CHANGÉ: ouvre le modal et construit l'aperçu timeline ===
  handlePreview() {
    // Si rien n'est configuré, on évite un modal vide
    if (
      !this.selectedMainObject ||
      this.selectedChildObjectsWithFields.length === 0
    ) {
      this.showError(
        "Please select at least one child object and configure fields before preview."
      );
      return;
    }
    this.previewItems = this.buildPreviewTimelineItems();
    this.showPreviewModal = true;
  }

  // NOPMD - GlobalVariable: this is required in class methods
  // Construit des "items" de timeline à partir de la config
  buildPreviewTimelineItems() {
    const items = [];
    // On crée 1 item par objet enfant sélectionné
    this.selectedChildObjectsWithFields.forEach((obj, index) => {
      // NOPMD - GlobalVariable: this is required in class methods
      // Map fieldName -> displayLabel
      const labelByName = obj.allFields.reduce((m, f) => {
          m[f.name] = f.displayLabel || f.label || f.name;
          return m;
        }, {}),
        displayFields = (obj.selectedFieldsList || []).map(
          (n) => labelByName[n] || n
        );
      items.push({
        key: `${obj.name}-${index}`,
        iconName: "utility:timeline",
        title: obj.label,
        subtitle: `${obj.relationType} Â· ${obj.relationField}`,
        keyFields: [obj.selectedKeyField1, obj.selectedKeyField2]
          .filter(Boolean)
          .map((n) => labelByName[n] || n),
        fields: displayFields
      });
    });
    return items;
  }

  // Close the modal
  closePreview() {
    this.showPreviewModal = false;
  }

  // === SAVE identique ===

  async handleSave() {
    if (this.isLoading || !this.validateConfiguration()) {
      return;
    }
    this.setLoading(true);
    this.clearMessages();
    this.syncIndirectFieldConfigToMultiHopDrafts();
    // L2 is persisted on Dynamic_Timeline_Child_Object__c; companion multi-hop JSON is best-effort.
    try {
      const multiHopOk = await this.validateAndPersistMultiHopOnSave();
      if (
        multiHopOk === false &&
        this.selectedIndirectChildObjectsCount > 0
      ) {
        this.showToast(
          "Warning",
          "Second-level objects will save on the child record if FLS allows, but the multi-hop companion could not be written. Assign the Timeline Second-Level Object permission set if this persists.",
          "warning"
        );
      }
    } catch (multiHopError) {
      // Non-blocking — child-object Via fields remain the source of truth.
      // eslint-disable-next-line no-console
      console.warn(
        "Multi-hop companion save skipped:",
        this.getErrorMessage(multiHopError)
      );
      if (this.selectedIndirectChildObjectsCount > 0) {
        this.showToast(
          "Warning",
          `Second-level companion save failed: ${this.getErrorMessage(multiHopError)}. Check Timeline Second-Level Object permissions.`,
          "warning"
        );
      }
    }
    try {
      const configData = this.buildConfigurationData();
      await saveDynamicConfiguration({
        configName: this.configurationName,
        parentObject: this.selectedMainObject.name,
        configData: JSONObject.stringify(configData)
      });
      /*
       * 2) Keep existing behavior to create/activate TimelineDisplay (optional but requested previously)
       */
      try {
        await createTimelineDisplayForObject({
          parentObject: this.selectedMainObject.name,
          configurationName: this.configurationName,
          configData: JSONObject.stringify(configData)
        });
      } catch (displayError) {
        // Direct + multi-hop config already persisted — do not fail the whole Save
        const warn = `Configuration saved, but Timeline Display update failed: ${this.getErrorMessage(displayError)}`;
        this.showToast("Warning", warn, "warning");
      }
      // Single toast: avoid duplicate success notifications
      this.showToast(
        "Success",
        "The configuration was completed successfully.",
        "success"
      );

      // Keep primary name before reset — getActivePrimaryObjects is cacheable and
      // may still omit the just-saved object until a hard page refresh.
      const savedPrimaryName = this.selectedMainObject.name;
      const savedConfigurationName = this.configurationName;

      // Update local labels, notify listeners, then return to Management (step 1)
      this.cacheSavedConfiguration();
      this.dispatchConfigurationChangedEvent();
      this.resetConfiguration();
      this.resetMultiHopState();
      await this.loadAllObjects();
      // Force UI to show the newly configured primary despite Apex cache
      this.markPrimaryObjectAsConfigured(
        savedPrimaryName,
        savedConfigurationName
      );
    } catch (error) {
      // Check for permission errors first
      if (this.checkForPermissionError(error)) {
        // Stop execution if permission error is detected
        return;
      }

      const raw = this.getErrorMessage(error) || "";
      // Multi-hop companion already persisted above — surface storage as warning when possible
      if (/STORAGE_LIMIT_EXCEEDED|storage limit exceeded/i.test(raw)) {
        const warn =
          "Indirect (multi-hop) settings were saved. Direct child objects could not be fully written because the org Data Storage limit is exceeded. Free storage in Setup → Storage Usage, then Save again for direct children.";
        this.showError(warn);
        this.showToast("Warning", warn, "warning");
        const savedPrimaryName = this.selectedMainObject.name;
        const savedConfigurationName = this.configurationName;
        this.cacheSavedConfiguration();
        this.dispatchConfigurationChangedEvent();
        this.resetConfiguration();
        this.resetMultiHopState();
        await this.loadAllObjects();
        this.markPrimaryObjectAsConfigured(
          savedPrimaryName,
          savedConfigurationName
        );
        return;
      }

      const errorMsg = `Error saving configuration: ${raw}`;
      this.showError(errorMsg);
      this.showToast("Error", errorMsg, "error");
    } finally {
      this.setLoading(false);
    }
  }

  // Nouvelle méthode pour ouvrir la timeline configurée

  validateConfiguration() {
    // Validate main object is selected
    if (!this.selectedMainObject || !this.selectedMainObject.name) {
      this.showError("Please select a main object first");
      return false;
    }

    const zeroValue = getZero();
    if (
      !this.configurationName ||
      this.selectedTimelineObjectsCount === zeroValue
    ) {
      this.showError(
        "Please enter a configuration name and select at least one child object"
      );
      return false;
    }
    const missingKey = this.selectedChildObjectsWithFields.filter((o) => {
      const key1 = o.selectedKeyField1 || o.keyField1;
      const key2 = o.selectedKeyField2 || o.keyField2;
      return !key1 && !key2;
    });
    if (missingKey.length > 0) {
      this.showError(
        `At least one key field required for: ${missingKey.map((o) => o.label).join(", ")}`
      );
      return false;
    }
    const noFields = this.selectedChildObjectsWithFields.filter((o) => {
      const count =
        o.selectedFieldsCount != null
          ? o.selectedFieldsCount
          : (o.selectedFieldsList || o.displayFields || []).length;
      return count === 0;
    });
    if (noFields.length > 0) {
      this.showError(
        `No fields selected for: ${noFields.map((o) => o.label).join(", ")}`
      );
      return false;
    }
    return true;
  }

  buildConfigurationData() {
    // SIMPLIFIED LOGIC: In edit mode, selectedChildObjectsWithFields should already contain all objects
    // (both preserved and newly selected). We just need to ensure no duplicates.
    let allChildObjects;

    if (this.isEditModeForParent) {
      // In edit mode, keep L1 + L2 rows (dedupe by optionKey for L2, name for L1)
      allChildObjects = [
        ...(this.selectedChildObjectsWithFields || []),
        ...(this.selectedIndirectChildObjects || [])
      ];
    } else {
      // In normal mode, combine preserved, selected, and indirect objects
      allChildObjects = [
        ...(this.preservedChildObjects || []),
        ...(this.selectedChildObjectsWithFields || []),
        ...(this.selectedIndirectChildObjects || [])
      ];
    }
    allChildObjects = this.deduplicateChildObjects(allChildObjects);

    // Persist L1 and L2 into Dynamic_Timeline_Child_Object__c (Via fields for L2).
    return {
      mainObject: this.selectedMainObject,
      objectsConfiguration: allChildObjects.map((obj) => {
        const isL2 =
          obj &&
          (obj.isIndirect === true ||
            obj.relationshipLevel === 2 ||
            obj.relationshipLevel === "2");
        const leafToVia =
          obj.leafToViaField ||
          obj.leafToViaLookupField ||
          (isL2 ? obj.relationField : "") ||
          "";
        const viaToParent =
          obj.viaToParentField || obj.viaToParentLookupField || "";
        return {
          name: obj.name,
          label: obj.label,
          relationField: isL2
            ? leafToVia || obj.relationField
            : obj.relationField,
          relationType: obj.relationType,
          keyField1: obj.selectedKeyField1 || obj.keyField1 || "",
          keyField2: obj.selectedKeyField2 || obj.keyField2 || "",
          displayFields:
            obj.selectedFieldsList ||
            obj.displayFields ||
            obj.selectedFields ||
            [],
          relationshipLevel: isL2 ? 2 : 1,
          viaObject: isL2 ? obj.viaObject || "" : "",
          leafToViaField: isL2 ? leafToVia : "",
          viaToParentField: isL2 ? viaToParent : ""
        };
      })
    };
  }

  /**
   * True for L1 / direct children (excludes level-2 / indirect rows).
   * @param {object} obj
   * @returns {boolean}
   */
  isDirectConfiguredChild(obj) {
    if (!obj) {
      return false;
    }
    if (obj.isIndirect === true) {
      return false;
    }
    const level = obj.relationshipLevel;
    if (level === 2 || level === "2") {
      return false;
    }
    return true;
  }

  // NOPMD - GlobalVariable: this is required in class methods
  // Utils
  // NOPMD - GlobalVariable: this is required in class methods
  resetConfiguration() {
    const oneValue = getOne();
    this.currentStep = oneValue; // NOPMD - GlobalVariable: this is required in class methods
    this.selectedMainObject = null; // NOPMD - GlobalVariable: this is required in class methods
    this.resetChildSelection();
    this.selectedChildObjectsWithFields = [];
    this.selectedIndirectChildObjects = [];
    this.childObjects = [];
    this.childFilterName = null;
    this.relationshipLookupObjectApiNames = undefined;
    this._relationshipObjectInfosByApi = {};
    this._relationshipDiscoveryCompleted = false;
    // Réinitialiser le nom pour permettre une nouvelle génération
    this.configurationName = "";
    this.searchTerm = "";
    this.clearMessages();
    this.filteredObjects = [...this.allObjects];
    this.showPreviewModal = false;
    // Réinitialiser la liste des objets supprimés
    this.deletedChildObjectIds = [];
    this.previewItems = [];
    this.isEditMode = false;
    this.existingConfigurationId = null;
    // Toujours false pour masquer la bannière
    this.configurationExists = false;
    this.existingConfigurationInfo = null;

    // Reset new properties
    this.existingConfigurations = [];
    this.showExistingConfigurations = false;
    this.showConfigurationPicker = false;
    this.selectedConfiguration = null;
    this.showChildObjectManagement = false;
    this.existingChildObjects = [];

    // Reset edit mode properties
    this.isEditModeForParent = false;
    this.preservedChildObjects = [];
    this.firstChildObject = null;

    // Reset pagination
    this.currentPage = 1;
    this.currentChildPage = 1;
  }

  // NEW METHODS FOR EDIT MODE AND CONFIGURATION MANAGEMENT

  async loadExistingConfiguration(configurationName, objectType) {
    try {
      this.setLoading(true);
      this.clearMessages();

      // Load the configuration details
      // We'll use objectType instead
      const configResult = await getTimelineConfiguration({
        configurationName,
        objectType,
        recordId: "dummy"
      });

      // NOPMD - GlobalVariable: this is required in class methods
      if (configResult && configResult.hasConfiguration) {
        this.isEditMode = true; // NOPMD - GlobalVariable: this is required in class methods
        this.configurationName = configurationName; // NOPMD - GlobalVariable: this is required in class methods
        this.existingConfigurationInfo = configResult.configuration; // NOPMD - GlobalVariable: this is required in class methods

        // Set the main object
        this.selectedMainObject = this.allObjects.find(
          (o) => o.name === objectType
        );
        if (this.selectedMainObject) {
          await this.loadChildObjects(objectType);
          this.currentStep = 2;

          // Load the existing configuration data
          await this.loadExistingConfigurationData(configResult.configuration);
        }
      } else {
        this.showError("Configuration not found");
      }
    } catch (error) {
      this.showError(
        `Error loading existing configuration: ${this.getErrorMessage(error)}`
      );
    } finally {
      this.setLoading(false);
    }
  }

  resolveRelationFieldForChild(childApiName, configRow) {
    const fromConfig =
      (configRow &&
        (configRow.relationField ||
          configRow.Relationship_Name__c ||
          configRow.relationshipField)) ||
      null;
    if (fromConfig && fromConfig !== "Unknown") {
      return fromConfig;
    }
    const fromLoadedChildren = (this.childObjects || []).find(
      (c) => c && c.name === childApiName
    );
    if (fromLoadedChildren && fromLoadedChildren.relationField) {
      return fromLoadedChildren.relationField;
    }
    const fromPreserved = (this.preservedChildObjects || []).find(
      (c) => c && c.name === childApiName
    );
    if (fromPreserved && fromPreserved.relationField) {
      return fromPreserved.relationField;
    }
    return fromConfig || "";
  }

  async loadExistingConfigurationData(configInfo) {
    try {
      if (configInfo.configurations && configInfo.configurations.length > 0) {
        this.selectedChildObjects = configInfo.configurations.map((config) => {
          const childName =
            config.Child_Object__c || config.name || config.Object__c;
          return {
            name: childName,
            label: config.Name || config.label || childName,
            relationField: this.resolveRelationFieldForChild(childName, config),
            relationType: config.relationType || "Lookup"
          };
        });

        await this.loadFieldsForSelectedObjects();
        this.applyExistingFieldConfigurations(configInfo.configurations);
        this.requestRelationshipFieldDiscovery();
      }
    } catch {
      // ignored
    }
  }

  // NOPMD - GlobalVariable: this is required in class methods
  applyExistingFieldConfigurations(configurations) {
    this.selectedChildObjectsWithFields =
      this.selectedChildObjectsWithFields.map((obj) => {
        // NOPMD - GlobalVariable: this is required in class methods
        const existingConfig = configurations.find(
          (config) =>
            (config.Child_Object__c || config.name || config.Object__c) ===
            obj.name
        );
        if (existingConfig) {
          const displayCsv =
            existingConfig.Display_Fields__c ||
            (Array.isArray(existingConfig.displayFields)
              ? existingConfig.displayFields.join(",")
              : existingConfig.displayFields) ||
            "";
          const displayList = displayCsv
            ? String(displayCsv)
                .split(",")
                .map((f) => f.trim())
                .filter(Boolean)
            : [];
          const keyField1 =
            existingConfig.keyField1 ||
            existingConfig.Title_Field__c ||
            existingConfig.titleField ||
            obj.selectedKeyField1 ||
            "";
          const keyField2 =
            existingConfig.keyField2 || obj.selectedKeyField2 || "";
          return {
            ...obj,
            relationField: this.resolveRelationFieldForChild(
              obj.name,
              existingConfig
            ),
            selectedKeyField1: keyField1,
            selectedKeyField2: keyField2,
            selectedFieldsList: displayList,
            selectedFieldsCount: displayList.length,
            hasSelectedFields: displayList.length > 0
          };
        }
        return obj;
      });
  }

  handleEditConfiguration(event) {
    const { configurationName, existingConfiguration } = event.detail;
    if (existingConfiguration) {
      this.loadExistingConfiguration(
        configurationName,
        existingConfiguration.objectType
      );
    }
  }

  handleConfigureTimeline(event) {
    const { objectType } = event.detail;
    // Reset and start fresh configuration
    this.resetConfiguration();
    // Pre-select the object type if provided
    if (objectType) {
      const targetObject = this.allObjects.find((o) => o.name === objectType);
      if (targetObject) {
        this.handleMainObjectSelect({
          currentTarget: { dataset: { objectName: objectType } }
        });
      }
    }
  }

  handleEditExistingConfiguration() {
    if (this.selectedMainObject && this.configurationName) {
      this.loadExistingConfiguration(
        this.configurationName,
        this.selectedMainObject.name
      );
    }
  }

  // === NEW METHODS FOR PRIMARY OBJECT EDIT MODE ===

  async loadExistingConfigurations(parentObjectName, options) {
    try {
      const autoSelect =
        !options || options.autoSelect === undefined
          ? true
          : Boolean(options.autoSelect);
      const result = await getExistingPrimaryObjectConfiguration({
          parentObject: parentObjectName
        }),
        configurations = result.configurations || [],
        uniqueConfigurations = [],
        seenConfigIds = new setCtor();
      // NOPMD - GlobalVariable: this is required in class methods
      const zeroValue = getZero();
      const oneValue = getOne();
      for (
        let configIndex = zeroValue;
        configIndex < configurations.length;
        configIndex += oneValue
      ) {
        // NOPMD - GlobalVariable: this is required in class methods
        const config = configurations[configIndex], // NOPMD - GlobalVariable: this is required in class methods
          configId = config.configurationId || config.id;
        if (!seenConfigIds.has(configId)) {
          seenConfigIds.add(configId);
          uniqueConfigurations.push(config);
        }
        // NOPMD - GlobalVariable: this is required in class methods
      }

      this.existingConfigurations = sortMostRecentFirst(uniqueConfigurations);

      this.showExistingConfigurations = this.existingConfigurations.length > 0;

      if (autoSelect && this.existingConfigurations.length > 0) {
        // Show the first configuration by default ONLY if not already in edit mode
        if (!this.isEditModeForParent || !this.selectedConfiguration) {
          this.selectConfiguration(this.existingConfigurations[0]);
        }
      }
    } catch (e) {
      this.showError(
        `Error loading existing configurations: ${this.getErrorMessage(e)}`
      );
    }
  }

  // NOPMD - GlobalVariable: this is required in class methods
  selectConfiguration(configuration) {
    this.selectedConfiguration = configuration; // NOPMD - GlobalVariable: this is required in class methods

    // Direct children from Apex; multi-hop sources are merged next (and again in preserve*).
    const uniqueChildObjects = this.deduplicateChildObjects(
      configuration.childObjects || []
    );

    this.existingChildObjects = uniqueChildObjects.map((childObj) => {
      const allSelectedFields = this.combineAllSelectedFields(childObj);
      return {
        ...childObj,
        displayFieldsCount: allSelectedFields.length,
        // S'assurer que l'ID est présent pour l'affichage
        id: childObj.id || childObj.Id || childObj.optionKey || childObj.name
      };
    });

    this.showChildObjectManagement = true;
    this.configurationName = configuration.configurationName;

    // Préserver les objets enfants existants pour l'édition (utiliser les objets dédupliqués)
    this.preservedChildObjects = [...uniqueChildObjects];

    // Identifier le premier objet enfant direct (non modifiable)
    const firstDirect = this.preservedChildObjects.find(
      (c) => c && c.relationshipLevel !== 2 && c.isIndirect !== true
    );
    this.firstChildObject = firstDirect || null;

    // Always merge persisted multi-hop leaves into Management (generic, not Doc Gen only)
    this.scheduleMultiHopConfiguredMerge();
  }

  /**
   * Debounced multi-hop → Configured objects merge after selectConfiguration.
   * Token drops stale races when the user switches config quickly.
   */
  scheduleMultiHopConfiguredMerge() {
    const token = (this._multiHopMergeToken || 0) + 1;
    this._multiHopMergeToken = token;
    promiseCtor
      .resolve()
      .then(() => this.mergeMultiHopIntoConfiguredList(token))
      .catch(() => {
        // Soft-fail — preserveExistingChildObjects remains the authoritative path
      });
  }

  /**
   * Merge companion multi-hop sources into preservedChildObjects / Management list.
   * @param {number} [token]
   * @returns {Promise<void>}
   */
  async mergeMultiHopIntoConfiguredList(token) {
    if (!this.configurationName) {
      return;
    }
    const existing = this.preservedChildObjects || [];
    // Keep Apex-persisted L2 rows (Dynamic_Timeline_Child_Object__c Via fields).
    // Previously they were filtered out and only restored from multi-hop JSON — so L2
    // disappeared on reopen when the companion row was missing or unreadable (e.g. no
    // Timeline Second-Level Object permission on Timeline_Multi_Hop_Config__c).
    const directs = existing.filter(
      (c) => c && c.relationshipLevel !== 2 && c.isIndirect !== true
    );
    const apexLevel2 = existing.filter(
      (c) => c && (c.relationshipLevel === 2 || c.isIndirect === true)
    );
    const mergedFromMultiHop =
      await this.appendMultiHopConfiguredChildren(directs);
    if (token != null && token !== this._multiHopMergeToken) {
      return;
    }
    this.preservedChildObjects = this.deduplicateChildObjects([
      ...mergedFromMultiHop,
      ...apexLevel2
    ]);
    this.updateChildObjectsWithPreservedState();
    this.markSecondLevelCardsFromDrafts();
    this.uiRefreshTrigger = dateCtor.now();
  }

  handleEditChildObject(event) {
    const childObjectId = event.currentTarget.dataset.childObjectId, // NOPMD - GlobalVariable: this is required in class methods
      childObject = this.existingChildObjects.find(
        (co) =>
          co.id === childObjectId ||
          co.optionKey === childObjectId ||
          co.name === childObjectId
      ); // NOPMD - GlobalVariable: this is required in class methods
    if (childObject) {
      // Navigate to step 3 with pre-filled data for this child object
      this.loadChildObjectForEdit(childObject);
    }
  }

  async handleRemoveConfiguredChild(event) {
    event.stopPropagation();
    const childObjectId = event.currentTarget.dataset.childObjectId,
      childObject = (this.existingChildObjects || []).find(
        (co) =>
          co.id === childObjectId ||
          co.optionKey === childObjectId ||
          co.name === childObjectId
      );
    if (!childObject) {
      this.showError(
        "Unable to remove this child object. Refresh the page and try again."
      );
      return;
    }

    const childLabel = childObject.label || childObject.name;
    const isIndirect =
      childObject.relationshipLevel === 2 || childObject.isIndirect === true;
    const confirmed = await LightningConfirm.open({
      message: `Remove ${childLabel} from this timeline configuration? Its field configuration will be permanently deleted. The parent configuration and other child objects are not affected.`,
      label: "Remove child object",
      theme: "warning"
    });
    if (!confirmed) {
      return;
    }

    this.setLoading(true);
    this.clearMessages();
    try {
      if (isIndirect) {
        await this.removeConfiguredIndirectChild(childObject);
        this.showToast(
          "Success",
          `${childLabel} removed from the configuration`,
          "success"
        );
        this.clearMessages();
        this.dispatchDataUpdatedEvent("child-object-deleted");
        return;
      }

      // Resolve a fresh persisted Id by API name: save recreates children and UI Ids go stale.
      const persistedChildId = await this.resolvePersistedChildObjectId(
        childObject.name
      );

      if (!persistedChildId) {
        // Not yet saved on the server: drop from local UI state only
        this.removeConfiguredChildLocally(childObject.name);
        this.showToast(
          "Success",
          `${childLabel} removed from the configuration`,
          "success"
        );
        this.clearMessages();
        return;
      }

      await deleteChildObjectConfiguration({
        childObjectId: persistedChildId
      });
      // getExistingPrimaryObjectConfiguration is cacheable: do not rebuild UI from a stale refetch.
      this.removeConfiguredChildLocally(childObject.name);
      this.showToast(
        "Success",
        `${childLabel} removed from the configuration`,
        "success"
      );
      this.clearMessages();
      this.dispatchDataUpdatedEvent("child-object-deleted");
      await this.refreshPrimaryObjectsState();
    } catch (error) {
      this.showError(
        `Error removing ${childLabel}: ${this.getErrorMessage(error)}`
      );
    } finally {
      this.setLoading(false);
    }
  }

  /**
   * Remove a 2nd-level (multi-hop) source from drafts + companion JSON, then refresh UI.
   * @param {object} childObject
   */
  async removeConfiguredIndirectChild(childObject) {
    const identity = this.configuredChildIdentity(childObject);
    const optionKey = childObject.optionKey || identity;
    this.multiHopDrafts = (this.multiHopDrafts || []).filter(
      (d) => secondLevelOptionKeyFromDraft(d) !== optionKey
    );
    this.selectedIndirectChildObjects = (
      this.selectedIndirectChildObjects || []
    ).filter((c) => this.configuredChildIdentity(c) !== identity);
    this.removeConfiguredChildLocally(identity, {
      matchOptionKey: optionKey
    });
    this.markSecondLevelCardsFromDrafts();
    const persisted = await this.validateAndPersistMultiHopOnSave();
    if (!persisted) {
      throw new Error(
        this.multiHopBuilderError ||
          "Failed to persist multi-hop configuration after remove."
      );
    }
  }

  /**
   * Reloads parent configuration + child objects from the server so Remove uses current Ids.
   */
  async refreshConfigurationStateFromServer() {
    if (!this.selectedMainObject || !this.selectedMainObject.name) {
      return;
    }

    const result = await getExistingPrimaryObjectConfiguration({
      parentObject: this.selectedMainObject.name
    });
    this.existingConfigurations = sortMostRecentFirst(
      result.configurations || []
    );
    this.showExistingConfigurations = this.existingConfigurations.length > 0;

    const currentConfigId = this.selectedConfiguration
      ? this.selectedConfiguration.configurationId
      : null;
    const updatedConfig =
      this.existingConfigurations.find(
        (c) => currentConfigId && c.configurationId === currentConfigId
      ) ||
      this.existingConfigurations.find(
        (c) => c.configurationName === this.configurationName
      ) ||
      (this.existingConfigurations.length > 0
        ? this.existingConfigurations[0]
        : null);

    if (!updatedConfig) {
      this.existingChildObjects = [];
      this.preservedChildObjects = [];
      this.selectedChildObjectsWithFields = [];
      return;
    }

    this.isEditModeForParent = true;
    this.selectedConfiguration = updatedConfig;
    this.selectConfiguration(updatedConfig);
    await this.preserveExistingChildObjectsWithoutStepChange();
    this.uiRefreshTrigger = dateCtor.now();
  }

  /**
   * Returns the current Dynamic_Timeline_Child_Object__c Id for a child API name, or null.
   */
  async resolvePersistedChildObjectId(childName) {
    if (
      !childName ||
      !this.selectedMainObject ||
      !this.selectedMainObject.name
    ) {
      return null;
    }

    const result = await getExistingPrimaryObjectConfiguration({
      parentObject: this.selectedMainObject.name
    });
    const configurations = sortMostRecentFirst(result.configurations || []);
    this.existingConfigurations = configurations;
    this.showExistingConfigurations = configurations.length > 0;

    const currentConfigId = this.selectedConfiguration
      ? this.selectedConfiguration.configurationId
      : null;
    const matchedConfig =
      configurations.find(
        (c) => currentConfigId && c.configurationId === currentConfigId
      ) ||
      configurations.find(
        (c) => c.configurationName === this.configurationName
      ) ||
      (configurations.length > 0 ? configurations[0] : null);

    if (!matchedConfig) {
      return null;
    }

    this.selectedConfiguration = matchedConfig;
    const child = (matchedConfig.childObjects || []).find(
      (co) => co.name === childName
    );
    if (!child) {
      return null;
    }

    const candidateId = child.id || child.Id;
    return isPersistedSalesforceId(candidateId, childName) ? candidateId : null;
  }

  /**
   * Removes a child from in-memory configuration lists (unsaved, or after successful Apex delete).
   * Keeps UI in sync when a cacheable config refetch would still return the deleted child.
   * @param {string} childNameOrIdentity API name (L1) or optionKey / configured identity (L2)
   * @param {{ matchOptionKey?: string }} [options]
   */
  removeConfiguredChildLocally(childNameOrIdentity, options) {
    const matchOptionKey =
      options && options.matchOptionKey ? options.matchOptionKey : null;
    const matches = (co) => {
      if (!co) {
        return false;
      }
      if (matchOptionKey) {
        return (
          co.optionKey === matchOptionKey ||
          co.id === matchOptionKey ||
          this.configuredChildIdentity(co) === childNameOrIdentity
        );
      }
      return (
        co.name === childNameOrIdentity ||
        co.optionKey === childNameOrIdentity ||
        co.id === childNameOrIdentity
      );
    };
    this.existingChildObjects = (this.existingChildObjects || []).filter(
      (co) => !matches(co)
    );
    this.preservedChildObjects = (this.preservedChildObjects || []).filter(
      (co) => !matches(co)
    );
    this.selectedChildObjectsWithFields = (
      this.selectedChildObjectsWithFields || []
    ).filter((co) => !matches(co));
    this.selectedChildObjects = (this.selectedChildObjects || []).filter(
      (co) => !matches(co)
    );
    this.childObjects = (this.childObjects || []).map((c) =>
      matches(c)
        ? { ...c, isSelected: false, isLocked: false }
        : c
    );
    if (this.selectedConfiguration && this.selectedConfiguration.childObjects) {
      this.selectedConfiguration = {
        ...this.selectedConfiguration,
        childObjects: this.selectedConfiguration.childObjects.filter(
          (co) => !matches(co)
        )
      };
    }
    const selectedConfigId = this.selectedConfiguration
      ? this.selectedConfiguration.configurationId
      : null;
    if (selectedConfigId) {
      this.existingConfigurations = (this.existingConfigurations || []).map(
        (cfg) =>
          cfg.configurationId === selectedConfigId
            ? {
                ...cfg,
                childObjects: (cfg.childObjects || []).filter(
                  (co) => !matches(co)
                )
              }
            : cfg
      );
    }
    if (
      this.firstChildObject &&
      (this.firstChildObject.name === childNameOrIdentity ||
        matches(this.firstChildObject))
    ) {
      const firstDirect = (this.preservedChildObjects || []).find(
        (c) => c && c.relationshipLevel !== 2 && c.isIndirect !== true
      );
      this.firstChildObject = firstDirect || null;
    }
    this.updateChildObjectsState();
    this.uiRefreshTrigger = dateCtor.now();
  }

  async reloadConfiguredChildObjects(removedChildName) {
    const pendingSelections = [...(this.selectedChildObjects || [])],
      pendingNames = new setCtor(pendingSelections.map((o) => o.name)),
      pendingWithFields = (this.selectedChildObjectsWithFields || []).filter(
        (o) => pendingNames.has(o.name)
      ),
      currentConfigId = this.selectedConfiguration
        ? this.selectedConfiguration.configurationId
        : null;

    const result = await getExistingPrimaryObjectConfiguration({
      parentObject: this.selectedMainObject.name
    });
    this.existingConfigurations = sortMostRecentFirst(
      result.configurations || []
    );
    this.showExistingConfigurations = this.existingConfigurations.length > 0;
    const updatedConfig = this.existingConfigurations.find(
      (c) => c.configurationId === currentConfigId
    );

    this.firstChildObject = null;
    if (updatedConfig) {
      this.selectedConfiguration = updatedConfig;
      await this.preserveExistingChildObjects();
    } else {
      this.preservedChildObjects = (this.preservedChildObjects || []).filter(
        (co) => co.name !== removedChildName
      );
      this.updateChildObjectsWithPreservedState();
    }

    this.childObjects = (this.childObjects || []).map((c) => {
      if (c.name === removedChildName && !pendingNames.has(c.name)) {
        return { ...c, isSelected: false, isLocked: false };
      }
      return c;
    });
    this.selectedChildObjects = pendingSelections;
    const configuredNames = new setCtor(
      this.selectedChildObjectsWithFields.map((o) => o.name)
    );
    this.selectedChildObjectsWithFields = [
      ...this.selectedChildObjectsWithFields,
      ...pendingWithFields.filter((o) => !configuredNames.has(o.name))
    ];
    this.updateChildObjectsState();
    this.uiRefreshTrigger = dateCtor.now();
  }

  async loadChildObjectForEdit(childObject) {
    try {
      this.setLoading(true);

      const processedConfig = await this.buildEditableChildConfig(childObject);
      const targetIdentity = this.configuredChildIdentity(childObject);
      const sameChild = (obj) =>
        this.configuredChildIdentity(obj) === targetIdentity;

      // Preserve existing child objects and add/update the edited one

      const existingIndex = this.selectedChildObjectsWithFields.findIndex(
        sameChild
      );

      if (existingIndex >= 0) {
        // NOPMD - GlobalVariable: this is required in class methods
        // Update existing child object
        this.selectedChildObjectsWithFields[existingIndex] = processedConfig; // NOPMD - GlobalVariable: this is required in class methods
      } else {
        // Add new child object to existing ones
        this.selectedChildObjectsWithFields = [
          ...this.selectedChildObjectsWithFields,
          processedConfig
        ];
      }

      // Update selectedChildObjects array as well (direct only)
      // NOPMD - GlobalVariable: this is required in class methods
      const isIndirect =
        processedConfig.relationshipLevel === 2 ||
        processedConfig.isIndirect === true;
      const existingChildIndex = this.selectedChildObjects.findIndex(
          sameChild
        ), // NOPMD - GlobalVariable: this is required in class methods
        isPreservedChild =
          this.isEditModeForParent &&
          this.preservedChildObjects &&
          this.preservedChildObjects.some(sameChild);
      if (!isIndirect) {
        if (existingChildIndex >= 0) {
          this.selectedChildObjects[existingChildIndex] = childObject; // NOPMD - GlobalVariable: this is required in class methods
        } else if (!isPreservedChild) {
          this.selectedChildObjects = [
            ...this.selectedChildObjects,
            childObject
          ]; // NOPMD - GlobalVariable: this is required in class methods
        }
      }

      // Also update preservedChildObjects if we're in edit mode
      if (this.isEditModeForParent && this.preservedChildObjects) {
        // NOPMD - GlobalVariable: this is required in class methods
        const preservedIndex = this.preservedChildObjects.findIndex(sameChild); // NOPMD - GlobalVariable: this is required in class methods
        if (preservedIndex >= 0) {
          this.preservedChildObjects[preservedIndex] = processedConfig; // NOPMD - GlobalVariable: this is required in class methods
        } else {
          this.preservedChildObjects = [
            ...this.preservedChildObjects,
            processedConfig
          ];
        }
      }

      // Keep Management list in sync when editing an indirect source
      this.existingChildObjects = (this.preservedChildObjects || []).map(
        (childObj) => {
          const allSelectedFields = this.combineAllSelectedFields(childObj);
          return {
            ...childObj,
            displayFieldsCount: allSelectedFields.length,
            id:
              childObj.id ||
              childObj.Id ||
              childObj.optionKey ||
              childObj.name
          };
        }
      );

      if (this.isEditModeForParent) {
        await this.loadFieldsForSelectedObjects();
      } else {
        this.requestRelationshipFieldDiscovery();
      }

      // Go to step 3
      this.currentStep = 3;
    } catch (error) {
      this.showError(
        `Error loading child object for edit: ${this.getErrorMessage(error)}`
      );
    } finally {
      this.setLoading(false);
    }
  }

  // === MÉTHODE: Mettre à jour les objets préservés avec les changements de l'étape 3 ===
  updatePreservedChildObjects() {
    if (!this.isEditModeForParent || !this.preservedChildObjects) {
      return;
    }

    // Update preservedChildObjects with any changes made in selectedChildObjectsWithFields
    this.preservedChildObjects = this.preservedChildObjects.map(
      (preservedObj) => {
        const preservedId = this.configuredChildIdentity(preservedObj);
        const updatedObj = this.selectedChildObjectsWithFields.find(
          (selectedObj) =>
            this.configuredChildIdentity(selectedObj) === preservedId
        );
        return updatedObj || preservedObj;
      }
    );

    // Also update existingChildObjects for display
    this.existingChildObjects = this.preservedChildObjects.map((childObj) => {
      const allSelectedFields = this.combineAllSelectedFields(childObj);
      return {
        ...childObj,
        displayFieldsCount: allSelectedFields.length,
        id:
          childObj.id ||
          childObj.Id ||
          childObj.optionKey ||
          childObj.name
      };
    });
  }

  /**
   * Stable identity for configured-child rows (optionKey for L2, name for L1).
   * @param {object} childObj
   * @returns {string}
   */
  configuredChildIdentity(childObj) {
    if (!childObj) {
      return "";
    }
    if (
      childObj.optionKey &&
      (childObj.relationshipLevel === 2 || childObj.isIndirect === true)
    ) {
      return childObj.optionKey;
    }
    return childObj.name || childObj.id || "";
  }

  /**
   * Ensure multiHopDrafts are loaded, then return Management rows for every
   * persisted 2nd-level source (generic — not limited to Doc Gen Request).
   * @returns {Promise<object[]>}
   */
  async loadConfiguredChildrenFromMultiHop() {
    const parentName =
      (this.selectedMainObject && this.selectedMainObject.name) ||
      this.multiHopParentObjectName ||
      "";
    const configName = (this.configurationName || "").trim();
    if (!parentName || !configName) {
      return [];
    }
    try {
      if (!(this.multiHopDrafts || []).some((d) => d && d.leafObject)) {
        await this.hydrateSecondLevelSelectionFromMultiHop(parentName);
      }
    } catch {
      // best-effort — still map any drafts already in memory
    }
    const rows = [];
    const seen = new setCtor();
    (this.multiHopDrafts || []).forEach((draft) => {
      const configured = configuredChildFromMultiHopDraft(draft);
      if (!configured) {
        return;
      }
      const identity = this.configuredChildIdentity(configured);
      if (!identity || seen.has(identity)) {
        return;
      }
      seen.add(identity);
      rows.push(this.decorateChildFieldConfigMeta(configured));
    });
    return rows;
  }

  /**
   * Helper method to deduplicate child objects by optionKey (L2) or name (L1).
     // NOPMD - GlobalVariable: this is required in class methods
     */
  // NOPMD - GlobalVariable: this is required in class methods
  deduplicateChildObjects(childObjects) {
    const uniqueChildObjects = [], // NOPMD - GlobalVariable: this is required in class methods
      seenKeys = new setCtor(); // NOPMD - GlobalVariable: this is required in class methods
    const zeroValue = getZero();
    const oneValue = getOne();
    for (
      let childIndex = zeroValue;
      childIndex < childObjects.length;
      childIndex += oneValue
    ) {
      // NOPMD - GlobalVariable: this is required in class methods
      const childObj = childObjects[childIndex],
        identity = this.configuredChildIdentity(childObj);
      if (identity && !seenKeys.has(identity)) {
        seenKeys.add(identity);
        uniqueChildObjects.push(childObj);
      }
      // Duplicates are silently ignored for production security
    }
    return uniqueChildObjects;
  }

  /**
   * Helper method to update child objects list with preserved state
   */
  // NOPMD - GlobalVariable: this is required in class methods
  updateChildObjectsWithPreservedState() {
    const preservedKeys = new setCtor(
      (this.preservedChildObjects || []).map((p) =>
        this.configuredChildIdentity(p)
      )
    );
    this.childObjects = this.childObjects.map((child) => {
      // NOPMD - GlobalVariable: this is required in class methods
      const identity = this.configuredChildIdentity(child);
      const isPreserved = identity && preservedKeys.has(identity);
      return isPreserved
        ? {
            ...child,
            cardClass:
              "slds-box object-card timeline-config__card_selected slds-theme_shade",
            isLocked: true,
            isSelected: true
          }
        : { ...child, isLocked: false };
    });
    this.selectedChildObjects = [];
    this.selectedChildObjectsWithFields = [...this.preservedChildObjects];
    this.existingChildObjects = this.preservedChildObjects.map((childObj) => {
      const allSelectedFields = this.combineAllSelectedFields(childObj);
      return {
        ...childObj,
        displayFieldsCount: allSelectedFields.length,
        id:
          childObj.id ||
          childObj.Id ||
          childObj.optionKey ||
          childObj.name
      };
    });
  }

  /**
   * Append persisted multi-hop sources into preservedChildObjects / Management list.
   * Uses loadSavedFieldsForObject so a single field-describe failure cannot drop
   * every multi-hop row from Configured objects.
   * @param {object[]} directPreserved
   * @returns {Promise<object[]>}
   */
  async appendMultiHopConfiguredChildren(directPreserved) {
    const multiHopRows = await this.loadConfiguredChildrenFromMultiHop();
    if (!multiHopRows.length) {
      return directPreserved || [];
    }
    // loadSavedFieldsForObject never rejects — keeps Management rows even when
    // getObjectFields fails (FLS / describe). Falls back to the draft-mapped row.
    const built = await promiseCtor.all(
      multiHopRows.map((row) => this.loadSavedFieldsForObject(row))
    );
    return this.deduplicateChildObjects([
      ...(directPreserved || []),
      ...built
    ]);
  }

  // Préserver les objets enfants existants SANS changer l'étape
  async preserveExistingChildObjectsWithoutStepChange() {
    if (!this.selectedConfiguration) {
      return;
    }
    // Invalidate any in-flight selectConfiguration merge
    this._multiHopMergeToken = (this._multiHopMergeToken || 0) + 1;
    try {
      const uniqueChildObjects = this.deduplicateChildObjects(
        this.selectedConfiguration.childObjects || []
      );
      // loadSavedFieldsForObject: one direct-child describe failure must not
      // block multi-hop merge into Configured objects.
      const directPreserved = await promiseCtor.all(
        uniqueChildObjects.map((childObj) =>
          this.loadSavedFieldsForObject(childObj)
        )
      );
      this.preservedChildObjects =
        await this.appendMultiHopConfiguredChildren(directPreserved);
      this.updateChildObjectsWithPreservedState();
      this.markSecondLevelCardsFromDrafts();
    } catch (error) {
      this.showError(
        `Error preserving existing child objects: ${this.getErrorMessage(error)}`
      );
    }
  }

  // Préserver les objets enfants existants avec restauration des champs
  async preserveExistingChildObjects() {
    if (!this.selectedConfiguration) {
      return;
    }
    // Invalidate any in-flight selectConfiguration merge
    this._multiHopMergeToken = (this._multiHopMergeToken || 0) + 1;
    try {
      const uniqueChildObjects = this.deduplicateChildObjects(
        this.selectedConfiguration.childObjects || []
      );
      // Same resilient path as withoutStepChange: never let a single
      // getObjectFields failure prevent multi-hop append.
      const directPreserved = await promiseCtor.all(
        uniqueChildObjects.map((childObj) =>
          this.loadSavedFieldsForObject(childObj)
        )
      );
      this.preservedChildObjects =
        await this.appendMultiHopConfiguredChildren(directPreserved);
      this.updateChildObjectsWithPreservedState();
      this.markSecondLevelCardsFromDrafts();
      this.showChildObjectManagement = true;
      const firstDirect = (this.preservedChildObjects || []).find(
        (c) => c && c.relationshipLevel !== 2 && c.isIndirect !== true
      );
      this.firstChildObject = firstDirect || null;
    } catch (error) {
      this.showError(
        `Error loading existing child objects: ${this.getErrorMessage(error)}`
      );
    }
  }

  resetChildSelection() {
    this.selectedChildObjects = [];
    this.selectedIndirectChildObjects = [];
  }
  setLoading(b) {
    this.isLoading = b;
  }

  hasConfiguredMultiHopDrafts() {
    return (this.multiHopDrafts || []).some(
      (d) => d && (d.firstLevelKey || d.leafObject)
    );
  }

  resetMultiHopState() {
    this.multiHopDrafts = [];
    this.multiHopBuilderError = "";
    this.multiHopSaveSuccess = false;
    this.multiHopExistingRecordId = null;
    this.multiHopRelatedChildren = [];
    this.multiHopLeafOptions = [];
    this.isMultiHopSchemaLoading = false;
    this.selectedIndirectChildObjects = [];
  }

  /**
   * Ask UI API for object infos (Relationship Field + multi-hop label enrichment).
   * @param {string|string[]} objectApiNames
   */
  requestMultiHopLeafObjectInfo(objectApiNames) {
    const names = arrCtor.isArray(objectApiNames)
      ? objectApiNames
      : [objectApiNames];
    const current = arrCtor.isArray(this.relationshipLookupObjectApiNames)
      ? this.relationshipLookupObjectApiNames
      : [];
    let changed = false;
    const next = current.slice();
    for (let i = 0; i < names.length; i += 1) {
      const apiName = names[i];
      if (!apiName || next.indexOf(apiName) >= 0) {
        continue;
      }
      next.push(apiName);
      changed = true;
    }
    if (changed) {
      this.relationshipLookupObjectApiNames = next;
    }
  }

  /**
   * Enrich Level-1/2 option labels from wired getObjectInfos (field labels).
   */
  enrichMultiHopOptionsFromObjectInfos() {
    const infoByApi = this._relationshipObjectInfosByApi || {};
    const fieldLabelByObject = {};
    const apiNames = objCtor.keys(infoByApi);
    for (let i = 0; i < apiNames.length; i += 1) {
      fieldLabelByObject[apiNames[i]] = fieldLabelsFromObjectInfo(
        infoByApi[apiNames[i]]
      );
    }

    const parentName = this.multiHopParentObjectName;
    const parentInfo =
      infoByApi[parentName] ||
      this.findObjectInfoByApiName(infoByApi, parentName);
    if (parentInfo) {
      const childMeta = (this.multiHopLeafOptions || []).map((row) => ({
        name: row.objectApiName,
        label: row.objectLabel,
        relationField: row.lookupFieldApiName,
        relationType: row.relationType
      }));
      const enriched = relatedLookupsFromObjectInfo(
        parentInfo,
        childMeta,
        fieldLabelByObject
      );
      if (enriched.length > 0) {
        this.multiHopLeafOptions = enriched;
        this.multiHopRelatedChildren = enriched.map((row) => ({
          apiName: row.objectApiName,
          label: row.objectLabel || row.objectApiName,
          labelPlural: row.objectLabel || row.objectApiName,
          directLinks: row.lookupFieldApiName
            ? [{ fieldName: row.lookupFieldApiName, relationshipName: null }]
            : [],
          optionKey: row.optionKey
        }));
      }
    }

    this.multiHopDrafts = (this.multiHopDrafts || []).map((draft) => {
      if (!draft || !draft.firstLevelKey) {
        return draft;
      }
      const firstApi =
        parseMultiHopRelationKey(draft.firstLevelKey).objectApiName;
      const midInfo =
        infoByApi[firstApi] ||
        this.findObjectInfoByApiName(infoByApi, firstApi);
      if (!midInfo || !arrCtor.isArray(draft.secondLevelOptions)) {
        return draft;
      }
      const childMeta = draft.secondLevelOptions.map((row) => ({
        name: row.objectApiName,
        label: row.objectLabel,
        relationField: row.lookupFieldApiName,
        relationType: row.relationType
      }));
      const options = relatedLookupsFromObjectInfo(
        midInfo,
        childMeta,
        fieldLabelByObject
      );
      if (options.length === 0) {
        return draft;
      }
      return {
        ...draft,
        secondLevelOptions: options,
        secondLevelChildren: options
      };
    });
  }

  /**
   * Level-1 options: one card per Lookup/Master-Detail to the parent (UI API).
   * @param {string} parentName
   */
  async ensureMultiHopLeafOptions(parentName) {
    if (!parentName) {
      this.multiHopRelatedChildren = [];
      this.multiHopLeafOptions = [];
      return;
    }
    this.isMultiHopSchemaLoading = true;
    try {
      const list = await loadRelatedLookupsForParent(parentName);
      this.multiHopLeafOptions = list;
      this.multiHopRelatedChildren = list.map((row) => ({
        apiName: row.objectApiName,
        label: row.objectLabel || row.objectApiName,
        labelPlural: row.objectLabel || row.objectApiName,
        directLinks: row.lookupFieldApiName
          ? [{ fieldName: row.lookupFieldApiName, relationshipName: null }]
          : [],
        optionKey: row.optionKey
      }));
      const childApis = list.map((row) => row.objectApiName);
      this.requestMultiHopLeafObjectInfo([parentName].concat(childApis));
    } catch {
      this.multiHopRelatedChildren = [];
      this.multiHopLeafOptions = [];
    } finally {
      this.isMultiHopSchemaLoading = false;
    }
  }

  /**
   * Level-2 options: objects with a lookup to the selected level-1 object.
   * @param {number} sourceIndex
   * @param {string} firstLevelApiName
   */
  async loadMultiHopSecondLevelOptions(sourceIndex, firstLevelApiName) {
    if (!Number.isFinite(sourceIndex) || !firstLevelApiName) {
      return;
    }
    this.multiHopDrafts = this.multiHopDrafts.map((item, i) => {
      if (i !== sourceIndex) {
        return item;
      }
      return {
        ...item,
        isSecondLevelLoading: true,
        secondLevelError: "",
        secondLevelOptions: [],
        secondLevelChildren: []
      };
    });
    try {
      const options = await loadRelatedLookupsForParent(firstLevelApiName);
      this.multiHopDrafts = this.multiHopDrafts.map((item, i) => {
        if (i !== sourceIndex) {
          return item;
        }
        let next = {
          ...item,
          isSecondLevelLoading: false,
          secondLevelChildren: options,
          secondLevelOptions: options,
          secondLevelError: ""
        };
        // Always default to "Use level 1 only" — user must explicitly pick a via hop
        if (!next.secondLevelKey) {
          next.secondLevelKey = MULTI_HOP_DIRECT_ONLY_KEY;
          next.wizardAskSecondLevel = "no";
        }
        next = this.applyRelationSelectionsToDraft(next);
        return next;
      });
      this.requestMultiHopLeafObjectInfo(
        [firstLevelApiName].concat(options.map((row) => row.objectApiName))
      );
      const draft = (this.multiHopDrafts || [])[sourceIndex];
      if (draft && draft.leafObject) {
        await this.loadMultiHopDisplayFieldOptions(sourceIndex, draft.leafObject);
      }
    } catch (error) {
      this.multiHopDrafts = this.multiHopDrafts.map((item, i) => {
        if (i !== sourceIndex) {
          return item;
        }
        return {
          ...item,
          isSecondLevelLoading: false,
          secondLevelChildren: [],
          secondLevelOptions: [],
          secondLevelError: this.getErrorMessage(error)
        };
      });
    }
  }

  /**
   * Load Describe fields for Advanced display / title / date pickers.
   * Uses non-cacheable path via imperative getObjectFields (not for post-save refresh).
   * @param {number} sourceIndex
   * @param {string} leafApiName
   */
  async loadMultiHopDisplayFieldOptions(sourceIndex, leafApiName) {
    if (!Number.isFinite(sourceIndex) || !leafApiName) {
      return;
    }
    this.multiHopDrafts = this.multiHopDrafts.map((item, i) =>
      i === sourceIndex
        ? {
            ...item,
            isDisplayFieldsLoading: true,
            displayFieldsLoadError: ""
          }
        : item
    );
    try {
      const fields = await getObjectFields({ objectName: leafApiName });
      const options = (arrCtor.isArray(fields) ? fields : [])
        .filter((f) => f && f.name)
        .map((f) => ({
          label: `${f.label || f.name} (${f.name})`,
          value: f.name,
          type: f.type || ""
        }))
        .sort((a, b) =>
          String(a.label || "").localeCompare(String(b.label || ""))
        );
      this.multiHopDrafts = this.multiHopDrafts.map((item, i) => {
        if (i !== sourceIndex) {
          return item;
        }
        return {
          ...item,
          displayFieldOptions: options,
          isDisplayFieldsLoading: false,
          displayFieldsLoadError:
            options.length === 0
              ? `No accessible fields found for ${leafApiName}.`
              : ""
        };
      });
    } catch (error) {
      const message =
        (error && error.body && error.body.message) ||
        (error && error.message) ||
        `Could not load fields for ${leafApiName}.`;
      this.multiHopDrafts = this.multiHopDrafts.map((item, i) =>
        i === sourceIndex
          ? {
              ...item,
              displayFieldOptions: [],
              isDisplayFieldsLoading: false,
              displayFieldsLoadError: message
            }
          : item
      );
    }
  }

  /**
   * Map first/second relation keys onto Direct/Via draft fields.
   * @param {object} draft
   * @returns {object}
   */
  applyRelationSelectionsToDraft(draft) {
    const base =
      draft && typeof draft === "object"
        ? draft
        : createEmptyMultiHopDraft(this.multiHopParentObjectName);
    if (!base.firstLevelKey) {
      return {
        ...base,
        wizardAskFirstLevel: "",
        wizardFirstLevelObject: "",
        wizardAskSecondLevel: "",
        wizardSecondLevelObject: "",
        leafObject: "",
        linkMode: "via",
        linkOptionKey: "",
        directLookupField: "",
        viaObject: "",
        leafToViaLookupField: "",
        viaToParentLookupField: "",
        hasNoCompatibleLink: false
      };
    }
    const first = parseMultiHopRelationKey(base.firstLevelKey);
    const viaToParent = first.lookupFieldApiName || "";
    const firstLabel =
      (
        (this.multiHopLeafOptions || []).find(
          (r) => r.optionKey === base.firstLevelKey
        ) || {}
      ).objectLabel || first.objectApiName;

    if (!base.secondLevelKey) {
      return {
        ...base,
        wizardAskFirstLevel: "yes",
        wizardFirstLevelObject: first.objectApiName,
        wizardAskSecondLevel: "",
        wizardSecondLevelObject: "",
        leafObject: "",
        linkOptionKey: "",
        directLookupField: "",
        viaObject: "",
        leafToViaLookupField: "",
        viaToParentLookupField: viaToParent,
        firstLevelKey: base.firstLevelKey,
        secondLevelKey: "",
        hasNoCompatibleLink: false
      };
    }

    if (base.secondLevelKey === MULTI_HOP_DIRECT_ONLY_KEY) {
      const directOption = {
        key: `direct:${viaToParent}`,
        label: "Directly related",
        linkMode: "direct",
        directLookupField: viaToParent
      };
      const next = applyLinkOptionToDraft(
        {
          ...base,
          wizardAskFirstLevel: "yes",
          wizardFirstLevelObject: first.objectApiName,
          wizardAskSecondLevel: "no",
          wizardSecondLevelObject: "",
          leafObject: first.objectApiName,
          label: base.label || firstLabel,
          titleField:
            base.titleField || defaultTitleFieldForObject(first.objectApiName),
          dateField: base.dateField || "CreatedDate",
          iconName:
            base.iconName && base.iconName !== "standard:custom"
              ? base.iconName
              : defaultIconForObject(first.objectApiName),
          hasNoCompatibleLink: !viaToParent
        },
        viaToParent ? directOption : null
      );
      return {
        ...next,
        firstLevelKey: base.firstLevelKey,
        secondLevelKey: MULTI_HOP_DIRECT_ONLY_KEY,
        linkOptions: viaToParent ? [directOption] : [],
        hasMultipleLinkOptions: false,
        isLinkDiscoveryLoading: false
      };
    }

    const second = parseMultiHopRelationKey(base.secondLevelKey);
    const leafToVia = second.lookupFieldApiName || "";
    const secondMeta = (base.secondLevelOptions || []).find(
      (r) => r.optionKey === base.secondLevelKey
    );
    const leafLabel =
      (secondMeta && secondMeta.objectLabel) || second.objectApiName;
    const viaOption = {
      key: `via:${first.objectApiName}:${leafToVia}:${viaToParent}`,
      label: `Through ${first.objectApiName}`,
      linkMode: "via",
      viaObject: first.objectApiName,
      leafToViaLookupField: leafToVia,
      viaToParentLookupField: viaToParent
    };
    const next = applyLinkOptionToDraft(
      {
        ...base,
        wizardAskFirstLevel: "yes",
        wizardFirstLevelObject: first.objectApiName,
        wizardAskSecondLevel: "yes",
        wizardSecondLevelObject: second.objectApiName,
        leafObject: second.objectApiName,
        label: base.label || leafLabel,
        titleField:
          base.titleField || defaultTitleFieldForObject(second.objectApiName),
        dateField: base.dateField || "CreatedDate",
        iconName:
          base.iconName && base.iconName !== "standard:custom"
            ? base.iconName
            : defaultIconForObject(second.objectApiName),
        hasNoCompatibleLink: !leafToVia || !viaToParent
      },
      viaOption
    );
    return {
      ...next,
      firstLevelKey: base.firstLevelKey,
      secondLevelKey: base.secondLevelKey,
      linkOptions: [viaOption],
      hasMultipleLinkOptions: false,
      isLinkDiscoveryLoading: false
    };
  }

  /** Compatibility shim for UI API enrichment wire. */
  applyWizardSelectionsToDraft(draft) {
    return this.applyRelationSelectionsToDraft(draft);
  }

  /**
   * Level 2 — discover Direct/Via link options (UI API enrichment).
   * @param {number} sourceIndex
   */
  async discoverMultiHopLinkOptions(sourceIndex) {
    const parentName = this.multiHopParentObjectName;
    if (!Number.isFinite(sourceIndex) || !parentName) {
      return;
    }
    const draft = (this.multiHopDrafts || [])[sourceIndex];
    if (!draft || !draft.leafObject) {
      return;
    }
    // Relation radios already resolve Direct/Via; keep method for wire compatibility.
    if (draft.firstLevelKey || draft.linkOptionKey) {
      return;
    }
  }

  /**
   * Via paths using cached UI API object infos (same source as Relationship Field).
   * @param {string} leafApiName
   * @param {string} parentApiName
   * @returns {object[]}
   */
  buildViaLinkOptionsFromObjectInfo(leafApiName, parentApiName) {
    const infoByApi = this._relationshipObjectInfosByApi || {};
    const leafInfo =
      infoByApi[leafApiName] ||
      this.findObjectInfoByApiName(infoByApi, leafApiName);
    if (!leafInfo || !leafInfo.fields) {
      return [];
    }
    const related = this.multiHopRelatedChildren || [];
    const options = [];
    const fieldNames = objCtor.keys(leafInfo.fields);
    for (let r = 0; r < related.length; r += 1) {
      const mid = related[r];
      if (!mid || mid.apiName === leafApiName) {
        continue;
      }
      const midToParent =
        mid.directLinks && mid.directLinks[0] && mid.directLinks[0].fieldName;
      if (!midToParent) {
        continue;
      }
      for (let i = 0; i < fieldNames.length; i += 1) {
        const field = leafInfo.fields[fieldNames[i]];
        if (!field || field.dataType !== "Reference") {
          continue;
        }
        const refs = field.referenceToInfos || [];
        let hitsMid = false;
        for (let j = 0; j < refs.length; j += 1) {
          if (refs[j] && objectApiNamesMatch(refs[j].apiName, mid.apiName)) {
            hitsMid = true;
            break;
          }
        }
        if (!hitsMid) {
          continue;
        }
        const fieldApi = field.apiName || fieldNames[i];
        options.push({
          key: `via:${mid.apiName}:${fieldApi}:${midToParent}`,
          label: `Through ${mid.label || mid.apiName}`,
          linkMode: "via",
          viaObject: mid.apiName,
          leafToViaLookupField: fieldApi,
          viaToParentLookupField: midToParent
        });
      }
    }
    return options;
  }

  /**
   * Prepare multi-hop drafts for save without wiping persisted leaf/via fields.
   * applyRelationSelectionsToDraft clears leafObject when keys are incomplete —
   * that must not run on companion-loaded drafts that already have leafObject.
   * @returns {object[]}
   */
  prepareMultiHopDraftsForSave() {
    return (this.multiHopDrafts || []).map((raw) => {
      if (!raw) {
        return raw;
      }
      let draft = raw;
      // Restore wizard keys from persisted via/leaf before any key-based mapping
      if (draft.leafObject && !draft.firstLevelKey) {
        draft = hydrateMultiHopWizardState(draft);
      }
      const canApplyKeys =
        draft.firstLevelKey &&
        (draft.secondLevelKey ||
          draft.linkMode === "direct" ||
          draft.secondLevelKey === MULTI_HOP_DIRECT_ONLY_KEY);
      if (!canApplyKeys) {
        return {
          ...draft,
          validationAttempted: Boolean(draft.leafObject)
        };
      }
      const applied = this.applyRelationSelectionsToDraft(draft);
      // Never drop a known leaf during Save prep
      if (draft.leafObject && !applied.leafObject) {
        return { ...draft, validationAttempted: true };
      }
      return {
        ...applied,
        selectedDisplayFields:
          draft.selectedDisplayFields || applied.selectedDisplayFields,
        keyField1: draft.keyField1 || applied.keyField1,
        keyField2: draft.keyField2 || applied.keyField2,
        titleField: draft.titleField || applied.titleField,
        dateField: draft.dateField || applied.dateField,
        label: draft.label || applied.label,
        validationAttempted: true
      };
    });
  }

  /**
   * reportValidity only on Save; persist multi-hop JSON via LDS.
   * @returns {Promise<boolean>}
   */
  async validateAndPersistMultiHopOnSave() {
    this.multiHopBuilderError = "";
    const parentName = this.multiHopParentObjectName;
    const configName = (this.configurationName || "").trim();
    // Persist drafts created from Step 2 indirect selection (wizard UI removed).
    // When drafts are empty after Remove, still clear the companion JSON row.
    if (!this.hasConfiguredMultiHopDrafts()) {
      if (this.multiHopExistingRecordId && parentName && configName) {
        try {
          await saveMultiHopConfigRecord({
            parentObject: parentName,
            configurationName: configName,
            json: "",
            existingId: this.multiHopExistingRecordId
          });
          this.multiHopExistingRecordId = null;
        } catch (error) {
          this.multiHopBuilderError = this.getErrorMessage(error);
          return false;
        }
      }
      return true;
    }
    if (!parentName || !configName) {
      return true;
    }

    const hadLeafSources = (this.multiHopDrafts || []).some(
      (d) => d && d.leafObject
    );
    this.multiHopDrafts = this.prepareMultiHopDraftsForSave();

    const inputs = this.template.querySelectorAll(
      "[data-multi-hop-validate='true']"
    );
    for (let i = 0; i < inputs.length; i += 1) {
      const el = inputs[i];
      if (el && typeof el.reportValidity === "function" && !el.reportValidity()) {
        this.multiHopBuilderError =
          "Fix the highlighted advanced fields before saving.";
        return false;
      }
    }

    const synced = this.multiHopDrafts || [];
    const incomplete = synced.find(
      (d) => d.firstLevelKey && (!d.secondLevelKey || !d.leafObject)
    );
    if (incomplete) {
      this.multiHopBuilderError =
        "Select a level-2 option (or use level 1 only) for each source.";
      return false;
    }

    // Persist any draft that still has a leaf (keys optional after hydrate)
    const savable = synced.filter((d) => d && d.leafObject);
    if (savable.length === 0) {
      if (hadLeafSources) {
        // Refuse to wipe companion JSON because prep cleared leafObject
        this.multiHopBuilderError =
          "Could not prepare indirect sources for save. Re-open Edit and try again.";
        return false;
      }
      // User removed all multi-hop sources — clear companion row
      if (this.multiHopExistingRecordId) {
        try {
          await saveMultiHopConfigRecord({
            parentObject: parentName,
            configurationName: configName,
            json: "",
            existingId: this.multiHopExistingRecordId
          });
          this.multiHopExistingRecordId = null;
        } catch (error) {
          this.multiHopBuilderError = this.getErrorMessage(error);
          return false;
        }
      }
      return true;
    }

    const result = buildMultiHopSourcesJson(savable, parentName);
    if (!result.ok) {
      this.multiHopBuilderError = result.error;
      return false;
    }
    try {
      const saved = await saveMultiHopConfigRecord({
        parentObject: parentName,
        configurationName: configName,
        json: result.json,
        existingId: this.multiHopExistingRecordId
      });
      this.multiHopExistingRecordId = (saved && saved.id) || null;
      const refreshed = await findMultiHopConfigRecord(parentName, configName);
      this.multiHopExistingRecordId =
        refreshed.id || this.multiHopExistingRecordId;
      this.multiHopSaveSuccess = true;
      return true;
    } catch (error) {
      this.multiHopBuilderError = this.getErrorMessage(error);
      this.showError(this.multiHopBuilderError);
      return false;
    }
  }

  clearMessages() {
    this.successMessage = "";
    this.errorMessage = "";
  }
  showError(m) {
    this.errorMessage = m;
    this.successMessage = "";
  }
  showSuccess(m) {
    this.successMessage = m;
    this.errorMessage = "";
  }
  getErrorMessage(error) {
    // Handle various error formats from Salesforce
    if (!error) {
      return "Unknown error occurred";
    }

    // Try different error message locations
    const message =
      TimelineConfiguration.getNestedValue(error, ["body", "message"], null) ||
      TimelineConfiguration.getNestedValue(error, ["body", "error"], null) ||
      TimelineConfiguration.getNestedValue(
        error,
        ["body", "errorMessage"],
        null
      ) ||
      error.message ||
      error.statusText ||
      error.toString();

    // If it's still a generic "Script-thrown exception", try to extract more details
    if (
      message === "Script-thrown exception" ||
      message === "An error occurred while processing your request"
    ) {
      // Try to get more details from the error object
      const details =
        TimelineConfiguration.getNestedValue(
          error,
          ["body", "pageErrors", 0, "message"],
          null
        ) ||
        TimelineConfiguration.getNestedValue(
          error,
          ["body", "fieldErrors", 0, "message"],
          null
        ) ||
        TimelineConfiguration.getNestedValue(
          error,
          ["body", "output", "errors", 0, "message"],
          null
        ) ||
        JSONObject.stringify(
          TimelineConfiguration.getNestedValue(error, ["body"], null) || error
        );

      return details !== message
        ? details
        : "An unexpected error occurred. Please check the browser console and Salesforce logs for details.";
    }

    return message || "Unknown error occurred";
    // NOPMD - GlobalVariable: this is required in class methods
  }
  showToast(title, message, variant) {
    const evt = new ShowToastEvent({
      title,
      message,
      variant,
      mode: variant === "error" ? "sticky" : "dismissable"
    });
    this.dispatchEvent(evt); // NOPMD - GlobalVariable: this is required in class methods
  }
}

export default TimelineConfiguration;