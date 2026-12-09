// Negative: a bare namespace object used as a value is refused by name.
import * as M from "./impl.js";

export function asValue(): unknown {
  return M;
}
