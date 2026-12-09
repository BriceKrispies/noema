// Object rest in a destructuring pattern (WG-6634d): the rest is the record of the other own properties, in order; the
// keys of the elements before it (a renamed key by its property name) are excluded.

export function restKeys(o: { a: number; b: number; c: number }): number {
  const { a, ...rest } = o;
  return a * 100 + rest.b * 10 + rest.c;
}

export function restRenamed(o: { x: number; y: number }): number {
  const { x: p, ...rest } = o;
  return p * 10 + rest.y;
}

export function restAbsent(o: { a: number; b?: number }): number {
  const { a, ...rest } = o;
  return a + (rest.b === undefined ? 1000 : rest.b);
}
