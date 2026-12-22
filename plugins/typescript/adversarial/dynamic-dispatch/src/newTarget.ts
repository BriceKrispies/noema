// Captured constructors, transparent wrappers, subclass allocation and abrupt ordering.
class Base {
  readonly nt: Function;
  constructor(readonly n: number) { this.nt = new.target; }
}
class Child extends Base {}
class Alternate {}
export function directTarget() {
  const a = new Base(7);
  return a.nt === Base && a.n === 7;
}
export function derivedTarget() {
  const a = new Child(6);
  return a.nt === Child && a.n === 6 && a instanceof Base && a instanceof Child;
}
export function alternatePrototype() {
  const a = Reflect.construct(Base, [8], Alternate);
  return a.nt === Alternate && a.n === 8 && a instanceof Alternate && !(a instanceof Base);
}
export function boundNewTarget() {
  const f = Base.bind(undefined, 3);
  const a = new f();
  return a.nt === Base && a.n === 3 && a instanceof Base && a instanceof f;
}
export function boundAlternate() {
  const f = Base.bind(undefined, 9);
  const a = Reflect.construct(f, [], Alternate) as Base;
  return a.nt === Alternate && a.n === 9 && a instanceof Alternate;
}
export function throwBeforeList() {
  const log = {n:0};
  const args = {get length() { ++log.n; return 0; }};
  try { Reflect.construct(Base, args, () => 0); return false; }
  catch (e) {return e instanceof TypeError && log.n === 0;}
}
export function targetBeforeList() {
  const log = {n:0};
  const args = {get length() { ++log.n; return 0; }};
  try { Reflect.construct(() => 2, args); return false; }
  catch (e) {return e instanceof TypeError && log.n === 0;}
}
export function explicitUndefinedTarget() {
  try { Reflect.construct(Base, [3], undefined as unknown as Function); return false; }
  catch (e) {return e instanceof TypeError;}
}
export function getPrototypeThenBody() {
  const log = {s:""};
  class Init { constructor() {log.s += "i";} }
  const proto = {};
  function Target() {}
  const p = new Proxy(Target, {get(t, k) {log.s += k === "prototype" ? "p" : "x"; return proto;}});
  const a = Reflect.construct(Init, {get length() {log.s += "l"; return 0;}}, p);
  return Reflect.getPrototypeOf(a) === proto && log.s === "lpi";
}
export function proxyConstructDrop() {
  let log = {s:""};
  const p = new Proxy(Base, {construct(target, args, nt) {
    log.s += target === Base && nt === Alternate && args[0] === 8 ? "t" : "x";
    return 1 as unknown as Base;
  }});
  try {Reflect.construct(p,[8],Alternate);return false;}
  catch(e) {return e instanceof TypeError && log.s === "t";}
}
export function trapGetterThrows() {
  const token = {};
  const p = new Proxy(Base, {get construct(): never {throw token;}});
  try {Reflect.construct(p, [1]); return false;} catch(e) {return e === token;}
}
export function ordinaryPrimitiveReturn() {
  const K = function(this: {n:number}, x: number) {this.n=x;return 33;} as unknown as new(n:number)=>{n:number};
  const a = new K(23);
  return a.n === 23 && a instanceof K;
}
export function ordinaryDynamicPrototype() {
  const K = function(this: {n:number}) {this.n=1;} as unknown as new()=>{n:number};
  const proto = {};
  K.prototype = proto;
  const a = new K();
  return a.n === 1 && Reflect.getPrototypeOf(a) === proto;
}
