// Class field initialisation order (WG-6980): a derived class's fields run after `super()` returns, in declaration
// order, before the rest of the derived constructor body; the base class's fields run inside its own construction.
export const log: string[] = [];
export function note(s: string): void {
  log.push(s);
}
export function trace(): string {
  return log.join(",");
}
function mark(tag: string, v: number): number {
  note(tag);
  return v;
}
export class Base {
  b1 = mark("base-field", 1);
  b2 = mark("base-field-2", 10);
  constructor() {
    note("base-ctor");
  }
  describe(): string {
    return "b" + this.b1 + "+" + this.b2;
  }
}
export class Derived extends Base {
  d1 = mark("derived-field", 2);
  constructor() {
    note("derived-pre-super");
    super();
    note("derived-ctor");
  }
  total(): number {
    return this.b1 + this.d1;
  }
}
export function makeDerived(): string {
  const d = new Derived();
  return d.describe() + "," + d.total() + ":" + trace();
}
export class Implicit extends Base {
  d1 = mark("implicit-field", 3);
}
export function makeImplicit(): string {
  const d = new Implicit();
  return d.describe() + "," + d.d1 + ":" + trace();
}
