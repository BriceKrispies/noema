// A closure captures a location. Reading it is a distinct, ordered effect.
export function lexicalNestedReceiver() {
  const log = {s: ""};
  const box = {
    get read(): (this: unknown) => boolean {
      log.s += "g";
      return function (this: unknown): boolean {
        log.s += this === box ? "b" : "o";
        return this === box;
      };
    }
  };
  const second = {read: box.read};
  return !second.read() && box.read() && log.s === "gogb";
}

export function lexicalLiveRebind() {
  let box: {read(): unknown} = {read(): unknown { return box; }};
  const saved = box.read;
  const old = box;
  box = {read(): unknown { return 3; }};
  return saved() === box && old.read() === box && old !== box;
}

export function lexicalConstMember() {
  const obj = {n: 1, inc(): number { return ++obj.n; }};
  return obj.inc() === 2 && obj.n === 2;
}

export function lexicalOwnUndefined() {
  const holder = {read: (): unknown => 1};
  const publish = (f: () => unknown): undefined => {
    holder.read = f;
    return undefined;
  };
  const x: unknown = publish(() => x);
  return holder.read() === undefined && x === undefined;
}

export function lexicalReadDuringInit() {
  const log = {s: ""};
  const invoke = (f: () => number): number => {
    log.s += "a";
    try { return f(); }
    catch (e) {
      log.s += e instanceof ReferenceError ? "r" : "!";
      return 42;
    } finally { log.s += "f"; }
  };
  const x: number = invoke(() => x);
  return x === 42 && log.s === "arf";
}

export function lexicalAbruptEscape() {
  const holder = {read: (): unknown => 1};
  const token = {};
  const publish = (f: () => unknown): never => {
    holder.read = f;
    throw token;
  };
  try {
    const x: unknown = publish(() => x);
    return false;
  } catch (e) {
    if (e !== token) return false;
  }
  let first: unknown;
  try { holder.read(); }
  catch (e) { first = e; }
  try { holder.read(); }
  catch (e) { return first instanceof ReferenceError && e instanceof ReferenceError && e !== first; }
  return false;
}

export function lexicalAssignDuringInit() {
  const log = {s: ""};
  const rhs = () => { log.s += "r"; return 7; };
  const run = (f: () => number) => f();
  try {
    let x: number = run(() => x = rhs());
    return false;
  } catch (e) { return e instanceof ReferenceError && log.s === "r"; }
}

export function lexicalUpdateDuringInit() {
  const log = {s: ""};
  const rhs = () => { log.s += "r"; return 7; };
  const run = (f: () => number) => f();
  try {
    let x: number = run(() => x += rhs());
    return false;
  } catch (e) { return e instanceof ReferenceError && log.s === ""; }
}

export function lexicalCellPrototype() {
  const log = {s: ""};
  Object.defineProperty(Object.prototype, "v", {
    configurable: true,
    set(_value: unknown) { log.s += "!"; }
  });
  try {
    const obj = {read(): unknown { return obj; }};
    return obj.read() === obj && log.s === "";
  } finally {
    Reflect.deleteProperty(Object.prototype, "v");
  }
}

export function lexicalSeparateActivations() {
  const make = () => {
    const obj = {read(): unknown { return obj; }};
    return obj;
  };
  const a = make();
  const b = make();
  return a !== b && a.read() === a && b.read() === b;
}

export function lexicalHeaderLocation() {
  let i = 0;
  for (let read: () => unknown = () => read; i < 1; i++) {
    const saved = read;
    read = () => 0;
    if (saved() !== saved) return false;
  }
  return i === 1;
}
