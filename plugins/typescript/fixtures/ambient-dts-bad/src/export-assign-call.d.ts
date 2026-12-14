// @ts-nocheck
// Negative shape (WG-6978 review): a call under `export = … as …`. The value wrapper is transparent to the
// type-subtree walk, so the call is runtime syntax and this file fails the structural check.
declare function make4(): number;
export = make4() as number;
