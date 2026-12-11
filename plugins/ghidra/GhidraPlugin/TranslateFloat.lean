import GhidraPlugin.TranslateBase
import Noema.Core.Machine
/-!
# Float value operations of the P-code translation (WG-6658)

The `float` rule family of the dialect `ghidra-pcode`, moved here verbatim from `Translate.lean`:
the binary and unary float operations, the float comparisons and NaN test, `FLOAT2FLOAT`, and
`INT2FLOAT` and `TRUNC`, whose rule is `float` and which convert through a float width.

`floatOp` returns `none` for an operation name outside this family, so the assembler in
`Translate.lean` keeps the one `unknown-op:<name>` refusal after both value families decline.
-/
namespace GhidraPlugin.Translate.Float

open Noema GhidraPlugin.Export

/-- The kernel expression of a float-family value operation on already-read inputs (`es`, `vs` the input
varnodes), for an output of `osize` bytes, or `none` outside the family. -/
def floatOp (name : String) (vs : Array Vn) (es : Array Expr) (osize : Nat) : R (Option (Expr × String)) := do
  let a0 := es[0]?
  let a1 := es[1]?
  let s0 := vs[0]?.map (·.size)
  let wo ← wOf osize
  match name with
  | "FLOAT_ADD" | "FLOAT_SUB" | "FLOAT_MULT" | "FLOAT_DIV" =>
    match a0, a1, s0 with
    | some x, some y, some n0 =>
      let fw ← fwOf n0
      let op : FloatOp := match name with | "FLOAT_ADD" => .add | "FLOAT_SUB" => .sub | "FLOAT_MULT" => .mul | _ => .div
      .ok (some (.prim (.fToBits fw) [.prim (.fBin op fw) [.prim (.fOfBits fw) [x], .prim (.fOfBits fw) [y]]], "float"))
    | _, _, _ => .error s!"arity:{name}"
  | "FLOAT_NEG" | "FLOAT_ABS" | "FLOAT_SQRT" =>
    match a0, s0 with
    | some x, some n0 =>
      let fw ← fwOf n0
      let op : FloatUnOp := match name with | "FLOAT_NEG" => .neg | "FLOAT_ABS" => .abs | _ => .sqrt
      .ok (some (.prim (.fToBits fw) [.prim (.fUn op fw) [.prim (.fOfBits fw) [x]]], "float"))
    | _, _ => .error s!"arity:{name}"
  | "FLOAT_EQUAL" | "FLOAT_NOTEQUAL" | "FLOAT_LESS" | "FLOAT_LESSEQUAL" =>
    match a0, a1, s0 with
    | some x, some y, some n0 =>
      let fw ← fwOf n0
      let op : NumCmp := match name with | "FLOAT_EQUAL" => .eq | "FLOAT_NOTEQUAL" => .ne | "FLOAT_LESS" => .lt | _ => .le
      .ok (some (flag (.prim (.fCmp op fw) [.prim (.fOfBits fw) [x], .prim (.fOfBits fw) [y]]), "float"))
    | _, _, _ => .error s!"arity:{name}"
  | "FLOAT_NAN" =>
    match a0, s0 with
    | some x, some n0 =>
      let fw ← fwOf n0
      .ok (some (flag (.prim (.fUno fw) [.prim (.fOfBits fw) [x], .prim (.fOfBits fw) [x]]), "float"))
    | _, _ => .error "arity:FLOAT_NAN"
  | "FLOAT2FLOAT" =>
    match a0, s0 with
    | some x, some n0 =>
      if n0 == 4 && osize == 8 then .ok (some (.prim (.fToBits .f64) [.prim .fExt [.prim (.fOfBits .f32) [x]]], "float"))
      else if n0 == 8 && osize == 4 then .ok (some (.prim (.fToBits .f32) [.prim .fTrunc [.prim (.fOfBits .f64) [x]]], "float"))
      else if n0 == osize then .ok (some (x, "float"))
      else .error s!"float-size:{n0}-{osize}"
    | _, _ => .error "arity:FLOAT2FLOAT"
  | "INT2FLOAT" =>
    match a0, s0 with
    | some x, some n0 =>
      let w ← wOf n0
      let fw ← fwOf osize
      if n0 > 8 then .error "int2float-size:16" else
      .ok (some (.prim (.fToBits fw) [.prim (.fOfInt fw) [.prim (.iToInt (sg w)) [toS w x]]], "float"))
    | _, _ => .error "arity:INT2FLOAT"
  | "TRUNC" =>
    match a0, s0 with
    | some x, some n0 =>
      let fw ← fwOf n0
      if osize > 8 then .error "trunc-size:16" else
      .ok (some (conv (sg wo) wo (.prim (.iOfInt (sg wo)) [.prim (.fToInt fw) [.prim (.fOfBits fw) [x]]]), "float"))
    | _, _ => .error "arity:TRUNC"
  | _ => .ok none

end GhidraPlugin.Translate.Float
