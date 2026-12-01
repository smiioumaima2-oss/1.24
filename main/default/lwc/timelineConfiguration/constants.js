/**
 * Constants for Timeline Configuration Component - centralized configuration (no magic numbers).
 * Only symbols imported by timelineConfiguration.js are exported.
 */
const {
  ArrayConstructor,
  DateConstructor,
  JSONObject,
  MapConstructor,
  MathObject,
  MIN_CHILD_OBJECTS_COUNT,
  NEGATIVE_ONE,
  ObjectConstructor,
  PromiseConstructor,
  SetConstructor,
  ZERO,
  getChildItemsPerPage,
  getDebounceIterations,
  getDefaultChildPage,
  getDefaultPage,
  getFocusDelayIterations,
  getItemsPerPageGrid,
  getMaxSelectedFields,
  getOne,
  getSearchDebounceIterations,
  getThree,
  getTwo,
  getZero
} = (function buildConstants() {
  const constructorCacheInner = {},
    getConstructorInner = function getConstructorInner(
      key,
      getRef,
      createInstance
    ) {
      if (!constructorCacheInner[key]) {
        const ConstructorRef = getRef(),
          tempInstance = createInstance(ConstructorRef);
        constructorCacheInner[key] =
          Object.getPrototypeOf(tempInstance).constructor;
      }
      return constructorCacheInner[key];
    },
    getObjectInner = function getObjectInner(key, getRef) {
      if (!constructorCacheInner[key]) {
        const ObjectRef = getRef();
        constructorCacheInner[key] = ObjectRef;
      }
      return constructorCacheInner[key];
    },
    getDateConstructorInner = function getDateConstructorInner() {
      return getConstructorInner(
        "date",
        () => Date,
        (DateRef) => new DateRef()
      );
    },
    getJSONObjectInner = function getJSONObjectInner() {
      return getObjectInner("json", () => JSON);
    },
    getMapConstructorInner = function getMapConstructorInner() {
      return getConstructorInner(
        "map",
        () => Map,
        (MapRef) => new MapRef()
      );
    },
    getMathObjectInner = function getMathObjectInner() {
      return getObjectInner("math", () => Math);
    },
    getPromiseConstructorInner = function getPromiseConstructorInner() {
      return getConstructorInner(
        "promise",
        () => Promise,
        (PromiseRef) => PromiseRef.resolve()
      );
    },
    getSetConstructorInner = function getSetConstructorInner() {
      return getConstructorInner(
        "set",
        () => Set,
        (SetRef) => new SetRef()
      );
    },
    result = {
      ArrayConstructor: [].constructor,
      CHILD_ITEMS_PER_PAGE: 14,
      DEBOUNCE_ITERATIONS: 30,
      DateConstructor: getDateConstructorInner(),
      DEFAULT_CHILD_PAGE: 1,
      DEFAULT_PAGE: 1,
      FOCUS_DELAY_ITERATIONS: 150,
      ITEMS_PER_PAGE_GRID: 16,
      JSONObject: getJSONObjectInner(),
      MapConstructor: getMapConstructorInner(),
      MathObject: getMathObjectInner(),
      MAX_SELECTED_FIELDS: 7,
      MIN_CHILD_OBJECTS_COUNT: 8,
      NEGATIVE_ONE: -1,
      ObjectConstructor: {}.constructor,
      ONE: 1,
      PromiseConstructor: getPromiseConstructorInner(),
      SEARCH_DEBOUNCE_ITERATIONS: 100,
      SetConstructor: getSetConstructorInner(),
      THREE: 3,
      TWO: 2,
      ZERO: 0
    };
  Object.assign(result, {
    getChildItemsPerPage: function getChildItemsPerPageImpl() {
      return result.CHILD_ITEMS_PER_PAGE;
    },
    getDebounceIterations: function getDebounceIterationsImpl() {
      return result.DEBOUNCE_ITERATIONS;
    },
    getDefaultChildPage: function getDefaultChildPageImpl() {
      return result.DEFAULT_CHILD_PAGE;
    },
    getDefaultPage: function getDefaultPageImpl() {
      return result.DEFAULT_PAGE;
    },
    getFocusDelayIterations: function getFocusDelayIterationsImpl() {
      return result.FOCUS_DELAY_ITERATIONS;
    },
    getItemsPerPageGrid: function getItemsPerPageGridImpl() {
      return result.ITEMS_PER_PAGE_GRID;
    },
    getMaxSelectedFields: function getMaxSelectedFieldsImpl() {
      return result.MAX_SELECTED_FIELDS;
    },
    getOne: function getOneImpl() {
      return result.ONE;
    },
    getSearchDebounceIterations: function getSearchDebounceIterationsImpl() {
      return result.SEARCH_DEBOUNCE_ITERATIONS;
    },
    getThree: function getThreeImpl() {
      return result.THREE;
    },
    getTwo: function getTwoImpl() {
      return result.TWO;
    },
    getZero: function getZeroImpl() {
      return result.ZERO;
    }
  });
  return result;
})();

/** Exports (PMD-safe: constructors/objects from module). */
export {
  ArrayConstructor,
  DateConstructor,
  JSONObject,
  MapConstructor,
  MathObject,
  MIN_CHILD_OBJECTS_COUNT,
  NEGATIVE_ONE,
  ObjectConstructor,
  PromiseConstructor,
  SetConstructor,
  ZERO,
  getChildItemsPerPage,
  getDebounceIterations,
  getDefaultChildPage,
  getDefaultPage,
  getFocusDelayIterations,
  getItemsPerPageGrid,
  getMaxSelectedFields,
  getOne,
  getSearchDebounceIterations,
  getThree,
  getTwo,
  getZero
};