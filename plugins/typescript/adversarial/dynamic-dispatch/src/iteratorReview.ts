// Each export has an independent oracle under mutable ES2022 intrinsics.
// No shared mutations or realm changes survive an export.

// If array spread snapshots indices it silently skips the throwing lookup.
export function spreadIteratorGetter() {
  const a = [[3]];
  const log = {s: ""};
  const marker = {};
  Object.defineProperty(a, Symbol.iterator, {get() {
    log.s += (this as unknown) === a ? "i" : "I";
    throw marker;
  }});
  try {
    const b = [, ...a, (log.s += "e", [4])].flat();
    return b.length < 0;
  } catch (e) {
    return e === marker && log.s === "i";
  }
}

// Deliberately yield the same elements as the underlying array.
// An index-only spread gets the numeric result right but misses both effects.
export function spreadIdenticalValues() {
  const a = [[3]];
  const log = {s: ""};
  Object.defineProperty(a, Symbol.iterator, {value: function(this: unknown) {
    log.s += this === a ? "o" : "O";
    let first = true;
    return {next() {
      log.s += "n";
      if (!first) return {done: true};
      first = false;
      return {done: false, value: a[0]};
    }};
  }});
  const b = [, ...a, , (log.s += "e", [4])].flat();
  return b.length === 2 && b[0] === 3 && b[1] === 4 && log.s === "onne";
}

export function spreadNonCallable() {
  const a = [[3]];
  const log = {s: ""};
  Object.defineProperty(a, Symbol.iterator, {value: 7});
  try {
    const b = [...a, (log.s += "e", [4])].flat();
    return b.length < 0;
  } catch (e) {
    return e instanceof TypeError && log.s === "";
  }
}

// A missing iterator on a nested array is irrelevant to the intrinsic flat.
export function noSpreadNoIterator() {
  const a = [3];
  const log = {s: ""};
  Object.defineProperty(a, Symbol.iterator, {get() { log.s += "i"; throw 17; }});
  Object.defineProperty(a, Symbol.isConcatSpreadable, {get() { log.s += "s"; throw 18; }});
  const b = [, a, , [4]].flat();
  return b.length === 2 && b[0] === 3 && b[1] === 4 && log.s === "";
}

// A frozen getter-less accessor can only be reported as undefined.
// JavaScript null is a *different* value even though it is nullish.
export function proxyNullAtGetterlessIndex() {
  const a = [9];
  const log = {s: ""};
  Object.defineProperty(a, "0", {configurable: false, set(_v: number) {}});
  const p = new Proxy(a, {get(_target, key) {
    if (key === "length") { log.s += "l"; return 1; }
    log.s += key === "0" ? "g" : "?";
    return null;
  }});
  try {
    const b = [p, (log.s += "a", [5])].flat();
    return b.length < 0;
  } catch (e) {
    return e instanceof TypeError && log.s === "alg";
  }
}

export function proxyUndefinedAtGetterlessIndex() {
  const a = [9];
  const log = {s: ""};
  Object.defineProperty(a, "0", {configurable: false, set(_v: number) {}});
  const p = new Proxy(a, {get(_target, key) {
    if (key === "length") { log.s += "l"; return 1; }
    log.s += key === "0" ? "g" : "?";
    return undefined;
  }});
  const b = [p, (log.s += "a", [5])].flat();
  return b.length === 2 && (0 in b) && b[0] === undefined && b[1] === 5 && log.s === "alg";
}

// Both outcomes can be TypeError. The proxy invariant must fail before
// evaluating the argument, unlike ordinary invocation of a null callee.
export function proxyNullBeforeArgument() {
  const a = [[7]];
  const log = {s: ""};
  Object.defineProperty(a, "flat", {configurable: false, set(_v: unknown) {}});
  const p = new Proxy(a, {get(_target, key) {
    log.s += key === "flat" ? "g" : "?";
    return null;
  }});
  try {
    p.flat((log.s += "a", 1));
    return false;
  } catch (e) {
    return e instanceof TypeError && log.s === "g";
  }
}

export function proxyConfigurableNullAfterArgument() {
  const a = [[7]];
  const log = {s: ""};
  Object.defineProperty(a, "flat", {configurable: true, set(_v: unknown) {}});
  const p = new Proxy(a, {get(_target, key) {
    log.s += key === "flat" ? "g" : "?";
    return null;
  }});
  try {
    p.flat((log.s += "a", 1));
    return false;
  } catch (e) {
    return e instanceof TypeError && log.s === "ga";
  }
}

// A symbol uses a heap identity in the model but is a primitive.
export function symbolProxyTarget() {
  const log = {s: ""};
  const target = Symbol("target") as unknown as number[];
  try {
    const p = new Proxy(target, {});
    log.s += "p";
    const b = [p].flat();
    return b.length < 0;
  } catch (e) {
    return e instanceof TypeError && log.s === "";
  }
}

export function symbolProxyHandler() {
  const log = {s: ""};
  const handler = Symbol("handler") as unknown as ProxyHandler<number[]>;
  try {
    const p = new Proxy([1], handler);
    log.s += "p";
    const b = [p].flat(0);
    return b.length < 0;
  } catch (e) {
    return e instanceof TypeError && log.s === "";
  }
}

