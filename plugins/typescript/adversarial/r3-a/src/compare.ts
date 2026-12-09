// Comparisons and conversions mixing objects, arrays, strings, null, undefined and numbers. The `any` annotations
// let the operators apply to the mixed operands that the checker would otherwise reject; the answers follow
// ToPrimitive, ToNumber and ToString exactly as Node evaluates them.

/** An object against a number: ToPrimitive gives "[object Object]", which is NaN, so every relation is false. */
export function objectRelationalWithNumber(n: number): boolean[] {
  const o: any = { v: n };
  return [o < n, o > n, o >= n];
}

/** An empty array converts to "" and then 0; a one-element array converts to its element's text. */
export function arrayRelational(x: number): boolean[] {
  const e: any = [];
  const a: any = [x];
  return [e < 1, e > 0, a < x + 1, a > x - 1];
}

/** A string against a number converts the string to a number; a string against a string compares text. */
export function stringVsNumberRelational(s: string, n: number): boolean[] {
  const a: any = s;
  return [a < n, a > n, a < s + "~"];
}

/** null converts to 0 in relational comparisons, so `null >= 0` holds and `null > 0` does not. */
export function nullRelational(n: number): boolean[] {
  const z: any = null;
  return [z < n, z >= n, z > n];
}

/** Booleans in arithmetic convert to 1 and 0, so `true + true + false` is 2. */
export function booleanArithmeticAny(n: number): number {
  const t: any = true;
  const f: any = false;
  return t + t + f + n;
}

/** An array in a string concatenation converts to its elements joined by commas. */
export function arrayPlusString(xs: number[]): string {
  const a: any = xs;
  return a + "!";
}

/** A template literal of an object gives "[object Object]"; the object's contents are not used. */
export function objectTemplate(x: number): string {
  const o = { v: x };
  return `${o}`;
}

/** A template literal of an array gives the elements joined by commas. */
export function arrayTemplate(xs: number[]): string {
  return `${xs}`;
}

/** Two objects with equal contents are unequal under strict equality, while an object equals itself. */
export function objectStrictWithAny(x: number): boolean[] {
  const a: any = { v: x };
  const b: any = { v: x };
  return [a === b, a === a, a !== b];
}

/** undefined converts to NaN, so every relation against a number is false, including `>=`. */
export function undefinedRelational(x: number): boolean[] {
  const u: any = undefined;
  return [u < x, u > x, u >= x];
}

/** Object.is tells -0 from +0 and treats NaN as equal to itself. */
export function objectIsSignedZero(x: number): boolean[] {
  return [Object.is(x, -0), Object.is(x, 0), Object.is(0 * x, -0)];
}

/** `includes` treats NaN as equal to NaN and -0 as equal to +0 (SameValueZero). */
export function includesNaNAndZero(x: number): boolean[] {
  const xs: number[] = [x, 0 / 0];
  return [xs.includes(0 / 0), xs.includes(0), xs.includes(x)];
}
