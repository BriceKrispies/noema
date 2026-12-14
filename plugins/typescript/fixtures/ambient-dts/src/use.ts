import { Widget, make } from "acme";

// A verified `declare global` subtree in a `.ts` file (WG-6978 review): its declaration nodes and their
// descendants are host-boundary declaration entries in the census, exactly as a `.d.ts` file's are. The
// interface is type-level; the variable and function declarations declare host globals.
declare global {
  interface AmbientTestWindow {
    __ambientTest?: number;
  }
  const ambientTestValue: number;
  function ambientTestFn(): string;
}

export function widgetLabel(n: number): string {
  const w = new Widget(n);
  return w.label();
}

export function madeSize(n: number): number {
  return make(n).size;
}

export function widgetTwice(n: number): string {
  const w = new Widget(n);
  w.label();
  return w.label();
}
