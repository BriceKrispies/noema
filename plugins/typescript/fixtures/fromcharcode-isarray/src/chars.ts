// String.fromCharCode (ToUint16 of each argument, concatenated) and Array.isArray (decided by the checker's type of an
// identifier argument).

export function fromOne(n: number): string {
  return String.fromCharCode(n);
}

export function fromTwo(a: number, b: number): string {
  return String.fromCharCode(a, b);
}

export function fromNone(): string {
  return String.fromCharCode();
}

export function isArr(xs: number[]): boolean {
  return Array.isArray(xs);
}

export function isStrArg(s: string): boolean {
  return Array.isArray(s);
}

export function isNumArg(n: number): boolean {
  return Array.isArray(n);
}
