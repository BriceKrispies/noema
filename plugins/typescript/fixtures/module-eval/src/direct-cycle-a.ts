import { bv } from "./direct-cycle-b.js";

// A direct, non-effectful read of a later-declaring module's `let` (WG-6979 final fix): evaluating this
// initialiser before direct-cycle-b's declaration has run is a temporal-dead-zone ReferenceError.
export const y2: number = bv + 1;
