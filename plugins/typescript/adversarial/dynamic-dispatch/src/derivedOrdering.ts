// Each independent export is a true witness in the mutable reference realm.
class Parent {
  n: number;
  constructor(n: number) { this.n = n; }
}
class Side {
  n: number;
  source = "side";
  constructor(n: number) { this.n = n; }
}
class Child extends Parent {
  constructor(log: {s: string}) { super((log.s += "a", 1)); }
}
class Implicit extends Parent {}
class Shape {}

export function delayedPrototype() {
  const log = {s: ""};
  const nt = new Proxy(Shape, {get(target, key) {
    log.s += key === "prototype" ? "p" : "?";
    return target.prototype;
  }});
  const o = Reflect.construct(Child, [log], nt);
  return o.n === 1 && log.s === "ap";
}

class AbruptChild extends Parent {
  constructor(source: {n: number}) { super(source.n); }
}
export function abortedSuperNoPrototype() {
  const token = {};
  const log = {s: ""};
  const nt = new Proxy(Shape, {get(target, key) {
    log.s += key === "prototype" ? "p" : "?";
    return target.prototype;
  }});
  const source = {get n(): number { log.s += "a"; throw token; }};
  try { Reflect.construct(AbruptChild, [source], nt); return false; }
  catch (e) { return e === token && log.s === "a"; }
}

export function implicitLiveSuper() {
  const old = Object.getPrototypeOf(Implicit);
  try {
    Object.setPrototypeOf(Implicit, Side);
    const x = new Implicit(4);
    return x.n === 4 && Reflect.get(x, "source") === "side";
  } finally { Object.setPrototypeOf(Implicit, old); }
}

export function explicitLiveSuper() {
  const log = {s: ""};
  const old = Object.getPrototypeOf(Child);
  try {
    Object.setPrototypeOf(Child, Side);
    const x = new Child(log);
    return x.n === 1 && log.s === "a" && Reflect.get(x, "source") === "side";
  } finally { Object.setPrototypeOf(Child, old); }
}

export function invalidLiveSuper() {
  const log = {s: ""};
  const old = Object.getPrototypeOf(Child);
  try {
    Object.setPrototypeOf(Child, () => 0);
    new Child(log);
    return false;
  } catch (e) {
    return e instanceof TypeError && log.s === "a";
  } finally { Object.setPrototypeOf(Child, old); }
}

class Check {}
export function groupedInstanceHook() {
  const log = {s: ""};
  const v = new Check();
  Object.defineProperty(Check, Symbol.hasInstance, { configurable: true,
    value: function(this: unknown, x: unknown) {
      log.s += this === Check && x === v ? "h" : "!";
      return true;
    }
  });
  try { return v instanceof (Check) && log.s === "h"; }
  finally { Reflect.deleteProperty(Check, Symbol.hasInstance); }
}

class Sink {
  constructor(log: {s: string}, n: number) {
    log.s += new.target === Sink && n === 1 ? "c" : "!";
  }
}
export function boundSpeciesCreation() {
  const log = {s: ""};
  const K = Sink.bind(null, log);
  const a = [9];
  Object.defineProperty(a, "constructor", {value: {get [Symbol.species]() {
    log.s += "s";
    return K;
  }}});
  const b = a.map(n => { log.s += "m"; return n; });
  return b[0] === 9 && log.s === "scm" && Object.getPrototypeOf(b) === Sink.prototype;
}

export function boundSpeciesSplit() {
  const log = {s: ""};
  const rx = /a/g;
  const inner = /a/gy;
  function supply(target: RegExp, flags: string) {
    log.s += target === rx && flags === "gy" ? "c" : "!";
    return inner;
  }
  const K = supply.bind(null);
  Object.defineProperty(rx, "constructor", {value: {get [Symbol.species]() {
    log.s += "s";
    return K;
  }}});
  Object.defineProperty(rx, "flags", {get() { log.s += "f"; return "g"; }});
  return rx[Symbol.split]("a", 0).length === 0 && log.s === "sfc";
}

class Named {
  tag: Function;
  constructor() { this.tag = new.target; }
}
export function reboundDistinctTarget() {
  const a = Named.bind(undefined);
  const b = a.bind(undefined);
  const x = Reflect.construct(b, [], Shape);
  const y = new b();
  return x.tag === Shape && y.tag === Named && Object.getPrototypeOf(x) === Shape.prototype;
}
