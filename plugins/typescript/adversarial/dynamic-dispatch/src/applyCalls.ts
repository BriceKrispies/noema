// No setup changes survive an export. Every positive oracle includes another
// observation such as identity, an effect trace, a descriptor or a completion.
export function inheritedArrayLike() {
  const log = {s: ""};
  const receiver = {n: 3};
  const args = {
    get length() {
      log.s += (this as unknown) === args ? "l" : "!";
      return 2;
    },
    get 0() {
      log.s += "a";
      receiver.n = 4;
      return 6;
    }
  };
  const proto = {get 1() {log.s += (this as unknown) === args ? "b" : "!";return 7;}};
  Reflect.setPrototypeOf(args, proto);
  function f(this: typeof receiver, a: number, b: number) {
    log.s += this === receiver && this.n === 4 ? "f" : "!";
    return a * 10 + b;
  }
  const v = f.apply(receiver, args as unknown as [number, number]);
  return v === 67 && log.s === "labf";
}

export function arrayLikeLengthOnce() {
  const log = {s: ""};
  const length = {valueOf() {log.s += "v"; return 2.8;}};
  const args = {
    get length() {log.s += "l"; return length;},
    get 0() {
      log.s += "a";
      Object.defineProperty(args, "length", {value: 0});
      Object.defineProperty(args, "1", {value: 7});
      return 6;
    },
    get 1() {log.s += "!"; return 0;},
    get 2() {log.s += "!"; return 0;},
    get [Symbol.iterator]() {log.s += "!"; throw 9;}
  };
  const v = Reflect.apply((x: number, y: number) => {log.s += "f";return x * 10 + y;},
    null, args as unknown as [number, number]);
  return v === 67 && log.s === "lvaf";
}

export function deletedIndexIsUndefined() {
  const log = {s: ""};
  const args = [1, 2, 3];
  Object.defineProperty(args, "0", {get() {log.s += "a"; delete args[1]; return 1;}});
  const f = (...xs: (number | undefined)[]) => {
    log.s += "f";
    return xs.length === 3 && xs[0] === 1 && xs[1] === undefined && xs[2] === 3;
  };
  return f.apply(null, args) && log.s === "af" && !(1 in args);
}

export function coercionAbortsBeforeIndices() {
  const marker = {};
  const log = {s: ""};
  const len = {[Symbol.toPrimitive](hint: string) {
    log.s += hint === "number" ? "n" : "!";
    throw marker;
  }};
  const args = {get length() {log.s += "l"; return len;}, get 0() {log.s += "!";return 1;}};
  try {
    Reflect.apply(() => {log.s += "!";}, null, args as unknown as []);
    return false;
  } catch (e) {
    return e === marker && log.s === "ln";
  }
}

export function abruptIndexPreservesEffects() {
  const log = {s: ""};
  const marker = Symbol("thrown");
  const args = {length: 3, get 0() {log.s += "a"; return 1;},
    get 1() {log.s += "b"; throw marker;}, get 2() {log.s += "!";return 3;}};
  const f = (..._xs: number[]) => {log.s += "!";};
  try {
    f.apply(null, args as unknown as number[]);
    return false;
  } catch (e) {
    return e === marker && log.s === "ab";
  }
}

export function negativeLengthAndEmpty() {
  const log = {s:""};
  const args = {get length() {log.s += "l";return -2;}, get 0() {log.s += "!";return 3;}};
  const f = (...xs: unknown[]) => {log.s += "f";return xs.length;};
  const n = Reflect.apply(f, null, args as unknown as unknown[]);
  return n === 0 && log.s === "lf";
}

export function functionApplyNullAndMissing() {
  const log = {s: ""};
  const f = function(this: unknown, ...xs: unknown[]) {
    log.s += this === null ? "n" : this === undefined ? "u" : "!";
    return xs.length;
  };
  const a = f.apply(null, null as unknown as []);
  const b = f.apply(undefined);
  return a === 0 && b === 0 && log.s === "nu";
}

export function reflectRejectsNull() {
  const log = {s: ""};
  try {
    Reflect.apply(() => {log.s += "!";}, null, (log.s += "a", null as unknown as []));
    return false;
  } catch (e) {
    return e instanceof TypeError && log.s === "a";
  }
}

export function primitiveArrayLike() {
  const log = {s: ""};
  const f = (_x: string) => {log.s += "!";};
  try {
    f.apply(null, (log.s += "a", "x" as unknown as [string]));
    return false;
  } catch (e) {
    return e instanceof TypeError && log.s === "a";
  }
}

export function symbolArrayLike() {
  const log = {s: ""};
  const f = () => {log.s += "!";};
  try {
    Reflect.apply(f, null, (log.s += "a", Symbol("list") as unknown as []));
    return false;
  } catch (e) {
    return e instanceof TypeError && log.s === "a";
  }
}

