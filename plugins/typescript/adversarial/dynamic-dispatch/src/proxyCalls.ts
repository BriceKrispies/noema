// Each result witnesses both the selected operation and its observable effects.
export function missingForwards() {
  const log = {s: ""};
  const target = (x: number) => { log.s += "t"; return x + 1; };
  const p = new Proxy(target, {});
  return p((log.s += "a", 4)) === 5 && log.s === "at";
}

export function nullForwardsWithReceiver() {
  const log = {s: ""};
  const target = function(this: {n: number}, x: number) {log.s += "t"; return this.n + x;};
  const handler = {apply: null} as unknown as ProxyHandler<typeof target>;
  const obj = {n: 8, run: new Proxy(target, handler)};
  return obj.run((log.s += "a", 3)) === 11 && log.s === "at";
}

export function shallowTrapArray() {
  const item = {x: 0};
  const log = {s: ""};
  const target = (_v: typeof item) => {log.s += "t"; return false;};
  const handler = {
    apply(t: typeof target, recv: unknown, xs: (typeof item)[]): boolean {
      log.s += "p";
      if (this !== handler || t !== target || recv !== undefined || xs[0] !== item) return false;
      xs[0].x += 1;
      xs[0] = {x: 20};
      return Array.isArray(xs) && xs.length === 1 && xs[0].x === 20;
    }
  };
  const p = new Proxy(target, handler);
  return p(item) && item.x === 1 && log.s === "p";
}

export function freshArrayEachCall() {
  const state = {old: [] as number[], count: 0};
  const p = new Proxy((_x: number) => false, {
    apply(_t, _recv, xs: number[]) {
      if (state.old === xs || xs.length !== 1 || xs[0] !== 5) return false;
      state.old = xs;
      xs[0] = 7;
      state.count++;
      return true;
    }
  });
  return p(5) && p(5) && state.count === 2 && state.old[0] === 7;
}

export function inheritedGetterAndTrap() {
  const log = {s: ""};
  const target = (_n: number) => false;
  const handler = {};
  const parent = {get apply() {
    log.s += (this as unknown) === handler ? "g" : "G";
    return function(this: unknown, t: typeof target, recv: unknown, args: number[]) {
      log.s += this === handler ? "t" : "T";
      return t === target && recv === undefined && args[0] === 8;
    };
  }};
  Reflect.setPrototypeOf(handler, parent);
  const p = new Proxy(target, handler);
  return p((log.s += "a", 8)) && log.s === "agt";
}

export function getterFallsThroughOnNewHeap() {
  const state = {n: 0};
  const handler = {get apply() {state.n++; return undefined;}};
  const p = new Proxy((n: number) => state.n + n, handler);
  return p(9) === 10 && state.n === 1;
}

export function getterThrowsIdentity() {
  const log = {s: ""};
  const marker = {};
  const handler = {get apply(): never {log.s += "g"; throw marker;}};
  const p = new Proxy((_x: number) => {log.s += "t";}, handler);
  try { p((log.s += "a", 0)); return false; }
  catch (e) { return e === marker && log.s === "ag"; }
}

export function argumentThrowsBeforeLookup() {
  const log = {s: ""};
  const marker = {};
  const input = {get x(): number {log.s += "x"; throw marker;}};
  const handler = {get apply() {log.s += "g"; return undefined;}};
  const p = new Proxy((_x: number) => {log.s += "t";}, handler);
  try { p(input.x); return false; }
  catch (e) { return e === marker && log.s === "x"; }
}

export function trapThrowsIdentity() {
  const marker = Symbol("error");
  const log = {s: ""};
  const p = new Proxy(() => {log.s += "t";}, {apply() {log.s += "p"; throw marker;}});
  try { p(); return false; }
  catch (e) { return e === marker && log.s === "p"; }
}

export function trapReplacedDuringArguments() {
  const log = {s: ""};
  const handler = {apply() {log.s += "x"; return 5;}};
  const p = new Proxy((_x: number) => {log.s += "t"; return 5;}, handler);
  const replacement = () => {log.s += "r"; return 5;};
  const result = p((Reflect.set(handler, "apply", replacement), 1));
  return result === 5 && log.s === "r";
}

export function changingCalleeDoesNotChangeTrapTarget() {
  const target = (x: number) => x;
  const state = {s: ""};
  const p = new Proxy(target, {apply(t, recv, args) {
    state.s += (recv as {n: number}).n === 3 && t === target ? "p" : "P";
    return args[0];
  }});
  const holder = {n: 3, f: p};
  const replacement = (x: number) => {state.s += "r"; return x;};
  const first = holder.f((holder.f = replacement, 1));
  return first === 1 && holder.f(2) === 2 && state.s === "pr";
}

export function nestedTarget() {
  const log = {s: ""};
  const inner = new Proxy((x: number) => {log.s += "t"; return x;}, {
    apply(target, _recv, xs) {log.s += "i"; return target(xs[0]);}
  });
  const outer = new Proxy(inner, {get apply() {log.s += "o"; return undefined;}});
  return typeof outer === "function" && outer(5) === 5 && log.s === "oit";
}

export function nestedTrap() {
  const log = {s: ""};
  const target = (_x: number) => 0;
  const trap = new Proxy((_t: typeof target, _recv: unknown, _xs: number[]) => 1, {
    apply(_target, _receiver, params) {
      log.s += "n";
      return params[0] === target && params[1] === undefined ? params[2][0] : 0;
    }
  });
  const p = new Proxy(target, {apply: trap});
  return p(7) === 7 && log.s === "n";
}

export function nonCallableTrap() {
  const log = {s: ""};
  const target = () => {log.s += "t";};
  const handler = {get apply() {log.s += "g"; return 1;}} as unknown as ProxyHandler<typeof target>;
  const p = new Proxy(target, handler);
  try { p(); return false; }
  catch (e) { return e instanceof TypeError && log.s === "g"; }
}

export function nonCallableTargetSkipsTrap() {
  const log = {s: ""};
  const handler = {get apply() {log.s += "g"; return () => true;}};
  const p = new Proxy({}, handler) as unknown as (n: number) => boolean;
  try { p((log.s += "a", 1)); return false; }
  catch (e) { return e instanceof TypeError && log.s === "a"; }
}

export function proxyInterceptsUnimplementedMatcher() {
  const marker = /b/;
  const log = {s: ""};
  const p = new Proxy(RegExp, {apply(target, recv, args) {
    log.s += target === RegExp && recv === undefined ? "p" : "P";
    return args[0] === "(" && args[1] === "gg" ? marker : /c/;
  }});
  return p("(", "gg") === marker && log.s === "p";
}

export function reflectApplyCopiesArgumentList() {
  const data = {n: 1};
  const src: [typeof data] = [data];
  const receiver = {};
  const p = new Proxy((_x: typeof data) => false, {
    apply(_target, recv, args) {
      if (recv !== receiver || args === src || args[0] !== data) return false;
      args[0].n++;
      args[0] = {n: 20};
      return true;
    }
  });
  return Reflect.apply(p, receiver, src) && src[0] === data && data.n === 2;
}
