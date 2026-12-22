// Observation under an ordinary mutable realm. No test runner substitutions.
export function replacement(pattern: string = "a") {
  const saved = RegExp;
  const rx = /b/;
  try {
    Reflect.set(globalThis, "RegExp", () => rx);
    return RegExp(pattern) === rx;
  } finally {
    Reflect.set(globalThis, "RegExp", saved);
  }
}
export function flatten() {
  const blocks: Record<string,number[]> = {x: [2]};
  const a = [...Object.values(blocks ?? {}).flat()];
  return a.length === 1 && a[0] === 2;
}
export function callback() {
  const parts = [" let "];
  return parts.find(c => c.search(/\s*let\s/) > -1) === " let ";
}
export function interference() {
  const a = {};
  const k = "unrelated";
  Reflect.set(a,k,1);
  const b = Object.create(a);
  return b.unrelated === 1;
}
