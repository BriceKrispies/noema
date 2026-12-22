export function boxedAssignTarget() {
  const token = Symbol("token");
  const log = {s: ""};
  const result: unknown = Object.assign(token, {get k() {log.s += "g"; return 7;}});
  return log.s === "g" && typeof result === "object" && result !== null &&
    Reflect.get(result, "k") === 7 && !Object.hasOwn(token as unknown as object, "k");
}

export function assignLiveKeys() {
  const key = Symbol("tail");
  const thrown = {};
  const log = {s: ""};
  const source = {
    first: 3,
    get a() {log.s += "a"; return 1;},
    get b() {log.s += "b"; return 2;},
    get [key]() {log.s += "s"; return 5;}
  };
  const dst = {
    first: 0,
    set a(v: number) {
      log.s += v === 1 ? "A" : "!";
      Object.defineProperty(source, "b", {enumerable: false});
      Object.defineProperty(source, "extra", {value: 7, enumerable: true});
    },
    set [key](v: number) {log.s += v === 5 ? "S" : "!"; throw thrown;}
  };
  try { Object.assign(dst, source); return false; }
  catch (e) {
    return e === thrown && log.s === "aAsS" && dst.first === 3 &&
      !Object.hasOwn(dst, "b") && !Object.hasOwn(dst, "extra");
  }
}

export function splicePartialSuffix() {
  const log = {s: ""};
  const a = [0, 1, 2, 3];
  Object.defineProperty(a, "2", {configurable: false});
  Object.defineProperty(a, "3", {configurable: true, get() {log.s += "g"; return 3;}});
  try { a.splice(0, 2); return false; }
  catch (e) {
    return e instanceof TypeError && log.s === "g" && a.length === 4 &&
      a[0] === 2 && a[1] === 3 && a[2] === 2 && !(3 in a);
  }
}

export function pushLivePrototype() {
  const a = [1];
  const log = {s: ""};
  const proto = {set 1(v: number) {
    log.s += (this as unknown) === a ? "s" : "!";
    Object.defineProperty(a, "1", {value: v, writable: true, configurable: true});
    Object.defineProperty(a, "length", {writable: false});
  }};
  function swap() {
    log.s += "a";
    Object.setPrototypeOf(a, proto);
    return 7;
  }
  try { a.push(swap(), 8); return false; }
  catch (e) {
    return e instanceof TypeError && log.s === "as" && a.length === 2 &&
      a[1] === 7 && !Object.hasOwn(a, "2");
  }
}

export function wrapperIdentity() {
  const k = Symbol("key");
  const a: any = Object.assign(k, {x: 1});
  const b: any = Object.assign(k, {x: 2});
  return a !== b && a !== k && a.x === 1 && b.x === 2 &&
    Object.getPrototypeOf(a) === Symbol.prototype &&
    a.description === "key" && !Object.hasOwn(k as any, "x");
}
