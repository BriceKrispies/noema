// Bindings and identity: two names for one array or record, copies by spread or map, object identity, reassignment.

/** Two names for one array: a push through the second name is seen through the first. */
export function arrayAliasPush(xs: number[]): number[] {
  const a = xs;
  const b = a;
  b.push(99);
  return a;
}

/** Two names for one record: a property write through one is read through the other. */
export function recordAliasWrite(x: number): number {
  const r: { v: number } = { v: x };
  const s = r;
  s.v = s.v * 3;
  return r.v;
}

/** A spread copy is independent of its source: writing the copy leaves the original alone. */
export function spreadCopyIndependent(x: number): number {
  const r = { v: x, w: 1 };
  const c = { ...r };
  c.v = c.v + 100;
  return r.v * 1000 + c.v;
}

/** Two object literals with equal contents are different objects; a copy of a name is the same object. */
export function objectIdentity(x: number): number {
  const a = { k: x };
  const b = { k: x };
  const c = a;
  const same = a === b ? 1 : 0;
  const alias = a === c ? 10 : 0;
  return same + alias;
}

/** An object taken from an array element is identical to the object put into it. */
export function identityThroughArray(x: number): boolean {
  const o = { k: x };
  const arr = [o, { k: x }];
  return arr[0] === o && arr[1] !== o;
}

/** A pushed array keeps its identity through a second name; a map copy is a different array. */
export function arrayIdentityAfterMutation(xs: number[]): boolean {
  const a = xs.map((v) => v);
  const b = a;
  a.push(1);
  const copy = a.map((v) => v);
  return a === b && copy !== a;
}

/** Reassigning a name does not change the object that another name still holds. */
export function reassignNotMutate(x: number): number {
  let cur = { v: x };
  const keep = cur;
  cur = { v: x + 1 };
  return keep.v * 10 + cur.v;
}
