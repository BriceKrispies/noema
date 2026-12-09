// `JSON.stringify` and `JSON.parse` (ECMA-262 25.5, ECMA-404), WG-6639. Each function is one construct of the model; the
// cases pin its output, its key order and the message of every error against Node 24.15.0.

export function strNum(x: number): string {
  return JSON.stringify(x);
}

export function strStr(s: string): string {
  return JSON.stringify(s);
}

export function strBool(b: boolean): string {
  return JSON.stringify(b);
}

export function strNull(): string {
  return JSON.stringify(null);
}

export function strUndefined(): string {
  return JSON.stringify(undefined);
}

/** The own keys of an object come out with the integer keys first, in ascending order. */
export function strKeyOrder(): string {
  return JSON.stringify({ b: 1, 2: 2, a: 3, 1: 4, "10": 5, "-1": 6, "01": 7 });
}

export function strRecord(o: Record<string, number>): string {
  return JSON.stringify(o);
}

export function strNested(x: number): string {
  return JSON.stringify({ a: [1, "x", null, true, x], b: { c: undefined, d: [] }, e: undefined, f: {} });
}

/** `undefined`, a function and a symbol-free object member are omitted from objects and are `null` in arrays. */
export function strOmitted(): string {
  return JSON.stringify({ a: undefined, b: () => 1, c: 1, d: [undefined, () => 2, 3] });
}

export function strToJson(x: number): string {
  return JSON.stringify({ a: { toJSON(key: string) { return key + "!" + x; } }, b: [{ toJSON(key: string) { return [key, x]; } }] });
}

export function strToJsonTop(): string {
  return JSON.stringify({ toJSON(key: string) { return "top:" + key; }, hidden: 1 });
}

export function strBigInt(): string {
  return JSON.stringify({ a: 1n });
}

export function strSelf(): string {
  const a: Record<string, unknown> = {};
  a.self = a;
  return JSON.stringify(a);
}

export function strCycleArray(): string {
  const a: unknown[] = [1];
  a.push(a);
  return JSON.stringify(a);
}

export function strCycleDeep(): string {
  const a: Record<string, unknown> = { x: 1 };
  const b: Record<string, unknown> = { a };
  const c: unknown[] = [0, b];
  a.c = c;
  return JSON.stringify({ top: a });
}

export function strCycleLong(): string {
  const a: Record<string, unknown> = {};
  const b: Record<string, unknown> = { a };
  const c: Record<string, unknown> = { b };
  const d: Record<string, unknown> = { c };
  const e: Record<string, unknown> = { d };
  const f: Record<string, unknown> = { e };
  a.f = f;
  return JSON.stringify(a);
}

export function strShared(): string {
  const s = { v: 1 };
  return JSON.stringify([s, s, { s }]);
}

export function strReplacerFn(x: number): string {
  return JSON.stringify({ a: x, b: "s", c: [x, 2] }, (key: string, value: unknown) => (typeof value === "number" ? value + 1 : value));
}

export function strReplacerOmit(): string {
  return JSON.stringify({ a: 1, b: 2, c: { b: 3, d: 4 } }, (key: string, value: unknown) => (key === "b" ? undefined : value));
}

export function strReplacerKeys(): string {
  return JSON.stringify({ a: 1, b: 2, c: { b: 3, d: 4 } }, (key: string, value: unknown) => (key === "" ? value : key));
}

export function strReplacerArray(): string {
  return JSON.stringify({ a: 1, b: 2, c: { b: 3, d: 4, a: 5 }, 1: 6 }, ["b", "a", "b", 1, "zz"]);
}

export function strSpaceNum(n: number): string {
  return JSON.stringify({ a: [1, { b: 2 }, []], c: {}, d: "x" }, null, n);
}

export function strSpaceStr(s: string): string {
  return JSON.stringify({ a: [1, { b: 2 }, []], c: {}, d: "x" }, null, s);
}

export function strSpaceArr(): string {
  return JSON.stringify([[], [1], [[2]]], null, 2);
}

export function parseAny(text: string): unknown {
  return JSON.parse(text);
}

export function parseReviverOdd(text: string): unknown {
  return JSON.parse(text, (key: string, value: unknown) => {
    if (typeof value === "number" && value % 2 !== 0) {
      return undefined;
    }
    return value;
  });
}

export function parseReviverKeys(text: string): unknown {
  return JSON.parse(text, (key: string, value: unknown) => (typeof value === "string" ? key + "=" + value : value));
}

export function roundTrip(text: string): string {
  return JSON.stringify(JSON.parse(text));
}
