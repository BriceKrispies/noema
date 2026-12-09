import { triple, bump, h, K } from "./barrel.js";
import { impl } from "./barrel.js";

export function viaBarrel(x: number): number {
  return triple(bump(x)) + h(K);
}

export function viaNamespaceReexport(x: number): number {
  return impl.f(x);
}
