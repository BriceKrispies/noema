export type Lane = "regular" | "rush";
export type Price = (units: number) => number;

export type Entry =
  | { kind: "charge"; lane: Lane; units: number }
  | { kind: "note"; serial: string | number };

export interface Audit {
  amounts: number[];
  notes: string[];
  total: number;
}
