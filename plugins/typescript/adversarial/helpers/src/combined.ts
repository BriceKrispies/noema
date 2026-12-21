import { readActive } from "./active.js";
import { readDormant } from "./dormant.js";

// Denying the second import must preempt the *first* module's effects.
export function readBoth(): number { return readActive() + readDormant(); }
