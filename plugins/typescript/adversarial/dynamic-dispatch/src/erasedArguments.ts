// Erased annotations must never certify the runtime representation.
// Helpers are top-level so both declaration and closure calling conventions are covered.
type Box = { n: number };
function scalar(x: number) { return x; }
function left(x: number, y: number) { return x; }
function equal(x: number, y: number) { return x === y; }
function receiver(this: number) { return this; }
function throughRest(...values: number[]) { return values[1]; }
function plusOne(x: number) { return x + 1; }

export function localAlias() {
  const call = scalar as unknown as (x: Box) => Box;
  const x = {n: 1};
  const y = call(x);
  x.n = 4;
  return y === x && y.n === 4;
}

export function closureAlias() {
  const call = ((x: number) => x) as unknown as (x: Box) => Box;
  const x = {n: 1};
  const y = call(x);
  y.n = 2;
  return x === y && x.n === 2;
}

export function applyIdentity() {
  const x = {n: 3};
  const y = Reflect.apply(scalar, undefined, [x as unknown as number]) as unknown as Box;
  x.n = 5;
  return y === x && y.n === 5;
}

export function applyEquality() {
  const f = equal as unknown as (a: Box, b: Box) => boolean;
  const x = {n: 1};
  const y = {n: 1};
  return Reflect.apply(f, null, [x, x]) && !Reflect.apply(f, null, [x, y]);
}

export function applyReceiver() {
  const f = receiver as unknown as (this: Box) => Box;
  const x = {n: 1};
  const y = Reflect.apply(f, x, []);
  y.n = 7;
  return x === y && x.n === 7;
}

export function applyListMutation() {
  const log = {s: ""};
  const x = {n: 1};
  const args = {
    length: 2,
    get 0() { log.s += "a"; return x; },
    get 1() { log.s += "b"; x.n = 8; return x; }
  };
  const y = Reflect.apply(left as Function, null, args) as Box;
  return log.s === "ab" && y === x && y.n === 8;
}

export function restAliasing() {
  const x = {n: 1};
  const f = throughRest as unknown as (...xs: Box[]) => Box;
  const y = f.bind(undefined, x)(x);
  x.n = 6;
  return x === y && y.n === 6;
}

export function noSnapshotGetter() {
  const log = {s: ""};
  const x = { get n() { log.s += "g"; return 2; } };
  const f = scalar as unknown as (v: Box) => Box;
  const y = Reflect.apply(f, null, [x]);
  log.s += "a";
  return y === x && y.n === 2 && log.s === "ag";
}

export function eraseNumericAdd() {
  const log = {s: ""};
  const x = {[Symbol.toPrimitive](hint: string) { log.s += hint; return "2"; }};
  const f = plusOne as unknown as (v: object) => string;
  return Reflect.apply(f, undefined, [x]) === "21" && log.s === "default";
}

export function constructReturnsArgument() {
  const x = {n: 1};
  const f = scalar as unknown as new (v: Box) => Box;
  const y = Reflect.construct(f, [x]);
  y.n = 9;
  return y === x && x.n === 9;
}

export function constructListMutation() {
  const log = {s: ""};
  const x = {n: 1};
  const args = {
    length: 2,
    get 0() { log.s += "a"; return x; },
    get 1() { log.s += "b"; x.n = 7; return {n: 7}; }
  };
  const y = Reflect.construct(left as Function, args) as Box;
  return log.s === "ab" && y === x && y.n === 7;
}

class Redirect {
  constructor(x: number) { return x as unknown as Redirect; }
}
export function classReturnsArgument() {
  const x = {n: 1};
  const K = Redirect as unknown as new (v: Box) => Box;
  const y = new K(x);
  x.n = 6;
  return y === x && y.n === 6;
}

class First {
  arg: number;
  readonly source = 1;
  constructor(x: number) { this.arg = x; }
}
class Second {
  arg: number;
  readonly source = 2;
  constructor(x: number) { this.arg = x; }
}
type Factory = new (v: Box) => {arg: Box, source: number};

export function capturedClassMutation() {
  const x = {n: 3};
  const holder = {K: First as unknown as Factory};
  function argument() {
    holder.K = Second as unknown as Factory;
    x.n = 5;
    return x;
  }
  const a = new holder.K(argument());
  const b = new holder.K(x);
  b.arg.n = 7;
  return a.source === 1 && b.source === 2 && a.arg === x && b.arg === a.arg && a.arg.n === 7;
}

export function constructCapturesClass() {
  const x = {n: 3};
  const holder = {K: First as unknown as Factory};
  const log = {s: ""};
  const args = {length: 1, get 0() {
    log.s += "g";
    holder.K = Second as unknown as Factory;
    x.n = 8;
    return x;
  }};
  const a = Reflect.construct(holder.K as Function, args) as {arg: Box, source: number};
  const b = Reflect.construct(holder.K, [x]);
  return log.s === "g" && a.source === 1 && b.source === 2 && a.arg === x && b.arg === x && a.arg.n === 8;
}
