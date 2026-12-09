// Heap: aliasing through parameters and helpers, identity of returned and stored objects, arrays of objects,
// nested records and arrays, mutation inside loops, and identity kept after an object moves into an array or
// a record. Results are arrays of numbers, so every observable difference shows up in the output.

function addTo(target: number[], v: number): void {
  target.push(v);
}

/** A helper pushes into the array through the parameter; the caller's name and a second alias see the same array. */
export function aliasThroughParamMutation(xs: number[]): number[] {
  const alias = xs;
  addTo(alias, xs.length);
  addTo(xs, 7);
  return [xs.length, alias.length, alias[alias.length - 1]];
}

function makeCell(v: number): { v: number } {
  return { v: v };
}

/** Two calls to the same factory give two objects; a copy of a name is the same object. */
export function returnedObjectIdentity(x: number): number[] {
  const a = makeCell(x);
  const b = makeCell(x);
  const c = a;
  c.v = c.v + 1;
  return [a === b ? 1 : 0, a === c ? 1 : 0, a.v, b.v];
}

/** Objects built in a loop and mutated through a `for-of` over the array; the first element is changed afterwards. */
export function arrayOfObjectsMutation(n: number): number[] {
  const cells: { k: number }[] = [];
  for (let i = 0; i < n; i++) {
    cells.push({ k: i });
  }
  for (const c of cells) {
    c.k = c.k * 2 + 1;
  }
  if (cells.length > 0) {
    cells[0].k = -5;
  }
  return cells.map((c) => c.k);
}

/** A nested record: writing through a name bound to the inner record, and a shallow spread sharing that inner record. */
export function nestedRecordWrite(x: number): number[] {
  const outer = { inner: { v: x }, tag: 1 };
  const inner = outer.inner;
  inner.v = inner.v * 3;
  const copy = { ...outer };
  copy.inner.v = copy.inner.v + 1;
  copy.tag = 2;
  return [outer.inner.v, outer.tag, copy.tag, copy.inner === outer.inner ? 1 : 0];
}

/** The same row is pushed on every iteration and mutated in between: every entry shows the final value. */
export function sameRowPushedRepeatedly(n: number): number[] {
  const row = { v: 0 };
  const rows: { v: number }[] = [];
  for (let i = 0; i < n; i++) {
    rows.push(row);
    row.v = row.v + i;
  }
  return rows.map((r) => r.v);
}

/** An object stored in a record field is the same object as the name it came from. */
export function identityThroughHolder(x: number): number[] {
  const a = { v: x };
  const holder: { o: { v: number } } = { o: a };
  holder.o.v = holder.o.v + 7;
  return [a.v, holder.o === a ? 1 : 0];
}

/** One array held by two records: a push shows through both; reassigning one record's list leaves the other alone. */
export function sharedArrayTwoRecords(x: number): number[] {
  const shared: number[] = [x];
  const p: { list: number[] } = { list: shared };
  const q: { list: number[] } = { list: shared };
  p.list.push(2);
  q.list = q.list.concat([3]);
  return [shared.length, p.list.length, q.list.length];
}

/** `slice()` copies: a copy taken in a loop keeps its length, and a later write to a copy does not reach the source. */
export function sliceCopiesIndependent(n: number): number[] {
  const base: number[] = [];
  const snaps: number[] = [];
  for (let i = 0; i < n; i++) {
    base.push(i);
    snaps.push(base.slice().length);
  }
  const copy = base.slice();
  copy[0] = 100;
  return [base.length, snaps.length, copy[0], base[0]];
}

/** An object pushed into an array is still found by `includes` after it is mutated; a slice shares its elements. */
export function objectIdentityInArrayAfterWrite(x: number): number[] {
  const o = { v: x };
  const list: { v: number }[] = [o];
  o.v = o.v + 1;
  const found = list.includes(o) ? 1 : 0;
  const sameFirst = list[0] === o ? 1 : 0;
  const clone: { v: number }[] = list.slice();
  clone[0].v = 50;
  return [found, sameFirst, o.v, clone.length];
}

/** An array stored in a record is mutated through an alias and through the record; both see every push. */
export function recordOfArrayPush(x: number): number[] {
  const g: { items: number[]; count: number } = { items: [], count: 0 };
  const alias = g.items;
  alias.push(x);
  g.items.push(x + 1);
  g.count = g.items.length;
  return [alias.length, g.count, alias[1]];
}

/** `reverse` mutates the caller's array in place; the function returns that same array. */
export function reverseCallerArray(xs: number[]): number[] {
  const alias = xs;
  alias.reverse();
  return xs;
}

/** `splice` through a second name removes an element that the first name no longer holds. */
export function spliceAliasedArray(xs: number[]): number[] {
  const ref = xs;
  const removed = ref.splice(1, 1);
  return [xs.length, removed.length, removed.length > 0 ? removed[0] : -1];
}

/** Objects carrying their original index are sorted by a key; the index order shows the stable order of equal keys. */
export function sortObjectsByKey(xs: number[]): number[] {
  const items: { k: number; i: number }[] = [];
  for (let i = 0; i < xs.length; i++) {
    items.push({ k: xs[i], i: i });
  }
  items.sort((p, q) => p.k - q.k);
  return items.map((it) => it.i);
}

/** Nested arrays: a row taken from a grid is the row in the grid, and a row put back into it is shared again. */
export function nestedArrayRowAlias(x: number): number[] {
  const grid: number[][] = [[0, 0], [0, 0]];
  const row = grid[0];
  row[1] = x;
  const copyRow = grid[1].slice();
  grid[1] = row;
  row[0] = x + 1;
  return [grid[0][1], grid[1][0], copyRow[0], grid[1] === row ? 1 : 0];
}
