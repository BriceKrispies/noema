// Tagged templates in a function that threads the heap (WG-6641): the tagged template is bound or returned, so its
// answer is a call result on the heap; the tag is a pure function of this file.

export function tag(s: readonly string[], a: number): number {
  return s.length * 100 + a;
}

export function bumpTagged(o: { n: number }, x: number): number {
  o.n = x + 1;
  const r = tag`ab${x}c`;
  return r + o.n;
}

export function retTagged(o: { n: number }, x: number): number {
  o.n = x * 2;
  return tag`q${x}`;
}

export function plainHeap(o: { n: number }): number {
  o.n = o.n + 5;
  const r = tag`only${o.n}`;
  return r + o.n;
}
