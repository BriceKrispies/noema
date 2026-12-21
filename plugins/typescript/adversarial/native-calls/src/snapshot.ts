import fixed, { count, bump } from "./state.js";
import current from "./live-default.js";

export function snapshotRead(): number {
  bump();
  return 100 * fixed + 10 * current + count;
}
