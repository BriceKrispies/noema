import { early } from "./cycle-b.js";

export let amount = 4;

export function bump(): number {
  return amount++;
}

export function cycleRead(): number {
  return 100 * early + amount;
}

import { beforeFixed } from "./cycle-b.js";
export const fixed = 4;
export function readFixed(): number { return fixed; }
export function literalForward(): number { return beforeFixed; }
