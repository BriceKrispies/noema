export interface Register {
  [slot: string]: number | undefined;
  rim: number;
  spine?: number;
  leaf: number;
}

export function tilt(value: number): number {
  return value * 2 + 3;
}

export { tilt as offset };

export function pigment(value: boolean): "ochre";
export function pigment(value: number): "indigo";
export function pigment(value: boolean | number): "ochre" | "indigo" {
  return typeof value === "boolean" ? "ochre" : "indigo";
}
