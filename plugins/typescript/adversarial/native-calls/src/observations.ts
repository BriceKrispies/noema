// Distinguish JavaScript-visible function objects from private runtime slots.
function f() { return 1; }
function kind(g: () => number) { return typeof g === "function"; }
function isList(x: unknown) { return x instanceof Array; }
export function kindTest() { return (kind)(f); }
export function arrayTest() { return (isList)([1]); }
export function reflectCode() { return Reflect.has(f, "%code"); }
export function reflectProto() {
  return Reflect.getPrototypeOf(f) === Reflect.getPrototypeOf({});
}
export function reflectDelete() { return Reflect.deleteProperty(f, "prototype"); }

export function unaryBig() {
  let reads = 0;
  const box = { get x(): any { reads++; return 1n; } };
  try { +box.x; return false; } catch { return reads === 1; }
}
export function signedBig() {
  const x: any = 42n;
  const negative: any = -x;
  const complement: any = ~x;
  return negative === -42n && complement === -43n && Number(x) === 42;
}

// Keep a reference to the callback and mutate the source during iteration.
export function hole() {
  const pred = (_: number, i: number, a: number[]) => {
    if (i === 0) a.pop();
    return true;
  };
  return [1, 2].filter(pred).length;
}
export function mapHole() {
  const cb = (x: number, i: number, a: number[]) => {
    if (i === 0) a.pop();
    return x * 2;
  };
  const ys = [1, 2].map(cb);
  return ys.length === 2 && !(1 in ys) && ys[0] === 2;
}
export function presentUndefined() {
  const cb = (x: number | undefined) => x === undefined;
  return [1, undefined].filter(cb).length;
}

class C { x = 1; constructor() { return {x: 2}; } }
export function newResult() { return new C().x; }
class B { static m() { return 1; } }
class D extends B {}
export function staticAssign() { D.m = () => 2; return D.m(); }
class E extends Error {}
export function errForward() { return new E("boom").message; }
class Frozen { constructor() { Object.freeze(this); } }
class Child extends Frozen { x = 1; }
export function freezeNew() {
  try { new Child(); return false; } catch { return true; }
}

class Example {
  xs = [1, 2];
  inc() { return this.xs.map(x => x + 1)[0]; }
}
export function mapCase() { return new Example().inc(); }
export function mapDetached() {
  const receiver = new Example();
  const detached = receiver.inc;
  try { detached(); return false; } catch { return receiver.inc() === 2; }
}

export function sparseConversion() {
  const cb = (x: number, i: number, a: number[]) => {
    if (i === 0) a.pop();
    return x * 2;
  };
  return [1, 2].map(cb).map(String).join(",");
}

async function asyncTarget() { return 1; }
export function asyncParent() {
  const p = Reflect.getPrototypeOf(f)!;
  Reflect.set(p, "probeKey", 7);
  const value = Reflect.get(asyncTarget, "probeKey");
  Reflect.deleteProperty(p, "probeKey");
  return value === 7;
}
