// Negative: the same tokens as runtime operators. A `void` expression and a logical not are not erased.
export function voidOperator(x: number): number {
  const u = void x;
  return (void x) === undefined ? 1 : 2;
}
export function notOperator(x: number): number {
  return !x ? 1 : 2;
}
