export function p00() {
  const saved = RegExp;
  const t = { s: "" };
  const rx = /q/;
  const a = (s: string) => { t.s += s; return rx; };
  function arg() {
    t.s += "a";
    Reflect.set(globalThis, "RegExp", () => /r/);
    return "b";
  }
  try {
    Reflect.set(globalThis, "RegExp", a);
    return RegExp(arg()) === rx && t.s === "ab";
  } finally {
    Reflect.set(globalThis, "RegExp", saved);
  }
}

export function p01() {
  const saved = RegExp;
  const t = { s: "" };
  function arg() {
    t.s += "a";
    Reflect.set(globalThis, "RegExp", saved);
    return "x";
  }
  try {
    Reflect.set(globalThis, "RegExp", () => { t.s += "b"; return /x/; });
    new RegExp(arg());
    return false;
  } catch (e) {
    return e instanceof TypeError && t.s === "a" && RegExp === saved;
  } finally {
    Reflect.set(globalThis, "RegExp", saved);
  }
}

export function p02() {
  const saved = RegExp;
  const t = { s: "" };
  class C {
    constructor(s: string) { t.s += s; }
  }
  function arg() {
    Reflect.set(globalThis, "RegExp", saved);
    t.s += "a";
    return "b";
  }
  try {
    Reflect.set(globalThis, "RegExp", C);
    const result = new RegExp(arg());
    return result instanceof C && RegExp === saved && t.s === "ab";
  } finally {
    Reflect.set(globalThis, "RegExp", saved);
  }
}

export function p03() {
  const t = { s: "" };
  const o = {
    n: 2,
    get f() {
      t.s += "g";
      return function(this: {n: number}, x: number) {
        t.s += "f";
        return this.n + x;
      };
    }
  };
  function key(): "f" { t.s += "k"; return "f"; }
  function arg() {
    t.s += "a";
    o.n = 7;
    Object.defineProperty(o, "f", { value: () => 10 });
    return 3;
  }
  return o[key()](arg()) === 10 && t.s === "kgaf";
}

export function p04() {
  const t = { s: "", enabled: false };
  const o = {
    n: 4,
    get f() {
      t.s += "g";
      if (!t.enabled) return undefined;
      return function(this: {n: number}, v: number) {
        t.s += "f";
        return this.n + v;
      };
    }
  };
  function arg() { t.s += "a"; return 8; }
  const first = o.f?.(arg());
  t.enabled = true;
  const next = o.f?.(arg());
  return first === undefined && next === 12 && t.s === "ggaf";
}

export function p05() {
  const t = { s: "" };
  const old = {
    n: 1,
    f(v: number) { t.s += "f"; return this.n + v; }
  };
  const box = { o: old };
  const change = {
    get arg() {
      t.s += "a";
      box.o = {n: 8, f(v: number) { t.s += "x"; return v; }};
      old.n = 4;
      return 3;
    }
  };
  return box.o.f(change.arg) === 7 && box.o !== old && t.s === "af";
}

export function p06() {
  const t = { s: "" };
  const obj = {};
  Object.setPrototypeOf(obj, Function.prototype);
  const holder = { f: obj as (n: number) => number };
  function arg() {
    t.s += "a";
    holder.f = () => 6;
    return 2;
  }
  try {
    holder.f(arg());
    return false;
  } catch (e) {
    return e instanceof TypeError && t.s === "a" && holder.f(1) === 6;
  }
}

export function p07() {
  const t = { s: "" };
  class C { constructor() { t.s += "c"; } }
  function arg() { t.s += "a"; return 1; }
  try {
    (C as unknown as (x: number) => void)(arg());
    return false;
  } catch (e) {
    return e instanceof TypeError && t.s === "a";
  }
}

export function p08() {
  const t = { s: "" };
  const f = () => { t.s += "f"; return []; };
  Object.defineProperty(f, "prototype", { value: {} });
  const provider = { get [Symbol.species]() { t.s += "s"; return f; } };
  const a = [[1]];
  Object.defineProperty(a, "constructor", { value: provider });
  Object.defineProperty(a, "0", { get() { t.s += "x"; return [1]; } });
  try {
    a.flat();
    return false;
  } catch (e) {
    return e instanceof TypeError && t.s === "s";
  }
}

