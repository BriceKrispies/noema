import * as shapes from "./objectDispatchBase.js";
import { Shape as DirectShape } from "./objectDispatchBase.js";

class Extended extends shapes.Shape {
  override read() { return super.read() + 1; }
}

// Two imports of one class share the constructor and the same prototype.
// A class with the same structure has a distinct prototype.
export function qualifiedConstruction() {
  const x = new shapes.Shape(7);
  return x.read() === 7 && x instanceof DirectShape && !(x instanceof shapes.Twin);
}
export function qualifiedInheritance() {
  const x = new Extended(4);
  return x instanceof shapes.Shape && x instanceof Extended && x.read() === 5;
}
export function qualifiedStatic() { return shapes.Shape.code() === 8; }
export function assertedConstructor() {
  const x = new (DirectShape as typeof shapes.Twin)(2);
  return x.read() === 2 && x instanceof (shapes.Shape as typeof shapes.Twin)
    && !(x instanceof shapes.Twin);
}
export function qualifiedThrow() {
  const log: number[] = [];
  try { new (shapes.Shape as typeof shapes.Twin)(-log.push(1)); return false; }
  catch (value) { return value === -1 && log.length === 1; }
}

// A getter with exactly the same result type is not a namespace projection.
export function getterConstructor() {
  const holder = { get Shape() { return shapes.Twin; } };
  return new holder.Shape(4).read();
}

// Distinct intrinsic prototypes share one parent, even under a false type assertion.
export function collectionPrototypes() {
  const map = new Map();
  const set = new Set();
  const mp = Reflect.getPrototypeOf(map)!;
  const sp = Reflect.getPrototypeOf(set)!;
  const disguised = set as unknown as Map<number, number>;
  return map instanceof Map && set instanceof Set && !(disguised instanceof Map)
    && mp !== sp && sp === Reflect.getPrototypeOf(new Set())
    && Reflect.getPrototypeOf(mp) === Reflect.getPrototypeOf(sp);
}
export function collectionPrototypeMember() {
  return typeof Reflect.get(Reflect.getPrototypeOf(new Set())!, "add");
}
export function collectionBrandSize() {
  const fake = {size: 41} as unknown as Map<number, number>;
  Reflect.getPrototypeOf(fake);
  return fake.size;
}
export function collectionBrandCall() {
  const fake = new Set<number>() as unknown as Map<number, number>;
  try { return fake.get(1); } catch { return 9; }
}
export function collectionPrototypeSize() {
  const s = new Set<number>();
  Reflect.setPrototypeOf(s, null);
  return typeof s.size === "undefined" && !(s instanceof Set);
}
export function collectionPrototypeSwap() {
  const map = new Map();
  const set = new Set();
  Reflect.setPrototypeOf(set, Reflect.getPrototypeOf(map));
  Reflect.setPrototypeOf(map, null);
  return set instanceof Map && !(set instanceof Set) && !(map instanceof Map);
}
export function collectionPrototypeCall() {
  const s = new Set<number>();
  Reflect.setPrototypeOf(s, null);
  try { return s.has(1) ? 1 : 2; } catch { return 9; }
}
