import { count } from "./state.js";
import { type as value } from "./side.js";
export /* type */ { type } from "./side.js";

export function valueRead(): number {
  return 10 * count + value;
}
