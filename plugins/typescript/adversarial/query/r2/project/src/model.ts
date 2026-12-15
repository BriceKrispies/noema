export interface Reading {
  baseline: number;
  label: string;
  peak: number;
  enabled?: boolean;
}

export type NumericFields<T> = {
  [K in keyof T as T[K] extends number ? K : never]: T[K];
};

export type Contents<T> = T extends readonly (infer Element)[] ? Element : never;

export type Packet =
  | { kind: "count"; units: number }
  | { kind: "label"; text: string };
