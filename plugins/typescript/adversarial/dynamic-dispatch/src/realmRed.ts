// Ordinary reference runtime. Each case restores realm mutations even on abrupt completion.
// Same-value pairs additionally test whether the selected method and getter really ran.
export function staticBrandReplacement() {
  const prior = Array;
  const a = [1];
  const log = {s: ""};
  const fake = { isArray(this: unknown, v: unknown): boolean {
    log.s += this === fake && v === a ? "r" : "R";
    return true;
  }};
  try {
    Reflect.set(globalThis, "Array", fake);
    const actual = Array.isArray(a);
    return actual && log.s === "r";
  } finally {
    Reflect.set(globalThis, "Array", prior);
  }
}

export function staticBrandGetter() {
  const prior = Array;
  const log = {s: ""};
  const a = [1];
  const fake = { get isArray(): (v: unknown) => boolean {
    log.s += "g";
    return function(this: unknown, v: unknown) {
      log.s += this === fake && v === a ? "r" : "R";
      return false;
    };
  }};
  try {
    Reflect.set(globalThis, "Array", fake);
    const result = Array.isArray((log.s += "a", a));
    return !result && log.s === "gar";
  } finally {
    Reflect.set(globalThis, "Array", prior);
  }
}

export function instanceBrandOverride() {
  const saved = Array;
  const a = [1];
  const log = {s: ""};
  const fake = { [Symbol.hasInstance](x: unknown) {
    log.s += x === a ? "i" : "I"; return true;
  }};
  try {
    Reflect.set(globalThis, "Array", fake);
    return a instanceof Array && log.s === "i";
  } finally {
    Reflect.set(globalThis, "Array", saved);
  }
}

export function speciesMap() {
  const a = [1];
  const log = {s: ""};
  const ctor = {get [Symbol.species]() { log.s += "s"; return null; }};
  Object.defineProperty(a, "constructor", {get() { log.s += "c"; return ctor; }});
  const result = a.map(x => { log.s += "m"; return x; });
  return result[0] === 1 && log.s === "csm";
}

export function speciesFilter() {
  const a = [1];
  const log = {s: ""};
  const marker = {};
  Object.defineProperty(a, "constructor", {get() { log.s += "c"; throw marker; }});
  try {
    a.filter(() => { log.s += "f"; return true; });
    return false;
  } catch (e) {
    return e === marker && log.s === "c";
  }
}

export function speciesSlice() {
  const a = [1];
  const log = {s: ""};
  Object.defineProperty(a, "constructor", {get() { log.s += "c"; return undefined; }});
  const result = a.slice(0);
  return result[0] === 1 && log.s === "c";
}

export function speciesConcat() {
  const a = [1];
  const log = {s: ""};
  Object.defineProperty(a, "constructor", {get() { log.s += "c"; return undefined; }});
  const result = a.concat([2]);
  return result[0] === 1 && result[1] === 2 && log.s === "c";
}

export function inheritedConstructorRead() {
  const p = Array.prototype;
  const d = Object.getOwnPropertyDescriptor(p, "constructor")!;
  const log = {s: ""};
  const a = [7];
  try {
    Object.defineProperty(p, "constructor", {configurable: true, get() {
      log.s += (this as unknown) === a ? "g" : "G"; return undefined;
    }});
    const b = a.map(x => x);
    return b[0] === 7 && log.s === "g";
  } finally {
    Object.defineProperty(p, "constructor", d);
  }
}

export function inheritedSpeciesRead() {
  const ctor = Array;
  const d = Object.getOwnPropertyDescriptor(ctor, Symbol.species)!;
  const log = {s: ""};
  const a = [7];
  try {
    Object.defineProperty(ctor, Symbol.species, {configurable: true, get() {
      log.s += (this as unknown) === ctor ? "g" : "G"; return undefined;
    }});
    const b = a.slice(0);
    return b[0] === 7 && log.s === "g";
  } finally {
    Object.defineProperty(ctor, Symbol.species, d);
  }
}

export function flatSpeciesIdentity() {
  const ctor = Array;
  const d = Object.getOwnPropertyDescriptor(ctor, Symbol.species)!;
  const log = {s: ""};
  const a = [[7]];
  try {
    Object.defineProperty(ctor, Symbol.species, {configurable: true, get() {
      log.s += (this as unknown) === ctor ? "g" : "G"; return ctor;
    }});
    const b = a.flat();
    return b.length === 1 && b[0] === 7 && log.s === "g";
  } finally {
    Object.defineProperty(ctor, Symbol.species, d);
  }
}

export function flatAliasReceiver() {
  const a = [[3]];
  const b = [[3]];
  const log = {s: ""};
  const old = a.flat;
  let selected = a;
  Reflect.set(a, "flat", function(this: unknown) {
    log.s += this === a ? "a" : "A";
    return [3];
  });
  const first = selected.flat((selected = b, Reflect.set(a, "flat", old), 1));
  const second = selected.flat();
  return first[0] === 3 && second[0] === 3 && selected === b && log.s === "a";
}

export function flatPrototypeAlias() {
  const a = [[3]];
  const original = a.flat;
  const proto = Reflect.getPrototypeOf(a)!;
  const log = {s: ""};
  try {
    Reflect.set(proto, "flat", function(this: unknown) {
      log.s += this === a ? "r" : "R"; return [3];
    });
    const b = a.flat((log.s += "a", Reflect.set(proto, "flat", original), 1));
    const c = a.flat();
    return b[0] === 3 && c[0] === 3 && log.s === "ar";
  } finally {
    Reflect.set(proto, "flat", original);
  }
}

