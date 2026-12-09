import { base } from "./throwing-dep.js";

// The module graph throws while it evaluates, so a call never reaches this function.
export function addBase(x: number): number {
  return x + base;
}
