import { note } from "./log";
import { total } from "./a";

note("b");
note("b" + total);

export function bTotal(): number {
  return total;
}
