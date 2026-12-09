// TypeScript-only features: numeric, string and const enums, namespaces with merged declarations, generic
// constraints, and `satisfies`.

/** Numeric enum with an explicit member and auto-increment: Low = 0, Mid = 5, High = 6. Reverse mapping by index. */
enum Level {
  Low,
  Mid = 5,
  High,
}

/** Numeric enum reverse mapping: `Level[n]` gives the member name, or "none" where there is no member. */
export function numericEnumReverse(n: number): string {
  const name: string | undefined = Level[n];
  return name === undefined ? "none" : name;
}

/** String enum compared by value: each label maps to a code. */
enum Color {
  Red = "red",
  Blue = "blue",
}

export function stringEnumCode(label: string): number {
  if (label === Color.Red) {
    return 1;
  }
  if (label === Color.Blue) {
    return 2;
  }
  return 0;
}

/** const enum with computed bit-flag initializers, used in a bitwise mask. Erased at compile time. */
const enum Flag {
  Read = 1 << 0,
  Write = 1 << 1,
  Exec = 1 << 2,
}

export function constEnumMask(bits: number): number {
  return bits & (Flag.Read | Flag.Exec);
}

/** Namespace with merged declarations: two `export namespace Stats` blocks; `twice` reads the `scale` of the first. */
export namespace Stats {
  export const scale = 2;
}

export namespace Stats {
  export function twice(x: number): number {
    return x * Stats.scale;
  }
}

interface HasId {
  id: number;
}

/** Generic with a constraint: the largest `id` among the items, or undefined for an empty array. */
export function maxId<T extends HasId>(items: T[]): number | undefined {
  let best: number | undefined = undefined;
  for (const item of items) {
    if (best === undefined || item.id > best) {
      best = item.id;
    }
  }
  return best;
}

/** `satisfies`: the object literal is checked against a record type and keeps its literal shape. */
const weights = { low: 1, mid: 5, high: 9 } satisfies Record<string, number>;

export function satisfiesLookup(key: string): number {
  if (key === "low") {
    return weights.low;
  }
  if (key === "high") {
    return weights.high;
  }
  return weights.mid;
}
