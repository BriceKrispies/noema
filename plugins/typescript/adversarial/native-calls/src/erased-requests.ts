import { count } from "./state.js";
import { type Token } from "./side.js";
import { type as tokenValue } from "./side.js";
export { Token as Reexported } from "./side.js";

// All three requests to side.js disappear under the checked emit options.
// An ordinary value import used only by a type query is also erased.
export function erasedRequests(): number {
  const token: Token = "";
  const value: typeof tokenValue = 9;
  return token === "" && value === 9 ? count : -1;
}

import { Level } from "./side.js";

namespace Source {
  export function combine(x: number, y: number) { return x * 10 + y; }
}

// The enum contributes a value without executing its module.
export function inlinedValue(): number {
  return Source.combine(Level.High, count);
}
