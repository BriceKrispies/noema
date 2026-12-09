// Properties: key enumeration order for keys written from variables, overwriting, integer-like versus other
// string keys, and counting through a record. Deletion is not translated, so it is not used here.

/** Keys written from strings: integer-like keys enumerate first in ascending order, the others in insertion order. */
export function keysFromStrings(names: string[]): Record<string, number> {
  const r: Record<string, number> = {};
  for (let i = 0; i < names.length; i++) {
    r[names[i]] = i;
  }
  return r;
}

/** A key written twice through a variable keeps its first position; the later value wins. */
export function dynamicKeyOverwrite(name: string, a: number, b: number): Record<string, number> {
  const r: Record<string, number> = { first: 0 };
  r[name] = a;
  r.last = 9;
  r[name] = b;
  return r;
}

/** A literal with an integer-like key, a literal word key, then dynamic and quoted integer-like writes. */
export function literalAndDynamicKeys(name: string, v: number): Record<string, number> {
  const r: Record<string, number> = { "10": 1, zed: 2 };
  r[name] = v;
  r["2"] = v + 1;
  return r;
}

/** Counting occurrences of each name in a record: the key order is the order of first appearance. */
export function occurrenceCounts(names: string[]): Record<string, number> {
  const r: Record<string, number> = {};
  for (let i = 0; i < names.length; i++) {
    const prev = r[names[i]];
    r[names[i]] = prev === undefined ? 1 : prev + 1;
  }
  return r;
}
