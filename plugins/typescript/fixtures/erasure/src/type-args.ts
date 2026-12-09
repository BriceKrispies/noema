// Type arguments: erased in a generic call and in a `new` expression.
function identity<T>(v: T): T {
  return v;
}
export function typeArgsCall(x: number): number {
  return identity<number>(x) + 1;
}
export function typeArgsNew(): number {
  const s = new Set<number>();
  return s.size + 2;
}
