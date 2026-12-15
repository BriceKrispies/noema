import { fold as combine } from "./operators";

export const limits = { counter: 18, kiosk: 27 } as const;

export function subtotal(points: readonly number[]): number {
  return combine(points, 0, (acc, point) => acc + point);
}

export function inspect(points: readonly number[], combine: (value: number) => number): number {
  const base = subtotal(points);
  return combine(base);
}

export function adjusted(points: readonly number[]): number {
  return inspect(points, value => Math.min(limits.counter, value * 2));
}
