import { refusedDirect } from "./refusals.js";
import * as namespace from "./factory-receiver.js";

function original(n: number) { return n; }

export function shadowedCall(): number {
  const alias = original;
  (alias as any).call = () => 11;
  return original.call(undefined, 1);
}

export function namespaceReceiver(): boolean {
  return namespace.bound();
}

export function refusedResult(): number {
  function create() { return () => refusedDirect(); }
  return create()();
}

export function invalidTarget(): number {
  const f = (42 as unknown) as () => number;
  return f();
}

export function namespaceTag(): boolean { return namespace.tag`x`; }

function pick() { return original; }
export function missingPrototype(): boolean { return pick().prototype === undefined; }
export function missingBind(): boolean { return typeof pick()["bind"] === "undefined"; }
export function hasPrototype(): boolean { return "prototype" in pick(); }
