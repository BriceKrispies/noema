import TypeScriptPlugin.JsBuild
/-!
# The bitwise operators on numbers (WG-6634)

ECMA-262 13.15 and 13.5 on binary64 operands, which the translator reaches after `ToNumber` (`js.lib.toNumber` on a value,
or the number itself):

* `ToUint32(x)` (7.1.7) is the integer `trunc(x) mod 2^32` for a finite `x`, and `0` for NaN and both infinities; the
  signed `ToInt32` (7.1.6) is the same residue read in the range `[-2^31, 2^31)`.
* `a & b`, `a | b`, `a ^ b`, `a << b` act on the 32-bit patterns (`IntWidth.u32`, `IntOp.and/or/xor/shl`) of the two
  `ToUint32` values, and their result is read as `ToInt32`. The shift count is `ToUint32(b) mod 32`, so a count of 32
  shifts by 0 and a count of 33 by 1.
* `a >> b` is the arithmetic shift of `ToInt32(a)` (the `i32` width's `shr`, sign-propagating) and `a >>> b` the logical
  shift of `ToUint32(a)`, both by `ToUint32(b) mod 32`.
* `~a` is `-ToInt32(a) - 1`.

Every result is an exact integer in the 32-bit range, so `fOfInt` is exact. The width operations are total on these
operands (no `Except` failure is reachable: each word is `ToUint32` of an integer, and each shift count is below 32).
-/
namespace TypeScriptPlugin.JsBitwise

open Noema TypeScriptPlugin.JsBuild

/-- `+∞` and `-∞`, and NaN, on a binary64 value `x` (the `ToUint32` cases that are `0`). -/
def nonFinite (x : B) : B :=
  iteB (primB (.fUno .f64) [x, x]) (litB (.bool true))
    (primB (.fCmp .eq .f64) [primB (.fUn .abs .f64) [x], litB (.f64 0x7FF0000000000000)])

/-- `ToUint32` of a binary64 value, as the integer in `[0, 2^32)`. -/
def toU32Int (x : B) : B :=
  iteB (nonFinite x) (litB (.int 0)) (primB .intMod [primB (.fToInt .f64) [x], litB (.int 4294967296)])

/-- `ToInt32` of a binary64 value, as the integer in `[-2^31, 2^31)`. -/
def toS32Int (x : B) : B :=
  letB (toU32Int x) fun u =>
    iteB (primB .intLt [u, litB (.int 2147483648)]) u (primB .intSub [u, litB (.int 4294967296)])

/-- The `u32` pattern of an integer in `[0, 2^32)`, and back. -/
def wordOf (i : B) : B := primB (.iOfInt .u32) [i]
def intOfWord (w : B) : B := primB (.iToInt .u32) [w]

/-- The signed reading of a `u32` pattern: `ToInt32` of the value it holds. -/
def signedOfWord (w : B) : B :=
  letB (intOfWord w) fun u =>
    iteB (primB .intLt [u, litB (.int 2147483648)]) u (primB .intSub [u, litB (.int 4294967296)])

/-- The shift count `ToUint32(b) mod 32`, an integer in `[0, 32)`. -/
def shiftCount (y : B) : B := primB .intMod [toU32Int y, litB (.int 32)]

/-- A binary bitwise operator on two `ToUint32` patterns, read back as `ToInt32`. -/
def bitDef (op : IntOp) : DefDecl :=
  def2 .f64 .f64 .f64 fun x y =>
    primB (.fOfInt .f64) [signedOfWord (primB (.iBin op .u32) [wordOf (toU32Int x), wordOf (toU32Int y)])]

/-- `a << b`. -/
def shlDef : DefDecl :=
  def2 .f64 .f64 .f64 fun x y =>
    primB (.fOfInt .f64) [signedOfWord (primB (.iBin .shl .u32) [wordOf (toU32Int x), wordOf (shiftCount y)])]

/-- `a >> b`: the arithmetic shift of `ToInt32(a)`, on the `i32` width. -/
def sarDef : DefDecl :=
  def2 .f64 .f64 .f64 fun x y =>
    primB (.fOfInt .f64) [primB (.iToInt .i32)
      [primB (.iBin .shr .i32) [primB (.iOfInt .i32) [toS32Int x], primB (.iOfInt .i32) [shiftCount y]]]]

/-- `a >>> b`: the logical shift of `ToUint32(a)`, a number in `[0, 2^32)`. -/
def shrDef : DefDecl :=
  def2 .f64 .f64 .f64 fun x y =>
    primB (.fOfInt .f64) [intOfWord (primB (.iBin .shr .u32) [wordOf (toU32Int x), wordOf (shiftCount y)])]

/-- `~a` on a number: `-ToInt32(a) - 1`. -/
def bitNotDef : DefDecl :=
  def1 .f64 .f64 fun x => primB (.fOfInt .f64) [primB .intSub [litB (.int (-1)), toS32Int x]]

/-- The library definitions, by identifier. -/
def defs : List (DefId × DefDecl) :=
  [ ("js.lib.bitAnd", bitDef .and), ("js.lib.bitOr", bitDef .or), ("js.lib.bitXor", bitDef .xor),
    ("js.lib.shl", shlDef), ("js.lib.sar", sarDef), ("js.lib.shr", shrDef), ("js.lib.bitNot", bitNotDef) ]

end TypeScriptPlugin.JsBitwise
