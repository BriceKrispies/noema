// Discarded expression values still propagate state and abrupt completion.
export function shortWrite() {
  let n = 0;
  let x: number | undefined;
  n === 0 && (n += 2);
  n === 2 || (n = 8);
  x ?? (x = n + 3);
  return n * 10 + x!;
}

function attach(parent: { child: number } | null, n: number) {
  parent !== null && (parent.child = n);
}
export function conditionalLink() {
  const parent = { child: 1 };
  attach(null, 20);
  attach(parent, 7);
  return parent.child;
}

function blow(): never { throw 9; }
export function guardedThrow() {
  let n = 0;
  try {
    n > 0 && blow();
    n === 0 && (n = 2, blow());
    return -1;
  } catch (e) { return n; }
}

export function pushOrder() {
  const xs = [3];
  const alias = xs;
  const n = xs.push(xs.length, alias.length, xs.push(5));
  return n === 5 && xs[1] === 5 && alias[2] === 1 && xs[3] === 1 && alias[4] === 2;
}

export function pushThrow() {
  const xs = [1];
  try { xs.push(2, blow()); }
  catch { return xs.length; }
  return -1;
}

export function pushRebind() {
  let xs = [4];
  const alias = xs;
  xs.push(5, (xs = [9])[0]);
  return alias.length === 3 && alias[2] === 9 && xs.length === 1 && xs[0] === 9;
}

export function pushClosure() {
  const seen: number[] = [];
  const keep = (v: number) => seen.push(v);
  const a = keep(10);
  const b = keep(20);
  return a * 100 + b * 10 + seen.length;
}

export function pushStatement() {
  const xs = [1];
  xs.push(xs.length, xs.length);
  return xs[1] === 1 && xs[2] === 1 && xs.push() === 3;
}

export function pushOverride() {
  const xs = [1];
  Reflect.set(xs, "push", () => 91);
  return xs.push(3);
}

export function loopPairs() {
  let total = 0;
  for (const [a, , b] of [[1, 2, 3], [2, 3, 7]]) {
    if (a === 1) continue;
    total += a * b;
  }
  return total;
}

export function loopFields() {
  let total = 0;
  for (const {left, right} of [{left: 1, right: 3}, {left: 2, right: 5}]) {
    total += left * right;
  }
  return total;
}

export function loopReadEffects() {
  let n = 1;
  const obj = {get a() { n++; return n; }, get b() { n *= 3; return n; }};
  for (const {a, b} of [obj]) return a * 10 + b;
  return -1;
}

export function loopMap() {
  const m = new Map<number, number>();
  m.set(2, 4);
  m.set(3, 9);
  let n = 0;
  for (const [key, value] of m) n += key * value;
  return n;
}
