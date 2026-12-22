export function replacedAssign() {
  const saved = Object
  const trace = {s: ""}
  const replacement = {
    get assign() {
      trace.s += "g"
      return function(this: unknown, t: {x: number}) {
        trace.s += this === Object ? "c" : "!"
        return t
      }
    }
  }
  try {
    Reflect.set(globalThis, "Object", replacement)
    const t = {x: 0}
    const v = Object.assign(t, (trace.s += "a", {x: 1}))
    return v === t && trace.s === "gac" && t.x === 0
  } finally {
    Reflect.set(globalThis, "Object", saved)
  }
}

export function assignTrace() {
  const log = {s: ""};
  const target = {set x(v: number) { log.s += v; }};
  const src = {
    get x() { log.s += "g"; Reflect.deleteProperty(this, "y"); return 3; },
    y: 9
  };
  const x = Object.assign(target, src, (log.s += "a", {x: 7}));
  return x === target && log.s === "ag37" && !Object.hasOwn(target, "y");
}
export function assignKey() {
  const key = Symbol("k");
  const target: any = {};
  const s: any = {};
  s[key] = 13;
  Object.assign(target, s);
  return target[key] === 13;
}
export function assignThrow() {
  const token = {};
  const src = {x: 7, get y() { throw token; }};
  const out: any = {};
  try { Object.assign(out, src); }
  catch (e) { return e === token && out.x === 7 && !Object.hasOwn(out, "y"); }
  return false;
}
