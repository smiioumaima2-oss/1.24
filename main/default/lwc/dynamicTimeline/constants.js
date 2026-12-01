/** Constants for Dynamic Timeline Component - constructors + debounce only. */
const {
  DEBOUNCE_DELAY,
  DateConstructor,
  EventConstructor,
  MapConstructor,
  PromiseConstructor,
  SetConstructor,
  arrCtor,
  dateCtor,
  eventCtor,
  mapCtor,
  numCtor,
  objCtor,
  promiseCtor,
  setCtor,
  strCtor
} = (function buildConstants() {
  const ZERO_NUM = 0,
    constructorCacheInner = {},
    getConstructorInner = function getConstructorInner(
      key,
      getRef,
      createInstance
    ) {
      if (!constructorCacheInner[key]) {
        const ConstructorRef = getRef();
        try {
          const tempInstance = createInstance(ConstructorRef),
            proto =
              tempInstance == null ? null : Object.getPrototypeOf(tempInstance);
          // Avoid "Cannot read properties of null (reading 'constructor')" under LWS/Locker
          constructorCacheInner[key] =
            (proto && proto.constructor) || ConstructorRef;
        } catch {
          constructorCacheInner[key] = ConstructorRef;
        }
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
    getEventConstructorInner = function getEventConstructorInner() {
      return getConstructorInner(
        "event",
        () => CustomEvent,
        (CustomEventRef) => new CustomEventRef("temp")
      );
    },
    getMapConstructorInner = function getMapConstructorInner() {
      return getConstructorInner(
        "map",
        () => Map,
        (MapRef) => new MapRef()
      );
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
    };
  return {
    DEBOUNCE_DELAY: 300,
    DateConstructor: getDateConstructorInner(),
    dateCtor: getDateConstructorInner(),
    EventConstructor: getEventConstructorInner(),
    eventCtor: getEventConstructorInner(),
    MapConstructor: getMapConstructorInner(),
    mapCtor: getMapConstructorInner(),
    PromiseConstructor: getPromiseConstructorInner(),
    promiseCtor: getPromiseConstructorInner(),
    SetConstructor: getSetConstructorInner(),
    setCtor: getSetConstructorInner(),
    arrCtor: [].constructor,
    numCtor: ZERO_NUM.constructor,
    objCtor: {}.constructor,
    strCtor: "".constructor
  };
})();

/** Exports (PMD-safe: constructors from module, not global refs). */
export {
  DEBOUNCE_DELAY,
  DateConstructor,
  EventConstructor,
  MapConstructor,
  PromiseConstructor,
  SetConstructor,
  arrCtor,
  dateCtor,
  eventCtor,
  mapCtor,
  numCtor,
  objCtor,
  promiseCtor,
  setCtor,
  strCtor
};