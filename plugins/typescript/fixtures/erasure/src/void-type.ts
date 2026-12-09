// `void` in a type position (the return type of a function-typed parameter): erased.
export function voidParam(x: number, f: (v: number) => void): number {
  return x + 1;
}
