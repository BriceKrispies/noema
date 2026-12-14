// @ts-nocheck
// Negative shape (WG-6978 review): a class property with an initializer (a second value child of the
// property declaration). This file fails the declarations-only check.
declare class C19 { x = 1; y: string; }
