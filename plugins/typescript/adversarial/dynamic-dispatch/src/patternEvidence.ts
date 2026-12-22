// Each probe returns true on the pinned reference. Mutations to globals are restored.
// These exercise one call site each. A refusal is distinct from a false result.
export function delimiterAndClass() {
  const r = RegExp("a/b[/]c", "gy");
  return r.source === "a\\/b[/]c" && r.test("a/b/c") && r.lastIndex === 5;
}

export function cookedEscapes() {
  const r = new RegExp("\u005cd+\\/\n", "m");
  return r.source === "\\d+\\/\\n" && r.test("28/\n") && !r.test("dd/\n");
}

export function flagsOrder() {
  const r = new RegExp("^.$", "ysmg");
  const ok = r.test("\n");
  const before = r.lastIndex;
  return r.flags === "gmsy" && ok && before === 1 && !r.test("ab") && r.lastIndex === 0;
}

export function cookedTemplate() {
  const r = new RegExp(`\\d+/`, `y`);
  return r.test("3/") && r.lastIndex === 2 && r.source === "\\d+\\/";
}

export function emptySourceAndState() {
  const a = RegExp("", "y");
  const b = RegExp("", "y");
  a.lastIndex = 1;
  return a !== b && a.source === "(?:)" && a.test("x") &&
    a.lastIndex === 1 && b.lastIndex === 0;
}

export function literalWrappers() {
  const r = RegExp(("^a" as string)!, ("m" satisfies string));
  return r.test("b\na") && !r.test("ba");
}

export function assertionBeforeExpression() {
  return new RegExp(<string>"^b", <string>"m").test("a\nb");
}

export function slashInFlags() {
  try { RegExp("a", "/g"); return false; }
  catch (e) { return e instanceof SyntaxError; }
}

export function duplicateFlags() {
  try { new RegExp("a", "gg"); return false; }
  catch (e) { return e instanceof SyntaxError; }
}

export function unsetCaptures() {
  const r = RegExp("(?:(a)|(b))+\\1$", "y");
  const m = r.exec("ab");
  return m !== null && m[0] === "ab" && m[1] === undefined && m[2] === "b";
}

export function leadingEmptyTypedSpread() {
  const left: [] = [];
  const log = {s: ""};
  Object.defineProperty(left, Symbol.iterator, {value() {
    log.s += "i";
    return ["b"][Symbol.iterator]();
  }});
  // The runtime arguments are "b", "g", "y". The final "y" is ignored.
  const r = RegExp(...left, "g", "y");
  return log.s === "i" && r.test("ab") && r.lastIndex === 2 && r.global && !r.sticky;
}

export function flagsShiftedBySpread() {
  const middle: [] = [];
  Object.defineProperty(middle, Symbol.iterator, {value() {
    return ["g"][Symbol.iterator]();
  }});
  const r = new RegExp("b", ...middle, "y");
  return r.test("ab") && r.lastIndex === 2 && r.global && !r.sticky;
}

export function trailingSpreadThrows() {
  const tail: [] = [];
  const marker = {};
  Object.defineProperty(tail, Symbol.iterator, {get() { throw marker; }});
  try { RegExp("x", "g", ...tail); return false; }
  catch (e) { return e === marker; }
}

export function spreadShortens() {
  const xs: [string, string] = ["x", "g"];
  Object.defineProperty(xs, Symbol.iterator, {value() {
    return ["b"][Symbol.iterator]();
  }});
  const r = RegExp(...xs);
  return r.source === "b" && !r.global && r.test("ab") && r.lastIndex === 0;
}

export function replacementInvalidPattern() {
  const saved = RegExp;
  const sentinel = /ok/;
  const log = {s: ""};
  try {
    Reflect.set(globalThis, "RegExp", (p: string, f: string) => {
      log.s += p + ":" + f;
      return sentinel;
    });
    return RegExp("(", "g/g") === sentinel && log.s === "(:g/g";
  } finally { Reflect.set(globalThis, "RegExp", saved); }
}

