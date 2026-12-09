// Objects: aliasing and mutation, identity comparison, frozen objects, and the Object.* static methods.

/** Aliasing: `alias` and `box` name one object, so a write through either is seen through both. */
export function aliasWriteThrough(seed: number): number[] {
  const box = { items: [] as number[], count: seed };
  const alias = box;
  alias.count = alias.count + 1;
  alias.items.push(alias.count);
  box.items.push(box.count * 10);
  return [box.count, box.items.length, ...box.items];
}

/** Object identity: `===` on two distinct arrays with equal contents, and on an array with itself. */
export function identityComparison(a: number[], b: number[]): boolean[] {
  const same = a;
  return [a === b, a === same, a.length === b.length];
}

/** Object.freeze: a write to a frozen object inside try/catch; reports whether the write was rejected. */
export function frozenWriteRejected(v: number): number[] {
  const o = Object.freeze({ x: v, y: v * 2 });
  try {
    (o as { x: number }).x = v + 1;
  } catch (e) {
    return [o.x, o.y, e instanceof TypeError ? 1 : 0];
  }
  return [o.x, o.y, 2];
}

/** Object.entries with Object.fromEntries: every value doubled, keys kept in insertion order. */
export function doubleValues(o: Record<string, number>): Record<string, number> {
  return Object.fromEntries(Object.entries(o).map(([k, v]): [string, number] => [k, v * 2]));
}

/** Object.keys with the default (string) sort: integer-like keys are listed first by the engine, then sorted. */
export function objectKeysSorted(o: Record<string, number>): string[] {
  return Object.keys(o).sort();
}

/** Object.assign: copies the own enumerable properties of two sources into a new object; the second source wins. */
export function objectAssignMerge(a: Record<string, number>, b: Record<string, number>): Record<string, number> {
  return Object.assign({}, b, a);
}
