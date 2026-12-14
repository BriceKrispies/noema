import "./cycle-b.js";
import { notes } from "./cycle-log.js";

// Entry imports cycle-b first: evaluation reaches cycle-a through the cycle and notes "a" before "b".
export function getLog(): string {
  return notes();
}
