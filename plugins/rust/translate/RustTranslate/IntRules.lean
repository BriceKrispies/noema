import Noema.Core.Syntax
import RustTranslate.Ty
/-!
# Integer, float, bool and char semantics of MIR operators (WG-6441)

Each MIR operator is one rule here, a function from kernel expressions to a kernel expression.  Nothing binds a
variable, so the arguments may be any expression of the right type.  The evidence for each rule is
`noema-rust-translate rules`: every rule is evaluated on the reference machine over the edge values of every width and
compared with the answers the Rust compiler's own arithmetic gave (`plugins/rust/translate/harness`).

Rust semantics assumed (the exported MIR, `-Zmir-opt-level=0`):

* `Add Sub Mul` wrap; the overflow-checked build has `AddWithOverflow ..` followed by an `Assert`, handled by the
  `withOverflow` rule and the assert terminator.
* `AddUnchecked ..` overflowing is undefined behaviour; the rule is the kernel's checked operation, a structured failure
  (a refinement of undefined behaviour).
* `Shl Shr` mask the shift amount to the width of the shifted value; `ShlUnchecked ShrUnchecked` with an amount that is
  too large are undefined behaviour and refine to the kernel's structured failure.
* `Div Rem` by zero and `MIN / -1` fail (the MIR asserts guard them; the kernel fails the same way).
* A comparison of floats is ordered except `!=`, which is unordered-or-unequal.
-/
namespace RustTranslate
open Noema

namespace IntRules

def bool (b : Bool) : Expr := .lit (.bool b)
def lit (w : IntWidth) (n : Nat) : Expr := .lit (w.lit n)
def int (i : Int) : Expr := .lit (.int i)

def bin (op : IntOp) (w : IntWidth) (a b : Expr) : Expr := .prim (.iBin op w) [a, b]
def un (op : IntUnOp) (w : IntWidth) (a : Expr) : Expr := .prim (.iUn op w) [a]
def cmp (op : NumCmp) (w : IntWidth) (a b : Expr) : Expr := .prim (.iCmp op w) [a, b]
def conv (src dst : IntWidth) (a : Expr) : Expr := if src == dst then a else .prim (.iConv src dst) [a]

/-- `Add`, `Sub`, `Mul`: wrapping. -/
def wrapping (op : IntOp) (w : IntWidth) (a b : Expr) : Expr := bin op w a b

/-- `AddUnchecked`, `SubUnchecked`, `MulUnchecked`: the kernel's checked operation. -/
def unchecked (op : IntOp) (w : IntWidth) (a b : Expr) : Expr :=
  bin (match op with | .add => .addChecked | .sub => .subChecked | .mul => .mulChecked | o => o) w a b

/-- The exact result of `op` in the unbounded integers. -/
def exact (op : IntOp) (w : IntWidth) (a b : Expr) : Expr :=
  let x := Expr.prim (.iToInt w) [a]
  let y := Expr.prim (.iToInt w) [b]
  .prim (match op with | .add => .intAdd | .sub => .intSub | _ => .intMul) [x, y]

/-- The exact result is not in the width's range. -/
def overflowed (w : IntWidth) (r : Expr) : Expr :=
  .prim .boolNot [.prim .boolAnd [.prim .intLe [int w.minInt, r], .prim .intLe [r, int w.maxInt]]]

def pair (t u : Ty) (a b : Expr) : Expr := .con (tupleName 2) [t, u] 0 [a, b]

/-- `AddWithOverflow`, `SubWithOverflow`, `MulWithOverflow`: the wrapped result and whether the exact one left the range. -/
def withOverflow (op : IntOp) (w : IntWidth) (a b : Expr) : Expr :=
  pair w.ty .bool (bin op w a b) (overflowed w (exact op w a b))

/-- The shift amount, converted to the width of the shifted value and masked to the width. -/
def shiftAmount (w : IntWidth) (src : IntWidth) (b : Expr) : Expr :=
  bin .and w (conv src w b) (lit w (w.bits - 1))

/-- `Shl`, `Shr`: the amount is masked. -/
def shift (op : IntOp) (w : IntWidth) (src : IntWidth) (a b : Expr) : Expr :=
  bin op w a (shiftAmount w src b)

/-- `ShlUnchecked`, `ShrUnchecked`: an amount outside the width is a structured failure. -/
def shiftUnchecked (op : IntOp) (w : IntWidth) (src : IntWidth) (a b : Expr) : Expr :=
  bin op w a (conv src w b)

/-- `Cmp` on integers, as `Ordering` (`Less`, `Equal`, `Greater` are constructors 0, 1, 2). -/
def ordering (lt eq : Expr) : Expr :=
  let o := "rust.std.core::cmp::Ordering"
  .ite lt (.con o [] 0 []) (.ite eq (.con o [] 1 []) (.con o [] 2 []))

/-! ### Casts (`as`) between integers, bool and char -/

/-- Integer to integer: truncate, zero-extend or sign-extend as the source type says. -/
def intToInt (src dst : IntWidth) (a : Expr) : Expr := conv src dst a

/-- `bool as int`. -/
def boolToInt (dst : IntWidth) (a : Expr) : Expr := .ite a (lit dst 1) (lit dst 0)

/-- `char as int`: the code point, converted to the destination. -/
def charToInt (dst : IntWidth) (a : Expr) : Expr := conv .u32 dst (.prim .charToU32 [a])

/-- `u8 as char`: every byte is a scalar value. -/
def u8ToChar (a : Expr) : Expr := .prim .charOfU32 [conv .u8 .u32 a]

/-- `int as float`. -/
def intToFloat (src : IntWidth) (dst : FloatWidth) (a : Expr) : Expr := .prim (.fOfInt dst) [.prim (.iToInt src) [a]]

/-- `float as int`: saturating, NaN is zero. -/
def floatToInt (src : FloatWidth) (dst : IntWidth) (a : Expr) : Expr := .prim (.fToIntSat src dst) [a]

end IntRules
end RustTranslate
