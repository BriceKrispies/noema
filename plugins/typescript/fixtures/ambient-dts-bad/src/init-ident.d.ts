// @ts-nocheck
// Negative shape (WG-6978 review): a variable initializer that is a plain identifier. Detected
// structurally (a second value child of the declaration) even though it runs no call.
declare const base18: number;
export declare const copy18 = base18;
