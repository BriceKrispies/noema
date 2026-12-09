// for...in over the heap (WG-6634d): keys in [[OwnPropertyKeys]] order (integer keys ascending, then creation order),
// each visited once, enumerable keys only; a break leaves the loop; null and undefined enumerate nothing.

export function keyOrder(o: { [k: string]: number }): number {
  let s = 0;
  for (const k in o) {
    s = s * 10 + o[k];
  }
  return s;
}

export function countKeys(o: { [k: string]: number } | undefined): number {
  let n = 0;
  for (const k in o) {
    n = n + 1;
  }
  return n;
}

export function firstBig(o: { [k: string]: number }): number {
  let s = 0;
  for (const k in o) {
    s = s + 1;
    if (o[k] > 1) {
      break;
    }
  }
  return s;
}

// A method is on the prototype and not enumerable; the field is an own enumerable property.
class P {
  x = 1;
  m(): number {
    return 0;
  }
}

export function classKeys(n: number): number {
  const p = new P();
  let c = 0;
  for (const k in p) {
    c = c + 1;
  }
  return c + n;
}
