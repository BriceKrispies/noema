import { fromA, BASE } from "./cycle-a.js";

export function fromB(n: number): number {
  return n <= 0 ? 0 : fromA(n - 1) + 2;
}

export const DOUBLE = 2 * 5;

export function scaled(n: number): number {
  return n * DOUBLE;
}
