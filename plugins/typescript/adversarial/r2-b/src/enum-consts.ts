// A constant that combines an enum member of ./enums.js with a constant of ./consts-b.js, evaluated after both.
import { Level } from "./enums.js";
import { TOP } from "./consts-b.js";

export const LEVEL_TOP = Level.High + TOP;

/** A function returning a constant that depends on two other modules, plus an argument. */
export function levelTop(x: number): number {
  return LEVEL_TOP + x;
}
