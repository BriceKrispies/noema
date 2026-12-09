// The remainder operator on numbers, on strings that convert, and on the other primitives, with the signs of zero,
// the infinities and the fractional operands that the fmod model has to get exactly.

/** a % b for a negative dividend and a positive divisor: the sign follows the dividend. */
export function remNegDividend(a: number, b: number): number {
  return a % b;
}

/** a % b for a positive dividend and a negative divisor: the sign follows the dividend, not the divisor. */
export function remNegDivisor(a: number, b: number): number {
  return a % b;
}

/** a % b with a zero dividend or a zero divisor: a zero result keeps the dividend's sign, a zero divisor is NaN. */
export function remZeroOperands(a: number, b: number): number {
  return a % b;
}

/** a % b with fractional operands: the remainder is exact, not rounded. */
export function remFractional(a: number, b: number): number {
  return a % b;
}

/** a % b with an infinite operand: an infinite dividend is NaN, an infinite divisor leaves the dividend. */
export function remInfiniteOperand(a: number, b: number): number {
  return a % b;
}

/** a % b where a string operand converts with ToNumber first. */
export function remStringOperand(a: any, b: number): number {
  return a % b;
}

/** a % b on booleans, null and undefined: true is 1, null is 0, undefined is NaN. */
export function remPrimitiveOperands(a: any, b: any): number {
  return a % b;
}
