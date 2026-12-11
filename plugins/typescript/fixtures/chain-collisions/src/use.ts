import { triple, bump, h, K, impl } from "./barrel.js";
import type { Shape } from "./barrel.js";
import * as more from "./more.js";
import "./impl.js";
import * as tags from "./tags.js";

export function viaBarrel(x: number): number {
  return triple(bump(x)) + h(K);
}

export function viaNs(x: number): number {
  return impl.f(x) + more.h(x);
}

export function typeOnly(s: Shape): number {
  return s.w;
}

// a tag that is the member of a namespace import
export function viaNsTag(x: number): number {
  return tags.weigh`a${x}b`;
}
