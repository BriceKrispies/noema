import "./order-b.js";
import "./order-a.js";
import { notes } from "./state-dep.js";

// Evaluation order is depth-first over the requested modules (ECMA-262 16.2.1.6.4): state-dep, then order-b,
// then order-a, so the shared log reads "init,b,a".
export function allNotes(): string {
  return notes();
}
