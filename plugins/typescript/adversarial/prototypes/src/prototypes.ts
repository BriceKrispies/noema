export function freshObjects() {
  const a = new Object();
  return a instanceof Object && a !== new Object() && !(a instanceof Function);
}

export function nullPrototype() {
  const root = Object.create(null);
  root.key = 9;
  return root.key === 9 && Reflect.getPrototypeOf(root) === null && !(root instanceof Object);
}

export function inheritedIdentity() {
  const base = {value: 1};
  const child = Object.create(base);
  base.value = 3;
  const inherited = child.value;
  child.value = 4;
  return Reflect.getPrototypeOf(child) === base && child instanceof Object &&
    inherited === 3 && child.value === 4 && base.value === 3;
}

export function noImplicitObject() {
  const base = Object.create(null);
  const child = Object.create(base);
  return child !== base && !(child instanceof Object) && Reflect.getPrototypeOf(child) === base;
}

export function inheritedBuiltin() {
  const normal = Object.create({});
  const bare = Object.create(null);
  const key = 'toString';
  return key in normal && !(key in bare) && Reflect.has(normal, key) && !Reflect.has(bare, key);
}

export function functionAncestry() {
  const fn = () => 42;
  const child = Object.create(fn);
  // Inherits from Function.prototype without having a [[Call]] slot.
  return fn instanceof Function && child instanceof Function &&
    child instanceof Object && typeof child === 'object';
}

export function arrayAncestry() {
  const base: number[] = [];
  const child = Object.create(base);
  return child instanceof Object && child instanceof Array && !Array.isArray(child);
}

export function arrayBuiltin() {
  const inherited = Object.create([]);
  const bare = Object.create(null);
  const key = 'map';
  return key in inherited && !(key in bare) &&
    Reflect.has(inherited, key) && !Reflect.has(bare, key) &&
    Reflect.has(inherited, Symbol.iterator) && !Reflect.has(bare, Symbol.iterator);
}

class Parent {}
class Child extends Parent {}
export function classAncestry() {
  const base = new Child();
  const v = Object.create(base);
  return v instanceof Child && v instanceof Parent && v instanceof Object && !(v instanceof Function);
}

export function invalidPrototype() {
  let counter = 0;
  try {
    Object.create((++counter) as any);
    return false;
  } catch (e) {
    return counter === 1 && e instanceof TypeError;
  }
}

export function symbolIsPrimitive() {
  const s: any = Symbol('s');
  if (s instanceof Object) return false;
  try {
    Object.create(s);
    return false;
  } catch (e) {
    return e instanceof TypeError;
  }
}

export function shadowed() {
  class Object {}
  class Function {}
  const value = new Object();
  return value instanceof Object && !(value instanceof Function) && !({} instanceof Object);
}

// A descriptor map cannot disappear when translating the first argument.
export function descriptorMap() {
  return Object.create(null, {x: {value: 42}}).x;
}
