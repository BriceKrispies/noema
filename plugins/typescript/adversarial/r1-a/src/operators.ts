// Operators and coercions. One construct per exported function; the comment above each names it.

/** Loose equality `==` between values of unrelated types (not the `== null` test). */
export function looseEquals(a: unknown, b: unknown): boolean {
  return a == b;
}

/** Strict equality `===` on two arrays: object identity, which is not carried by the value model. */
export function sameArrayIdentity(a: number[], b: number[]): boolean {
  return a === b;
}

/** `+` with a string operand and a number operand: concatenation of a number's string form. */
export function concatStringNumber(n: number): string {
  return "value=" + n;
}

/** `+` with a string operand and an array operand: ToPrimitive of an object. */
export function concatArray(xs: number[]): string {
  return xs + "!";
}

/** `+` on values of any type (`1 + "2"`, `null + 1`, `true + true`): the dynamic addition. */
export function dynamicAdd(a: any, b: any): any {
  return a + b;
}

/** `%` on negative and fractional operands: the sign of the result follows the dividend. */
export function remainderSigned(a: number, b: number): number {
  return a % b;
}

/** The exponentiation operator `**`. */
export function power(a: number, b: number): number {
  return a ** b;
}

/** The left shift `<<` on 32-bit integers. */
export function shiftLeft(a: number, n: number): number {
  return a << n;
}

/** The unsigned right shift `>>>`. */
export function unsignedShift(a: number): number {
  return a >>> 0;
}

/** The bitwise complement `~`. */
export function bitwiseNot(a: number): number {
  return ~a;
}

/** The unary plus `+` applied to a string: ToNumber of text. */
export function unaryPlusString(s: string): number {
  return +s;
}

/** The postfix increment `++` as a statement on a local. */
export function postfixIncrement(n: number): number {
  let i = n;
  i++;
  return i;
}

/** The logical assignment `??=` to a local variable. */
export function nullishAssign(x: number | undefined): number {
  let v = x;
  v ??= 7;
  return v;
}

/** The comma operator: the value of the last operand, with the first operand assigning. */
export function commaOperator(a: number, b: number): number {
  let c = a;
  return (c = c * 2, c + b);
}

/** The `in` operator on a string key and a record. */
export function hasKey(key: string, o: Record<string, number>): boolean {
  return key in o;
}

/** The `instanceof` operator against the built-in `Array`. */
export function isArrayInstance(x: unknown): boolean {
  return x instanceof Array;
}

/** The `delete` operator on a computed property of a local object. */
export function deleteOwnKey(k: string): Record<string, number> {
  const m: Record<string, number> = { a: 1, b: 2 };
  delete m[k];
  return m;
}

/** The `typeof` operator on a value of any kind. */
export function typeName(x: unknown): string {
  return typeof x;
}

/** The nullish coalescing operator `??` on a string: the empty string does not fall through. */
export function nullishDefault(x: string | null | undefined): string {
  return x ?? "fallback";
}

/** `x !== x`, the NaN test by self-inequality. */
export function isNaNBySelfInequality(x: number): boolean {
  return x !== x;
}

/** Division by zero: signed infinities and NaN. */
export function divideByZero(a: number): number {
  return a / 0;
}

/** Optional property chains `o?.a?.b` where any link may be missing. */
export function deepOptional(o: { a?: { b?: number } } | undefined): number | undefined {
  return o?.a?.b;
}
