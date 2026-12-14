// Decorators (WG-6980): decorator expressions are evaluated in source order (the class's, then the members'), applied
// bottom-up per element (members in source order, then the class), and a function result replaces a method or one side
// of an accessor on the prototype. The log records the order the decorators run at class definition.
export const log: string[] = [];
export function note(s: string): void {
  log.push(s);
}
export function trace(): string {
  return log.join(",");
}
function tag(name: string): (v: any, ctx: any) => any {
  return (v: any, ctx: any) => {
    note(name + ":" + ctx.kind + ":" + String(ctx.name));
    return v;
  };
}
@tag("a")
@tag("b")
export class Widget {
  @tag("m1")
  @tag("m2")
  greet(): string {
    return "hi";
  }
  @tag("f")
  y: number = 3;
}
export function greetIt(): string {
  const w = new Widget();
  return w.greet() + ":" + w.y;
}
function wrap(v: any, ctx: any): any {
  note("wrap:" + ctx.kind + ":" + String(ctx.name));
  return function (): string {
    return "wrapped";
  };
}
export class Rep {
  @wrap
  greet(): string {
    return "orig";
  }
}
export function repTest(): string {
  return new Rep().greet();
}
function accDec(v: any, ctx: any): any {
  note("acc:" + ctx.kind + ":" + String(ctx.name));
  return function (): number {
    return 42;
  };
}
export class Acc {
  @accDec
  get value(): number {
    return 1;
  }
  set value(v: number) {
    note("set:" + v);
  }
}
export function accTest(): string {
  const a = new Acc();
  a.value = 7;
  return a.value + ":" + trace();
}
// Stacked decorators (review S2): the inner replaces, the outer returns undefined, which keeps the inner's
// replacement (not the original member).
function innerR(v: any, c: any): any {
  return function (): string { return "REPLACED"; };
}
function outerKeep(v: any, c: any): any {
  return undefined;
}
export class Stacked {
  @outerKeep
  @innerR
  m(): string { return "ORIG"; }
}
export function stackedTest(): string {
  return new Stacked().m();
}
function innerG(v: any, c: any): any {
  return function (): string { return "NEWG"; };
}
export class StackedG {
  @outerKeep
  @innerG
  get v(): string { return "ORIGG"; }
}
export function stackedGetterTest(): string {
  return new StackedG().v;
}
// A setter-only replacement (review S1): the getter is kept, the replacement setter runs on assignment.
function decSet(v: any, c: any): any {
  return function (val: number): void { note("newset:" + val); };
}
export class SAcc {
  stored: number = 1;
  get v(): number { return this.stored; }
  @decSet
  set v(val: number) { note("origset:" + val); }
}
export function setterTest(): string {
  const o = new SAcc();
  o.v = 7;
  return o.v + ":" + trace();
}
// Both accessors replaced (review S1).
function decG(v: any, c: any): any {
  return function (): string { return "G"; };
}
function decS(v: any, c: any): any {
  return function (val: string): void { note("S:" + val); };
}
export class BAcc {
  _v: string = "-";
  @decG
  get v(): string { return "origG"; }
  @decS
  set v(val: string) { this._v = "origS:" + val; }
  get stored(): string { return this._v; }
}
export function bothAccTest(): string {
  const o = new BAcc();
  const g = o.v;
  o.v = "in";
  return g + ":" + o.stored + ":" + trace();
}
// Application grouping (review S3): instance methods, then static fields, then instance fields.
function markOrd(): number {
  note("static-init");
  return 9;
}
export class OrdC {
  @tag("of")
  f: number = 1;
  @tag("om")
  m(): string { return "x"; }
  @tag("osf")
  static sf: number = markOrd();
}
export function orderTrace(): string {
  return trace();
}
// A function-local decorated class (review S4): its application is per call, so the class and its callers refuse by
// name at their constructs; the module still evaluates and sibling functions agree.
export function localDecorated(): string {
  function locDec(v: any, c: any): any {
    return function (): string { return "LOCALREPL"; };
  }
  class Local {
    @locDec
    m(): string { return "orig"; }
  }
  return new Local().m();
}
export function localSibling(): string {
  return "sibling-ok";
}
// Depth-3 stacking: the inner decorator replaces, two outer decorators return undefined, which keep the
// replacement at every level.
function r14(v: any, c: any): any {
  return function (): string { return "R14"; };
}
function k14(v: any, c: any): any {
  return undefined;
}
export class Stack3 {
  @k14
  @k14
  @r14
  m(): string { return "ORIG14"; }
}
export function stack3Test(): string {
  return new Stack3().m();
}
export class Stack3G {
  @k14
  @k14
  @innerG
  get v(): string { return "ORIGG"; }
}
export function stack3GetterTest(): string {
  return new Stack3G().v;
}
