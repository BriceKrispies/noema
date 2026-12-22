export function p0() {
  const a: [number[]] = [[3]];
  const token = {};
  const log = {s: ""};
  Object.defineProperty(a, Symbol.iterator, {get() {
    log.s += "i";
    throw token;
  }});
  try {
    const b = [...a, (log.s += "e", [4])].flat();
    return b.length < 0;
  } catch (e) {
    return e === token && log.s === "i";
  }
}

export function p1() {
  const a = ["x"];
  const source = a as unknown as string;
  const log = {s: ""};
  Object.defineProperty(a, Symbol.iterator, {value: undefined});
  try {
    const b = [...source, (log.s += "e", "y")];
    return b.length < 0;
  } catch (e) {
    return e instanceof TypeError && log.s === "";
  }
}

export function p2() {
  const a = [3, 4];
  const it = a.values();
  const log = {s: ""};
  Object.defineProperty(a, "0", {get() {
    if (log.s !== "") throw 9;
    log.s += "g";
    const nested = it.next();
    log.s += !nested.done && nested.value === 4 ? "n" : "x";
    return 3;
  }});
  const b = [...it];
  a[2] = 5;
  const end = it.next();
  return b.length === 1 && b[0] === 3 && end.done === true && log.s === "gn";
}

export function p3() {
  let a = [[2]];
  const original = a;
  const log = {s: ""};
  Object.defineProperty(a, Symbol.iterator, {get() {
    log.s += "g";
    a = [[8]];
    return function(this: unknown) {
      log.s += this === original ? "i" : "x";
      let ready = true;
      return {next() {
        if (!ready) return {done: true};
        ready = false;
        const v = a[0];
        a = [[7]];
        return {done: false, value: v};
      }};
    };
  }});
  const b = [...a, a[0]].flat();
  return log.s === "gi" && b.length === 2 && b[0] === 8 && b[1] === 7 && original[0][0] === 2;
}

export function p4() {
  const a = [1];
  const log = {s: ""};
  const p = new Proxy(a, {get(target, key) {
    if (key === "length") { log.s += "l"; return 1; }
    log.s += key === "0" ? "g" : "x";
    Object.defineProperty(target, "0", {configurable: false, set(_v: number) {}});
    return null;
  }});
  try {
    const b = [p].flat();
    return b.length < 0;
  } catch (e) {
    return e instanceof TypeError && log.s === "lg" && a[0] === undefined;
  }
}
