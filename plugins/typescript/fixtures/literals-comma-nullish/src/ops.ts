// BigInt radix literals and separators (WG-6637), the comma operator, and the logical assignment `??=` on a local.

export function hexBig(): bigint {
  return 0x1Fn;
}

export function octalBig(): bigint {
  return 0o17n;
}

export function binaryBig(): bigint {
  return 0b101n;
}

export function upperRadixBig(): bigint {
  return 0XFFn + 0O7n + 0B11n;
}

export function separatedBig(): bigint {
  return 1_000n + 0x00_ffn;
}

export function decimalBig(): bigint {
  return 123n;
}

// The comma operator: the left operand assigns, the right operand is the value.
export function commaValue(a: number, b: number): number {
  let c = a;
  return (c = c * 2, c + b);
}

// The comma operator as a statement sequence.
export function commaStatements(a: number, b: number): number {
  let c = 0;
  c = a, c = c + b;
  return c;
}

// `??=` on a local: the literal is assigned only when the local is nullish.
export function nullishNumber(x: number | undefined): number {
  let v = x;
  v ??= 7;
  return v;
}

export function nullishString(s: string | null): string {
  let v = s;
  v ??= "fallback";
  return v;
}

export function nullishKeeps(x: number): number {
  let v = x;
  v ??= 7;
  return v;
}