// Distinguish a proxy has capability refusal from an inaccurate result.
// HasProperty re-enters the handler, including for the initially absent index.
export function proxyHasCreatesElement() {
  const a = [3, , 5];
  const log = {s: ""};
  const p = new Proxy(a, {has(target, key) {
    if (key === "1") { log.s += "h"; target[1] = 4; }
    return Reflect.has(target, key);
  }});
  const b = [p].flat();
  return log.s === "h" && b.length === 3 && b[0] === 3 && b[1] === 4 && b[2] === 5;
}

// Species is read after depth conversion, while the outer length is fixed
// before it. Index presence and the inherited getter are observed later.
export function depthReplacesSpecies() {
  const a = [[1], , [3]];
  const log = {s: ""};
  const proto = {get 1() { log.s += (this as unknown) === a ? "i" : "I"; return [7]; }};
  Reflect.setPrototypeOf(proto, Array.prototype);
  Reflect.setPrototypeOf(a, proto);
  const ctor = {get [Symbol.species]() {
    log.s += (this as unknown) === ctor ? "s" : "S";
    delete a[2];
    return null;
  }};
  const depth = {valueOf() {
    log.s += "d";
    a[3] = [4];
    Object.defineProperty(a, "constructor", {get() { log.s += "c"; return ctor; }});
    return 1;
  }};
  const b = a.flat(depth as unknown as number);
  return log.s === "dcsi" && b.length === 2 && b[0] === 1 && b[1] === 7;
}

export function inheritedHoleWritesOwnIndex() {
  const a = [, [8], , [9]];
  const log = {s: ""};
  const proto = {get 0() {
    log.s += (this as unknown) === a ? "i" : "I";
    delete a[1];
    a[2] = [6];
    return [5];
  }};
  Reflect.setPrototypeOf(proto, Array.prototype);
  Reflect.setPrototypeOf(a, proto);
  const b = a.flat();
  return log.s === "i" && b.length === 3 && b[0] === 5 && b[1] === 6 && b[2] === 9;
}

// The selected method must survive replacement during argument evaluation.
// A second call must see the replacement even though both return the same value.
export function savedMethodBeforeMutation() {
  const a = [[1]];
  const log = {s: ""};
  const original = a.flat;
  Object.defineProperty(a, "flat", {configurable: true, get() {
    log.s += (this as unknown) === a ? "g" : "G";
    return original;
  }});
  const b = a.flat((Object.defineProperty(a, "flat", {value: function(this: unknown) {
    log.s += this === a ? "r" : "R";
    return [1];
  }}), log.s += "a", 1));
  log.s += "b";
  const c = a.flat();
  return b[0] === 1 && c[0] === 1 && log.s === "gabr";
}

// A previously cached species identity is invalid after an element getter.
// Each invocation gets a fresh constructor lookup. Only the second one throws.
export function speciesChangedByRead() {
  const a = [[3]];
  const log = {s: ""};
  const ctor = {get [Symbol.species]() { log.s += "s"; return false; }};
  Object.defineProperty(a, "0", {get() {
    log.s += "g";
    Object.defineProperty(a, "constructor", {value: ctor});
    return [3];
  }});
  const b = a.flat();
  try {
    a.flat();
    return false;
  } catch (e) {
    return e instanceof TypeError && b[0] === 3 && log.s === "gs";
  }
}

// Iterator records retain next, avoid terminal value reads and call next
// with no arguments. Returning the same value on each path is insufficient.
export function captureNext() {
  const log = {s: ""};
  const src = [[5]];
  const it = {
    get next() {
      log.s += "g";
      let n = 0;
      return function(this: unknown, ...args: unknown[]) {
        log.s += this === it && args.length === 0 ? "n" : "x";
        if (n++ === 0) return {done:false, value:[5]};
        return {done:true, get value() {log.s += "v"; throw 9;}};
      };
    }
  };
  Object.defineProperty(src, Symbol.iterator, {value: () => it});
  const b = [...src].flat();
  return b[0] === 5 && b.length === 1 && log.s === "gnn";
}

export function liveLengthDuringSpread() {
  const log = {s: ""};
  const a = [[2],[3]];
  Object.defineProperty(a, "0", {get() {
    log.s += "a";
    a.length = 1;
    return [2];
  }});
  const b = [...a].flat();
  return b.length === 1 && b[0] === 2 && log.s === "a";
}

// Separate acquisition of the object's identity from installing the getter.
// Returning the next method twice would restart the counter.
export function captureAfterInit() {
  const log = {s: ""};
  const src = [[5]];
  const it = {};
  Object.defineProperty(it, "next", {get() {
    log.s += "g";
    let n = 0;
    return function(this: unknown, ...args: unknown[]) {
      log.s += this === it && args.length === 0 ? "n" : "x";
      if (n++ === 0 && log.s.length < 4) return {done:false, value:[5]};
      return {done:true, get value() {log.s += "v"; throw 9;}};
    };
  }});
  Object.defineProperty(src, Symbol.iterator, {value: () => it});
  const b = [...src].flat();
  return b[0] === 5 && b.length === 1 && log.s === "gnn";
}
