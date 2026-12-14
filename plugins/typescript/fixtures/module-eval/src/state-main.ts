import { bump, get, note, notes } from "./state-dep.js";

// The top-level statements of state-dep have run (counter 11, log ["init"]) before this call (WG-6642).
export function scenario(x: number): number {
  bump();
  return get() + x;
}

export function logScenario(s: string): string {
  note(s);
  return notes();
}
