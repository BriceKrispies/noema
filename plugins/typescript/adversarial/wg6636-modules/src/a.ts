import { events, note, shared } from "./log.js";

// Top-level statements run when the module is evaluated, in the order of the modules' dependencies.
note("a");

export const table: number[] = [];
export let total = 0;
for (let i = 1; i <= 4; i++) {
  table.push(i * i);
  total += i * i;
}

/** The exported object of another module, changed here; the count is put back before returning. */
export function hit(times: number): number {
  for (let i = 0; i < times; i++) {
    shared.hits += 1;
  }
  const seen = shared.hits;
  shared.hits = 0;
  return seen;
}

export function tableSum(extra: number): number {
  let s = 0;
  for (const x of table) {
    s += x;
  }
  return s + extra * total + events.length * 0;
}
