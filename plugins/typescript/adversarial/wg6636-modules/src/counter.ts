// A counter module: a `let` that functions of the module assign. Module state persists across calls, so each function
// leaves the counter at zero when it returns (one case leaves no mark on the next).

let n = 0;

export function inc(): number {
  n++;
  return n;
}

export function add(by: number): number {
  n += by;
  return n;
}

export function preInc(): number {
  return ++n;
}

export function current(): number {
  return n;
}

export function reset(): void {
  n = 0;
}

/** Increments `k` times through `inc`, reads the count, and restores zero. */
export function countTo(k: number): number {
  for (let i = 0; i < k; i++) {
    inc();
  }
  const seen = current();
  reset();
  const after = current();
  return seen * 10 + after;
}

/** `add` and the pre-increment in one expression, then the reset. */
export function mixed(by: number): number {
  add(by);
  const p = preInc();
  const r = p * 100 + n;
  n = 0;
  return r;
}
