// Expand the first iterable before the next argument mutates its source.
// A delayed spread would pass three arguments instead of two. A nullish
// method must skip the mutation and still leave the array length at one.
export function spread() {
  const xs = [1];
  globalThis.publish?.(...xs, xs.push(2));
  return xs.length;
}
