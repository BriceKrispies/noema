import { note } from "./log.js";
import { total } from "./a.js";

note("b");
note("b" + total);

export function bTotal(): number {
  return total;
}
