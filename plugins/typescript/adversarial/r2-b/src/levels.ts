// Functions over the enums of ./enums.js: comparison with a member, reverse mapping by a number, and member arithmetic.
import { Level, Tag } from "./enums.js";

/** Comparison of a number with an enum member. */
export function levelCode(x: number): number {
  return x === Level.Mid ? 1 : x === Level.High ? 2 : 0;
}

/** Reverse mapping of a numeric enum: a member value gives its name, and a value with no member gives undefined. */
export function levelName(x: number): string {
  return Level[x];
}

/** Comparison of a string enum member. */
export function tagIsOk(t: Tag): boolean {
  return t === Tag.Ok;
}

/** Difference of two members of a numeric enum, computed from the auto-incremented values, plus an argument. */
export function levelSpan(x: number): number {
  return Level.High - Level.Low + x;
}
