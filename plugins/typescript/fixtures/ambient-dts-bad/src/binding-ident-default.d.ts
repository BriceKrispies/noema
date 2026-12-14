// @ts-nocheck
// Negative shape (WG-6978 review): a shorthand binding element with an identifier default
// (`{ copy = base }`). The bound name's symbol is declared by the element itself, so the second value
// child is an initializer whatever its kind; this file fails the declarations-only check.
declare const base: number;
export declare const { copy = base }: { copy: number };
