// Standard built-ins: Array methods, Map and Set, JSON, Math, Number and String statics.

/** Array.prototype.reduce with an initial value. */
export function reduceSum(xs: number[]): number {
  return xs.reduce((acc, x) => acc + x, 0);
}

/** Array.prototype.flat with the default depth of one. */
export function flatOneLevel(xss: number[][]): number[] {
  return xss.flat();
}

/** Array.prototype.flatMap with an arrow callback returning a two-element array per item. */
export function flatMapPairs(xs: number[]): number[] {
  return xs.flatMap((x) => [x, x * 10]);
}

/** Array.prototype.sort with a comparator, applied to a copy built by push. */
export function sortDescending(xs: number[]): number[] {
  const copy: number[] = [];
  for (const x of xs) {
    copy.push(x);
  }
  return copy.sort((a, b) => b - a);
}

/** Array.prototype.splice: removes one element at index 1 from a copy, then appends the removed element. */
export function spliceRemoveMiddle(xs: number[]): number[] {
  const copy = [...xs];
  const removed = copy.splice(1, 1);
  return [...copy, ...removed];
}

/** Array.prototype.findLast. The lib is ES2022, so the method is reached through a structural type. */
type WithFindLast = { findLast(pred: (x: number) => boolean): number | undefined };

export function lastEven(xs: number[]): number {
  const hit = (xs as unknown as WithFindLast).findLast((x) => x % 2 === 0);
  return hit === undefined ? -1 : hit;
}

/** Map keyed by numbers: -0 is stored as +0, NaN is one key, and keys keep first-insertion order. */
export function mapKeyNormalisation(xs: number[]): number[] {
  const m = new Map<number, number>();
  for (const x of xs) {
    m.set(x, (m.get(x) ?? 0) + 1);
  }
  m.set(-0, 100);
  m.set(NaN, 200);
  const keys: number[] = [];
  for (const k of m.keys()) {
    keys.push(k);
  }
  return keys;
}

/** Set built from an array, then NaN and -0 added: SameValueZero dedupe, insertion order kept. */
export function setDedupeOrder(xs: number[]): number[] {
  const s = new Set<number>(xs);
  s.add(NaN);
  s.add(NaN);
  s.add(-0);
  const out: number[] = [];
  for (const v of s) {
    out.push(v);
  }
  return out;
}

/** JSON.stringify with a replacer that doubles numbers; NaN and Infinity become null. */
export function jsonStringifyDoubled(o: Record<string, number>): string {
  return JSON.stringify(o, (_key: string, value: unknown) => (typeof value === "number" ? value * 2 : value));
}

/** JSON.parse with a reviver that removes odd numbers (returning undefined deletes the property). */
export function jsonParseDropOdd(text: string): Record<string, unknown> {
  const parsed: Record<string, unknown> = JSON.parse(text, (key: string, value: unknown) => {
    if (key !== "" && typeof value === "number" && value % 2 !== 0) {
      return undefined;
    }
    return value;
  });
  return parsed;
}

/** Math.floor, Math.ceil, Math.round and Math.trunc on one number: the halfway and negative-zero edges. */
export function mathRoundingFamily(x: number): number[] {
  return [Math.floor(x), Math.ceil(x), Math.round(x), Math.trunc(x)];
}

/** Math.max with a spread argument: the maximum of an array, -Infinity for an empty one. */
export function mathMaxSpread(xs: number[]): number {
  return Math.max(...xs);
}

/** Number.isInteger, Number.isFinite and the global isNaN. */
export function numberPredicates(x: number): boolean[] {
  return [Number.isInteger(x), Number.isFinite(x), isNaN(x)];
}

/** Number statics as values: MAX_SAFE_INTEGER, both infinities and NaN, picked by index; 0 outside the table. */
export function numberConstantTable(k: number): number {
  const table = [Number.MAX_SAFE_INTEGER, Number.POSITIVE_INFINITY, Number.NEGATIVE_INFINITY, Number.NaN];
  return table[k] ?? 0;
}

/** String(n) with padStart: a number rendered as text and left-padded with zeros to width five. */
export function padZeroNegative(n: number): string {
  return String(n).padStart(5, "0");
}

/** String.prototype.trim and split: a comma-separated list with surrounding whitespace removed. */
export function csvTrimmedFields(s: string): string[] {
  return s.trim().split(",");
}

/** String length in UTF-16 code units: astral characters count as two. */
export function utf16Length(s: string): number {
  return s.length;
}
