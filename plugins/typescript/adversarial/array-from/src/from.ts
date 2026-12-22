export function unicode() {
  const values = Array.from("A\uD834\uDD1E\uD800Z\uDC00");
  return values.length === 5 && values[1] === "\uD834\uDD1E" &&
    values[2] === "\uD800" && values[3] === "Z" && values[4] === "\uDC00";
}

export function empty() {
  const first = Array.from("");
  const second = Array.from("");
  return first !== second && first.length === 0 && second.length === 0;
}

export function fresh() {
  const a = [1, 2, 3];
  const b = Array.from(a);
  b[1] = 7;
  a.push(8);
  return a !== b && a[1] === 2 && b[1] === 7 && b.length === 3;
}

export function shallow() {
  const one = {value: 1};
  const a = [one, one];
  const b = Array.from(a);
  b[0].value = 4;
  return b !== a && b[0] === b[1] && b[0] === one && one.value === 4;
}

export function ordered() {
  const s = new Set<number>();
  s.add(2);
  s.add(3);
  s.add(2);
  s.delete(2);
  s.add(2);
  const b = Array.from(s);
  s.clear();
  return b.length === 2 && b[0] === 3 && b[1] === 2;
}

export function once() {
  let calls = 0;
  const values = Array.from([++calls, ++calls]);
  return values[0] === 1 && values[1] === 2 && calls === 2;
}

export function shadowed() {
  const Array = {from(values: number[]) { return values[0] + 10; }};
  return Array.from([3]) === 13;
}

export function mapped() {
  return Array.from([1], x => x + 1);
}

export function arrayLike() {
  return Array.from({length: 2, 0: "a", 1: "b"});
}

export function forged() {
  const values = {length: 1, 0: 8} as unknown as number[];
  return Array.from(values)[0];
}

function* replacement() { yield 9; }

export function ownIterator() {
  const values = [1, 2];
  Reflect.set(values, Symbol.iterator, replacement);
  return Array.from(values)[0];
}

export function swappedPrototype() {
  const values = [8];
  Reflect.setPrototypeOf(values, null);
  return Array.from(values)[0];
}

export function livePrototype() {
  const v = {tag: 1};
  const base = {tag: 2};
  if (!Reflect.setPrototypeOf(v, base) || Reflect.getPrototypeOf(v) !== base) return false;
  if (Reflect.setPrototypeOf(base, v)) return false;
  Object.freeze(v);
  return Reflect.setPrototypeOf(v, base) && !Reflect.setPrototypeOf(v, null);
}
