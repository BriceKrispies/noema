// Evaluation order (WG-6689): every function logs the order in which its subexpressions ran and answers the log with the
// value, so a translation that evaluates in another order, or evaluates a short-circuited operand, gives another answer.

function tick(log: string[], tag: string, v: number): number {
  log.push(tag);
  return v;
}

function tickS(log: string[], tag: string, v: string): string {
  log.push(tag);
  return v;
}

function show(log: string[], r: number): string {
  return log.join(",") + "=" + r;
}

function sum3(x: number, y: number, z: number): number {
  return x * 100 + y * 10 + z;
}

// Call arguments, left to right.
export function callArgs(a: number): string {
  const log: string[] = [];
  const r = sum3(tick(log, "a", a), tick(log, "b", a + 1), tick(log, "c", a + 2));
  return show(log, r);
}

// A non-commutative operator: the left operand is evaluated first.
export function operands(a: number): string {
  const log: string[] = [];
  const r = tick(log, "l", a) - tick(log, "m", 3) * tick(log, "r", a + 1);
  return show(log, r);
}

export function comparison(a: number): string {
  const log: string[] = [];
  const r = tick(log, "l", a) < tick(log, "r", 2) ? 1 : 0;
  return show(log, r);
}

// The receiver, then the arguments.
class Adder {
  base: number;
  constructor(base: number) {
    this.base = base;
  }
  plus(n: number): number {
    return this.base + n;
  }
}

function holder(log: string[], base: number): Adder {
  log.push("recv");
  return new Adder(base);
}

export function memberThenArgs(a: number): string {
  const log: string[] = [];
  const r = holder(log, a).plus(tick(log, "arg", 10));
  return show(log, r);
}

// Template parts in order.
export function templateParts(a: number): string {
  const log: string[] = [];
  const s = `${tick(log, "x", a)}-${tick(log, "y", a + 1)}-${tickS(log, "z", "q")}`;
  return log.join(",") + "=" + s;
}

// Short circuit: the right operand is not evaluated.
export function andOr(a: number, b: number): string {
  const log: string[] = [];
  const r = tick(log, "a", a) && tick(log, "b", b) || tick(log, "c", 7);
  return show(log, r);
}

export function nullish(a: number | undefined, b: number): string {
  const log: string[] = [];
  const left = a === undefined ? undefined : tick(log, "pre", a);
  const r = left ?? tick(log, "right", b);
  return show(log, r);
}

export function conditional(a: number): string {
  const log: string[] = [];
  const r = tick(log, "c", a) > 0 ? tick(log, "t", 1) : tick(log, "f", 2);
  return show(log, r);
}

// Member key, then value: `o[k()] = v()`; the value is the expression's value.
function target(log: string[], arr: number[]): number[] {
  log.push("target");
  return arr;
}

export function keyThenValue(i: number, v: number): string {
  const log: string[] = [];
  const arr = [0, 0, 0];
  target(log, arr)[tick(log, "key", i)] = tick(log, "value", v);
  return log.join(",") + "=" + arr.join("/");
}

export function assignValue(i: number, v: number): string {
  const log: string[] = [];
  const arr = [0, 0, 0];
  const r = (target(log, arr)[tick(log, "key", i)] = tick(log, "value", v)) + 1;
  return log.join(",") + "=" + arr.join("/") + ":" + r;
}

// Chained and nested assignments as values.
export function chained(a: number): string {
  let x = 0;
  let y = 0;
  const o = { p: 0, q: 0 };
  y = x = a;
  o.p = o.q = a + 1;
  const z = (x = x + 5) * 2 + (y = y + 1);
  return x + "/" + y + "/" + z + "/" + o.p + "/" + o.q;
}

// Compound assignment reads the target before the right operand runs.
function bump(o: { n: number }): number {
  o.n = o.n + 100;
  return 1;
}

export function compoundProperty(a: number): string {
  const o = { n: a };
  o.n += bump(o);
  return "n=" + o.n;
}

export function compoundLocal(a: number): string {
  let x = a;
  x += (x = 10, 1);
  return "x=" + x;
}

export function compoundValue(a: number): string {
  const o = { n: a };
  let y = 1;
  const r = (o.n *= 3) + (y += 2);
  return o.n + "/" + y + "/" + r;
}

// Logical assignment: the right operand runs only when the target does not decide it.
export function logicalAssign(a: number | undefined, b: number): string {
  const log: string[] = [];
  let x: number | undefined = a;
  const r = (x ??= tick(log, "rhs", b));
  return log.join(",") + "=" + r + "/" + x;
}

export function orAssign(a: number, b: number): string {
  const log: string[] = [];
  const o = { v: a };
  const r = (o.v ||= tick(log, "rhs", b));
  return log.join(",") + "=" + r + "/" + o.v;
}

// Destructuring assignment, from a source evaluated first; a swap reads both sides before writing.
export function swap(a: number, b: number): string {
  let x = a;
  let y = b;
  [x, y] = [y, x];
  return x + "/" + y;
}

