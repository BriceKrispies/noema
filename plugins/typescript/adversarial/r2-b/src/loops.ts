// Control flow: loops, unlabelled break and continue, return and throw across loops, try/catch and calls.
// Each exported function probes one edge; none uses labels, switch, do-while, finally or closures.

/** An unlabelled break leaves only the inner loop; the outer loop keeps going. */
export function innerBreakOnly(n: number): number {
  let steps = 0;
  for (let i = 0; i < n; i++) {
    for (let j = 0; j < 10; j++) {
      if (j === i) break;
      steps++;
    }
  }
  return steps;
}

/** `continue` in a for loop still runs the update expression before the next test. */
export function continueRunsUpdate(n: number): number {
  let sum = 0;
  for (let i = 0; i < n; i++) {
    if (i % 2 === 1) continue;
    sum += i;
  }
  return sum;
}

/** `continue` in a while loop skips the rest of the body and re-tests the condition. */
export function whileContinueSkipsTail(xs: number[]): number[] {
  const out: number[] = [];
  let k = 0;
  while (k < xs.length) {
    const x = xs[k];
    k++;
    if (x < 0) continue;
    out.push(x * 10);
  }
  return out;
}

/** A return inside a for-of nested in a for-of ends both loops at the first match. */
export function returnFromNestedLoops(rows: number[][], target: number): number {
  let visited = 0;
  for (const row of rows) {
    for (const cell of row) {
      visited++;
      if (cell === target) return visited;
    }
  }
  return -visited;
}

/** A return inside a try block skips the statements after the try; the catch is not entered. */
export function returnInsideTry(x: number): number {
  let tag = 0;
  try {
    if (x > 0) return x + 1;
    tag = 1;
  } catch (e) {
    return -1;
  }
  return tag * 100;
}

/** A throw caught inside a loop body: the handler's continue skips the tail of that iteration only. */
export function catchInsideLoop(xs: number[]): number {
  let ok = 0;
  let bad = 0;
  for (const x of xs) {
    try {
      if (x < 0) throw x;
      ok += x;
    } catch (e) {
      bad += 1;
      continue;
    }
    ok += 1000;
  }
  return ok * 10 + bad;
}

/** A catch that throws a new value, caught by the enclosing try. */
export function rethrowToOuter(x: number): number {
  try {
    try {
      if (x > 0) throw x;
      return 0;
    } catch (e) {
      throw (e as number) * 2;
    }
  } catch (f) {
    return (f as number) + 1;
  }
}

/** A break inside a catch inside a loop: the loop ends and the sum up to that point is returned. */
export function breakFromCatch(xs: number[]): number {
  let total = 0;
  for (let i = 0; i < xs.length; i++) {
    try {
      if (xs[i] === 0) throw xs[i];
      total += xs[i];
    } catch (e) {
      break;
    }
  }
  return total;
}

/** for-of over a string walks code points, so an astral character is one element. */
export function codePointsBeforeStop(s: string, stop: string): number {
  let n = 0;
  for (const ch of s) {
    if (ch === stop) break;
    n++;
  }
  return n;
}

/** A let declared in a loop body starts again on every iteration. */
export function bodyLocalIsFresh(xs: number[]): number[] {
  const out: number[] = [];
  for (const x of xs) {
    let seen = -1;
    if (x > 0) seen = x;
    out.push(seen);
  }
  return out;
}

/** A variable assigned on one branch only keeps its initial value on the other branch. */
export function assignedOnOneBranch(xs: number[]): number {
  let last = 7;
  let count = 0;
  for (const x of xs) {
    if (x % 3 === 0) {
      last = x;
      count++;
    }
  }
  return last * 100 + count;
}

/** for-of re-reads the array length at each step, so elements pushed during the loop are visited. */
export function forOfSeesPushed(xs: number[]): number {
  let visits = 0;
  for (const x of xs) {
    visits++;
    if (x < 3) xs.push(x + 10);
  }
  return visits;
}

/** A const in a nested block shadows the outer const only inside that block. */
export function shadowedBlock(x: number): number {
  let inner = 0;
  const v = x + 1;
  {
    const v = 10;
    inner = v;
  }
  return v + inner;
}

/** A for-let variable shadows an outer let of the same name; the outer one is unchanged. */
export function loopShadowsOuter(n: number): number {
  let i = 100;
  let s = 0;
  for (let i = 0; i < n; i++) s += i;
  return i + s;
}

/** An outer-loop continue emulated with a flag set by an inner-loop break. */
export function flagEmulatedOuterContinue(n: number): number {
  let total = 0;
  for (let i = 0; i < n; i++) {
    let skip = false;
    for (let j = 0; j < n; j++) {
      if (j > i) {
        skip = true;
        break;
      }
      total += j;
    }
    if (skip) continue;
    total += 1000;
  }
  return total;
}

function guard(x: number): number {
  if (x === 3) throw x * 7;
  return x;
}

/** A throw in a called function is caught by a try in the caller's loop; the loop goes on. */
export function throwFromCallee(n: number): number {
  let acc = 0;
  for (let i = 0; i < n; i++) {
    try {
      acc += guard(i);
    } catch (e) {
      acc += (e as number) + 1000;
    }
  }
  return acc;
}
