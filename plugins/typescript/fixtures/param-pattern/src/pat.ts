// A destructuring parameter of a callback (WG-6641): each element is an array pair, and the callback binds its two
// names from it.

export function doubledPairs(pairs: [string, number][]): number {
  return pairs.map(([k, v]): number => (k.length + v) * 2).reduce((a, b) => a + b, 0);
}

export function firstOfEach(rows: number[][]): number {
  return rows.map(([first]): number => first + 1).reduce((a, b) => a + b, 0);
}
