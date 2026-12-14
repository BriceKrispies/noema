// @ts-nocheck
// Negative shape (WG-6978 review): a parameter default in a declared signature (a second value child
// of the parameter, its type annotation aside). This file fails the declarations-only check.
declare function f20(x: number = 1): void;