export function callabilityPrecedesLength() {
  const log = {s: ""};
  const args = {get length(): number {log.s += "!";throw 7;}};
  const bad = {} as unknown as () => void;
  try {
    Reflect.apply((log.s += "t", bad), (log.s += "r", null),
      (log.s += "s", args as unknown as []));
    return false;
  } catch (e) {
    return e instanceof TypeError && log.s === "trs";
  }
}

export function borrowedApplyBadReceiver() {
  const log = {s: ""};
  const args = {get length(): number {log.s += "!";throw 7;}};
  const bad = {} as unknown as Function;
  try {
    Function.prototype.apply.call(bad, (log.s += "r", null), (log.s += "s", args));
    return false;
  } catch (e) {
    return e instanceof TypeError && log.s === "rs";
  }
}

export function nonCallableProxy() {
  const log = {s:""};
  const bad = new Proxy({}, {apply() {log.s += "!";return 0;}});
  const args = {get length(): number {log.s += "!";throw 7;}};
  try {
    Reflect.apply(bad as unknown as () => void, null, (log.s += "s", args as unknown as []));
    return false;
  } catch (e) {
    return e instanceof TypeError && log.s === "s";
  }
}

export function classCallReadsListFirst() {
  class C {}
  const log = {s: ""};
  const marker = {};
  const args = {get length(): number {log.s += "l";throw marker;}};
  try {
    Reflect.apply(C as unknown as () => void, null, args as unknown as []);
    return false;
  } catch (e) {
    return e === marker && log.s === "l";
  }
}

export function classCallThenThrows() {
  class C {}
  const log = {s: ""};
  const args = {get length() {log.s += "l";return 1;}, get 0() {log.s += "x";return 7;}};
  try {
    Reflect.apply(C as unknown as (x: number) => void, null, args as unknown as [number]);
    return false;
  } catch (e) {
    return e instanceof TypeError && log.s === "lx";
  }
}

export function proxyReadsWithoutHas() {
  const log = {s:""};
  const target = {length: 2, 0: 3, 1: 4};
  const args = new Proxy(target, {
    get(t, key, r) {
      log.s += key === "length" ? "l" : key === "0" ? "a" : key === "1" ? "b" : "!";
      return Reflect.get(t, key, r);
    },
    has() {log.s += "!";return false;}
  });
  const f = (x: number, y: number) => {log.s += "f";return x * 10 + y;};
  return Reflect.apply(f, null, args as unknown as [number, number]) === 34 && log.s === "labf";
}

export function applyShadowGetter() {
  const log = {s:""};
  const receiver = {};
  const args = {get length() {log.s += "!";return 0;}};
  const f = (_: number) => {log.s += "!";return 7;};
  Object.defineProperty(f,"apply",{get() {
    log.s += "g";
    return function(this: unknown, th: unknown, list: unknown) {
      log.s += this === f && th === receiver && list === args ? "m" : "!";
      return 7;
    };
  }});
  const v = f.apply((log.s += "t", receiver), (log.s += "a", args as unknown as [number]));
  return v === 7 && log.s === "gtam";
}

export function applyCapturedBeforeArgument() {
  const log = {s:""};
  const f = (x: number) => {log.s += "f";return x;};
  function swap(): [number] {
    log.s += "a";
    Object.defineProperty(f, "apply", {value: () => {log.s += "r";return 7;}});
    return [7];
  }
  const a = f.apply(null, swap());
  const b = f.apply(null, [7]);
  return a === 7 && b === 7 && log.s === "afr";
}

export function applyOptionalMissing() {
  const log = {s:""};
  const f = () => {log.s += "!";return 7;};
  Object.defineProperty(f, "apply", {get() {log.s += "g";return undefined;}});
  const v = f.apply?.((log.s += "!", null), []);
  return v === undefined && log.s === "g";
}

export function applyBorrowedNested() {
  const log = {s:""};
  const receiver = {x: 1};
  const args = {get length() {log.s += "l";return 1;}, get 0() {log.s += "a";return 6;}};
  function f(this: typeof receiver, x: number) {
    log.s += this === receiver ? "f" : "!";
    return x + this.x;
  }
  const a = Function.prototype.apply.call(f, receiver, args);
  const b = Reflect.apply(Function.prototype.apply, f, [receiver, args]);
  return a === 7 && b === 7 && log.s === "laflaf";
}

export function reflectCapturedBeforeArgument() {
  const log = {s:""};
  const prior = Reflect.apply;
  const f = (x: number) => {log.s += "f";return x;};
  function swap(): [number] {
    log.s += "a";
    Reflect.set(Reflect, "apply", function(this: unknown) {
      log.s += this === Reflect ? "r" : "!";
      return 7;
    });
    return [7];
  }
  try {
    const a = Reflect.apply(f, null, swap());
    const b = Reflect["apply"](f, null, [7]);
    const c = prior(f, null, [7]);
    return a === 7 && b === 7 && c === 7 && log.s === "afrf";
  } finally {
    Reflect.set(Reflect, "apply", prior);
  }
}

