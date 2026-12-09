import { stamp } from "./refused-dep.js";

export function stampPlus(x: number): number {
  return stamp + x;
}

export function noStamp(x: number): number {
  return x * 2;
}
