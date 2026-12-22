declare interface Fake { Object: {hasOwn(x: object, k: string): boolean}; }
// Type assertions do not introduce a declaration for an ECMAScript global.
export function forged() {
  return (globalThis as unknown as Fake)["Object"].hasOwn({}, "x");
}
