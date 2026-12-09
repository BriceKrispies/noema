// A namespace import: the module's exports are members of the namespace object.
import * as M from "./impl.js";
import * as Cyc from "./cycle-a.js";

export function viaNamespace(x: number): number {
  return M.f(x) + Cyc.fromA(x) + Cyc.BASE;
}
