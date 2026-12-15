export function tally(seed: number): number {
  return seed * 3 - 2;
}

export { tally as measure };

export function seal(value: number): "brass";
export function seal(value: string): "linen";
export function seal(value: number | string): "brass" | "linen" {
  return typeof value === "number" ? "brass" : "linen";
}

export class Gauge {
  shift(value: number): number {
    return value + 4;
  }
}

export class Dial extends Gauge {
  override shift(value: number): number {
    return super.shift(value) * 2;
  }
}

interface Totals {
  wet: number;
  ash: string;
  dry: number;
  due?: number;
}

export type NumericColumns = {
  [K in keyof Totals as Totals[K] extends number ? K : never]: Totals[K];
};
