// Each export checks the original mutable-realm JS result including the trace.
function digits(a: number, b: number) { return a * 10 + b; }

export function snapshotDirect() {
  const xs: [number] = [2];
  const n = digits(...xs, (xs[0] = 7, 3));
  return n === 23 && xs[0] === 7;
}

export function abruptDirect() {
  const xs: [number] = [2];
  const log = {s: ""};
  const token = {};
  Object.defineProperty(xs, Symbol.iterator, {get() {log.s += "i"; throw token;}});
  try {
    digits(...xs, (log.s += "a", 3));
    return false;
  } catch (e) {
    return e === token && log.s === "i";
  }
}

export function spreadIndirect() {
  const log = {s: ""};
  const xs: [number] = [2];
  Object.defineProperty(xs, "0", {get() { log.s += "x"; return 2; }});
  const o = {
    get f() {
      log.s += "m";
      return function(this: unknown, a: number, b: number): number {
        log.s += this === o ? "f" : "!";
        return a * 10 + b;
      };
    }
  };
  const n = o.f(...xs, (log.s += "b", 3));
  return n === 23 && log.s === "mxbf";
}

export function spreadCall() {
  const log = {s: ""};
  const receiver = {n: 2};
  const fn = function(this: {n: number}, n: number) { log.s += "f"; return this.n + n; };
  const args: [typeof receiver, number] = [receiver, 3];
  Object.defineProperty(args, "1", {get() { log.s += "a"; receiver.n = 4; return 3; }});
  return fn.call(...args) === 7 && log.s === "af";
}

export function callShadowGetter() {
  const log = {s: ""};
  const arg = {};
  const f = (n: number) => { log.s += "f"; return n; };
  Object.defineProperty(f, "call", {get() {
    log.s += "g";
    return function(this: unknown, first: unknown, n: number) {
      log.s += this === f && first === arg ? "r" : "!";
      return n;
    };
  }});
  const n = f.call(arg, (log.s += "a", 3));
  return n === 3 && log.s === "gar";
}

export function callNullSkip() {
  const log = {s: ""};
  const f = (n: number) => { log.s += "f"; return n; };
  Object.defineProperty(f, "call", {get() {log.s += "g"; return undefined;}});
  const r = f.call?.(undefined, (log.s += "a", 1));
  return r === undefined && log.s === "g";
}

export function callCapture() {
  const log = {s: ""};
  const f = function(this: {x: number}, n: number) {log.s += "f"; return this.x + n;};
  const receiver = {x: 4};
  function arg() {
    log.s += "a";
    Object.defineProperty(f, "call", {value: () => {log.s += "r"; return 7;}});
    return 3;
  }
  const n = f.call(receiver, arg());
  const m = f.call(receiver, 3);
  return n === 7 && m === 7 && log.s === "afr";
}

export function callComputed() {
  const log = {s: ""};
  const f = function(this: {x: number}, n: number) {log.s += "f"; return this.x + n;};
  function key(): "call" {log.s += "k"; return "call";}
  return f[key()]({x: 4}, (log.s += "a", 3)) === 7 && log.s === "kaf";
}

export function referenceSelect(toggle = true) {
  const log = {s: ""};
  const o = {get f() {
    log.s += "g";
    return function(this: unknown): void { log.s += this === o ? "r" : this === undefined ? "u" : "!"; };
  }};
  (o.f)();
  (toggle ? o.f : o.f)();
  return log.s === "grgu";
}

export function optionalOnce() {
  const log = {s: ""};
  const o = {get f() {
    log.s += "g";
    return function(this: unknown, n: number): number {log.s += this === o ? "f" : "!"; return n;};
  }};
  function base() {log.s += "b"; return o;}
  function key(): "f" {log.s += "k"; return "f";}
  const n = base()?.[key()]?.((log.s += "a", 1));
  return n === 1 && log.s === "bkgaf";
}

export function stoppedVsGrouped() {
  const log = {s: ""};
  const holder = {get o(): undefined | {f(n: number): void} {log.s += "g"; return undefined;}};
  holder.o?.f((log.s += "x", 1));
  try {
    (holder.o?.f)!((log.s += "a", 1));
    return false;
  } catch (e) {
    return e instanceof TypeError && log.s === "gga";
  }
}

export function computedKeyCoercion() {
  const log = {s: ""};
  const o = {get f() {log.s += "g"; return (n: number) => n;}};
  const key = {[Symbol.toPrimitive](hint: string) {
    log.s += hint === "string" ? "k" : "!";
    return "f";
  }};
  const n = o[key as unknown as "f"]((log.s += "a", 2));
  return n === 2 && log.s === "kga";
}

export function callableObjectOrder() {
  const log = {s: ""};
  const o = {get f() {log.s += "g"; return {} as (n: number) => number;}};
  try {
    o.f((log.s += "a", 2));
    return false;
  } catch (e) {
    return e instanceof TypeError && log.s === "ga";
  }
}

export function expressionCalleeChanged() {
  const log = {s: ""};
  let f = (n: number) => {log.s += "f"; return n;};
  function acquire() {log.s += "g"; return f;}
  function arg() {
    log.s += "a";
    f = (n: number) => {log.s += "r"; return n;};
    return 2;
  }
  const x = acquire()?.(arg());
  return x === 2 && f(2) === 2 && log.s === "gafr";
}

class Parent {
  value() { return 1; }
}
class Child extends Parent {
  read() { return super.value(); }
}
export function superLiveTarget() {
  const child = new Child();
  const log = {s: ""};
  const home = Object.getPrototypeOf(child);
  const saved = Object.getPrototypeOf(home);
  const other = {value(this: unknown) { log.s += this === child ? "f" : "!"; return 1; }};
  try {
    Object.setPrototypeOf(home, other);
    return child.read() === 1 && log.s === "f";
  } finally {
    Object.setPrototypeOf(home, saved);
  }
}
