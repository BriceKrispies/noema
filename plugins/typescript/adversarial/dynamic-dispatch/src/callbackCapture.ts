// Capture the live callback once. Equal return values are deliberately
// insufficient to pass these probes. Each export restores the realm.
export function callbackSameResult() {
  const saved = String;
  const log = {s: ""};
  try {
    Reflect.set(globalThis, "String", function(this: unknown) {
      log.s += this === undefined ? "s" : "!";
      return "7";
    });
    const xs = [7].map(String);
    return xs[0] === "7" && log.s === "s";
  } finally { Reflect.set(globalThis, "String", saved); }
}

export function callbackCapturedOnce() {
  const saved = String;
  const log = {s: ""};
  const a = [7, 8];
  const receiver = {};
  try {
    Reflect.set(globalThis, "String", function(this: unknown, x: number, i: number, source: number[]) {
      log.s += this === receiver && source === a && x === source[i] ? "c" : "!";
      if (i === 0) {
        Reflect.set(globalThis, "String", () => "late");
        source[1] = 9;
      }
      return x === 7 ? "seven" : "nine";
    });
    const out = a.map(String, receiver);
    return log.s === "cc" && out[0] === "seven" && out[1] === "nine" &&
      a[1] === 9 && String(9) === "late";
  } finally { Reflect.set(globalThis, "String", saved); }
}

export function callbackBeforeSpecies() {
  const saved = Object.getOwnPropertyDescriptor(globalThis, "String")!;
  const log = {s: ""};
  const a = [7];
  const receiver = {};
  const callback = function(this: unknown, x: number, i: number, src: number[]) {
    log.s += this === receiver && x === 7 && i === 0 && src === a ? "c" : "!";
    return "7";
  };
  Object.defineProperty(a, "constructor", {get() { log.s += "s"; return undefined; }});
  try {
    Object.defineProperty(globalThis, "String", {configurable: true, get() {
      log.s += "g";
      return callback;
    }});
    const out = (log.s += "r", a).map(String, (log.s += "t", receiver));
    return out[0] === "7" && log.s === "rgtsc";
  } finally { Object.defineProperty(globalThis, "String", saved); }
}

export function callbackEmptyRead() {
  const saved = Object.getOwnPropertyDescriptor(globalThis, "String")!;
  const a: number[] = [];
  const log = {s: ""};
  Object.defineProperty(a, "constructor", {get() { log.s += "s"; return undefined; }});
  try {
    Object.defineProperty(globalThis, "String", {configurable: true, get() {
      log.s += "g";
      return () => { log.s += "!"; return "unused"; };
    }});
    const out = a.map(String);
    return out.length === 0 && log.s === "gs";
  } finally { Object.defineProperty(globalThis, "String", saved); }
}

export function callbackNonCallableEmpty() {
  const saved = String;
  const a: number[] = [];
  const log = {s: ""};
  Object.defineProperty(a, "constructor", {get() { log.s += "!"; return undefined; }});
  try {
    Reflect.set(globalThis, "String", 17);
    a.map(String, (log.s += "t", null));
    return false;
  } catch (e) {
    return e instanceof TypeError && log.s === "t";
  } finally { Reflect.set(globalThis, "String", saved); }
}

export function callbackAbrupt() {
  const saved = String;
  const token = {};
  const log = {s: ""};
  const a = [1, 2, 3];
  try {
    Reflect.set(globalThis, "String", (x: number, i: number) => {
      log.s += x === 1 ? "a" : x === 2 ? "b" : "!";
      if (i === 1) throw token;
      return "ok";
    });
    a.map(String);
    return false;
  } catch (e) {
    return e === token && log.s === "ab";
  } finally { Reflect.set(globalThis, "String", saved); }
}

export function callbackReadAbrupt() {
  const saved = Object.getOwnPropertyDescriptor(globalThis, "String")!;
  const token = {};
  const log = {s: ""};
  const a = [1];
  Object.defineProperty(a, "constructor", {get() { log.s += "!"; return undefined; }});
  try {
    Object.defineProperty(globalThis, "String", {configurable: true, get() {
      log.s += "g";
      throw token;
    }});
    a.map(String, (log.s += "!", null));
    return false;
  } catch (e) {
    return e === token && log.s === "g";
  } finally { Object.defineProperty(globalThis, "String", saved); }
}

export function callbackIntrinsicSymbol() {
  const a = [Symbol("x"), Symbol()];
  const out = a.map(String);
  return out.length === 2 && out[0] === "Symbol(x)" && out[1] === "Symbol()";
}

export function callbackFilterReceiver() {
  const a = [1, 2, 3];
  const receiver = {n: 2};
  const log = {s: ""};
  const out = a.filter(function(this: typeof receiver, x, i, source) {
    log.s += this === receiver && source === a && x === source[i] ? "f" : "!";
    return this.n === x;
  }, receiver);
  return out.length === 1 && out[0] === 2 && log.s === "fff";
}
