// A cycle of function imports: a hoisted function may call its cycle partner (ECMA-262 16.2.1.6.4).
import { fromB } from "./cycle-b.js";

export const BASE = 10;

export function fromA(n: number): number {
  return n <= 0 ? BASE : fromB(n - 1) + 1;
}
