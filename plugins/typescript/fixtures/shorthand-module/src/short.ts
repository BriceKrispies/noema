// The compiler records the property name and its lexical binding independently.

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

export function shadowed(seed: number): number {
  const capture = (base: number): number => {
    const read = (): number => {
      const packet = {base};
      return packet.base;
    };
    return read();
  };
  return capture(seed + 1);
}

export function latest(seed: number): number {
  let total = seed;
  const read = (): number => {
    const packet = {total};
    return packet.total;
  };
  total += 3;
  return read();
}

export function assigned(seed: number): number {
  let value = 0;
  const read = (): number => value;
  ({value} = {value: seed + 6});
  return read();
}

export function writeConst(): number {
  const value = 0;
  // @ts-expect-error The target is a const binding.
  ({value} = {value: 3});
  return value;
}

export function writeImport(): number {
  // @ts-expect-error An import alias cannot be assigned.
  ({scale} = {scale: 9});
  return scale;
}
