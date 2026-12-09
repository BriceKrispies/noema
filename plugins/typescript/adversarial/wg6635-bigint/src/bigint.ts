// BigInt on the translated model: literals, the operators of BigInt, comparisons with numbers, BigInt(n), toString and typeof.

/** A BigInt literal past the safe-integer range. */
export function bigLit(): bigint {
  return 123456789012345678901234567890n;
}

/** Addition and subtraction of BigInt values. */
export function bigAddSub(a: bigint, b: bigint): bigint {
  return a + b - 1n;
}

/** Multiplication of BigInt values. */
export function bigMul(a: bigint, b: bigint): bigint {
  return a * b;
}

/** Division truncates toward zero. */
export function bigDiv(a: bigint, b: bigint): bigint {
  return a / b;
}

/** The remainder takes the sign of the dividend. */
export function bigRem(a: bigint, b: bigint): bigint {
  return a % b;
}

/** Exponentiation with a non-negative exponent. */
export function bigPow(a: bigint, b: bigint): bigint {
  return a ** b;
}

/** Ordering of two BigInt values. */
export function bigLess(a: bigint, b: bigint): boolean {
  return a < b;
}

/** Ordering of a BigInt against a number, exact. */
export function bigLessEqNum(a: bigint, x: number): boolean {
  return a <= x;
}

/** BigInt(n) of an integer-valued number, then a comparison. */
export function bigFromInt(n: number): bigint {
  return BigInt(n) * 3n;
}

/** The decimal text of a BigInt. */
export function bigText(a: bigint): string {
  return a.toString();
}

/** typeof of a BigInt value. */
export function bigTypeof(a: bigint): string {
  return typeof a;
}

/** Strict equality of BigInt values. */
export function bigEq(a: bigint, b: bigint): boolean {
  return a === b;
}

/** Truthiness: zero is false, any other BigInt is true. */
export function bigTruthy(a: bigint): number {
  return a ? 1 : 0;
}

/** A negative BigInt result from a subtraction. */
export function bigNegative(a: bigint): bigint {
  return a - 10n;
}
