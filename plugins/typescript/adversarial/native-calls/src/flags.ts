// These checks require a nullable read and a throwing BigInt operation.
// Their masks and those of enum members differ between compiler releases.
function lookup(x: { value: number } | null): number {
  try { return x!.value; } catch { return 8; }
}
function divide(x: bigint): number {
  try { return x / 0n === 1n ? 0 : -1; } catch { return 7; }
}
export function flagReads(): number {
  return 10 * lookup(null) + divide(3n);
}
