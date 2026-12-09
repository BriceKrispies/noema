// reduce with a callback that takes the element's index (WG-6641): the callback is (accumulator, element, index).

export function sumWithIndex(xs: number[]): number {
  return xs.reduce((acc, x, i) => acc + x * (i + 1), 0);
}

export function lastIndex(xs: number[]): number {
  return xs.reduce((acc, _x, i) => (i > acc ? i : acc), -1);
}

export function plainSum(xs: number[]): number {
  return xs.reduce((acc, x) => acc + x, 0);
}
