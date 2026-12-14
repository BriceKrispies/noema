// The same-file shape: a direct read of a later declaration in the same module (WG-6979 final fix).
// @ts-expect-error block-scoped variable used before its declaration (the TDZ shape under test)
export const y: number = bv + 1;

export let bv = 42;

export function getY(): number {
  return y;
}
