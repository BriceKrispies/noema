// Records as values: key enumeration order (integer-like keys first), overwriting, and spread precedence.
// Integer-like keys are written as quoted string keys; a bare numeric key in an object literal is not translated.

/** Integer-like keys enumerate first in ascending order; the other keys follow in insertion order. */
export function recordKeyOrder(x: number, y: number): Record<string, number> {
  return { b: x, "2": y, a: 3, "1": x + y };
}

/** Assigning an existing key keeps its place; assigning a new key appends it. */
export function overwriteKeepsPosition(x: number): Record<string, number> {
  const r: Record<string, number> = { a: 1, b: x };
  r.a = 9;
  r.c = 4;
  return r;
}

/** A spread followed by a literal key: the key keeps its first position and takes the later value. */
export function spreadThenOverride(o: Record<string, number>): Record<string, number> {
  return { ...o, z: 1, a: 99 };
}

/** A literal key followed by a spread of a record holding the same key: the spread's value wins, the position stays first. */
export function explicitThenSpread(o: Record<string, number>): Record<string, number> {
  return { a: 99, ...o };
}

/** Reads of integer-like string keys, where the key may be absent. */
export function recordIndexKeys(o: Record<string, number>): number {
  return o["10"] * 100 + o["9"];
}
