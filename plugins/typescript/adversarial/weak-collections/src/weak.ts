export function mapIdentity() {
  const map = new WeakMap<object, number>();
  const key = {x: 2};
  const alias = key;
  if (map.set(key, 1) !== map || map.has({x: 2})) return false;
  key.x = 3;
  if (!map.has(alias) || map.get(alias) !== 1) return false;
  map.set(alias, 7);
  return map.get(key) === 7 && map.delete(key) && !map.delete(key) &&
    !map.has(alias) && map.get(alias) === undefined;
}

export function setIdentity() {
  const set = new WeakSet<object>();
  const key = {};
  const another = {};
  if (set.add(key) !== set || set.add(key) !== set || !set.has(key) || set.has(another)) return false;
  return set.delete(key) && !set.delete(key) && !set.has(key);
}

export function brands() {
  const m = new WeakMap<object, string>(null);
  const s = new WeakSet<object>(null);
  return m instanceof WeakMap && s instanceof WeakSet && !(m instanceof Map) &&
    !(s instanceof Set) && !(s instanceof WeakMap) && !(m instanceof WeakSet) &&
    m !== new WeakMap<object, string>();
}

export function sharedPrototypes() {
  const a = new WeakMap<object, number>();
  const b = new WeakMap<object, number>();
  const c = new WeakSet<object>();
  return Reflect.getPrototypeOf(a) === Reflect.getPrototypeOf(b) &&
    Reflect.getPrototypeOf(a) !== Reflect.getPrototypeOf(c);
}

export function distinguishMissing() {
  const map = new WeakMap<object, undefined>();
  const key = {};
  map.set(key, undefined);
  return map.has(key) && map.get(key) === undefined && !map.has({});
}

export function invalidMapKey() {
  const map = new WeakMap<object, number>();
  let effects = 0;
  try {
    map.set((++effects) as any, ++effects);
    return false;
  } catch (error) {
    return effects === 2 && error instanceof TypeError &&
      !map.delete(1 as any) && !map.has(1 as any) && map.get(1 as any) === undefined;
  }
}

export function invalidSetKey() {
  const set = new WeakSet<object>();
  try {
    set.add(null as any);
    return false;
  } catch (error) {
    return error instanceof TypeError && !set.has(null as any) && !set.delete(null as any);
  }
}

export function symbolIdentity() {
  const m = new WeakMap<object, number>();
  const a: any = Symbol('same');
  const b: any = Symbol.for('same');
  m.set(a, 3);
  try {
    m.set(b, 9);
    return false;
  } catch (error) {
    return error instanceof TypeError && m.get(a) === 3 && !m.has(b);
  }
}

export function frozenAssociation() {
  const m = new WeakMap<object, number>();
  const k = {};
  Object.freeze(m);
  m.set(k, 23);
  return m.get(k) === 23 && m.delete(k);
}

export function shadowed() {
  class WeakMap { value = 7; }
  const x = new WeakMap();
  return x instanceof WeakMap && x.value === 7;
}

// The initializer has its own iterator and close semantics.
export function fromEntries() {
  return new WeakMap<object, number>([[{}, 4]]).has({});
}

// A type assertion is not evidence for the collection's internal slots.
export function wrongBrand() {
  const m = new Map<object, number>() as unknown as WeakMap<object, number>;
  return m.has({});
}
