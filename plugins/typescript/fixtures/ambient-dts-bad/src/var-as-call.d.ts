// @ts-nocheck
// Negative shape (WG-6978 review): a variable initializer under an `as` wrapper. The wrapper is
// transparent to the type-subtree walk and the initializer is a second value child of the declaration.
declare function foo14(): number;
export declare const z14 = foo14() as number;
