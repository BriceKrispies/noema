// Non-null assertion `x!`: erased; the value is the operand.
export function nonNull(x: number | undefined): number {
  return x! + 1;
}
