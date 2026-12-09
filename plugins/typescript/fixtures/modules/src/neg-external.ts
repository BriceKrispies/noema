// Negative: a binding of a module outside the project is refused by name (declared ambiently in ext.d.ts).
import { extValue } from "ext-lib";

export function useExternal(): number {
  return extValue + 1;
}
