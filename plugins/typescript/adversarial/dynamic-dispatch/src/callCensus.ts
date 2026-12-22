export function assignOrder() {
  const t = {x: 0}
  const result = Object.assign(t, {x: 1}, {y: t.x})
  return result === t && result.x === 1 && result.y === 0
}

export function sameResultDifferentMutation() {
  const a = [7]
  Object.defineProperty(a, "pop", {value: () => 7})
  return a.pop() === 7 && a.length === 1
}

export function replacedString() {
  const saved = String
  try {
    Reflect.set(globalThis, "String", () => "changed")
    return String(7) === "changed"
  } finally {
    Reflect.set(globalThis, "String", saved)
  }
}

export function replacedNamespace() {
  const saved = Object
  try {
    Reflect.set(globalThis, "Object", {keys: () => ["fake"]})
    return Object.keys({a: 1})[0] === "fake"
  } finally {
    Reflect.set(globalThis, "Object", saved)
  }
}

export function originalString() {
  return String() === "" && String(undefined) === "undefined" &&
    String(Symbol()) === "Symbol()" && String(Symbol("s")) === "Symbol(s)";
}

export function coerceAfterEvaluation() {
  const log = {s: ""};
  const a = {[Symbol.toPrimitive](hint: string) { log.s += "L" + hint; return "x"; }};
  const b = {[Symbol.toPrimitive](hint: string) { log.s += "R" + hint; return 2; }};
  const answer = (a as unknown as string) + (log.s += "e", b as unknown as number);
  return answer === "x2" && log.s === "eLdefaultRdefault";
}

export function coerceShortCircuit() {
  const log = {s: ""};
  const token = {};
  const a = {[Symbol.toPrimitive]() { log.s += "L"; throw token; }};
  const b = {[Symbol.toPrimitive]() { log.s += "R"; return 2; }};
  try { return (a as unknown as number) + (b as unknown as number) === 0; }
  catch (e) { return e === token && log.s === "L"; }
}

export function captureBeforeUnshift() {
  const a = [3];
  const selected = Array.prototype.unshift;
  const result = a.unshift((Reflect.set(a, "unshift", () => 20), 2));
  return a[0] === 2 && result === 2 && a.unshift() === 20 && selected !== a.unshift;
}

export function hiddenArrayKey() {
  const a = [2];
  const log = {s: ""};
  Object.defineProperty(a, "shift", {get() {
    log.s += "g";
    return function(this: number[]) { log.s += this === a ? "t" : "!"; return this[0]; };
  }});
  return a.shift() === 2 && log.s === "gt" && a.length === 1;
}
