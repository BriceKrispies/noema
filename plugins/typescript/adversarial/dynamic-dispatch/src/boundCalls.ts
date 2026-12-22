// Every export witnesses a mutable-realm result and its relevant effects.
export function reboundReceiver() {
  const first = {n: 2};
  const other = {n: 7};
  const log = {s: ""};
  function sum(this: {n: number}, x: number, y: number, z: number) {
    log.s += this === first ? "f" : "!";
    return this.n * 1000 + x * 100 + y * 10 + z;
  }
  const a = sum.bind(first, 3);
  const b = a.bind(other, 4);
  first.n = 8;
  return b.call(other, 5) === 8345 && log.s === "f" && a.length === 2 && b.length === 1;
}

export function boundFreshIdentity() {
  const f = (n: number) => n;
  const a = f.bind(null);
  const b = f.bind(null);
  return a !== b && a !== f && !Object.hasOwn(a, "prototype") &&
    Object.getPrototypeOf(a) === Object.getPrototypeOf(f) && a(3) === 3;
}

export function boundMetadataOrder() {
  const log = {s: ""};
  const f = (n: number) => n;
  const before = Object.getPrototypeOf(f);
  Object.defineProperty(f, "length", {get() {
    log.s += "l";
    Object.setPrototypeOf(f, null);
    Object.defineProperty(f, "name", {get() { log.s += "n"; return "changed"; }});
    return 4.9;
  }});
  const b = f.bind(null, (log.s += "a", 5));
  return log.s === "aln" && b.name === "bound changed" && b.length === 3 &&
    Object.getPrototypeOf(b) === before && b() === 5;
}

export function boundMetadataThrow() {
  const token = {};
  const log = {s: ""};
  const f = () => 2;
  Object.defineProperty(f, "length", {get() { log.s += "l"; throw token; }});
  Object.defineProperty(f, "name", {get() { log.s += "n"; return "bad"; }});
  try { f.bind(null); return false; }
  catch (e) { return e === token && log.s === "l"; }
}

export function boundNonNumericLength() {
  const log = {s: ""};
  const f = () => 1;
  Object.defineProperty(f, "length", {value: {valueOf() {log.s += "v"; return 7;}}});
  Object.defineProperty(f, "name", {value: 3});
  const b = f.bind(undefined);
  return b.name === "bound " && b.length === 0 && log.s === "";
}

export function boundInheritedLength() {
  const log = {s: ""};
  const f = () => 1;
  const proto = {bind: f.bind, get length() {log.s += "l"; return 9;}};
  Reflect.deleteProperty(f, "length");
  Object.setPrototypeOf(f, proto);
  const b = f.bind(undefined);
  return b.length === 0 && log.s === "" && Object.getPrototypeOf(b) === proto;
}

export function boundDescriptorShape() {
  const f = function foo(a: number, b: number) {return a + b;};
  const b = f.bind(undefined, 2);
  const n = Object.getOwnPropertyDescriptor(b, "name");
  const l = Object.getOwnPropertyDescriptor(b, "length");
  const keys = Reflect.ownKeys(b);
  return n !== undefined && l !== undefined && !n.writable && !n.enumerable && n.configurable === true &&
    !l.writable && !l.enumerable && l.configurable === true &&
    n.value === "bound foo" && l.value === 1 && keys.length === 2 && keys[0] === "length" && keys[1] === "name";
}

export function boundInvalidReceiver() {
  const log = {s: ""};
  const f = () => 1;
  const o = {bind: f.bind} as unknown as {bind(x: unknown): unknown};
  try { o.bind((log.s += "a", null)); return false; }
  catch (e) { return e instanceof TypeError && log.s === "a"; }
}

export function boundShadow() {
  const log = {s: ""};
  const f = (n: number) => n;
  Object.defineProperty(f, "bind", {get() {
    log.s += "g";
    return function(this: unknown) {log.s += this === f ? "s" : "!"; return () => 3;};
  }});
  const b = f.bind(null, (log.s += "a", 3));
  return b() === 3 && log.s === "gas";
}

export function boundMutableArgument() {
  const box = {n: 2};
  const f = (x: {n: number}) => x.n;
  const b = f.bind(undefined, box);
  box.n = 5;
  return b() === 5;
}

export function boundArrowIneligible() {
  const log = {s: ""};
  const f = () => { log.s += "f"; return {}; };
  const B = f.bind(null) as unknown as new (n: number) => object;
  try { new B((log.s += "a", 2)); return false; }
  catch (e) { return e instanceof TypeError && log.s === "a"; }
}

export function boundClass() {
  class C {
    n: number;
    constructor(x: number, y: number) { this.n = x * 10 + y; }
  }
  const receiver = {n: 0};
  const B = C.bind(receiver, 3);
  const o = new B(7);
  return o.n === 37 && receiver.n === 0 && o instanceof B && o instanceof C;
}

export function boundInstanceOverride() {
  const log = {s: ""};
  function F() {}
  const B = F.bind(undefined);
  Object.defineProperty(F, Symbol.hasInstance, {value: function(this: unknown, x: unknown) {
    log.s += this === F ? "f" : "!";
    return x === 1;
  }});
  return (1 as unknown as object) instanceof B && log.s === "f";
}