export function objectPattern(a: number): string {
  const log: string[] = [];
  let p = 0;
  let q = 0;
  ({ p, q } = { p: tick(log, "p", a), q: tick(log, "q", a + 1) });
  return log.join(",") + "=" + p + "/" + q;
}

// Increments in operands: the old value of a postfix, the new value of a prefix.
export function incrementOrder(a: number): string {
  let x = a;
  const r = x++ * 10 + ++x;
  return x + "/" + r;
}

export function elementIncrement(i: number): string {
  const arr = [5, 6, 7];
  let k = i;
  arr[k++] = k;
  return arr.join("/") + ":" + k;
}

// An effect inside a throw path: the later operands are not evaluated after a throw.
function boom(log: string[], bad: boolean): number {
  log.push("boom");
  if (bad) {
    throw new Error("bad");
  }
  return 1;
}

export function throwStops(bad: boolean): string {
  const log: string[] = [];
  try {
    const r = sum3(tick(log, "a", 1), boom(log, bad), tick(log, "c", 3));
    return show(log, r);
  } catch (e) {
    return log.join(",") + "!" + (e as Error).message;
  }
}

// Await inside expressions, in evaluation order.
async function later(log: string[], tag: string, v: number): Promise<number> {
  log.push(tag);
  return v;
}

export async function awaitOperands(a: number): Promise<string> {
  const log: string[] = [];
  const r = (await later(log, "l", a)) - (await later(log, "r", 3)) * 2;
  return show(log, r);
}

export async function awaitArgs(a: number): Promise<string> {
  const log: string[] = [];
  const r = sum3(await later(log, "a", a), tick(log, "b", 2), await later(log, "c", 3));
  return show(log, r);
}

export async function awaitConditional(a: number): Promise<string> {
  const log: string[] = [];
  const r = (await later(log, "c", a)) > 0 ? await later(log, "t", 1) : await later(log, "f", 2);
  return show(log, r);
}

export async function awaitShortCircuit(a: number): Promise<string> {
  const log: string[] = [];
  const r = (await later(log, "a", a)) || (await later(log, "b", 9));
  return show(log, r);
}

export async function awaitKey(i: number): Promise<string> {
  const log: string[] = [];
  const arr = [10, 20, 30];
  const r = arr[await later(log, "key", i)] + (await later(log, "add", 1));
  return show(log, r);
}

export async function awaitAssign(a: number): Promise<string> {
  const log: string[] = [];
  const o = { n: 0 };
  let x = 0;
  x = await later(log, "x", a);
  o.n = (await later(log, "n", a + 1)) + x;
  return log.join(",") + "=" + x + "/" + o.n;
}

export async function awaitTemplate(a: number): Promise<string> {
  const log: string[] = [];
  const s = `${await later(log, "p", a)}:${await later(log, "q", a + 1)}`;
  return log.join(",") + "=" + s;
}

// Literals: elements and members in source order, a computed key before its value.
export function literals(a: number): string {
  const log: string[] = [];
  const arr = [tick(log, "a0", a), tick(log, "a1", a + 1), tick(log, "a2", a + 2)];
  const obj = { x: tick(log, "ox", 1), y: tick(log, "oy", 2), [tickS(log, "key", "k")]: tick(log, "ov", 3) };
  return log.join(",") + "=" + arr.join("/") + ":" + obj.x + obj.y + obj.k;
}

function sumRest(first: number, ...xs: number[]): number {
  return first * 100 + xs[0] * 10 + xs[1];
}

export function spreadArgs(a: number): string {
  const log: string[] = [];
  const rest = [tick(log, "r0", a), tick(log, "r1", 2)];
  const r = sumRest(tick(log, "first", 1), ...rest);
  return show(log, r);
}

// Construction: the arguments in order.
class Pair {
  first: number;
  second: number;
  constructor(first: number, second: number) {
    this.first = first;
    this.second = second;
  }
  diff(): number {
    return this.first - this.second;
  }
}

export function constructorArgs(a: number): string {
  const log: string[] = [];
  const p = new Pair(tick(log, "first", a), tick(log, "second", 10));
  return show(log, p.diff());
}

// Unary operators and `typeof`, `void`, the comma operator.
export function unary(a: number): string {
  const log: string[] = [];
  const r = -tick(log, "neg", a) + (typeof tick(log, "ty", a)).length + (!tick(log, "not", a) ? 1 : 0);
  return show(log, r);
}

export function commaOrder(a: number): string {
  const log: string[] = [];
  const r = (log.push("first"), tick(log, "second", a));
  return show(log, r);
}

// Assignments in conditions and loop headers.
export function whileAssign(a: number): string {
  let n = a;
  let total = 0;
  while ((n = n - 1) >= 0) {
    total += n;
  }
  return n + "/" + total;
}

export function ifAssign(a: number): string {
  let x = 0;
  const log: string[] = [];
  if ((x = tick(log, "x", a)) > 1) {
    return "big" + x;
  }
  return log.join(",") + "small" + x;
}

export function conditionalAssign(a: number): string {
  let x = 0;
  let y = 0;
  const r = a > 0 ? (x = 1) : (y = 2);
  return x + "/" + y + "/" + r;
}

