import "./tdz-cb.js";
import { early } from "./tdz-ca.js";

// Entry order (tdz-cb first) evaluates tdz-ca before tdz-cb's `bv` declaration runs, so evaluating this
// module graph throws the temporal-dead-zone ReferenceError before getEarly is ever reached (WG-6979 S2).
export function getEarly(): number {
  return early;
}
