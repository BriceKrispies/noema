// Strict ES2022. Each export isolates mutations. Successful observations
// include order, identity or descriptor checks alongside the result.
export function mapLengthBeforeSpecies() {
  const a = [1, 2, 3];
  const log = {s: ""};
  const ctor = { get [Symbol.species](): null {
    log.s += (this as unknown) === ctor ? "s" : "S";
    a.length = 1;
    return null;
  }};
  Object.defineProperty(a, "constructor", { get() {
    log.s += (this as unknown) === a ? "c" : "C"; return ctor;
  }});
  const out = a.map((x,i,src) => { log.s += src === a && i === 0 ? "m" : "M"; return x; });
  return out.length === 3 && out[0] === 1 && !(1 in out) && !(2 in out) && log.s === "csm";
}

export function filterNestedSpecies() {
  const a = [2, 3];
  const log = {s: ""};
  Object.defineProperty(a, "constructor", {get() {
    log.s += "c"; return undefined;
  }});
  const b = a.filter((v,i,src) => {
    log.s += src === a ? "f" : "F";
    if (i === 0) {
      const one = src.slice(0, 1);
      src[1] = one[0];
    }
    return v === 2;
  });
  return log.s === "cfcf" && b.length === 2 && b[0] === 2 && b[1] === 2;
}

export function callbackEligibility() {
  const a: number[] = [];
  const log = {s: ""};
  Object.defineProperty(a, "constructor", {get() { log.s += "c"; return undefined; }});
  const nonfunction = 7 as unknown as (x: number) => number;
  try {
    a.map((log.s += "a", nonfunction));
    return false;
  } catch (e) {
    return e instanceof TypeError && log.s === "a";
  }
}

export function sliceConversion() {
  const a = [3, 4, 5];
  const log = {s: ""};
  const start = {valueOf() { log.s += "v"; a[3] = 6; return -2; }};
  const end = {valueOf() { log.s += "e"; delete a[1]; return 4; }};
  Object.defineProperty(a, "constructor", {get() { log.s += "c"; return undefined; }});
  const b = a.slice(start as unknown as number, end as unknown as number);
  return b.length === 2 && !(0 in b) && b[1] === 5 && log.s === "vec";
}

export function concatSpreadOrder() {
  const a = [1];
  const log = {s:""};
  const b = { get [Symbol.isConcatSpreadable]() { log.s += "b"; return true; },
    get length() { log.s += "l"; return 3; },
    get 1() { log.s += "o"; return 8; }};
  Object.defineProperty(a, "constructor", {get() { log.s += "c"; return undefined; }});
  Object.defineProperty(a, Symbol.isConcatSpreadable, {get() { log.s += "a"; return true; }});
  const out = a.concat(b as unknown as number[]);
  return out.length === 4 && !(1 in out) && out[2] === 8 && !(3 in out) && log.s === "cablo";
}

export function concatPreservesIdentity() {
  const a = [1], b = [2];
  const log = {s:""};
  Object.defineProperty(a, Symbol.isConcatSpreadable, { get() {
    log.s += "a"; Reflect.set(b, Symbol.isConcatSpreadable, false); return false;
  }});
  Object.defineProperty(b, "0", { get() { log.s += "x"; return 2; }});
  const out = a.concat(b);
  return out.length === 2 && (out[0] as unknown) === a &&
    (out[1] as unknown) === b && log.s === "a";
}

export function invalidSpecies() {
  const a = [[4]];
  const log = {s: ""};
  const ctor = {get [Symbol.species]() { log.s += "s"; return false; }};
  Object.defineProperty(a, "constructor", {get() { log.s += "c"; return ctor; }});
  Object.defineProperty(a, "0", {get() { log.s += "x"; return [4]; }});
  try {
    a.flat();
    return false;
  } catch (e) {
    return e instanceof TypeError && log.s === "cs";
  }
}

export function constructorNull() {
  const a = [4];
  const log = {s:""};
  Object.defineProperty(a, "constructor", {get() { log.s += "c"; return null; }});
  try {
    a.map(x => { log.s += "m"; return x; });
    return false;
  } catch (e) {
    return e instanceof TypeError && log.s === "c";
  }
}

export function flatNotConstructible() {
  const a = [[4]];
  const ctor = { [Symbol.species]: () => [] };
  Object.defineProperty(a, "constructor", {value: ctor});
  try {
    a.flat();
    return false;
  } catch (e) {
    return e instanceof TypeError;
  }
}

export function mapInheritedSetter() {
  const p = Array.prototype;
  const log = {s:""};
  const a = [9, 8];
  const len = p.length;
  if (Object.getOwnPropertyDescriptor(p, "1") !== undefined) return false;
  try {
    Object.defineProperty(p, "1", {configurable: true, set(_v: unknown) { log.s += "x"; }});
    const b = a.map(x => x);
    const d = Object.getOwnPropertyDescriptor(b, "1");
    return d !== undefined && d.value === 8 && d.writable === true && d.configurable === true &&
      d.enumerable === true && log.s === "";
  } finally {
    Reflect.deleteProperty(p, "1");
    p.length = len;
  }
}

export function observedElisions() {
  const x = [7];
  const a = [, ...x, , 9, ,];
  const b = a.slice(0);
  const c = b.flat();
  return b.length === 5 && !(0 in b) && b[1] === 7 && !(2 in b) && b[3] === 9 &&
    !(4 in b) && c.length === 2 && c[0] === 7 && c[1] === 9;
}

export function aliasBrandOrder() {
  const A = Array, is = A.isArray;
  const a = [1];
  const log = {s: ""};
  try {
    const ok = A.isArray((Reflect.set(A, "isArray", function(this: unknown, v: unknown) {
      log.s += this === A && v === a ? "c" : "C"; return true;
    }), log.s += "a", a));
    return ok && A.isArray(a) && is(a) && log.s === "ac";
  } finally {
    Reflect.set(A, "isArray", is);
  }
}

export function instanceofTruthiness() {
  const A = Array;
  const log = {s:""};
  const a = [1];
  try {
    Object.defineProperty(A, Symbol.hasInstance, {configurable: true, get() {
      log.s += (this as unknown) === A ? "g" : "G";
      return function(this: unknown, value: unknown) {
        log.s += this === A && value === a ? "i" : "I";
        return {};
      };
    }});
    return (log.s += "l", a) instanceof Array && log.s === "lgi";
  } finally {
    Reflect.deleteProperty(A, Symbol.hasInstance);
  }
}

export function separateBrandFromChain() {
  const a = [1], b = {};
  Reflect.setPrototypeOf(a, null);
  Reflect.setPrototypeOf(b, Array.prototype);
  return Array.isArray(a) && !(a instanceof Array) && !Array.isArray(b) && b instanceof Array;
}

export function brandDoesNotReadPrototype() {
  const log = {s:""};
  const marker = {};
  const proxy = new Proxy([2], {getPrototypeOf() { log.s += "g"; throw marker; }});
  const branded = Array.isArray(proxy);
  if (!branded || log.s !== "") return false;
  try {
    return proxy instanceof Array && false;
  } catch (e) {
    return e === marker && log.s + "!" === "g!";
  }
}

export function nonArraySpeciesIgnored() {
  const log = {s:""};
  const a = {length: 1, 0: [9], flat: Array.prototype.flat,
    get constructor(): never { log.s += "c"; throw 1; }};
  const b = a.flat();
  return b.length === 1 && (b[0] as unknown) === 9 && log.s === "";
}
