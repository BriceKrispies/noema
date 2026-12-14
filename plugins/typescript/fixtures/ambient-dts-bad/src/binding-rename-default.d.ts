// @ts-nocheck
// Negative shape (WG-6978 review): a rename binding element with an identifier default
// (`{ ren: bound = base }`, three value children). This file fails the declarations-only check.
declare const base: number;
export declare const { ren: bound = base }: { ren: number };
