// Side effects and diagnostics are both observable. Each export is independent.
export function computedLiteralOnNull() {
  const o = null as unknown as {run(n: number): void};
  const log = {s: ""};
  try { o["run"]((log.s += "a", 0)); return false; }
  catch (e) {
    return log.s === "" && e instanceof TypeError &&
      e.message === "Cannot read properties of null (reading 'run')";
  }
}

export function computedKeyEffectOnUndefined() {
  const o = undefined as unknown as {run(n: number): void};
  const log = {s: ""};
  try { o[(log.s += "k", "run" as const)]((log.s += "a", 0)); return false; }
  catch (e) {
    return log.s === "k" && e instanceof TypeError &&
      e.message === "Cannot read properties of undefined (reading 'run')";
  }
}

export function computedObjectOnNull() {
  const o = null as unknown as {run(n: number): void};
  const log = {s: ""};
  const key = {toString() {log.s += "s"; return "run";}};
  try { o[(log.s += "k", key as unknown as "run")]((log.s += "a", 0)); return false; }
  catch (e) { return e instanceof TypeError && log.s === "k"; }
}

export function computedErrorIdentity() {
  const o = null as unknown as {run(): void};
  let first: unknown;
  try { o["run"](); } catch (e) { first = e; }
  try { o["run"](); return false; }
  catch (e) { return first instanceof TypeError && e instanceof TypeError && e !== first; }
}

export function namedNonConstructor() {
  const ctor = (() => 0) as unknown as new (n: number) => object;
  const log = {s: ""};
  try { new ctor((log.s += "a", 1)); return false; }
  catch (e) {
    return log.s === "a" && e instanceof TypeError && e.message === "ctor is not a constructor";
  }
}

export function replacementNonConstructor() {
  const saved = RegExp;
  const log = {s: ""};
  try {
    Reflect.set(globalThis, "RegExp", () => /x/);
    new RegExp((log.s += "a", "a"));
    return false;
  } catch (e) {
    return log.s === "a" && e instanceof TypeError && e.message === "RegExp is not a constructor";
  } finally { Reflect.set(globalThis, "RegExp", saved); }
}

export function bigintNonConstructor() {
  const ctor = 1n as unknown as new (n: number) => object;
  const log = {s: ""};
  try { new ctor((log.s += "a", 1)); return false; }
  catch (e) { return log.s === "a" && e instanceof TypeError; }
}

export function angleAssertionRunsExactlyOnce() {
  const saved = RegExp;
  const log = {s: ""};
  const marker = /x/;
  try {
    Reflect.set(globalThis, "RegExp", (p: string, f: string) => {
      log.s += p + f;
      return marker;
    });
    const r = RegExp(<string>(log.s += "p", "("), <string>(log.s += "f", "i"));
    return r === marker && log.s === "pf(i";
  } finally { Reflect.set(globalThis, "RegExp", saved); }
}

export function assertedReference() {
  const box = {value: 3, run(x: number) {return this.value + x;}};
  return (<typeof box.run>box.run)(2) === 5;
}

function unpack(first: {v: number}, second: number) {
  return first.v === 2 && second === 1;
}

export function spreadShallowSnapshot() {
  const x = {v: 1};
  const args: [{v: number}] = [x];
  return unpack(...args, (args[0] = {v: 3}, x.v = 2, 1));
}
