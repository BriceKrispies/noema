// IEEE edges of the number operations and Math functions. One exported function per edge or combination.

/** Math.round at the half-way cases: -0.5 gives -0, 2.5 gives 3, -2.5 gives -2, 0.49999999999999994 gives 0. */
export function roundHalf(x: number): number {
  return Math.round(x);
}

/** Math.floor, Math.ceil and Math.trunc on the same argument: the sign of zero of each result. */
export function floorCeilTrunc(x: number): number[] {
  return [Math.floor(x), Math.ceil(x), Math.trunc(x)];
}

/** Math.min with a zero-argument Math.min() as an operand: Math.min() is +Infinity. */
export function minWithEmpty(x: number): number {
  return Math.min(x, Math.min());
}

/** Math.max with a zero-argument Math.max() as an operand: Math.max() is -Infinity. */
export function maxWithEmpty(x: number): number {
  return Math.max(x, Math.max());
}

/** Math.min of two arguments where they are zeros of different sign: the negative zero wins. */
export function minZeroOrder(a: number, b: number): number {
  return Math.min(a, b);
}

/** Math.max of two arguments where they are zeros of different sign: the positive zero wins. */
export function maxZeroOrder(a: number, b: number): number {
  return Math.max(a, b);
}

/** Math.min of three arguments with a NaN in any position: the result is NaN. */
export function minThreeNaN(a: number, b: number, c: number): number {
  return Math.min(a, b, c);
}

/** Math.min applied to a Math.max result: a combination of the zero-order and NaN rules. */
export function minOfMax(a: number, b: number): number {
  return Math.min(Math.max(a, b), 0);
}

/** Math.abs of a negative zero and of a negative infinity. */
export function absSignedZero(x: number): number {
  return Math.abs(x);
}

/** Math.sqrt of a negative zero (-0), of a negative number (NaN) and of +Infinity. */
export function sqrtSignedZero(x: number): number {
  return Math.sqrt(x);
}

/** The remainder by 2 of signed zeros and negative integers: the sign of a zero result follows the dividend. */
export function remainderZeroSign(a: number): number {
  return a % 2;
}

/** The remainder with an infinite dividend or divisor: NaN, the dividend, or the divisor side. */
export function remainderInfinite(a: number, b: number): number {
  return a % b;
}

/** The remainder of a large magnitude by 3 (the exact result of a binary64 fmod at the top of the range). */
export function remainderLarge(a: number): number {
  return a % 3;
}

/** Unary minus applied to a numeric string, so that -"0" is -0 and -"" is -0. */
export function negateString(s: string): number {
  const v: any = s;
  return -v;
}

/** Multiplication by -1 of a numeric string: the zero results carry a negative sign. */
export function timesMinusOneString(s: string): number {
  const v: any = s;
  return v * -1;
}

/** Number.isInteger on a number: negative zero is an integer, NaN and the infinities are not. */
export function isIntegerNum(x: number): boolean {
  return Number.isInteger(x);
}

/** Number.isInteger on a string: a string is never an integer (no coercion). */
export function isIntegerString(s: string): boolean {
  const v: any = s;
  return Number.isInteger(v);
}

/** The safe-integer boundary: MAX_SAFE_INTEGER plus n, compared with one more addition of 1. */
export function safeAddBoundary(n: number): boolean {
  return Number.MAX_SAFE_INTEGER + n === Number.MAX_SAFE_INTEGER + n + 1;
}

/** Adding n to 2^53 and subtracting 2^53 again: the sum is rounded when n is odd. */
export function twoFiftyThreeRound(n: number): number {
  return 9007199254740992 + n - 9007199254740992;
}

/** A literal above 2^53 (rounded to 2^53 by the source) used as the dividend of a remainder. */
export function bigLiteralRemainder(b: number): number {
  return 9007199254740993 % b;
}

/** A literal above 2^53 used as an addend: the sum is rounded to a binary64 value. */
export function bigLiteralSum(b: number): number {
  return 9007199254740993 + b;
}

/** Infinity arithmetic: x times +Infinity plus x divided by -Infinity (NaN for zeros, Infinity otherwise). */
export function infinityProducts(x: number): number {
  return x * Number.POSITIVE_INFINITY + x / Number.NEGATIVE_INFINITY;
}

/** Zero times an infinity is NaN; a negative zero times a positive number keeps the negative zero. */
export function zeroTimesInfinity(a: number, b: number): number {
  return a * b;
}

/** Division with zero or infinite operands: the sign of the quotient follows both signs. */
export function quotientSignedZero(a: number, b: number): number {
  return a / b;
}

/** Comparison against Number.NaN and against itself: only NaN equals itself under self-inequality. */
export function nanConstantCompare(x: number): boolean {
  return x !== x || Number.NaN === x;
}

/** Math.PI scaled by a radius: the signed zeros and the infinities of the radius. */
export function circleSquare(r: number): number {
  return Math.PI * r * r;
}
