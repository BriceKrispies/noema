// String methods and template/array conversions at their edges: index arguments that are NaN, negative, fractional or
// infinite, surrogate halves in the arguments, and values that convert to text when joined or interpolated.

/** slice with one argument: NaN and negative zero start at 0, a fraction truncates, a negative count counts from the
 * end. */
export function sliceStartEdges(s: string, a: number): string {
  return s.slice(a);
}

/** slice with two arguments on a string holding a surrogate pair: fractional indices truncate toward zero. */
export function sliceFractionalPair(s: string, a: number, b: number): string {
  return s.slice(a, b);
}

/** includes on a receiver and an argument that overlap: the search is by code units. */
export function includesOverlap(s: string, t: string): boolean {
  return s.includes(t);
}

/** join over numbers: each element is converted with ToString, so negative zero is "0" and NaN is "NaN". */
export function joinNumbers(xs: number[]): string {
  return xs.join(",");
}

/** join over values of mixed types: null and undefined join as empty text, true as "true". */
export function joinMixed(xs: any[]): string {
  return xs.join("-");
}

/** A template with a boolean and an undefined value: "true" and "undefined". */
export function templateBoolUndefined(b: boolean, u: any): string {
  return `${b}|${u}`;
}

/** trimEnd followed by a template: the surrogate pair stays whole and the trailing white space is gone. */
export function trimEndThenLength(s: string): number {
  return s.trimEnd().length;
}

/** startsWith on a lone surrogate and a full pair: the pair starts with the high half only when it is the prefix. */
export function startsWithHalf(s: string, t: string): boolean {
  return s.startsWith(t);
}

/** codePointAt past the end of the string is undefined, which the caller reads as -1. */
export function codePointPastEnd(s: string, i: number): number {
  const c = s.codePointAt(i);
  return c === undefined ? -1 : c;
}
