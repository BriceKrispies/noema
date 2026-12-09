// A cycle of two modules, entered here: `t2early` evaluates first and calls back into functions of this module while
// its `let` and `const` bindings are still in their temporal dead zone.
import { early, seen } from "./t2early.js";

function describe(e: unknown): string {
  const err = e as Error;
  return err.name + ":" + err.message;
}

export function peek(): string {
  try {
    return "v" + lateValue;
  } catch (e) {
    return describe(e);
  }
}

/** A write to a binding whose declaration has not run is a ReferenceError too; afterwards the old value is back. */
export function poke(v: number): string {
  try {
    lateW = v;
    lateW = 1;
    return "w" + v;
  } catch (e) {
    return describe(e);
  }
}

export function peekConst(): string {
  try {
    return "c" + lateConst.length;
  } catch (e) {
    return describe(e);
  }
}

export let lateValue = early + 1;
export let lateW = 1;
export const lateConst: number[] = [early, lateValue];

export function seenFirst(): string {
  return seen.join("|");
}

export function lateNow(): number {
  return lateValue + lateW + lateConst.length;
}
