// Object.assign (own enumerable properties of each source copied into the target, the later source winning),
// Object.fromEntries (a new object from [key, value] pairs), and a copy into a frozen target (a TypeError).

export function mergeSources(a: { x: number }, b: { x: number; y: number }): { x: number; y: number } {
  return Object.assign({}, b, a);
}

export function assignOne(a: { p: number; q: number }): { p: number; q: number } {
  return Object.assign({ p: 0, q: 0 }, a);
}

export function fromPairs(o: { p: number; q: number }): Record<string, number> {
  return Object.fromEntries(Object.entries(o));
}

export function fromLiteralPairs(n: number): Record<string, number> {
  return Object.fromEntries([["a", n], ["b", n + 1]]);
}

export function assignToFrozen(v: number): string {
  const target: { x: number } = Object.freeze({ x: v });
  try {
    Object.assign(target, { x: v + 1 });
    return "copied";
  } catch (e) {
    return (e as TypeError).message;
  }
}
