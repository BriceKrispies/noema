// `pop`, `shift` and `unshift` on arrays: a module array and arrays of a function.

const q: number[] = [];

/** Leaves the queue empty, as it was. */
export function cycle(k: number): number {
  for (let i = 0; i < k; i++) {
    q.push(i + 1);
  }
  const added = q.unshift(100, 200);
  const first = q.shift();
  const last = q.pop();
  const len = q.length;
  while (q.length > 0) {
    q.pop();
  }
  return added * 10000 + (first === undefined ? -1 : first) * 100 + (last === undefined ? -1 : last) + len * 1000000;
}

export function trim(xs: number[]): number {
  const a = xs.shift();
  const b = xs.pop();
  return (a === undefined ? -1 : a) * 100 + (b === undefined ? -1 : b) * 10 + xs.length;
}

export function emptyPop(): string {
  const xs: number[] = [];
  const v = xs.pop();
  const w = xs.shift();
  return (v === undefined ? "u" : "d") + (w === undefined ? "u" : "d");
}

export function grow(xs: number[], n: number): number {
  for (let i = 0; i < n; i++) {
    xs.unshift(i);
  }
  return xs.length * 10 + (xs[0] === undefined ? -1 : xs[0]);
}
