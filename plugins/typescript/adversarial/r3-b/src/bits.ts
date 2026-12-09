// Bitwise operators on integer constants, folded into enum members: shift counts taken modulo 32, the 32-bit wrap of
// operands outside the signed range, and the unsigned shift of a negative value. Each function returns one member; its
// argument is unused.

export enum Bits {
  ShiftByThirtyTwo = 1 << 32,
  ShiftByNegativeOne = 1 << -1,
  UnsignedMinusOne = -1 >>> 0,
  XorWithNegativeOne = 5 ^ -1,
  WrapAddOne = (2147483647 + 1) | 0,
  LargeOr = 4294967296 | 0,
  LargeNegativeOr = -2147483649 | 0,
  AndSignMask = -1 & 0x7fffffff,
}

/** A left shift by 32 uses a shift count of 0 (the count is taken modulo 32). */
export function bitsShiftByThirtyTwo(_x: number): number {
  return Bits.ShiftByThirtyTwo;
}

/** A left shift by -1 uses a shift count of 31. */
export function bitsShiftByNegativeOne(_x: number): number {
  return Bits.ShiftByNegativeOne;
}

/** An unsigned right shift by 0 of minus one is the unsigned 32-bit value. */
export function bitsUnsignedMinusOne(_x: number): number {
  return Bits.UnsignedMinusOne;
}

/** An exclusive or with minus one complements the bits. */
export function bitsXorNegativeOne(_x: number): number {
  return Bits.XorWithNegativeOne;
}

/** Adding one to the largest signed 32-bit integer and or-ing with zero wraps to the most negative one. */
export function bitsWrapAddOne(_x: number): number {
  return Bits.WrapAddOne;
}

/** An operand of 2^32 wraps to zero under the 32-bit conversion. */
export function bitsLargeOr(_x: number): number {
  return Bits.LargeOr;
}

/** An operand of -2^31 - 1 wraps around to the largest positive 32-bit value. */
export function bitsLargeNegativeOr(_x: number): number {
  return Bits.LargeNegativeOr;
}

/** A mask with a negative operand keeps the low 31 bits. */
export function bitsAndSignMask(_x: number): number {
  return Bits.AndSignMask;
}
