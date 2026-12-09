// `return`, `break` and `continue` inside `try` or `catch` run the `finally` block first (ECMA-262 14.15.3, 14.7, 14.8, 14.10),
// and an abrupt completion of the finally block replaces the pending one (WG-6639).

/** A `break` and a `continue` in the try block each run the finally block; the string is the order of the effects. */
export function finallyRuns(x: number): string {
  let s = "";
  for (let i = 0; i < 3; i++) {
    try {
      s += "t" + i;
      if (i === x) break;
      if (i === 1) continue;
      s += "u" + i;
    } finally {
      s += "f" + i;
    }
  }
  return s;
}

/** The returned value is computed before the finally block, which cannot change it. */
export function returnBeforeFinally(x: number): number {
  let r = x;
  try {
    return r;
  } finally {
    r = 99;
  }
}

/** A `return` in the finally block replaces the `return` of the try block, but only when it runs. */
export function finallyOverridesReturn(x: number): number {
  try {
    return x;
  } finally {
    if (x > 0) {
      return -1;
    }
  }
}

/** A `continue` in the finally block replaces the pending `break`. */
export function finallyContinueOverridesBreak(n: number): number {
  let c = 0;
  for (let i = 0; i < n; i++) {
    try {
      if (i === 2) break;
      c += 1;
    } finally {
      if (i === 2) continue;
      c += 10;
    }
  }
  return c;
}

/** Two nested `try` statements: the inner finally block runs first. The returned object is changed by both afterwards. */
export function nestedOrder(): { s: string } {
  const r = { s: "" };
  try {
    try {
      r.s += "a";
      return r;
    } finally {
      r.s += "b";
    }
  } finally {
    r.s += "c";
  }
}

/** A throw in the finally block replaces the pending `return`. */
export function throwInFinally(x: number): number {
  try {
    return x;
  } finally {
    if (x > 0) {
      throw new Error("fin");
    }
  }
}

/** A `return` out of a loop in the try block: the finally block runs, its assignment is not seen by the returned value. */
export function returnFromLoop(n: number): number {
  let acc = 0;
  try {
    for (let i = 0; i < n; i++) {
      acc += i;
      if (acc > 5) return acc;
    }
  } finally {
    acc = -1;
  }
  return acc;
}

/** `continue outer` and `break outer` leave the inner loop through the finally block of each iteration. */
export function labelled(n: number): number {
  let c = 0;
  outer: for (let i = 0; i < n; i++) {
    for (let j = 0; j < n; j++) {
      try {
        if (j === 1) continue outer;
        if (i === 2) break outer;
        c += 1;
      } finally {
        c += 100;
      }
    }
  }
  return c;
}

/** A `return` in the catch block runs the finally block too. */
export function catchReturn(x: number): { s: string } {
  const r = { s: "" };
  try {
    if (x < 0) throw new Error("neg");
    r.s += "t";
    return r;
  } catch (e) {
    r.s += "c";
    return r;
  } finally {
    r.s += "f";
  }
}

/** A `return` in the finally block swallows a throw of the try block. */
export function finallyReturnSwallows(x: number): number {
  try {
    throw new Error("x");
  } finally {
    return x;
  }
}

/** A `return` inside a `try` inside a `try` with a catch: the outer finally block runs once. */
export function returnThroughCatch(x: number): { s: string } {
  const r = { s: "" };
  try {
    try {
      if (x > 0) return r;
      r.s += "i";
    } catch (e) {
      r.s += "e";
    }
    r.s += "m";
  } finally {
    r.s += "f";
  }
  return r;
}
