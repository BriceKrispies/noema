// `o.k++` and `o.k--` as statements in a heap-threading function (WG-6641): the property is read as a number, then
// changed by one.

export function bumpCount(o: { count: number }): number {
  o.count++;
  o.count++;
  return o.count;
}

export function dropCount(o: { count: number }): number {
  o.count--;
  return o.count * 10;
}
