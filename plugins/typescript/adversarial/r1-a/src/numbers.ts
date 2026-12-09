// Number and string-to-number semantics. One construct per exported function.

/** `String(x)` on a number: the shortest text that reads back as the same number. */
export function numberToText(x: number): string {
  return String(x);
}

/** The method `toFixed`, which rounds to a fixed number of fraction digits. */
export function toFixedTwo(x: number): string {
  return x.toFixed(2);
}

/** The global `parseInt` with an explicit radix. */
export function parseIntRadix(s: string): number {
  return parseInt(s, 10);
}

/** The global `parseFloat` on text with leading spaces and a fraction. */
export function parseFloatText(s: string): number {
  return parseFloat(s);
}

/** The global `Number(s)` on text: empty, padded, hexadecimal, exponent and long-digit forms. */
export function numberFromText(s: string): number {
  return Number(s);
}

/** `Number.isSafeInteger`, which is not a modelled `Number` member. */
export function isSafeInt(x: number): boolean {
  return Number.isSafeInteger(x);
}

/** The constant `Number.EPSILON`, which is not a modelled `Number` constant. */
export function epsilon(): number {
  return Number.EPSILON;
}

/** `Math.pow`, the function form of exponentiation. */
export function mathPow(x: number): number {
  return Math.pow(x, 2);
}

/** A spread argument `Math.max(...xs)`. */
export function maxOfArray(xs: number[]): number {
  return Math.max(...xs);
}

/** `Math.floor` of negative fractions and signed zero (a modelled `Math` function). */
export function floorNegative(x: number): number {
  return Math.floor(x);
}

/** `.length` of a string counts UTF-16 code units, so a surrogate pair has length 2. */
export function utf16Length(s: string): number {
  return s.length;
}

/** The method `charCodeAt`, which returns a UTF-16 code unit. */
export function firstCharCode(s: string): number {
  return s.charCodeAt(0);
}

/** The method `codePointAt`, which reads a surrogate pair as one code point. */
export function firstCodePoint(s: string): number | undefined {
  return s.codePointAt(0);
}

/** The static `String.fromCharCode` on a number. */
export function fromCode(n: number): string {
  return String.fromCharCode(n);
}

/** Numeric literal forms: hexadecimal, octal, binary, a digit separator and an exponent. */
export function literalForms(): number {
  return 0x1f + 0o7 + 0b101 + 1_000 + 1e3;
}
