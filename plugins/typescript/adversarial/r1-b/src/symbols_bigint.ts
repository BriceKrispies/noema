// Symbol and BigInt: unique symbols as property keys, the global symbol registry, and arbitrary-precision integers.
// Every BigInt result is returned as a string.

/** Symbol as a property key: a hidden key is not listed by Object.keys; its description is appended. */
export function symbolKeyedRecord(n: number): string[] {
  const hidden = Symbol("hidden");
  const o: Record<string | symbol, number> = { visible: n };
  o[hidden] = n + 1;
  const keys: string[] = Object.keys(o);
  keys.push(String(hidden.description));
  return keys;
}

/** Symbol.for and Symbol(): two registry symbols are the same, a fresh symbol with the same text is not. */
export function symbolRegistry(n: number): string {
  const a: symbol = Symbol.for("wg.key");
  const b: symbol = Symbol.for("wg.key");
  const c: symbol = Symbol("wg.key");
  return a === b && a !== c ? "registry" + String(n) : "other";
}

/** BigInt factorial: a loop over BigInt values with `*=` and `<=`; the result as a decimal string. */
export function bigintFactorial(n: number): string {
  let acc = 1n;
  for (let i = 1n; i <= BigInt(n); i++) {
    acc *= i;
  }
  return acc.toString();
}

/** BigInt past the safe-integer range: MAX_SAFE_INTEGER plus a delta, with the typeof of the result. */
export function bigintBoundary(delta: number): string {
  const sum = BigInt(Number.MAX_SAFE_INTEGER) + BigInt(delta);
  return typeof sum + ":" + sum.toString();
}

/** BigInt bitwise AND with a literal mask: the low byte of a (possibly negative) integer, as a decimal string. */
export function bigintMaskByte(n: number): string {
  return (BigInt(n) & 0xffn).toString();
}
