import "./cycle-a.js";
import { notes } from "./cycle-log.js";

// Entry imports cycle-a first: evaluation reaches cycle-b through the cycle and notes "b" before "a".
export function getLog(): string {
  return notes();
}
