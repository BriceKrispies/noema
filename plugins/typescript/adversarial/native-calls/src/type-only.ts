import { count } from "./state.js";
export /* comment */ type { Token } from "./side.js";
export // type is not itself a modifier in a comment
  type { Token as RenamedToken } from "./side.js";

export function typeOnlyRead(): number {
  return count;
}
