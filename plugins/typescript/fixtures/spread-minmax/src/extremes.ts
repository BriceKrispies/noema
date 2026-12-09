// Math.max and Math.min of a spread array, mixed with plain arguments (ToNumber of each element, in order).

export function maxOf(xs: number[]): number {
  return Math.max(...xs);
}

export function minOf(xs: number[]): number {
  return Math.min(...xs);
}

export function maxMixed(a: number, xs: number[]): number {
  return Math.max(a, ...xs, 0);
}

export function minMixed(a: number, xs: number[]): number {
  return Math.min(a, ...xs, 0);
}
