export function own() {
  const record = {x: undefined};
  return Object.hasOwn(record, 'x') ? 1 : 0;
}
export function absent() {
  const record = {x: 1};
  return Object.hasOwn(record, 'toString') ? 1 : 0;
}
export function accessor() {
  const record = {get x(): number { throw 4; }};
  return Object.hasOwn(record, 'x') ? 1 : 0;
}
export function nonEnumerable() {
  const xs = [8];
  return Object.hasOwn(xs, 'length') ? 1 : 0;
}
export function keyEffect() {
  const record: {x?: number} = {};
  return Object.hasOwn(record, (record.x = 2, 'x')) ? 1 : 0;
}
export function nullish() {
  try {
    return Object.hasOwn(null as unknown as object, 'x') ? 0 : -1;
  } catch (e) {
    return e instanceof TypeError && e.message === 'Cannot convert undefined or null to object' ? 1 : -2;
  }
}
export function shadow() {
  const Object = {hasOwn: () => 7};
  return Object.hasOwn();
}

export function functionLength() {
  const fn = () => 1;
  return Object.hasOwn(fn, 'length');
}

export function literalPrototype() {
  const base = {__proto__: null};
  const computed = {['__proto__']: null};
  return !Object.hasOwn(base, '__proto__') && Object.hasOwn(computed, '__proto__') &&
    !(Object.create(base) instanceof Object) ? 1 : 0;
}
