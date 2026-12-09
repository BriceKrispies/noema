// Mixed-type operators: `+` with non-string operands, `??` against `||`, `== null`, strict equality across types,
// truthiness, `typeof`, unary `+`. One exported function per edge or combination.

/** `+` with a string made of an array literal: null, the argument and a second null, joined as a string. */
export function plusDynamicMixed(a: any): string {
  return [null, a] + "";
}

/** `??` keeps a zero and a negative zero and a NaN; only null takes the default. */
export function nullishKeepsZero(x: number | null): number {
  return x ?? 7;
}

/** `||` replaces a zero, a negative zero and a NaN with the default, and keeps any other number. */
export function orReplacesZero(x: number | null): number {
  return x || 7;
}

/** `??` keeps the empty string, which `||` would replace. */
export function nullishKeepsEmpty(s: string | null): string {
  return s ?? "dflt";
}

/** `||` replaces the empty string with the default. */
export function orReplacesEmpty(s: string | null): string {
  return s || "dflt";
}

/** `== null` is true for null and undefined and for nothing else (not for 0, "", NaN or false). */
export function looseNullEq(x: any): boolean {
  return x == null;
}

/** `!= null` is the negation of the nullish test. */
export function looseNullNe(x: any): boolean {
  return x != null;
}

/** Two nullish tests compared with each other: null and undefined agree, null and 0 do not. */
export function sameNullishness(a: any, b: any): boolean {
  return (a == null) === (b == null);
}

/** Strict equality of two numbers that are zeros of different sign, and NaN against a number. */
export function strictZeroSign(a: number, b: number): boolean {
  return a === b;
}

/** Strict equality across types: "1" and 1, null and undefined, true and 1, and two equal strings. */
export function strictMixedTypes(a: any, b: any): boolean {
  return a === b;
}

/** Strict equality of a number with itself: NaN is the only number not equal to itself. */
export function strictNaNSelf(x: number): boolean {
  return x === x;
}

/** Double negation of values of every type: 0, -0, NaN, "", "0", null and undefined are falsy. */
export function truthyDouble(x: any): boolean {
  return !!x;
}

/** `&&` returns the left operand when it is falsy, so a negative zero and a NaN come back as they are. */
export function andKeepsFalsy(a: number, b: number): number {
  return a && b;
}

/** `||` returns the right operand when the left one is falsy, including a NaN left operand. */
export function orPicksRight(a: number, b: number): number {
  return a || b;
}

/** typeof of values of every kind: null is an object, NaN and -0 are numbers, "" is a string. */
export function typeOfEdges(x: any): string {
  return typeof x;
}

/** Unary plus of values of every kind: null is 0, undefined is NaN, a boolean is 0 or 1, "" and blanks are 0. */
export function unaryPlusEdges(x: any): number {
  return +x;
}

/** `+` of a boolean and an untyped value: true plus null is 1, true plus undefined is NaN, true plus a string joins. */
export function addBoolAny(b: any): any {
  return true + b;
}

/** `+` of an untyped value and a string: the untyped side is converted with ToString (-0 is "0", null is "null"). */
export function plusTemplateMix(a: any, b: string): string {
  return a + b;
}
