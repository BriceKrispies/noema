// Iteration: `for`-`of` over arrays and strings, hand-written iterators, classes, generators and symbol keys.
// One construct per exported function.

/** `for`-`of` over an array of numbers. */
export function forOfArray(xs: number[]): number {
  let s = 0;
  for (const x of xs) {
    s = s + x;
  }
  return s;
}

/** `for`-`of` over a string: one element per code point, so a surrogate pair is one element. */
export function forOfString(s: string): string {
  let out = "";
  for (const ch of s) {
    out = out + ch;
  }
  return out;
}

/** A hand-written iterator object with a `next` method returning `{ done, value }`. */
export function handWrittenIterator(n: number): number {
  const it = {
    next(): { done: boolean; value: number } {
      return { done: false, value: n };
    },
  };
  return it.next().value;
}

/** A class declared inside a function, with a constructor parameter property and a method. */
export function classIterator(n: number): number {
  class Counter {
    constructor(readonly limit: number) {}

    total(): number {
      return this.limit * 2;
    }
  }
  return new Counter(n).total();
}

/** A generator function, which yields the numbers below `n`. */
export function* countUp(n: number): Generator<number> {
  for (let i = 0; i < n; i = i + 1) {
    yield i;
  }
}

/** A computed property key taken from the well-known symbol `Symbol.iterator`. */
export function symbolKey(): number {
  const o = { [Symbol.iterator]: 7 };
  return o[Symbol.iterator];
}
