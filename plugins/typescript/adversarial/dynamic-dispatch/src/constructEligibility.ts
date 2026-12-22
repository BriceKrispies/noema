// Observation functions are true on the reference when the full trace agrees.
export function nestedCallableType() {
  const f = () => 1;
  const p = new Proxy(f, {});
  const q = new Proxy(p, {});
  return typeof p === "function" && typeof q === "function";
}

export function nestedConstructorType() {
  class C {}
  const p = new Proxy(new Proxy(C, {}), {});
  return typeof p === "function";
}

export function proxyArrowIneligible() {
  const log = {s: ""};
  const p = new Proxy(new Proxy(() => ({}), {}), {
    get construct() { log.s += "g"; return () => ({}); }
  });
  const K = p as unknown as new (n: number) => object;
  try {
    new K((log.s += "a", 1));
    return false;
  } catch (e) {
    return e instanceof TypeError && log.s === "a";
  }
}

export function classViaCall() {
  const log = {s: ""};
  class C { constructor() { log.s += "c"; } }
  const fn = C as unknown as (n: number) => void;
  try {
    fn.call(undefined, (log.s += "a", 1));
    return false;
  } catch (e) {
    return e instanceof TypeError && log.s === "a";
  }
}

export function constructorErrorName() {
  const K = (() => ({})) as unknown as new () => object;
  try {
    new K();
    return false;
  } catch (e) {
    return e instanceof TypeError && e.message === "K is not a constructor";
  }
}

export function ordinaryReplacementObject() {
  const marker = {};
  const K = (function() { return marker; }) as unknown as new () => object;
  return new K() === marker;
}

export function capturedLocalClass() {
  const log = {s: ""};
  class C {
    n: number;
    constructor(n: number) { log.s += "c"; this.n = n; }
  }
  const box = { get K() { log.s += "g"; return C; } };
  function arg() {
    log.s += "a";
    Object.defineProperty(box, "K", {value: () => 0});
    return 7;
  }
  const c = new box.K(arg());
  return c.n === 7 && log.s === "gac";
}

export function shadowMetadata() {
  const log = {s: ""};
  const obj = { method() { log.s += "m"; return []; } };
  const f = obj.method;
  Object.defineProperty(f, "\u0018", {value: 2});
  const a = [[2]];
  Object.defineProperty(a, "constructor", {value: {[Symbol.species]: f}});
  Object.defineProperty(a, "0", {get() {log.s += "i"; return [2];}});
  try {
    a.flat();
    return false;
  } catch (e) {
    return e instanceof TypeError && log.s === "";
  }
}

export function proxyEligibleBeforeFlags() {
  const token = {};
  const log = {s: ""};
  const r = /a/g;
  const K = new Proxy(function() {}, {
    get construct() { log.s += "g"; return () => ({}); }
  });
  Object.defineProperty(r, "constructor", {value: {[Symbol.species]: K}});
  Object.defineProperty(r, "flags", {get() { log.s += "f"; throw token; }});
  try {
    r[Symbol.matchAll]("a");
    return false;
  } catch (e) {
    return e === token && log.s === "f";
  }
}

export function symbolBodyAfterFlags() {
  const log = {s: ""};
  const r = /a/g;
  Object.defineProperty(r, "constructor", {value: {[Symbol.species]: Symbol}});
  Object.defineProperty(r, "flags", {get() { log.s += "f"; return "g"; }});
  try {
    r[Symbol.matchAll]("a");
    return false;
  } catch (e) {
    return e instanceof TypeError && log.s === "f";
  }
}
