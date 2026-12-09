// Functions: higher-order functions, closures with mutable captured state, generators and iterators,
// overloads, and parameter defaults with rest parameters.

/** Higher-order: a generic compose that returns a new function, applied to each element. */
export function composeMapped(xs: number[]): number[] {
  const compose =
    <A, B, C>(f: (a: A) => B, g: (b: B) => C) =>
    (x: A): C =>
      g(f(x));
  const pipeline = compose((x: number) => x + 1, (y: number) => y * 2);
  return xs.map((x) => pipeline(x));
}

/** Closure with mutable captured state: `next` increments the captured `n` and returns it, `steps` times. */
export function closureMutableCapture(steps: number): number[] {
  let n = 0;
  const next = (): number => {
    n += 1;
    return n;
  };
  const out: number[] = [];
  for (let i = 0; i < steps; i++) {
    out.push(next());
  }
  return out;
}

/** Closure factory: an array of functions each closing over one element, applied to 10. */
export function makeAdders(xs: number[]): number[] {
  const adders = xs.map((x) => (y: number): number => x + y);
  return adders.map((add) => add(10));
}

/** yield* delegation: a generator that delegates to another generator twice, collected with for-of. */
export function generatorYieldStar(n: number): number[] {
  function* range(k: number): Generator<number> {
    for (let i = 0; i < k; i++) {
      yield i;
    }
  }
  function* twice(k: number): Generator<number> {
    yield* range(k);
    yield* range(k);
  }
  const out: number[] = [];
  for (const v of twice(n)) {
    out.push(v);
  }
  return out;
}

/** Custom iterable: an object with a [Symbol.iterator] method whose iterator yields `n` strings. */
export function customIterableStrings(n: number): string[] {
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
  const out: string[] = [];
  for (const s of source) {
    out.push(s);
  }
  return out;
}

/** Iterator return(): an endless iterator stopped by `break`; the count of return() calls is appended. */
export function iteratorEarlyExit(limit: number): number[] {
  const closed = { count: 0 };
  const counting: Iterable<number> = {
    [Symbol.iterator](): Iterator<number> {
      let i = 0;
      return {
        next(): IteratorResult<number> {
          i++;
          return { value: i, done: false };
        },
        return(): IteratorResult<number> {
          closed.count++;
          return { value: 0, done: true };
        },
      };
    },
  };
  const seen: number[] = [];
  for (const v of counting) {
    if (v > limit) {
      break;
    }
    seen.push(v);
  }
  seen.push(closed.count);
  return seen;
}

/** Generator return value: a generator returning a string, read through the final `next()` result. */
function* finishing(n: number): Generator<number, string, undefined> {
  yield n;
  yield n + 1;
  return "done:" + String(n);
}

export function generatorReturnValue(n: number): string {
  const g = finishing(n);
  g.next();
  g.next();
  const last = g.next();
  return last.done ? String(last.value) : "pending";
}

/** Overloads: a number or a string with an optional width; the implementation pads with '*'. */
export function formatPadded(x: number): string;
export function formatPadded(x: string, width: number): string;
export function formatPadded(x: number | string, width = 0): string {
  const text = typeof x === "number" ? String(x) : x;
  return text.padStart(width, "*");
}

/** Parameter default and rest parameter: `base` defaults to 10; the rest values are added to it. */
export function sumWithBase(base = 10, ...rest: number[]): number {
  let total = base;
  for (const r of rest) {
    total += r;
  }
  return total;
}
