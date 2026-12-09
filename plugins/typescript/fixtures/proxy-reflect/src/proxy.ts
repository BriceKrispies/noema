// Proxy and Reflect (ECMA-262 10.5, 28.1), WG-6642: forwarding without traps, the get, set, has and deleteProperty traps,
// the invariants of a frozen target (V8's messages), and the Reflect functions. Each function answers a number or a string.

type Rec = Record<string, number>;

/** No traps: every operation reaches the target. */
export function forwardGet(k: string): number {
  const p = new Proxy<Rec>({ a: 1, b: 2 }, {});
  return p[k];
}

export function forwardSet(): number {
  const t: Rec = { a: 1 };
  const p = new Proxy<Rec>(t, {});
  p.a = 5;
  p.b = 7;
  return t.a * 10 + t.b;
}

/** A `get` trap answering twice the stored value, or -1 for a missing key. */
export function getTrap(k: string): number {
  const p = new Proxy<Rec>({ a: 1, b: 2 }, {
    get(target: Rec, key: string): number {
      const v = target[key];
      return v === undefined ? -1 : v * 2;
    },
  });
  return p[k];
}

/** A `set` trap that stores the value doubled. */
export function setTrap(v: number): number {
  const t: Rec = {};
  const p = new Proxy<Rec>(t, {
    set(target: Rec, key: string, value: number): boolean {
      target[key] = value * 2;
      return true;
    },
  });
  p.x = v;
  return t.x;
}

/** A `set` trap answering false: a strict-mode assignment is a TypeError. */
export function setFalse(): number {
  const p = new Proxy<Rec>({}, {
    set(): boolean {
      return false;
    },
  });
  p.x = 1;
  return 0;
}

/** A frozen target property read through a trap that answers another value. */
export function getInvariant(): number {
  const p = new Proxy<Rec>(Object.freeze({ a: 1 }), {
    get(): number {
      return 99;
    },
  });
  return p.a;
}

/** The same trap answering the stored value is accepted. */
export function getInvariantOk(): number {
  const p = new Proxy<Rec>(Object.freeze({ a: 1 }), {
    get(target: Rec, key: string): number {
      return target[key];
    },
  });
  return p.a;
}

export function setInvariant(): number {
  const p = new Proxy<Rec>(Object.freeze({ a: 1 }), {
    set(): boolean {
      return true;
    },
  });
  p.a = 2;
  return 1;
}

export function setInvariantSame(): number {
  const p = new Proxy<Rec>(Object.freeze({ a: 1 }), {
    set(): boolean {
      return true;
    },
  });
  p.a = 1;
  return 1;
}

export function hasTrap(k: string): boolean {
  const p = new Proxy<Rec>({ a: 1 }, {
    has(): boolean {
      return true;
    },
  });
  return Reflect.has(p, k);
}

export function hasForward(k: string): boolean {
  const p = new Proxy<Rec>({ a: 1 }, {});
  return Reflect.has(p, k);
}

export function hasInvariant(): boolean {
  const p = new Proxy<Rec>(Object.freeze({ a: 1 }), {
    has(): boolean {
      return false;
    },
  });
  return Reflect.has(p, "a");
}

export function deleteTrap(): boolean {
  const t: Rec = { a: 1 };
  const p = new Proxy<Rec>(t, {
    deleteProperty(): boolean {
      return false;
    },
  });
  return Reflect.deleteProperty(p, "a");
}

export function deleteInvariant(): boolean {
  const p = new Proxy<Rec>(Object.freeze({ a: 1 }), {
    deleteProperty(): boolean {
      return true;
    },
  });
  return Reflect.deleteProperty(p, "a");
}

export function nonObjectTarget(): number {
  const p = new Proxy<Rec>(1 as unknown as Rec, {});
  return p.a;
}

/** The reactive store of the corpus: a `set` trap that reads the old value with Reflect.get, writes with Reflect.set. */
export function storeNotifies(): number {
  const t: Rec = { n: 1 };
  let count = 0;
  const p = new Proxy<Rec>(t, {
    set(target: Rec, key: string, value: number): boolean {
      const before = Reflect.get(target, key);
      const ok = Reflect.set(target, key, value);
      if (!Object.is(before, value)) {
        count = count + 1;
      }
      return ok;
    },
  });
  p.n = 1;
  p.n = 2;
  p.m = 3;
  p.m = 3;
  return count * 100 + t.n * 10 + t.m;
}

export function reflectGet(k: string): number {
  return Reflect.get({ a: 4, b: 5 } as Rec, k);
}

export function reflectSet(): number {
  const t: Rec = {};
  const ok = Reflect.set(t, "z", 9);
  return ok ? t.z : -1;
}

export function reflectSetFrozen(): boolean {
  return Reflect.set(Object.freeze({ a: 1 }) as Rec, "a", 2);
}

export function reflectOwnKeys(): string {
  const keys = Reflect.ownKeys({ b: 1, a: 2, 2: 0, 1: 0 });
  return keys.length + ":" + String(keys[0]) + String(keys[1]) + String(keys[2]) + String(keys[3]);
}

export function reflectProto(): boolean {
  return Reflect.getPrototypeOf({}) === Reflect.getPrototypeOf({ a: 1 });
}

export function reflectNonObject(): number {
  return Reflect.get(1 as unknown as object, "a");
}

export function typeofProxy(): string {
  return typeof new Proxy<Rec>({}, {});
}
