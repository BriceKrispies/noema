// `instanceof Array` (WG-6641): an array value is an instance of Array; a number, an object or undefined is not.

export function isArr(x: unknown): boolean {
  return x instanceof Array;
}

export function isArrTyped(xs: number[]): boolean {
  return xs instanceof Array;
}

export function isObj(o: { n: number }): boolean {
  return o instanceof Array;
}
