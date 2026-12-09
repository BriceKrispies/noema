// Destructuring defaults, rest parameters, spreads and object spread overrides at their edges.

/** An object destructuring default applies to undefined only: null, NaN and -0 are kept. */
export function defaultOnlyUndefined(x: any): any {
  const { a = 1 } = { a: x };
  return a;
}

/** An array destructuring default applies to undefined only, so null is kept. */
export function arrayDefaultNull(x: any): any {
  const [v = 5] = [x];
  return v;
}

/** An array destructuring default on a NaN and a negative zero: neither is undefined, so both come back unchanged. */
export function defaultNaNSlot(x: number): number {
  const [v = 9] = [x];
  return v;
}

/** A rest parameter with zero or more trailing values: the count of the rest is added to the first argument. */
export function restCount(a: number, ...xs: number[]): number {
  return a + xs.length;
}

/** An array spread of an array with itself: the empty array, a negative zero and NaN are copied unit by unit. */
export function spreadTwice(xs: number[]): number[] {
  return [...xs, ...xs];
}

/** A spread of a string into an array: a surrogate pair stays one element of the string's code points. */
export function spreadStringUnits(s: string): string[] {
  return [...s];
}

/** An object spread followed by a property that overrides the spread's: an undefined override is kept as undefined. */
export function spreadOverride(v: any): any {
  const base = { a: 1, b: 2 };
  const r = { ...base, a: v };
  return r.a;
}
