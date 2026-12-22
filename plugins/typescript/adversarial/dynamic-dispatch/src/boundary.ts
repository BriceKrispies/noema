import {TOKEN, prior, identify} from "./shared.js";

export function importedToken() {
  const replacement = prior("seed");
  const table: Record<symbol, number> = {};
  table[TOKEN] = 1;
  table[replacement] = 2;
  try {
    Reflect.set(globalThis, "Symbol", () => replacement);
    return identify(table) === 1 && table[Symbol("seed")] === 2 && TOKEN !== replacement;
  } finally {
    Reflect.set(globalThis, "Symbol", prior);
  }
}

export function constructorIdentity() {
  const C = RegExp;
  const a = new C("a", "g");
  const b = RegExp("a", "g");
  return a !== b && a.test("a") && a.lastIndex === 1 && b.lastIndex === 0 && b.source === "a";
}

export function shadowRegExp() {
  const saved = RegExp;
  const replacement = /b/;
  const log = {trace: ""};
  try {
    Reflect.set(globalThis, "RegExp", () => { log.trace += "r"; return replacement; });
    return RegExp("a") === replacement && /a/.test("a") && log.trace === "r";
  } finally {
    Reflect.set(globalThis, "RegExp", saved);
  }
}

export function unsupportedMatcher(pattern: string = "a") {
  return new RegExp(pattern).test("a");
}

export function reflectedKeys() {
  const a: symbol = Symbol("z");
  const b: symbol = Symbol.for("z");
  const obj = {[a]: 1, x: 2, [b]: 3, 4: 4, [Symbol.split]: 5, y: 6};
  const keys = Reflect.ownKeys(obj);
  return keys.length === 6 && keys[0] === "4" && keys[1] === "x" && keys[2] === "y" &&
    keys[3] === a && keys[4] === b && keys[5] === Symbol.split;
}

export function stringPrototype() {
  const proto = String.prototype;
  const before = proto.search;
  const log = {trace: ""};
  try {
    Reflect.set(proto, "search", function(this: string) {
      log.trace += this;
      return 7;
    });
    return "abc".search(/b/) === 7 && log.trace === "abc";
  } finally {
    Reflect.set(proto, "search", before);
  }
}

export function libraryIdentity() { return globalThis["Object"] === Object; }

export function replacedWithData() {
  const original = Symbol;
  const trace = {n: 0};
  try {
    Reflect.set(globalThis, "Symbol", 7);
    Symbol((++trace.n, "x"));
    return false;
  } catch (e) {
    return e instanceof TypeError && trace.n === 1;
  } finally {
    Reflect.set(globalThis, "Symbol", original);
  }
}

export function nonCallableMethod() {
  const r = /x/;
  const trace = {n: 0};
  Reflect.set(r, "test", 4);
  try {
    r.test((++trace.n, "x"));
    return false;
  } catch (e) {
    return e instanceof TypeError && trace.n === 1;
  }
}
