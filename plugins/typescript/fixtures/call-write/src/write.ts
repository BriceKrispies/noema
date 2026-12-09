// A call that may throw, as the value written to a property of a heap-threading function (WG-6641): the thrown
// completion is checked before the write.

export function scale(n: number): number {
  if (n > 2) {
    throw new Error("big");
  }
  return n * 10;
}

export function store(o: { n: number }, x: number): number {
  o.n = scale(x);
  return o.n + 1;
}

export function storeFail(o: { n: number }, x: number): string {
  try {
    o.n = scale(x);
    return "stored";
  } catch (err) {
    o.n = 0;
    return "failed";
  }
}
