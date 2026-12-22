// Module initialization captures a value, not an expression to replay.
export const TOKEN: symbol = Symbol("seed");
export const prior = Symbol;
export function identify(table: Record<symbol, number>) {
  return table[TOKEN];
}
