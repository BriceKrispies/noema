// A shorthand property `{ x }` that reads a binding of the module (WG-6752): an import, a constant.
// The checker's symbol of `x` there is the property's own; the binding is the module's only declaration of the name.

import {scale} from './dep.js';

const base = 10;
const config = {mode: 'fast', depth: 2};

export function pack(n: number): number {
  const o = {base, scale, n};
  return o.base + o.scale * o.n;
}

export function nested(): string {
  const wrap = {config, label: 'cfg'};
  return wrap.label + ':' + wrap.config.mode + wrap.config.depth;
}
