// Relational operators: the number fast path (both operands numbers) and the general path (IsLessThan on values, where
// a string pair compares by code units and any other pair converts both sides with ToNumber). Operands are typed any
// where the probe is a mixed pair, as in JavaScript code that compares whatever it receives.

/** a < b on mixed values: a string against a number converts the string. */
export function ltMixedNumeric(a: any, b: any): boolean {
  return a < b;
}

/** a <= b with null and undefined: null is 0, undefined is NaN, so only the null pairs compare true. */
export function leNullUndefined(a: any, b: any): boolean {
  return a <= b;
}

/** a > b on strings and numbers: the string pair compares by code units, the mixed pair by number. */
export function gtStringNumber(a: any, b: any): boolean {
  return a > b;
}

/** a >= b with empty strings, false and null: each converts to 0. */
export function geEmptyFalse(a: any, b: any): boolean {
  return a >= b;
}

/** a > b on the numeric fast path: both operands are numbers, NaN and signed zeros included. */
export function numGt(a: number, b: number): boolean {
  return a > b;
}

/** a >= b on the numeric fast path. */
export function numGe(a: number, b: number): boolean {
  return a >= b;
}

/** a < b on the numeric fast path with the infinities and signed zeros. */
export function numLt(a: number, b: number): boolean {
  return a < b;
}

/** a <= b on the numeric fast path. */
export function numLe(a: number, b: number): boolean {
  return a <= b;
}
