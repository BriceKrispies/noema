// Array methods over values at their edges: reduce with and without an initial value, flat and flatMap with nested and
// scalar results, Set with SameValueZero, includes, join with nested and nullish elements, map with an index, and
// filter with truthiness. One exported function per edge or combination.

/** reduce without an initial value: a sum over one element is that element (-0 stays -0); over none it is a refusal. */
export function reduceNoInitSum(xs: number[]): number {
  return xs.reduce((a, b) => a + b);
}

/** reduce with an initial zero: a single negative zero plus zero is +0, and infinities that cancel give NaN. */
export function reduceWithInitSum(xs: number[]): number {
  return xs.reduce((a, b) => a + b, 0);
}

/** reduce that concatenates strings from an empty initial value: a surrogate pair built from two halves. */
export function reduceConcatUnits(xs: string[]): string {
  return xs.reduce((a, b) => a + b, "");
}

/** reduce with a product from one: a zero times an infinity is NaN, and -0 times 1 keeps the sign. */
export function reduceProductOne(xs: number[]): number {
  return xs.reduce((a, b) => a * b, 1);
}

/** flat of one level: nested arrays are spread once, a deeper array stays, and null and NaN are kept. */
export function flatOneLevel(xs: any[]): any[] {
  return xs.flat();
}

/** flatMap that returns a two-element array per element: a negative zero element gives a negative zero partner. */
export function flatMapPairs(xs: number[]): number[] {
  return xs.flatMap((x) => [x, -x]);
}

/** flatMap that returns scalars: a string result is not spread, a number is kept as it is. */
export function flatMapScalars(xs: any[]): any[] {
  return xs.flatMap((x) => x);
}

/** A Set built from numbers: NaN is one element, and 0 and -0 are one element (SameValueZero). */
export function setSizeSameValueZero(xs: number[]): number {
  return new Set(xs).size;
}

/** Set membership of a signed zero or a NaN against a set built from the other zero or from NaN. */
export function setHasSignedZero(xs: number[], x: number): boolean {
  return new Set(xs).has(x);
}

/** includes uses SameValueZero: NaN is found, and -0 matches 0 in either direction. */
export function includesNaNZero(xs: number[], x: number): boolean {
  return xs.includes(x);
}

/** join with nested arrays and nullish elements: a null or an undefined element is the empty string. */
export function joinNestedNulls(xs: any[]): string {
  return xs.join(";");
}

/** map with the index as the second argument, where the element is a negative zero at index 0. */
export function mapWithIndexSum(xs: number[]): number[] {
  return xs.map((x, i) => x + i);
}

/** filter(Boolean): zeros, NaN, the empty string, null and undefined are removed; "0" and [] are kept. */
export function filterFalsyEdges(xs: any[]): any[] {
  return xs.filter(Boolean);
}

/** filter with a callback that returns the element: a NaN and a negative zero are removed as falsy. */
export function filterPredicateNaN(xs: number[]): number[] {
  return xs.filter((x) => x);
}
