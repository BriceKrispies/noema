import current, { create as build, selected, choose, recording } from "./factory-barrel.js";
import fixed, { choose as direct } from "./factory-values.js";

export function factoryCounters(): number {
  const first = build(10);
  const second = build(20);
  return 10000 * first(1) + 100 * second(2) + first(3);
}

function invoke(build: (x: number) => (y: number) => number): number {
  return build(4)(7);
}

export function factoryShadow(): number {
  return invoke(x => y => x * y);
}

// Read a live binding once per call, before its arguments can replace it.
export function factoryOrder(): number {
  choose(10);
  const first = selected(choose(20));
  return 100 * first + selected(4);
}

export function factoryReceiver(): number {
  const box = {
    bias: 6,
    run: function (n: number): number { return this === undefined ? n : this.bias + n; },
  };
  const detached = box.run;
  return 10 * box.run(2) + detached(3);
}

export function factoryThrow(): string {
  let trace = "";
  const fail = (): ((n: number) => number) => { trace += "F"; throw "stop"; };
  const argument = () => { trace += "A"; return 1; };
  try {
    fail()(argument());
  } catch (error) {
    if (error === "stop") trace += "C";
  }
  return trace;
}

export function factoryDecorators(): string {
  let trace = "";
  const write = (s: string) => { trace += s; };
  @(recording(write)("A"))
  @(recording(write)("B"))
  class Sample {
    static { write("S"); }
  }
  return trace;
}

function pick(viaBarrel: boolean) {
  if (viaBarrel) return choose;
  return direct;
}

function fresh() {
  return (n: number) => n;
}

export function factoryIdentity(): boolean {
  const saved = pick(true);
  saved(9);
  return saved === pick(false) && saved === pick(true) && saved === direct &&
    selected(1) === 10 && fresh() !== fresh();
}

type Factory = (value: number) => (step: number) => number;

export function factoryWrapper(): number {
  let bias = 2;
  const make = (value: number) => (step: number) => value + step + bias;
  const read = (make as Factory)(3);
  bias = 7;
  return read(4);
}

// A default expression snapshots its value, while a re-export aliases a cell.
export function factoryDefaults(): boolean {
  choose(5);
  const old = current;
  choose(8);
  return current === selected && old !== current && fixed !== old &&
    fixed(1) === 1 && old(1) === 6 && current(1) === 9;
}

import * as values from "./factory-values.js";

export function projected(): boolean {
  const detached = values.choose;
  return detached === choose && values.counter(3)(4) === 7;
}

function read(this: any) { return this.x === 1; }
export function detachedThrow(): number {
  const f = read;
  try { return f() ? 1 : 2; } catch { return 3; }
}

function localFactory() {
  function plain() { return 5; }
  const saved = plain;
  return () => saved === plain ? plain : saved;
}
export function localIdentity(): boolean {
  const a = localFactory();
  const b = localFactory();
  return a() === a() && a() !== b() && a()() === 5;
}
