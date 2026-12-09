// Symbols: unique identities, description, typeof, the registry, and symbol-keyed properties.

/** Two symbols with the same text are different; a registry symbol is the same for the same key. */
export function symbolIdentity(n: number): string {
  const a: symbol = Symbol("k");
  const b: symbol = Symbol("k");
  const r1: symbol = Symbol.for("reg");
  const r2: symbol = Symbol.for("reg");
  const r3: symbol = Symbol.for("other");
  let s = "";
  s += a === a ? "1" : "0";
  s += a === b ? "1" : "0";
  s += r1 === r2 ? "1" : "0";
  s += r1 === r3 ? "1" : "0";
  s += r1 === a ? "1" : "0";
  return s + String(n);
}

/** description is the text given, or undefined; typeof is "symbol". */
export function symbolDescription(label: string): string {
  const a = Symbol(label);
  const b = Symbol();
  const c = Symbol.for(label);
  const d = a.description;
  const e = b.description;
  return typeof a + ":" + String(d) + ":" + String(e) + ":" + String(c.description) + ":" + typeof label;
}

/** A symbol-keyed property does not collide with the string key of the same text, and is read back through the symbol. */
export function symbolKeyed(n: number): number {
  const hidden: symbol = Symbol("n");
  const other: symbol = Symbol("n");
  const o: Record<string | symbol, number> = { n: n };
  o[hidden] = n + 1;
  o[other] = n + 2;
  o["n"] = n * 10;
  return o[hidden] * 10000 + o[other] * 100 + o["n"];
}
