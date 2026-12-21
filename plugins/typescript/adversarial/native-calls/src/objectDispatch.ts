import * as shapes from "./objectDispatchBase.js";
import { Shape as DirectShape } from "./objectDispatchBase.js";

class Extended extends shapes.Shape {
  override read() { return super.read() + 1; }
}

// Two imports of one class share the constructor and the same prototype.
// A class with the same structure has a distinct prototype.
export function qualifiedConstruction() {
  const x = new shapes.Shape(7);
  return x instanceof DirectShape && !(x instanceof shapes.Twin) && x.read() === 7;
}
export function qualifiedInheritance() {
  const x = new Extended(4);
  return x instanceof shapes.Shape && x instanceof Extended && x.read() === 5;
}
export function qualifiedStatic() { return shapes.Shape.code() === 8; }
export function assertedConstructor() {
  const x = new (DirectShape as typeof shapes.Twin)(2);
  return x instanceof (shapes.Shape as typeof shapes.Twin) && !(x instanceof shapes.Twin)
    && x.read() === 2;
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

// A genuine Map can lose its prototype. A Set can gain Map.prototype
// without gaining Map's internal slots. Neither check may use the static type.
export function collectionPrototypes() {
  const map = new Map();
  const set = new Set();
  const proto = Reflect.getPrototypeOf(map);
  if (!(map instanceof Map) || !(set instanceof Set) || set instanceof Map) return false;
  Reflect.setPrototypeOf(set, proto);
  Reflect.setPrototypeOf(map, null);
  return set instanceof Map && !(set instanceof Set) && !(map instanceof Map);
}
export function collectionPrototypeMember() {
  return typeof Reflect.get(Reflect.getPrototypeOf(new Set())!, "add");
}
