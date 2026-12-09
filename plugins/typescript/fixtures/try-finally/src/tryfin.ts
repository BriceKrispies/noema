// `try`/`finally` (WG-6634d): the finally block runs after a normal completion and after a throw, which is then
// propagated again; with a catch, the catch block runs first. Throws come from a checked divide-by-zero-free helper:
// a BigInt division by zero (RangeError) is the throw used here.

export function onNormal(x: number): number {
  let r = 0;
  try {
    r = x + 1;
  } finally {
    r = r * 10;
  }
  return r;
}

export function finallyAfterThrow(n: bigint): number {
  let r = 1;
  try {
    r = Number(n / 0n);
  } finally {
    r = r + 5;
  }
  return r;
}

export function caught(n: bigint): number {
  let r = 1;
  try {
    r = Number(n / 0n);
  } catch (e) {
    r = 100;
  } finally {
    r = r + 5;
  }
  return r;
}

export function catchThrows(n: bigint): number {
  let r = 1;
  try {
    r = Number(n / 0n);
  } catch (e) {
    r = Number(n / 0n);
  } finally {
    r = r + 5;
  }
  return r;
}