export function flatDetached() {
  const fn = [[1]].flat as unknown as (level: number) => unknown;
  const log = {s: ""};
  try {
    fn((log.s += "a", 1));
    return false;
  } catch (e) {
    return e instanceof TypeError && log.s === "a";
  }
}

export function valuesCapturedAlias() {
  const ctor = Object;
  const v = ctor.values;
  const a = { x: 2 };
  const log = {s: ""};
  try {
    Reflect.set(ctor, "values", function(this: unknown, x: unknown) {
      log.s += this === ctor && x === a ? "r" : "R"; return [2];
    });
    const b = v(a);
    const c = Object.values(a);
    return b[0] === 2 && c[0] === 2 && log.s === "r";
  } finally {
    Reflect.set(ctor, "values", v);
  }
}

export function valuesCapturedBinding() {
  const saved = Object;
  const original = Object.values;
  const log = {s: ""};
  const a = { x: 2 };
  const fake = { values(this: unknown, x: unknown): number[] {
    log.s += this === fake && a === x ? "r" : "R"; return [2];
  }};
  try {
    const b = Object.values((log.s += "a", Reflect.set(globalThis, "Object", fake), a));
    const c = Object.values(a);
    return b[0] === 2 && c[0] === 2 && saved.values === original && log.s === "ar";
  } finally {
    Reflect.set(globalThis, "Object", saved);
  }
}

export function valuesAccessorAlias() {
  const old = Object.getOwnPropertyDescriptor(Object, "values")!;
  const ctor = Object;
  const log = {s: ""};
  const o = {a: 2};
  try {
    Object.defineProperty(ctor, "values", {
      configurable: true,
      get() {
        log.s += (this as unknown) === ctor ? "g" : "G";
        return function(this: unknown, x: unknown) {
          log.s += this === undefined && x === o ? "c" : "C"; return [2];
        };
      }
    });
    const invoke = Object.values;
    Object.defineProperty(ctor, "values", old);
    const b = invoke((log.s += "a", o));
    return b[0] === 2 && log.s === "gac";
  } finally {
    Object.defineProperty(ctor, "values", old);
  }
}

export function valuesDeleted() {
  const old = Object.getOwnPropertyDescriptor(Object, "values")!;
  const ctor = Object;
  const log = {s:""};
  try {
    Reflect.deleteProperty(ctor, "values");
    Object.values((log.s += "a", {x:1}));
    return false;
  } catch (e) {
    return e instanceof TypeError && log.s === "a";
  } finally {
    Object.defineProperty(ctor, "values", old);
  }
}

export function valuesStringUnits() {
  const a = Object.values("a\ud83d\ude42");
  return a.length === 3 && a[0] === "a" && a[1] === "\ud83d" && a[2] === "\ude42";
}

export function replacedObjectKeys() {
  const saved = Object;
  const log = {s:""};
  const a = {x:1};
  const fake = { keys(this: unknown, x: unknown): string[] {
    log.s += this === fake && x === a ? "r" : "R"; return ["x"];
  }};
  try {
    Reflect.set(globalThis, "Object", fake);
    const b = Object.keys(a);
    return b[0] === "x" && log.s === "r";
  } finally {
    Reflect.set(globalThis, "Object", saved);
  }
}

export function replacedObjectIdentity() {
  const saved = Object;
  const log = {s:""};
  const a = {x:1};
  const fake = { is(this: unknown, x: unknown, y: unknown): boolean {
    log.s += this === fake && x === a && y === a ? "r" : "R"; return true;
  }};
  try {
    Reflect.set(globalThis, "Object", fake);
    return Object.is(a,a) && log.s === "r";
  } finally {
    Reflect.set(globalThis, "Object", saved);
  }
}

export function descriptorShape() {
  const f = Object.getOwnPropertyDescriptor(Array.prototype, "flat")!;
  const v = Object.getOwnPropertyDescriptor(Object, "values")!;
  const c = Object.getOwnPropertyDescriptor(Array.prototype, "constructor")!;
  return f.value === [[2]].flat && f.configurable === true && !f.enumerable &&
    f.writable === true && f.value.name === "flat" && f.value.length === 0 &&
    v.value === Object.values && v.value.length === 1 &&
    v.value.name === "values" && v.configurable === true && v.writable === true &&
    !v.enumerable && c.value === Array && c.configurable === true && c.writable === true && !c.enumerable;
}

export function valuesOrderDescriptor() {
  const log = {s:""};
  const a = {get first(): number {
      log.s += "f";
      Object.defineProperty(a, "second", {enumerable:true});
      return 2;
    }, get second() { log.s += "s"; return 2; }};
  Object.defineProperty(a, "second", {enumerable:false});
  const r = Object.values(a);
  return r.length === 2 && r[0] === 2 && r[1] === 2 && log.s === "fs";
}

export function valuesIndirectMutation() {
  const log = {s:""};
  const x = { z: 3 };
  const get = Object.values;
  const holder = { get values() {
    log.s += "g"; return get;
  }};
  const alias = holder;
  const r = alias.values((log.s += "a", Object.defineProperty(holder, "values", {
    value() { log.s += "c"; return [3]; }
  }),x));
  const s = holder.values(x);
  return r[0] === 3 && s[0] === 3 && log.s === "gac";
}

export function nestedAllocationIdentity() {
  const log = {s:""};
  const token = {};
  const cells = [token];
  const src = {a:cells, get b(){log.s+="b"; return cells;}};
  const listed = Object.values(src);
  const out = listed.flat();
  return log.s === "b" && listed[0] === cells && listed[1] === cells &&
    out[0] === out[1] && out[1] === token && out.length === 2;
}
