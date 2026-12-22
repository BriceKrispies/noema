// Include an async declaration in the middle of the function block.
// Only ordinary declarations should consume ordinary prototype indices.
function left() { return 11; }
async function middle() { return 12; }
function right() { return 13; }

export function modulePairs() {
  const a = left;
  const b = right;
  const m = middle;
  return a.prototype !== b.prototype &&
    a.prototype.constructor === left && b.prototype.constructor === right &&
    a === left && b === right && m === middle && a() === 11 && b() === 13;
}

export function declarationDescriptors() {
  const fn = left;
  const proto = fn.prototype;
  const p = Object.getOwnPropertyDescriptor(fn, "prototype");
  const c = Object.getOwnPropertyDescriptor(proto, "constructor");
  return p !== undefined && c !== undefined &&
    p.value === proto && p.writable === true && p.enumerable === false && p.configurable === false &&
    c.value === fn && c.writable === true && c.enumerable === false && c.configurable === true;
}

export function expressionDescriptors() {
  const fn = function identity(n: number) { return n; };
  const p = Reflect.getOwnPropertyDescriptor(fn, "prototype");
  const c = Reflect.getOwnPropertyDescriptor(fn.prototype, "constructor");
  return p !== undefined && c !== undefined && p.value === fn.prototype &&
    p.writable === true && p.enumerable === false && p.configurable === false &&
    c.value === fn && c.writable === true && c.enumerable === false && c.configurable === true;
}

export function freshPairs() {
  const make = (n: number) => function local() { return n; };
  const a = make(1);
  const b = make(2);
  return a !== b && a.prototype !== b.prototype &&
    a.prototype.constructor === a && b.prototype.constructor === b &&
    a() === 1 && b() === 2;
}

export function freshPrototypeParent() {
  const fn = function () { return 3; };
  return Reflect.getPrototypeOf(fn.prototype) === Object.prototype &&
    Reflect.getPrototypeOf(fn) === Function.prototype &&
    Reflect.getPrototypeOf(left.prototype) === Object.prototype;
}

export function deleteDistinguishesOwners() {
  const fn = function () { return 3; };
  const proto = fn.prototype;
  return !Reflect.deleteProperty(fn, "prototype") && fn.prototype === proto &&
    Reflect.deleteProperty(proto, "constructor") &&
    !Object.hasOwn(proto, "constructor") && Object.hasOwn(fn, "prototype") &&
    fn.prototype === proto;
}

export function inheritedConstructorAfterDelete() {
  const fn = function () { return 3; };
  const proto = fn.prototype;
  return Reflect.deleteProperty(proto, "constructor") && proto.constructor === Object;
}

export function constructorCanBecomeAccessor() {
  const fn = function () { return 3; };
  const proto = fn.prototype;
  const log = {s: ""};
  const installed = Reflect.defineProperty(proto, "constructor", {
    get() { log.s += this === proto ? "g" : "G"; return right; }
  });
  return installed && proto.constructor === right && log.s === "g" &&
    fn.prototype === proto && fn() === 3;
}

export function replacementDoesNotRewireOldPair() {
  const fn = function () { return 5; };
  const old = fn.prototype;
  const fresh = {constructor: right};
  return Reflect.set(fn, "prototype", fresh) && fn.prototype === fresh &&
    old.constructor === fn && fresh.constructor === right &&
    !Reflect.deleteProperty(fn, "prototype") && fn() === 5;
}

export function frozenPrototypeSlot() {
  const fn = function () { return 5; };
  const old = fn.prototype;
  return Reflect.defineProperty(fn, "prototype", {writable: false}) &&
    !Reflect.set(fn, "prototype", {}) &&
    !Reflect.defineProperty(fn, "prototype", {writable: true}) &&
    !Reflect.deleteProperty(fn, "prototype") &&
    Reflect.set(old, "constructor", right) && old.constructor === right &&
    fn.prototype === old;
}

export function noPrototypeAccessorConversion() {
  const fn = function () { return 5; };
  const old = fn.prototype;
  const log = {s: ""};
  const ok = Reflect.defineProperty(fn, "prototype", {
    get() { log.s += "g"; return {}; }
  });
  return !ok && fn.prototype === old && log.s === "";
}

export function instanceUsesCurrentPrototype() {
  const fn = function () { return 5; };
  const old = fn.prototype;
  const after = {};
  const first = Object.create(old);
  const second = Object.create(after);
  const before = first instanceof fn && !(second instanceof fn);
  return before && Reflect.set(fn, "prototype", after) &&
    !(first instanceof fn) && second instanceof fn && old.constructor === fn;
}

export function detachedPrototypeSurvives() {
  const fn = function () { return 5; };
  const old = fn.prototype;
  if (!Reflect.set(fn, "prototype", null) || fn.prototype !== null) return false;
  try { const obj = {}; obj instanceof fn; return false; }
  catch (e) { return e instanceof TypeError && old.constructor === fn; }
}

export function freshObjectsAcrossConstruction() {
  const fn = function (this: {n: number}, n: number) { this.n = n; };
  const before = fn.prototype;
  const a = Reflect.construct(fn, [1]);
  const after = {};
  if (!Reflect.set(fn, "prototype", after)) return false;
  const b = Reflect.construct(fn, [2]);
  return a !== b && Reflect.getPrototypeOf(a) === before && Reflect.getPrototypeOf(b) === after &&
    before.constructor === fn && Reflect.get(a, "n") === 1 && Reflect.get(b, "n") === 2;
}
