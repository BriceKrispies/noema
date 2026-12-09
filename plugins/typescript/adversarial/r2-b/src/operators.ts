// Operators on the edges: negative zero, NaN, operand-valued logical operators, nullish coalescing, mixed comparison,
// typeof, and an optional parameter.

/** `%` of a negative dividend that divides evenly gives negative zero, visible through 1 / x. */
export function remainderNegativeZero(a: number, b: number): number {
  return 1 / (a % b);
}

/** NaN is not equal to itself; zero equals negative zero and is not NaN. */
export function strictEqualitySpecials(x: number): boolean[] {
  return [x === x, x === 0, x !== x];
}

/** `||` returns an operand, not a boolean: 0 and NaN fall through to the right operand. */
export function orReturnsOperand(x: number, s: string): string {
  const v = x || 7;
  return "" + v + (s || "empty");
}

/** `??` keeps 0 and empty text and replaces only null and undefined. */
export function nullishKeepsFalsy(a: number | null | undefined, s: string | null): string {
  return "" + (a ?? -1) + "|" + (s ?? "none");
}

/** A string compared with a number converts the string to a number; NaN compares false both ways. */
export function mixedComparison(s: string, n: number): boolean[] {
  const k: any = n;
  return [s < k, s > k, s <= k];
}

/** typeof of null is "object", so the nullish test must not rely on it. */
export function typeofNullish(x: number | null | undefined): string {
  return typeof x === "object" ? "obj" : typeof x;
}

/** An optional parameter is undefined when absent, and an explicit undefined takes the same path. */
export function scaleOptional(x: number, factor?: number): number {
  const f = factor === undefined ? 10 : factor;
  return x * f;
}
