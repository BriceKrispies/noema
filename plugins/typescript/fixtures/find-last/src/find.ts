// Array.prototype.findLast (WG-6641): the last element for which the predicate is truthy, else undefined. The receiver
// is reached through a structural type by a cast, which does not change the value.

type WithFindLast = { findLast(pred: (x: number) => boolean): number | undefined };

export function lastEven(xs: number[]): number {
  const hit = (xs as unknown as WithFindLast).findLast((x) => x % 2 === 0);
  return hit === undefined ? -1 : hit;
}

export function lastBig(xs: number[]): number {
  const hit = (xs as unknown as WithFindLast).findLast((x) => x > 2);
  return hit === undefined ? -1 : hit;
}
