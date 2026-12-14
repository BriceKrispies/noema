// @ts-nocheck
// Negative shape (WG-6978 review): a call as the expression of a heritage clause. Only the type arguments
// of `ExpressionWithTypeArguments` are type-level; its expression child is runtime syntax.
declare function mixin7(): new () => object;
declare class C7 extends mixin7() { z: number; }
