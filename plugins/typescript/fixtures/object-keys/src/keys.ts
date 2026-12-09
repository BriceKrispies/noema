// Object.keys, Object.values and Object.entries of an object on the heap: the own enumerable string keys in
// insertion order (the object's own keys only; a method of a literal is enumerable).

export function keysOf(o: { b: number; a: number }): string[] {
  return Object.keys(o);
}

export function valuesOf(o: { b: number; a: number }): number[] {
  return Object.values(o);
}

export function entriesOf(o: { b: number; a: number }): [string, number][] {
  return Object.entries(o);
}

export function keysLiteral(n: number): string[] {
  const o = { a: n, f(): number { return n; } };
  return Object.keys(o);
}

export function valuesLiteralGetter(n: number): number[] {
  const o = { g: 1, get h(): number { return n; } };
  return Object.values(o);
}
