// @ts-nocheck
// Negative shape (WG-6978 review): an enum member with an initializer (a second value child). Detected
// structurally from the exported children; this file fails the declarations-only check.
declare enum E5 { A, B = A }
