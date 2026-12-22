// In each case the assertion includes any effects needed to distinguish the trace.
export function captureBeforeReplace(pattern = "x") {
  const saved = RegExp;
  const rx = /b/;
  try {
    Reflect.set(globalThis, "RegExp", () => rx);
    const result = RegExp(Reflect.set(globalThis,"RegExp",saved) ? pattern : "c");
    return result === rx && RegExp === saved;
  } finally { Reflect.set(globalThis, "RegExp", saved); }
}

export function missingSelected(pattern = "a") {
  try { return new RegExp(pattern).test("a"); }
  catch { return false; }
}

export function missingUnselected(pattern = "a", enabled = false) {
  if (enabled) return new RegExp(pattern).test("a");
  return true;
}

export function failBeforeSelection(pattern = "a") {
  const thrown = {};
  const obj = {get text(): string {throw thrown;}};
  try { RegExp(obj.text); return false; }
  catch (e) {return e === thrown;}
}

export function aliasCapture(pattern = "b") {
  const saved = RegExp;
  const rx = /b/;
  try {
    Reflect.set(globalThis, "RegExp", () => rx);
    const ctor = RegExp;
    Reflect.set(globalThis, "RegExp", saved);
    return ctor(pattern) === rx;
  } finally { Reflect.set(globalThis, "RegExp", saved); }
}

export function nonConstructor(pattern = "a") {
  const saved = RegExp;
  const rx = /b/;
  let changed = false;
  try {
    Reflect.set(globalThis, "RegExp", () => rx);
    new RegExp((changed = true) ? pattern : "");
    return false;
  } catch (e) { return changed && e instanceof TypeError; }
  finally { Reflect.set(globalThis, "RegExp", saved); }
}

class Alternate {
  constructor(readonly token: string) {}
}
export function replacementConstruction(pattern = "a") {
  const saved = RegExp;
  try {
    Reflect.set(globalThis, "RegExp", Alternate);
    const x = new RegExp(pattern) as unknown as Alternate;
    return x.token === pattern;
  } finally { Reflect.set(globalThis, "RegExp", saved); }
}

export function substituteSymbol() {
  const saved = Symbol;
  try {
    Reflect.set(globalThis,"Symbol", RegExp);
    const result = Symbol("a") as unknown as RegExp;
    return result.test("a");
  } finally { Reflect.set(globalThis, "Symbol", saved); }
}

export function selectedSymbol(pattern = "a") {
  const saved = RegExp;
  try {
    Reflect.set(globalThis, "RegExp", Symbol);
    return typeof RegExp(pattern) === "symbol";
  } finally { Reflect.set(globalThis, "RegExp", saved); }
}

export function detachedLiteral() {
  const a = {create:RegExp};
  return a.create("a").test("a");
}

export function orderedCall() {
  const box = {total:0};
  const f = {get run() {box.total = 1; return (v:number) => box.total * 10 + v;}};
  return f.run(++box.total) === 22 && box.total === 2;
}

export function ordinaryReplacement() {
  const f = {run(n:number) {return 2+n;}};
  return f.run(Reflect.set(f,"run", () => 99) ? 5 : 4) === 7 && f.run(5) === 99;
}
