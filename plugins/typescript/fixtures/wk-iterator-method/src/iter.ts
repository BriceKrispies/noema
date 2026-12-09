// Object literals with a `[Symbol.iterator]()` member and other computed method names (WG-6641): the key is evaluated,
// converted with ToPropertyKey, and the method is the property under that key.

export function countStrings(n: number): number {
  const source: Iterable<string> = {
    [Symbol.iterator](): Iterator<string> {
      let i = 0;
      return {
        next(): IteratorResult<string> {
          if (i < n) {
            i++;
            return { value: "item" + String(i), done: false };
          }
          return { value: undefined, done: true };
        },
      };
    },
  };
  let total = 0;
  for (const s of source) {
    total += s.length;
  }
  return total;
}

export function computedName(n: number): number {
  const key = "twice";
  const o = {
    [key](x: number): number {
      return x * 2;
    },
  };
  return o.twice(n) + 1;
}
