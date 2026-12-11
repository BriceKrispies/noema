import GhidraPlugin.TranslateBase
import Noema.Core.Machine
/-!
# Integer value operations of the P-code translation (WG-6658)

One rule-family module of the dialect `ghidra-pcode`: the pure value operations on fixed-width
integers that `GhidraPlugin.Translate.valueOp` assembled --- `copy`, `int`, `bool`, `compare`,
`shift`, `carry`, `convert` (zext, sext, piece, subpiece) and `popcount` --- moved here verbatim
from `Translate.lean`. The small integer families are grouped in this one module because they all
operate on integer widths through the shared `two`/`one` shapes and the resize/sext helpers of
`GhidraPlugin.TranslateBase`, and several of them have only a handful of operations; the float
operations, which work through float widths, are in `TranslateFloat`.

`intOp` returns `none` for an operation name outside this family, so the assembler in
`Translate.lean` can try the float family next and keep the one `unknown-op:<name>` refusal.
-/
namespace GhidraPlugin.Translate.Int

open Noema GhidraPlugin.Export

/-- The kernel expression of an integer-family value operation on already-read inputs (`es`, `vs` the input
varnodes), for an output of `osize` bytes, or `none` outside the family. -/
def intOp (name : String) (vs : Array Vn) (es : Array Expr) (osize : Nat) : R (Option (Expr × String)) := do
  let a0 := es[0]?
  let a1 := es[1]?
  let s0 := vs[0]?.map (·.size)
  let s1 := vs[1]?.map (·.size)
  let wo ← wOf osize
  let two (f : IntWidth → Expr → Expr → Expr) (rule : String) : R (Option (Expr × String)) := do
    match a0, a1, s0, s1 with
    | some x, some y, some n0, some n1 =>
      -- a 10-byte operand rides zero-extended in a u128, so signed and carry logic would read the wrong sign bit
      if n0 == 10 then .error "varnode-size:10"
      else if n0 != n1 then .error s!"size-mismatch:{name}"
      else do
        let w ← wOf n0
        .ok (some (f w x y, rule))
    | _, _, _, _ => .error s!"arity:{name}"
  let one (f : IntWidth → Expr → Expr) (rule : String) : R (Option (Expr × String)) := do
    match a0, s0 with
    | some x, some n0 => .ok (some (f (← wOf n0) x, rule))
    | _, _ => .error s!"arity:{name}"
  match name with
  | "COPY" =>
    match a0 with
    | some x => .ok (some (x, "copy"))
    | none => .error "arity:COPY"
  | "INT_ADD" => two (fun w x y => bin .add w x y) "int"
  | "INT_SUB" => two (fun w x y => bin .sub w x y) "int"
  | "INT_MULT" => two (fun w x y => bin .mul w x y) "int"
  | "INT_AND" => two (fun w x y => bin .and w x y) "int"
  | "INT_OR" => two (fun w x y => bin .or w x y) "int"
  | "INT_XOR" => two (fun w x y => bin .xor w x y) "int"
  | "INT_DIV" => two (fun w x y => bin .div w x y) "int"
  | "INT_REM" => two (fun w x y => bin .rem w x y) "int"
  | "INT_SDIV" => two (fun w x y => fromS w (bin .div (sg w) (toS w x) (toS w y))) "int"
  | "INT_SREM" => two (fun w x y => fromS w (bin .rem (sg w) (toS w x) (toS w y))) "int"
  | "INT_NEGATE" => one (fun w x => .prim (.iUn .not w) [x]) "int"
  | "INT_2COMP" => one (fun w x => .prim (.iUn .neg w) [x]) "int"
  | "INT_EQUAL" => two (fun w x y => flag (cmp .eq w x y)) "compare"
  | "INT_NOTEQUAL" => two (fun w x y => flag (cmp .ne w x y)) "compare"
  | "INT_LESS" => two (fun w x y => flag (cmp .lt w x y)) "compare"
  | "INT_LESSEQUAL" => two (fun w x y => flag (cmp .le w x y)) "compare"
  | "INT_SLESS" => two (fun w x y => flag (cmp .lt (sg w) (toS w x) (toS w y))) "compare"
  | "INT_SLESSEQUAL" => two (fun w x y => flag (cmp .le (sg w) (toS w x) (toS w y))) "compare"
  | "INT_CARRY" => two (fun w x y => flag (cmp .lt w (bin .add w x y) x)) "carry"
  | "INT_SCARRY" => two (fun w x y =>
      let s := bin .add w x y
      let t := bin .and w (.prim (.iUn .not w) [bin .xor w x y]) (bin .xor w x s)
      flag (cmp .ne w (bin .shr w t (lit w (bitsOf w - 1))) (lit w 0))) "carry"
  | "INT_SBORROW" => two (fun w x y =>
      let d := bin .sub w x y
      let t := bin .and w (bin .xor w x y) (bin .xor w x d)
      flag (cmp .ne w (bin .shr w t (lit w (bitsOf w - 1))) (lit w 0))) "carry"
  | "BOOL_NEGATE" => one (fun w x => bin .xor w x (lit w 1)) "bool"
  | "BOOL_AND" => two (fun w x y => bin .and w x y) "bool"
  | "BOOL_OR" => two (fun w x y => bin .or w x y) "bool"
  | "BOOL_XOR" => two (fun w x y => bin .xor w x y) "bool"
  | "INT_ZEXT" =>
    match a0, s0 with
    | some x, some n0 => .ok (some (resize (← wOf n0) wo x, "convert"))
    | _, _ => .error "arity:INT_ZEXT"
  | "INT_SEXT" =>
    match a0, s0 with
    | some x, some n0 =>
      if n0 == 10 then .error "varnode-size:10"
      else .ok (some (sext (← wOf n0) wo x, "convert"))
    | _, _ => .error "arity:INT_SEXT"
  | "INT_LEFT" | "INT_RIGHT" | "INT_SRIGHT" =>
    match a0, a1, s0, s1 with
    | some x, some y, some n0, some n1 =>
      let w ← wOf n0
      if n0 == 10 then .error "varnode-size:10"
      else if n1 > 8 then .error "shift-amount-size:16" else
      let wa ← wOf n1
      let amt := resize wa .u64 y
      let big := cmp .ge .u64 amt (lit .u64 (bitsOf w))
      let amtW := resize .u64 w amt
      let (body, over) :=
        match name with
        | "INT_LEFT" => (bin .shl w x amtW, lit w 0)
        | "INT_RIGHT" => (bin .shr w x amtW, lit w 0)
        | _ => (fromS w (bin .shr (sg w) (toS w x) (conv .u64 (sg w) amt)),
                fromS w (bin .shr (sg w) (toS w x) (lit (sg w) (bitsOf w - 1))))
      .ok (some (.ite big over body, "shift"))
    | _, _, _, _ => .error s!"arity:{name}"
  | "PIECE" =>
    match a0, a1, s0, s1 with
    | some hi, some lo, some nh, some nl =>
      let wh ← wOf nh
      let wl ← wOf nl
      .ok (some (bin .or wo (bin .shl wo (resize wh wo hi) (lit wo (8 * nl))) (resize wl wo lo), "convert"))
    | _, _, _, _ => .error "arity:PIECE"
  | "SUBPIECE" =>
    match a0, vs[1]?, s0 with
    | some x, some c, some n0 =>
      if c.space != .const then .error "subpiece-offset-not-constant" else
      let w ← wOf n0
      let sh := if c.off == 0 then x else bin .shr w x (lit w (8 * c.off))
      .ok (some (resize w wo sh, "convert"))
    | _, _, _ => .error "arity:SUBPIECE"
  | "POPCOUNT" =>
    match a0, s0 with
    | some x, some n0 =>
      let w ← wOf n0
      if n0 > 8 then .error "popcount-size:16" else
      let k (c : Nat) := lit w c
      let m (pat : Nat) := k (pat % (2 ^ bitsOf w))
      let x1 := bin .sub w x (bin .and w (bin .shr w x (k 1)) (m 0x5555555555555555))
      let x2 := bin .add w (bin .and w x1 (m 0x3333333333333333)) (bin .and w (bin .shr w x1 (k 2)) (m 0x3333333333333333))
      let x3 := bin .and w (bin .add w x2 (bin .shr w x2 (k 4))) (m 0x0f0f0f0f0f0f0f0f)
      let r := if bitsOf w == 8 then x3 else bin .shr w (bin .mul w x3 (m 0x0101010101010101)) (k (bitsOf w - 8))
      .ok (some (resize w wo r, "popcount"))
    | _, _ => .error "arity:POPCOUNT"
  | _ => .ok none

end GhidraPlugin.Translate.Int
