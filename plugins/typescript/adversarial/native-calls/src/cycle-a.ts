import { early } from "./cycle-b.js";

export let amount = 4;

export function bump(): number {
  return amount++;
}

export function cycleRead(): number {
  return 100 * early + amount;
}
