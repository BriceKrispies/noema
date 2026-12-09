// Statements: loops, switch, labels, var, closures, and try/catch/finally. One construct per exported function.

/** A `do`/`while` loop, which runs its body at least once. */
export function doWhileCount(n: number): number {
  let i = 0;
  do {
    i = i + 1;
  } while (i < n);
  return i;
}

/** A `switch` with empty case labels, a fallthrough from one case into the next, and a default. */
export function switchFallthrough(x: number): string {
  let out = "";
  switch (x) {
    case 1:
    case 2:
      out = "low";
      break;
    case 3:
      out = out + "three";
    default:
      out = out + "other";
  }
  return out;
}

/** A labelled `break` out of an outer `for` loop. */
export function labelledBreak(n: number): number {
  let found = -1;
  outer: for (let i = 0; i < n; i = i + 1) {
    for (let j = 0; j < n; j = j + 1) {
      if (i * j === 6) {
        found = i * 10 + j;
        break outer;
      }
    }
  }
  return found;
}

/** A `for`-`in` loop over the keys of a record. */
export function forInKeys(o: Record<string, number>): string[] {
  const ks: string[] = [];
  for (const k in o) {
    ks.push(k);
  }
  return ks;
}

/** A `var` declaration, which is function-scoped. */
export function varBinding(n: number): number {
  var x = n;
  return x;
}

/** Closures created in a loop, each capturing the loop variable `i`. */
export function closuresOverLoopVariable(n: number): number {
  const fs: Array<() => number> = [];
  for (let i = 0; i < n; i = i + 1) {
    fs.push(() => i);
  }
  return fs.length;
}

/** A callback that captures a local which is reassigned before the callback runs. */
export function mutableCaptureInMap(xs: number[]): number[] {
  let k = 1;
  k = k + 1;
  return xs.map((x) => x + k);
}

/** A `return` inside `finally`, which replaces the value of the `try` and `catch` blocks. */
export function tryFinallyReturn(x: number): number {
  try {
    if (x < 0) {
      throw new Error("negative");
    }
    return x;
  } catch (e) {
    return 0;
  } finally {
    return -1;
  }
}

/** `catch` without a binding (optional catch binding), rethrowing a number. */
export function catchWithoutBinding(x: number): number {
  try {
    if (x < 0) {
      throw x;
    }
    return x;
  } catch {
    return -1;
  }
}

/** A rethrow from a nested `catch`, caught by the outer `try`. */
export function nestedRethrow(x: number): string {
  try {
    try {
      if (x === 0) {
        throw new RangeError("zero");
      }
      return "ok";
    } catch (e) {
      throw e;
    }
  } catch (e2) {
    return "outer:" + typeof e2;
  }
}
