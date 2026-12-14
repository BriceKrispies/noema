import "./direct-cycle-b.js";
import { y2 } from "./direct-cycle-a.js";

// Entry imports direct-cycle-b first, so direct-cycle-a evaluates before `bv` is declared: the module graph
// throws the temporal-dead-zone ReferenceError at evaluation, before getY2 is ever reached.
export function getY2(): number {
  return y2;
}
