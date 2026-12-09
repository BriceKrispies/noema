// Enums with constant initializers that the translation folds at compile time (enumExpr). One enum and one
// function per edge: each function returns one member, so the member's value is the function's result.

/** A member initialised to negative zero: the folded value must keep the sign. */
export enum NegZero {
  A = -0,
  B = 1,
}

/** Returns the member A of NegZero (negative zero). */
export function enumNegZero(_k: number): number {
  return NegZero.A;
}

/** The reciprocal of a negative-zero member: -Infinity in JavaScript. */
export function enumNegZeroInverse(_k: number): number {
  return 1 / NegZero.A;
}

/** A member that subtracts 1 from a literal above 2^53: the literal is rounded to 2^53 first. */
export enum BigMinusOne {
  A = 9007199254740993 - 1,
}

/** Returns BigMinusOne.A (9007199254740991 in JavaScript). */
export function enumBigMinusOne(_k: number): number {
  return BigMinusOne.A;
}

/** A member that subtracts 2 from a literal above 2^53. */
export enum BigMinusTwo {
  A = 9007199254740993 - 2,
}

/** Returns BigMinusTwo.A (9007199254740990 in JavaScript). */
export function enumBigMinusTwo(_k: number): number {
  return BigMinusTwo.A;
}

/** A left shift by 32: the count is taken modulo 32, so the member is 1. */
export enum ShiftWrap {
  A = 1 << 32,
}

/** Returns ShiftWrap.A. */
export function enumShiftWrap(_k: number): number {
  return ShiftWrap.A;
}

/** An arithmetic right shift by a negative count (31 after the modulo) of a negative number. */
export enum NegCountShift {
  A = -7 >> 1,
  B = 5 >> -1,
}

/** Returns NegCountShift.A, the arithmetic shift of -7 by 1. */
export function enumSignedShiftDown(_k: number): number {
  return NegCountShift.A;
}

/** Returns NegCountShift.B, the shift of 5 by 31 (zero). */
export function enumNegCountShift(_k: number): number {
  return NegCountShift.B;
}

/** The unsigned shift of -1 by 0: the 32-bit pattern read as an unsigned number. */
export enum Unsigned {
  A = -1 >>> 0,
  B = -1 >>> 31,
}

/** Returns Unsigned.A (4294967295). */
export function enumUnsignedShift(_k: number): number {
  return Unsigned.A;
}

/** Returns Unsigned.B (1). */
export function enumUnsignedShiftHigh(_k: number): number {
  return Unsigned.B;
}

/** Bitwise complement folded at compile time: ~2147483647 and ~-1. */
export enum Complement {
  A = ~2147483647,
  B = ~-1,
}

/** Returns Complement.A (-2147483648). */
export function enumComplement(_k: number): number {
  return Complement.A;
}

/** Returns Complement.B (0). */
export function enumComplementZero(_k: number): number {
  return Complement.B;
}

/** A bitwise OR that wraps 2^31 to a negative 32-bit value. */
export enum OrWrap {
  A = 2147483648 | 0,
}

/** Returns OrWrap.A (-2147483648). */
export function enumOverflowOr(_k: number): number {
  return OrWrap.A;
}

/** A member that multiplies 0 by -1: a negative zero in JavaScript. */
export enum ZeroTimesNegOne {
  A = 0 * -1,
}

/** Returns ZeroTimesNegOne.A (-0). */
export function enumZeroTimesNegOne(_k: number): number {
  return ZeroTimesNegOne.A;
}

/** A member that refers to an earlier member: B is +0 and C is -0 (zero times -1 of a positive zero). */
export enum Chain {
  A = -0,
  B = A + 0,
  C = B * -1,
}

/** Returns Chain.C (-0). */
export function enumChainNegZero(_k: number): number {
  return Chain.C;
}
