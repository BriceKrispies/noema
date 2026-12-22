export function shiftedNamespaceSlots() {
  const before = Object.getOwnPropertyDescriptor(Math, "max")!;
  const saved = Math.max;
  const log = {s: ""};
  try {
    Reflect.deleteProperty(Math, "max");
    Object.defineProperty(Math, "max", {configurable: true, get() {
      log.s += "g";
      return function(this: unknown, x: number) {
        log.s += this === Math ? "r" : "!";
        return x;
      };
    }});
    const y = Math.max((log.s += "a", 7));
    return y === 7 && log.s === "gar" && saved !== Math.max;
  } finally { Object.defineProperty(Math, "max", before); }
}

export function replacedMathReceiver() {
  const saved = Math;
  const log = {s: ""};
  const target = {floor(n: number) { log.s += "f"; return 4; }};
  try {
    const proxy = new Proxy(target, {get(t, key) {
      log.s += key === "floor" ? "g" : "!";
      return t.floor;
    }});
    Reflect.set(globalThis, "Math", proxy);
    const y = Math.floor((log.s += "a", 1));
    return y === 4 && log.s === "gaf";
  } finally { Reflect.set(globalThis, "Math", saved); }
}

export function shiftedGlobalSlots() {
  const before = Object.getOwnPropertyDescriptor(globalThis, "String")!;
  const log = {s: ""};
  try {
    Reflect.deleteProperty(globalThis, "String");
    Object.defineProperty(globalThis, "String", {configurable: true, get() {
      log.s += "g";
      return () => "ok";
    }});
    const y = String((log.s += "a", 4));
    return y === "ok" && log.s === "ga";
  } finally { Object.defineProperty(globalThis, "String", before); }
}