export function andAssign(a: number): string {
  let x = 0;
  let y = 0;
  const r = a > 0 && (x = a + 1);
  y = a > 0 || (y = 7) ? 1 : 2;
  return x + "/" + y + "/" + r;
}

// The iterable of a `for of` is evaluated once, before the first step.
function build(log: string[], n: number): number[] {
  log.push("build");
  const out: number[] = [];
  for (let i = 0; i < n; i++) {
    out.push(i * 2);
  }
  return out;
}

export function forOfEffect(a: number): string {
  const log: string[] = [];
  let sum = 0;
  for (const v of build(log, a)) {
    log.push("v" + v);
    sum += v;
  }
  return log.join(",") + "=" + sum;
}

// A `switch` discriminant and case tests are evaluated in order, up to the first match.
export function switchEffect(a: number): string {
  const log: string[] = [];
  switch (tick(log, "d", a)) {
    case tick(log, "c1", 1):
      log.push("one");
      break;
    case tick(log, "c2", 2):
      log.push("two");
      break;
    default:
      log.push("other");
  }
  return log.join(",");
}

// Read-modify-write of an element: the key is evaluated once, the old value is read before the right operand.
export function compoundElement(i: number, v: number): string {
  const log: string[] = [];
  const arr = [10, 20, 30];
  const r = (arr[tick(log, "key", i)] += tick(log, "value", v));
  return log.join(",") + "=" + arr.join("/") + ":" + r;
}

export function incrementProperty(a: number): string {
  const o = { n: a };
  const arr = [a, a + 1];
  const r = o.n++ + o.n++ * 10;
  const s = ++arr[1] + arr[1]++;
  return o.n + "/" + r + "/" + arr.join(",") + "/" + s;
}

export function nestedAssign(a: number): string {
  let x = 0;
  let y = 0;
  let z = 0;
  const log: string[] = [];
  x = y = z = tick(log, "v", a);
  return log.join(",") + "=" + x + y + z;
}

export function elementLogical(i: number, v: number): string {
  const log: string[] = [];
  const arr: (number | undefined)[] = [1, undefined, 0];
  const r = (arr[tick(log, "k", i)] ??= tick(log, "rhs", v));
  const q = (arr[tick(log, "k2", i)] &&= tick(log, "rhs2", v + 1));
  return log.join(",") + "=" + r + "/" + q + "/" + arr.join("/");
}

// Await in literals, in a construction, in conditions and across `finally`.
export async function awaitLiteral(a: number): Promise<string> {
  const log: string[] = [];
  const o = { p: await later(log, "p", a), q: [await later(log, "q0", a + 1), await later(log, "q1", a + 2)] };
  return log.join(",") + "=" + o.p + "/" + o.q.join("/");
}

export async function awaitNew(a: number): Promise<string> {
  const log: string[] = [];
  const p = new Pair(await later(log, "first", a), await later(log, "second", 10));
  return show(log, p.diff());
}

export async function awaitCondition(a: number): Promise<string> {
  const log: string[] = [];
  let n = 0;
  while ((await later(log, "w" + n, a - n)) > 0) {
    n++;
  }
  if ((await later(log, "i", n)) > 1) {
    return log.join(",") + "!" + n;
  }
  return log.join(",") + "." + n;
}

export async function awaitFinally(a: number): Promise<string> {
  const log: string[] = [];
  try {
    return log.join(",") + (await later(log, "r", a));
  } finally {
    log.push("fin");
  }
}

export async function awaitReceiver(a: number): Promise<string> {
  const log: string[] = [];
  const r = (await holderLater(log, a)).plus(await later(log, "arg", 10));
  return show(log, r);
}

async function holderLater(log: string[], base: number): Promise<Adder> {
  log.push("recv");
  return new Adder(base);
}

export async function awaitCompound(a: number): Promise<string> {
  const log: string[] = [];
  const o = { n: a };
  let x = a;
  o.n += await later(log, "o", 5);
  x *= await later(log, "x", 3);
  return log.join(",") + "=" + o.n + "/" + x;
}

export async function awaitThrows(a: number): Promise<string> {
  const log: string[] = [];
  try {
    const r = sum3(await later(log, "a", 1), await failing(log, a), await later(log, "c", 3));
    return show(log, r);
  } catch (e) {
    return log.join(",") + "!" + (e as Error).message;
  }
}

async function failing(log: string[], a: number): Promise<number> {
  log.push("failing");
  if (a > 0) {
    throw new Error("rejected" + a);
  }
  return 2;
}

// Iterating a host collection (WG-6977): the recorded elements walk (see fixtures/host-iteration); no case here.
export function hostIteration(root: ParentNode): number {
  let n = 0;
  for (const el of root.querySelectorAll("a")) {
    n += el.childElementCount;
  }
  return n;
}

// Negative: a destructuring assignment whose target is not a variable.
export function destructureToProperty(a: number): string {
  const o = { p: 0, q: 0 };
  [o.p, o.q] = [a, a + 1];
  return o.p + "/" + o.q;
}
