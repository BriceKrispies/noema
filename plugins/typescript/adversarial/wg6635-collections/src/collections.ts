// Set and Map on the heap: insertion order, SameValueZero keys, live iteration with deletion and appends.

/** Set built from an array, then deletions and re-adds: insertion order, dead entries leave and re-added ones go last. */
export function setOrder(xs: number[], drop: number): number[] {
  const s = new Set<number>(xs);
  s.delete(drop);
  s.add(drop);
  s.add(NaN);
  s.add(NaN);
  s.add(-0);
  s.add(0);
  const out: number[] = [];
  for (const v of s) {
    out.push(v);
  }
  out.push(s.size);
  return out;
}

/** An iteration sees entries appended during it and skips entries deleted before they are reached. */
export function setLiveIteration(n: number): number[] {
  const s = new Set<number>([1, 2, 3]);
  const out: number[] = [];
  for (const v of s) {
    out.push(v);
    if (v === 1) {
      s.delete(2);
      s.add(10);
    }
    if (v === 3 && n > 0) {
      s.add(20 + n);
      n = 0;
    }
  }
  return out;
}

/** Deleting the current entry and re-adding it during the iteration visits it again at the end. */
export function setReAddWhileIterating(limit: number): number[] {
  const s = new Set<number>([5, 6]);
  const out: number[] = [];
  let visits = 0;
  for (const v of s) {
    out.push(v);
    visits++;
    if (visits <= limit) {
      s.delete(v);
      s.add(v);
    }
  }
  return out;
}

/** clear() during an iteration ends it unless entries are added afterwards. */
export function setClearWhileIterating(addAfter: boolean): number[] {
  const s = new Set<number>([1, 2, 3]);
  const out: number[] = [];
  for (const v of s) {
    out.push(v);
    if (v === 1) {
      s.clear();
      if (addAfter) {
        s.add(7);
      }
    }
  }
  out.push(s.size);
  return out;
}

/** Map with number keys: -0 is +0, NaN is one key, and first-insertion order is kept. */
export function mapNumberKeys(xs: number[]): number[] {
  const m = new Map<number, number>();
  for (const x of xs) {
    m.set(x, (m.get(x) ?? 0) + 1);
  }
  const out: number[] = [];
  for (const k of m.keys()) {
    out.push(k);
  }
  for (const v of m.values()) {
    out.push(v);
  }
  out.push(m.size);
  return out;
}

/** Map entries read through entries() and the Map itself. */
export function mapEntries(a: number, b: number): number[] {
  const m = new Map<number, number>([
    [1, a],
    [2, b],
  ]);
  m.set(1, a + b);
  const out: number[] = [];
  for (const e of m.entries()) {
    out.push(e[0]);
    out.push(e[1]);
  }
  for (const e of m) {
    out.push(e[0] * 100 + e[1]);
  }
  return out;
}

/** Strings as keys, has, delete result and get of a missing key. */
export function mapStringKeys(k: string): number[] {
  const m = new Map<string, number>();
  m.set("a", 1).set("b", 2).set(k, 3);
  const out: number[] = [];
  out.push(m.size);
  out.push(m.has(k) ? 1 : 0);
  out.push(m.delete("zz") ? 1 : 0);
  out.push(m.delete("a") ? 1 : 0);
  out.push(m.get("a") === undefined ? -1 : 0);
  out.push(m.get(k) ?? -2);
  out.push(m.size);
  return out;
}

/** forEach with a function value: value, key and the collection, in insertion order, seeing entries added meanwhile. */
export function forEachOrder(n: number): number[] {
  const m = new Map<number, number>([[1, 10]]);
  const out: number[] = [];
  m.forEach((v, k) => {
    out.push(k * 1000 + v);
    if (k < n) {
      m.set(k + 1, v + 1);
    }
  });
  const s = new Set<number>([4, 5]);
  s.forEach((v) => {
    out.push(v);
  });
  return out;
}

/** Spread of a set, of keys() and of values() into array literals, with elements around them. */
export function spreadCollections(n: number): number[] {
  const s = new Set<number>([n, n + 1, n]);
  const m = new Map<number, number>([
    [n, 1],
    [n + 5, 2],
  ]);
  const a = [0, ...s, 9, ...m.keys(), ...m.values()];
  return a;
}

/** Set of a Set, of a Map's keys through an array, and size. */
export function copies(n: number): number[] {
  const s = new Set<number>([1, n, 1]);
  const t = new Set<number>(s);
  t.add(99);
  const m = new Map<number, number>(new Map<number, number>([[n, 5]]));
  return [s.size, t.size, m.size, m.get(n) ?? 0];
}

/** Object keys of a Set are compared by identity. */
export function identityKeys(n: number): number[] {
  const a = [n];
  const b = [n];
  const s = new Set<number[]>();
  s.add(a);
  s.add(b);
  s.add(a);
  return [s.size, s.has(a) ? 1 : 0, s.has([n]) ? 1 : 0];
}

/** A Set passed to and mutated by another function. */
function fill(s: Set<number>, n: number): void {
  for (let i = 0; i < n; i++) {
    s.add(i * 2);
  }
}

export function mutateInCallee(n: number): number[] {
  const s = new Set<number>();
  fill(s, n);
  fill(s, n + 1);
  return [s.size, s.has(0) ? 1 : 0, s.has(1) ? 1 : 0];
}

/** Set size and has on a set that is only built: still a value. */
export function plainSet(xs: number[]): number {
  const s = new Set<number>(xs);
  return s.size + (s.has(3) ? 100 : 0);
}
