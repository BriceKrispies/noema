// Array.prototype.find (WG-6977): the first element the predicate answers truthy for, in order and stopping there,
// else undefined. A predicate of one, two (element, index) or three (element, index, array) parameters, a captured
// threshold, a mutated capture the predicate itself changes as it runs, and a `thisArg` an arrow ignores and a
// method of a class reads.
export function firstEven(xs: number[]): number {
  const hit = xs.find((x) => x % 2 === 0);
  return hit === undefined ? -1 : hit;
}

export function firstOver(xs: number[], limit: number): number {
  const hit = xs.find((x) => x > limit);
  return hit === undefined ? -1 : hit;
}

export function firstAt(xs: number[], at: number): number {
  const hit = xs.find((_x, i) => i >= at);
  return hit === undefined ? -1 : hit;
}

export function firstWithArray(xs: number[]): number {
  const hit = xs.find((x, _i, arr) => x + arr.length > 5);
  return hit === undefined ? -1 : hit;
}

export function firstEvenThisArg(xs: number[]): number {
  const hit = xs.find((x) => x % 2 === 0, { ignored: 1 });
  return hit === undefined ? -1 : hit;
}

// The predicate's own effects show the order and the stop: `seen` is the sum of the elements it was called on, so
// [3, 4, 20, 100] with a stop above 10 answers 3 + 4 + 20 + 20 = 47, never seeing 100.
export function sumUntilOver(xs: number[], limit: number): number {
  let seen = 0;
  const hit = xs.find((x) => {
    seen += x;
    return x > limit;
  });
  return hit === undefined ? seen : seen + hit;
}

class Over {
  limit: number;
  constructor(limit: number) {
    this.limit = limit;
  }
  pred(x: number): boolean {
    return x > this.limit;
  }
}

export function firstAbove(xs: number[], limit: number): number {
  const over = new Over(limit);
  const hit = xs.find(over.pred, over);
  return hit === undefined ? -1 : hit;
}
