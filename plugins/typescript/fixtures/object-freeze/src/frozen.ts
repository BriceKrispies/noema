// Object.freeze: the own properties become read-only and non-configurable, and a strict-mode write to one throws a
// TypeError (WG-6637). Object.freeze of a number is the number itself.

export function frozenSum(v: number): number {
  const o = Object.freeze({ x: v, y: v * 2 });
  return o.x + o.y;
}

export function frozenWriteRejected(v: number): boolean {
  const o: { x: number } = Object.freeze({ x: v });
  try {
    o.x = v + 1;
    return false;
  } catch (e) {
    return true;
  }
}

export function frozenMessage(v: number): string {
  const o: { x: number } = Object.freeze({ x: v });
  try {
    o.x = v + 1;
    return "written";
  } catch (e) {
    return (e as TypeError).message;
  }
}

export function freezeNumber(v: number): number {
  return Object.freeze(v);
}
