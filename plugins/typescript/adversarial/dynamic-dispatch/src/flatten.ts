// Ordinary mutable realm. Each observable distinction is checked here.
export function p00() {
  const b: Record<string, number[]> = {x: [2]};
  const a = [...Object.values(b ?? {}).flat()];
  return a.length === 1 && a[0] === 2;
}

export function p01() {
  const pair = [[1], [2]];
  const a = pair.flat();
  return a !== (pair as unknown) && a.length === 2 &&
    a[0] === 1 && a[1] === 2 && pair[1][0] === 2;
}

export function p02() {
  const a = [[1], [2], [3]];
  const t = {s: ""};
  Object.defineProperty(a, "flat", {
    get() {
      t.s += (this as unknown) === a ? "g" : "G";
      return function(this: unknown, depth: number) {
        t.s += (this as unknown) === a && depth === 1 ? "c" : "C";
        return [3];
      };
    }, configurable: true
  });
  const first = a.flat((t.s += "a", Object.defineProperty(a, "flat", {
    value() { t.s += "n"; return [3]; }, configurable: true
  }), 1));
  const second = a.flat();
  return first[0] === 3 && second[0] === 3 && t.s === "gacn";
}

export function p03() {
  const t = {s: ""};
  const a = [[3]];
  const marker = {};
  Object.defineProperty(a, "flat", {get() { t.s += "g"; throw marker; }});
  try {
    a.flat((t.s += "a", 1));
    return false;
  } catch (e) {
    return e === marker && t.s === "g";
  }
}

export function p04() {
  const a = [[1], [2]];
  const t = {s: ""};
  const original = a.flat;
  const b = a.flat((Reflect.set(a, "flat", function(this: unknown) {
    t.s += (this as unknown) === a ? "n" : "N"; return [1, 2];
  }), t.s += "a", 1));
  const c = a.flat();
  return b[0] === 1 && b[1] === 2 && c[0] === 1 && c[1] === 2
    && original !== a.flat && t.s === "an";
}

export function p05() {
  const a = [[1, 2], [3], [4]];
  delete a[0][0];
  delete a[1];
  const b = a.flat();
  const c = a.flat(0);
  return b.length === 2 && b[0] === 2 && b[1] === 4 &&
    c.length === 2 && c[0] === a[0] && c[1] === a[2] && !(0 in c[0]);
}

export function p06() {
  const a = [[1], [2]];
  const nested = a[0];
  const proto = {get 0() { return this === (nested as unknown) ? 7 : 8; }};
  Reflect.setPrototypeOf(proto, Array.prototype);
  Reflect.setPrototypeOf(nested, proto);
  delete nested[0];
  const b = a.flat();
  return b.length === 2 && b[0] === 7 && b[1] === 2;
}

export function p07() {
  const log = {s: ""};
  const a = [[1], [2], [3]];
  Object.defineProperty(a, "0", { get() {
    log.s += "a";
    delete a[1];
    a[3] = [4];
    return [1];
  }});
  Object.defineProperty(a, "2", { get() { log.s += "b"; return [3]; }});
  const b = a.flat();
  return log.s === "ab" && b.length === 2 && b[0] === 1 && b[1] === 3 && a.length === 4;
}

export function p08() {
  const log = {s: ""};
  const a = [[1, 2], [3]];
  const marker = {};
  Object.defineProperty(a[0], "0", {get() { log.s += "x"; throw marker; }});
  Object.defineProperty(a, "1", {get() { log.s += "y"; return [3]; }});
  try {
    a.flat();
    return false;
  } catch (e) {
    return e === marker && log.s === "x";
  }
}

export function p09() {
  const log = {s: ""};
  const a: Record<string, number[]> = {q: [4], 2: [2], 1: [1], z: [5]};
  Object.defineProperty(a, "1", {enumerable: true, get() {
    log.s += (this as unknown) === a ? "g" : "G";
    delete a["2"];
    Object.defineProperty(a, "q", {enumerable: false});
    a.later = [9];
    return [1];
  }});
  Object.defineProperty(a, "z", {enumerable: true, get() { log.s += "z"; return [5]; }});
  const b = Object.values(a).flat();
  return log.s === "gz" && b.length === 2 && b[0] === 1 && b[1] === 5;
}

export function p10() {
  const k = Symbol("s");
  const log = {s: ""};
  const a = {get b() { log.s += "b"; return [3]; },
    get [k]() { log.s += "s"; return [4]; },
    get 10() { log.s += "t"; return [2]; },
    get 1() { log.s += "o"; return [1]; }};
  const b = Object.values(a).flat();
  return log.s === "otb" && b.length === 3 && b[0] === 1 && b[1] === 2 && b[2] === 3;
}

export function p11() {
  const a = {x: [2]};
  const log = {s: ""};
  const saved = Object.values;
  try {
    const first = Object.values((Reflect.set(Object, "values", function(this: unknown, v: unknown) {
      log.s += this === Object && v === a ? "n" : "N"; return [[2]];
    }), log.s += "a", a));
    const second = Object.values(a);
    return first[0][0] === 2 && second[0][0] === 2 && log.s === "an";
  } finally {
    Reflect.set(Object, "values", saved);
  }
}

export function p12() {
  const marker = {};
  const log = {s: ""};
  const a = {get x(): number[] { log.s += "x"; throw marker; },
    get y() { log.s += "y"; return [7]; }};
  try {
    Object.values(a).flat((log.s += "d", 1));
    return false;
  } catch (e) {
    return e === marker && log.s === "x";
  }
}

export function p13() {
  const a = [[2]];
  const log = {s: ""};
  const marker = {};
  const ctor = {get [Symbol.species](): never { log.s += "s"; throw marker; }};
  Object.defineProperty(a, "constructor", {get() { log.s += "c"; return ctor; }});
  Object.defineProperty(a, "0", {get() { log.s += "e"; return [2]; }});
  try {
    a.flat((log.s += "d", 1));
    return false;
  } catch (e) {
    return e === marker && log.s === "dcs";
  }
}

export function p14() {
  const a = [[1], [2]];
  const log = {s: ""};
  const depth = {valueOf() {
    log.s += "v"; a[0] = [5]; a[2] = [3]; return 1;
  }};
  Object.defineProperty(a, "constructor", {get() { log.s += "c"; return undefined; }});
  const b = a.flat(depth as unknown as 1);
  return b.length === 2 && b[0] === 5 && b[1] === 2 && log.s === "vc";
}

export function p15() {
  const a = [[2]];
  const log = {s: ""};
  Reflect.set(a, "flat", 7);
  try {
    a.flat((log.s += "a", 1));
    return false;
  } catch(e) {
    return e instanceof TypeError && log.s === "a";
  }
}

export function elision() {
  const nested = [, 5,,];
  const src = [, nested,,];
  const result = src.flat();
  return src.length === 3 && nested.length === 3 && !(0 in nested) &&
    !(2 in nested) && result.length === 1 && result[0] === 5;
}
