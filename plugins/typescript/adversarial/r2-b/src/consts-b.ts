// A second module: it imports the same binding of ./consts-a.js under two names, and an enum from ./enums.js.
// TOTAL and TOP are evaluated after the constants of ./consts-a.js and ./enums.js they read.
import { BASE, BASE as ROOT, DOUBLE_BASE } from "./consts-a.js";
import { Level } from "./enums.js";

export const TOTAL = DOUBLE_BASE + ROOT;
export const TOP = Level.High * BASE;

/** A function reading a constant that depends on another module's constant. */
export function totalWith(x: number): number {
  return TOTAL * x + BASE;
}

/** A function reading a constant that depends on an enum member from another module. */
export function topWith(x: number): number {
  return TOP - x;
}
