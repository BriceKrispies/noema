// Capture during module evaluation. Subsequent lookups of the global binding
// must not change this value or the properties addressed through it.
const captured: symbol = Symbol("seed");

export function distinctKeys() {
  const fresh: symbol = Symbol("seed");
  const alias: symbol = captured;
  const obj: Record<PropertyKey, number> = {};
  obj[alias] = 1;
  obj[fresh] = 2;
  obj["Symbol(seed)"] = 3;
  return alias === captured && fresh !== captured &&
    obj[captured] === 1 && obj[fresh] === 2 && obj["Symbol(seed)"] === 3;
}

export function registryAndWellKnown() {
  const register = Symbol.for;
  const wellKnown: symbol = Symbol.match;
  const registered: symbol = register("Symbol.match");
  const unique: symbol = Symbol("Symbol.match");
  const keys: Record<symbol, number> = {};
  keys[wellKnown] = 11;
  keys[registered] = 22;
  keys[unique] = 33;
  return Symbol["match"] === wellKnown && Symbol.for("Symbol.match") === registered &&
    keys[Symbol.match] === 11 && keys[registered] === 22 && keys[unique] === 33;
}

export function mutableGlobal() {
  const before = Symbol;
  const replacement: symbol = before("seed");
  const obj: Record<symbol, number> = { [captured]: 7 };
  try {
    Reflect.set(globalThis, "Symbol", () => replacement);
    const current: symbol = Symbol("seed");
    const fresh: symbol = before("seed");
    obj[current] = 9;
    return current === replacement && fresh !== replacement && fresh !== captured &&
      obj[captured] === 7 && obj[replacement] === 9;
  } finally {
    Reflect.set(globalThis, "Symbol", before);
  }
}

export function bindingBeforeArgument() {
  const saved = Symbol;
  const replacement: symbol = Symbol("other");
  try {
    const a: symbol = Symbol((Reflect.set(globalThis, "Symbol", () => replacement), "first"));
    const b: symbol = Symbol("second");
    return a !== replacement && b === replacement;
  } finally {
    Reflect.set(globalThis, "Symbol", saved);
  }
}

export function methodBeforeArgument() {
  const saved = Symbol.for;
  const replacement: symbol = Symbol("replacement");
  try {
    const a: symbol = Symbol.for((Reflect.set(Symbol, "for", () => replacement), "marker"));
    const b: symbol = Symbol.for("marker");
    return a === saved("marker") && a !== replacement && b === replacement;
  } finally {
    Reflect.set(Symbol, "for", saved);
  }
}

// The value returned by both methods is the same. Only the accessor trace,
// receiver and argument order distinguish the live call from a direct fold.
export function registryAccessor() {
  const saved = Symbol.for;
  const expected: symbol = saved("trace");
  const state = { trace: "" };
  try {
    Object.defineProperty(Symbol, "for", {
      configurable: true,
      get() {
        state.trace += "g";
        return function(this: unknown, key: string) {
          state.trace += this === Symbol ? "r" : "x";
          return saved(key);
        };
      },
    });
    const key: symbol = Symbol.for((state.trace += "a", "trace"));
    return key === expected && state.trace === "gar";
  } finally {
    Object.defineProperty(Symbol, "for", {
      value: saved, writable: true, enumerable: false, configurable: true,
    });
  }
}

export function symbolArgumentThrows() {
  let effects = 0;
  try {
    Symbol((++effects, captured) as unknown as string);
    return false;
  } catch (error) {
    return error instanceof TypeError && effects === 1;
  }
}

export function symbolIsNotConstructible() {
  const Ctor = Symbol as unknown as new (description: string) => object;
  let effects = 0;
  try {
    new Ctor((++effects, "seed"));
    return false;
  } catch (error) {
    return error instanceof TypeError && effects === 1;
  }
}

export function symbolPrimitiveVisibility() {
  // The implementation's internal well-known key name is never a JS property.
  const tag = (Symbol.iterator as any)["%wk"];
  return tag === undefined && !Object.hasOwn(captured as unknown as object, "description") &&
    captured.description === "seed";
}

export function descriptionGetter() {
  const descriptor = Object.getOwnPropertyDescriptor(Symbol.prototype, "description");
  if (!descriptor) return false;
  try {
    Object.defineProperty(Symbol.prototype, "description", {
      configurable: true, get(this: unknown) { return this === captured ? "live" : "wrong"; },
    });
    return captured.description === "live";
  } finally {
    Object.defineProperty(Symbol.prototype, "description", descriptor);
  }
}
