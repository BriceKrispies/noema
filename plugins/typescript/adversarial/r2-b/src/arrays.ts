// Array methods that translate: includes, join, filter, reduce, map with index, flat, flatMap and string concatenation.

/** includes uses SameValueZero: NaN is found, and -0 matches 0. */
export function includesSameValueZero(xs: number[], x: number): boolean[] {
  return [xs.includes(x), xs.includes(0)];
}

/** join renders null and undefined elements as empty text and keeps the separator. */
export function joinNullish(xs: (number | string | null | undefined)[]): string {
  return xs.join("-");
}

/** filter(Boolean) drops 0, empty text, NaN, null and undefined, and keeps every other element. */
export function filterTruthy(xs: (number | string | null | undefined)[]): (number | string | null | undefined)[] {
  return xs.filter(Boolean);
}

/** reduce without an initial value folds from the first element. */
export function reduceNoInit(xs: number[]): number {
  return xs.reduce((a, b) => a - b);
}

/** reduce with an initial value returns it for an empty array. */
export function reduceWithInit(xs: number[], init: number): number {
  return xs.reduce((a, b) => a * 10 + b, init);
}

/** map passes the index as the second argument of the callback. */
export function mapWithIndex(xs: number[]): number[] {
  return xs.map((x, i) => x * 10 + i);
}

/** flat removes one level only; empty inner arrays contribute nothing. */
export function flatDeep(xs: number[][]): number[] {
  return xs.flat();
}

/** flatMap concatenates the arrays returned by the callback; an empty array drops the element. */
export function flatMapFilter(xs: number[]): number[] {
  return xs.flatMap((x) => (x > 0 ? [x] : []));
}

/** Concatenating an array into a string uses its elements' text, and null or undefined elements are empty. */
export function concatArrayString(xs: (number | null | undefined)[], n: number): string {
  return "p" + xs + n;
}
