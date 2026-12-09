// Throw order (WG-6633): a may-throw read or call in each operand position, the left operand before the right, and
// the try/catch around them. A property read on undefined or null is a TypeError (D9).

export function readX(o: { x: number } | undefined): number {
  return o!.x;
}

export function readY(o: { y: number } | undefined): number {
  return o!.y;
}

export function readXN(o: { x: number } | null): number {
  return o!.x;
}

export function add2(p: number, q: number): number {
  return p + q;
}

// Operand positions of a call that may throw.
export function leftOperand(a: { x: number } | undefined): number {
  return readX(a) + 10;
}

export function rightOperand(a: { x: number } | undefined): number {
  return 10 + readX(a);
}

export function conditionOperand(a: { x: number } | undefined): number {
  return readX(a) > 0 ? 1 : 2;
}

export function branchOperand(c: boolean, a: { x: number } | undefined): number {
  return c ? readX(a) : 0;
}

export function templateOperand(a: { x: number } | undefined): string {
  return `v=${readX(a)}`;
}

export function negOperand(a: { x: number } | undefined): number {
  return -readX(a);
}

export function arrayOperand(a: { x: number } | undefined): number[] {
  return [1, readX(a)];
}

export function argOperand(a: { x: number } | undefined): number {
  return add2(1, readX(a));
}

// Argument list: the first argument throws before the second is evaluated.
export function argOrder(a: { x: number } | undefined, b: { y: number } | undefined): number {
  return add2(readX(a), readY(b));
}

// Left operand before right.
export function leftFirst(a: { x: number } | undefined, b: { y: number } | undefined): number {
  return readX(a) + readY(b);
}

// try/catch around the same positions.
export function caughtRead(a: { x: number } | undefined): number {
  try {
    return readX(a) + 1;
  } catch (e) {
    return 7;
  }
}

export function caughtTrim(s: string | undefined): string {
  try {
    return s!.trim();
  } catch (e) {
    return "none";
  }
}

// A method on a receiver that may be undefined.
export function trimmed(s: string | undefined): string {
  return s!.trim();
}

// A reduce without an initial value on an empty array throws a TypeError, in an operand position.
export function firstOf(xs: number[]): number {
  return xs.reduce((p, q) => p + q) + 1;
}

// An element read on a receiver that may be undefined: the key is the property name V8 reports.
export function elemOf(xs: number[] | undefined, i: number): number {
  return xs![i] + 1;
}
