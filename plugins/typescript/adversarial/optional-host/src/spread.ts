// Expand the first iterable before the next argument mutates its source.
// A delayed spread would pass three arguments instead of two. A nullish
// method must skip the mutation and still leave the array length at one.
export function spread() {
  const xs = [1];
  globalThis.publish?.(...xs, xs.push(2));
  return xs.length;
}

function* replacement() { yield 9; }

export function customIterator() {
  const xs = [1];
  Reflect.set(xs, Symbol.iterator, replacement);
  // An indexed read would send 1 instead of 9. Require a named refusal
  // before apply unless the member is absent and the spread is skipped.
  globalThis.publish?.(...xs, xs.push(2));
  return xs.length;
}