export function capturedPatternBeforeMutation() {
  const saved = RegExp;
  const sentinel = /alt/;
  const log = {s: ""};
  const box = {p: "first"};
  try {
    Reflect.set(globalThis, "RegExp", (p: string, f: string) => {
      log.s += p + "/" + f;
      return sentinel;
    });
    const r = RegExp(box.p, (box.p = "second", "gg"));
    return r === sentinel && box.p === "second" && log.s === "first/gg";
  } finally { Reflect.set(globalThis, "RegExp", saved); }
}

export function capturedCallableBeforeFlags() {
  const saved = RegExp;
  const marker = /a/;
  const log = {s: ""};
  try {
    Reflect.set(globalThis, "RegExp", (p: string, f: string) => {
      log.s += p + f;
      return marker;
    });
    const r = RegExp("(", (Reflect.set(globalThis, "RegExp", saved), "i"));
    return r === marker && log.s === "(i" && RegExp === saved;
  } finally { Reflect.set(globalThis, "RegExp", saved); }
}

export function capturedOriginalBeforeTail() {
  const saved = RegExp;
  const marker = /q/;
  const tail: [] = [];
  try {
    Object.defineProperty(tail, Symbol.iterator, {value() {
      Reflect.set(globalThis, "RegExp", () => marker);
      return [][Symbol.iterator]();
    }});
    const r = new RegExp("b", "g", ...tail);
    return r !== marker && r.test("ab") && r.lastIndex === 2 && RegExp("b") === marker;
  } finally { Reflect.set(globalThis, "RegExp", saved); }
}

export function abruptFlagsBeforeInvalidPattern() {
  const marker = {};
  const log = {s: ""};
  const box = {get flags(): string { log.s += "f"; throw marker; }};
  try { new RegExp("(", box.flags); return false; }
  catch (e) { return e === marker && log.s === "f"; }
}

export function abruptFirstPreventsFlags() {
  const marker = {};
  const log = {s: ""};
  const box = {
    get p(): string { log.s += "p"; throw marker; },
    get f(): string { log.s += "f"; return "g"; }
  };
  try { RegExp(box.p, box.f); return false; }
  catch (e) { return e === marker && log.s === "p"; }
}

export function aliasReassignedLiteral() {
  const marker = /ok/;
  let ctor = RegExp;
  ctor = (() => marker) as unknown as RegExpConstructor;
  return ctor("x", "y") === marker;
}

export function aliasesAndIdentities() {
  const saved = RegExp;
  const marker = /ok/;
  try {
    Reflect.set(globalThis, "RegExp", () => marker);
    const r = saved("b", "g");
    return r !== marker && r.test("ab") && r.lastIndex === 2 && RegExp("b", "g") === marker;
  } finally { Reflect.set(globalThis, "RegExp", saved); }
}

class Alternate {
  constructor(readonly pattern: string, readonly flags: string) {}
}
export function capturedReplacementConstructor() {
  const saved = RegExp;
  try {
    Reflect.set(globalThis, "RegExp", Alternate);
    const r = new RegExp("(", (Reflect.set(globalThis, "RegExp", saved), "gg")) as unknown as Alternate;
    return r.pattern === "(" && r.flags === "gg" && RegExp === saved;
  } finally { Reflect.set(globalThis, "RegExp", saved); }
}

export function argumentObjectRetention() {
  const saved = RegExp;
  const marker = /ok/;
  const p = {s: "before", toString() {throw 42;}};
  const log = {s: ""};
  try {
    Reflect.set(globalThis, "RegExp", (v: typeof p, f: string) => {
      log.s += v === p ? v.s + f : "wrong";
      return marker;
    });
    const r = RegExp(p as unknown as string, (p.s = "after", "g"));
    return r === marker && log.s === "afterg";
  } finally { Reflect.set(globalThis, "RegExp", saved); }
}