export function reflectNamespaceReplacement() {
  const log = {s:""};
  const saved = Reflect;
  const write = Reflect.set;
  const other = {
    apply(this: unknown): number {log.s += this === other ? "a" : "!";return 7;},
    get(this: unknown): number {log.s += this === other ? "g" : "!";return 8;}
  };
  try {
    write(globalThis, "Reflect", other);
    const a = Reflect.apply(() => {log.s += "!";return 7;}, null, []);
    const b = Reflect.get({x:8}, "x");
    const c = saved.get({x:9}, "x");
    return a === 7 && b === 8 && c === 9 && log.s === "ag";
  } finally {
    write(globalThis, "Reflect", saved);
  }
}

export function reflectGlobalGetter() {
  const log = {s:""};
  const saved = Reflect;
  const other = {
    get apply(): (this: unknown) => number {
      log.s += "g";
      return function(this: unknown) {log.s += this === other ? "m" : "!";return 7;};
    }
  };
  try {
    Object.defineProperty(globalThis, "Reflect", {configurable: true,
      get() {log.s += "r";return other;}});
    const v = Reflect.apply(() => {log.s += "!";return 7;}, null, (log.s += "a", []));
    return v === 7 && log.s === "rgam";
  } finally {
    Object.defineProperty(globalThis, "Reflect", {
      value: saved, writable: true, configurable: true, enumerable: false
    });
  }
}

export function replacedLegacyMethodArity() {
  const log = {s:""};
  const saved = Reflect.get;
  const read = Reflect as unknown as {get(a: number): number};
  try {
    Reflect.set(Reflect, "get", function(this: unknown, a: number) {
      log.s += this === Reflect && a === 7 ? "g" : "!";
      return a;
    });
    return read.get((log.s += "a", 7)) === 7 && log.s === "ag";
  } finally {
    Reflect.set(Reflect, "get", saved);
  }
}

export function reflectDetachedAlias() {
  const log = {s:""};
  const original = Reflect.apply;
  try {
    Reflect.set(Reflect, "apply", function(this: unknown) {
      log.s += this === undefined ? "d" : this === Reflect ? "r" : "!";
      return 7;
    });
    const replacement = Reflect.apply;
    const f = () => {log.s += "f";return 7;};
    const a = replacement(f, null, []);
    const b = Reflect.apply(f, null, []);
    const c = original(f, null, []);
    return a === 7 && b === 7 && c === 7 && log.s === "drf";
  } finally {
    Reflect.set(Reflect, "apply", original);
  }
}

export function descriptorsOfApply() {
  const a = Object.getOwnPropertyDescriptor(Function.prototype, "apply");
  const b = Object.getOwnPropertyDescriptor(Reflect, "apply");
  return a !== undefined && b !== undefined &&
    a.value === Function.prototype.apply && b.value === Reflect.apply &&
    a.value !== b.value && a.value.length === 2 && b.value.length === 3 &&
    a.value.name === "apply" && b.value.name === "apply" &&
    a.enumerable === false && b.enumerable === false &&
    a.writable === true && b.writable === true && a.configurable === true && b.configurable === true;
}

export function callableProxyArgumentAbrupt() {
  const log = {s:""};
  const marker = {};
  const f = new Proxy(() => {log.s += "!";}, {apply() {log.s += "!";}});
  const args = {get length(): number {log.s += "l";throw marker;}};
  try {
    Reflect.apply(f, null, args as unknown as []);
    return false;
  } catch (e) {
    return e === marker && log.s === "l";
  }
}

// Diagnostic witnesses. Missing capabilities may stop native execution.
// A successful execution must observe all effects even if its result agrees.
export function callableProxySelected() {
  const log = {s:""};
  const receiver = {};
  const target = (x: number) => {log.s += "!";return x;};
  const f = new Proxy(target, {apply(t, r, xs) {
    log.s += t === target && r === receiver && xs.length === 1 && xs[0] === 7 ? "p" : "!";
    return 7;
  }});
  const args = {length: 1, get 0() {log.s += "x";return 7;}};
  return Reflect.apply(f, receiver, args as unknown as [number]) === 7 && log.s === "xp";
}

export function completeReflectKeys() {
  const keys = Reflect.ownKeys(Reflect);
  return keys.includes("apply") && keys.includes("get") &&
    keys.includes("construct") && keys.includes(Symbol.toStringTag);
}

export function mathApplyPrototypeOverride() {
  const log = {s:""};
  const proto = Function.prototype;
  const saved = proto.apply;
  try {
    Reflect.set(proto, "apply", function(this: unknown) {
      log.s += this === Math.min ? "m" : "!";
      return 7;
    });
    const v = Math.min.apply(null, (log.s += "a", [7]));
    return v === 7 && log.s === "am";
  } finally {
    Reflect.set(proto, "apply", saved);
  }
}