export function p09() {
  const t = { s: "" };
  class Out {
    constructor(n: number) { t.s += n === 1 && new.target === Out ? "c" : "x"; }
  }
  const f = Out.bind(undefined);
  const a = [3];
  Object.defineProperty(a, "constructor", { value: { [Symbol.species]: f } });
  const result = a.map(v => { t.s += "m"; return v + 1; });
  return result instanceof Out && result[0] === 4 && t.s === "cm";
}

export function p10() {
  const t = { s: "" };
  const r = /x/;
  Object.defineProperty(r, Symbol.search, {
    configurable: true,
    get() {
      t.s += "g";
      Object.defineProperty(r, Symbol.search, { value: () => 7 });
      return function(this: RegExp, v: string) {
        t.s += this === r ? "r" : "x";
        return v === "abc" ? 7 : 8;
      };
    }
  });
  return "abc".search(r) === 7 && t.s === "gr";
}

export function p11() {
  const t = { s: "" };
  const r = /a/;
  Object.defineProperty(r, Symbol.replace, { configurable: true, get() {
    t.s += "g";
    return () => "ok";
  }});
  function arg() {
    t.s += "a";
    Object.defineProperty(r, Symbol.replace, { value: function(this: RegExp, s: string, x: string) {
      t.s += this === r ? "r" : "x";
      return s + x;
    }});
    return "k";
  }
  return "o".replace(r, arg()) === "ok" && t.s === "ar";
}

export function p12() {
  const t = { s: "" };
  const target = (n: number) => { t.s += "f"; return n; };
  const handler: ProxyHandler<typeof target> = {
    apply() { t.s += "o"; return 5; }
  };
  const holder = { f: new Proxy(target, handler) };
  function arg() {
    t.s += "a";
    handler.apply = function(this: ProxyHandler<typeof target>, fn, recv, args) {
      t.s += this === handler && fn === target && recv === holder ? "p" : "x";
      return args[0];
    };
    return 5;
  }
  return holder.f(arg()) === 5 && t.s === "ap";
}

export function p13() {
  const t = { s: "" };
  class Base { constructor(x: number) { t.s += "b"; } }
  class Derived extends Base {}
  const marker = {};
  const wrap = new Proxy(Base, {
    construct(fn, args, nt) {
      t.s += fn === Base && nt === Derived && args[0] === 3 ? "c" : "x";
      return marker;
    }
  });
  const args = {length: 1, get 0() { t.s += "a"; return 3; }};
  return Reflect.construct(wrap, args, Derived) === marker && t.s === "ac";
}

export function p14() {
  const t = { s: "" };
  const a = { s: "a" };
  const b = { s: "b" };
  function f(this: {s: string}, x: string, y: string, z: string) {
    t.s += this.s + x + y + z;
    return this;
  }
  const g = f.bind(a, "x").bind(b, "y");
  return g.call(b, "z") === a && t.s === "axyz";
}

export function p15() {
  const t = { s: "" };
  const marker = {};
  const it = {
    [Symbol.iterator]() {
      t.s += "i";
      return {
        next(): IteratorResult<number> { t.s += "n"; throw marker; },
        return(): IteratorResult<number> { t.s += "r"; return {done: true, value: 0}; }
      };
    }
  };
  const f = 1 as unknown as (...args: number[]) => void;
  try {
    f(...it);
    return false;
  } catch (e) {
    return e === marker && t.s === "in";
  }
}

export function p16() {
  const t = { s: "" };
  class Base {
    n = 2;
    get m() {
      t.s += "g";
      return function(this: Base, v: number) { t.s += "f"; return this.n + v; };
    }
  }
  class Child extends Base {
    alter() {
      t.s += "a";
      this.n = 8;
      Object.defineProperty(Base.prototype, "m", {value: () => 10});
      return 2;
    }
    go() { return super.m(this.alter()); }
  }
  return new Child().go() === 10 && t.s === "gaf";
}

export function p17() {
  const saved = Symbol;
  const token: symbol = saved("key");
  const t = { s: "" };
  const obj = { [token]: 7 };
  function arg() {
    t.s += "a";
    Reflect.set(globalThis, "Symbol", saved);
    return "key";
  }
  try {
    Reflect.set(globalThis, "Symbol", (s: string) => { t.s += s; return token; });
    const alias = Symbol;
    const result: symbol = alias(arg());
    return result === token && Reflect.get(obj, result) === 7 && t.s === "akey" && Symbol === saved;
  } finally {
    Reflect.set(globalThis, "Symbol", saved);
  }
}
