// Consumers of the re-export chain: a renamed re-export, a star re-export, a namespace import, and a function of another module.
import { SUM, DOUBLE_BASE, ns } from "./barrel.js";
import * as C from "./consts-a.js";
import { totalWith } from "./consts-b.js";

/** A value reached through a renamed re-export of a constant that depends on another module's constant. */
export function viaReexport(x: number): number {
  return SUM + x;
}

/** A value reached through a star re-export and a namespace re-export of the same module. */
export function viaStarReexport(x: number): number {
  return DOUBLE_BASE + ns.BASE + x;
}

/** A value reached through a namespace import of the module that defines it. */
export function viaNamespaceImport(x: number): number {
  return C.BASE * C.DOUBLE_BASE + x;
}

/** A call of a function of another module, which reads that module's constant. */
export function viaFunctionOfOtherModule(x: number): number {
  return totalWith(x) + 1;
}
