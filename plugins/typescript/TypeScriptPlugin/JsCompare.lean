import TypeScriptPlugin.JsLib
import TypeScriptPlugin.JsBuild
import TypeScriptPlugin.JsLibStd
/-!
# Relational comparison (`<`, `<=`, `>`, `>=`) on JavaScript values (WG-6624)

ECMA-262 7.2.13 `IsLessThan` on two primitive values: when both are strings the comparison is by UTF-16 code units,
lexicographically (a proper prefix is less); otherwise both are converted with `ToNumber` and compared as binary64
numbers, where NaN compares false. The operators are derived from `js.lib.ltV` and `js.lib.leV`:

* `a < b` is `ltV a b`, `a > b` is `ltV b a`;
* `a <= b` is `leV a b`, `a >= b` is `leV b a`.

`leV` on two strings is `not (strLt b a)`: the string order is total, so there is no undefined result to exclude.
The conversions of the non-string case are the `js.lib.toNumber` model, which refuses (`js.refused.string-to-number`)
outside its exact domain.
-/
namespace TypeScriptPlugin.JsCompare

open Noema TypeScriptPlugin.JsLib TypeScriptPlugin.JsBuild TypeScriptPlugin.JsLibStd

/-- `a < b` on two strings held as UTF-16LE bytes, from code unit `i` on: the first differing unit decides; if `b` is
exhausted first (or both are), `a` is not less; if `a` is exhausted first, it is less. -/
def strLtFrom : DefDecl :=
  def3 .bytes .bytes .int .bool fun a b i =>
    iteB (ile (ulen b) i) bFalse
      (iteB (ile (ulen a) i) bTrue
        (iteB (ieq (uget a i) (uget b i))
          (call3 "js.lib.strLtFrom" a b (iadd i (il 1)))
          (ilt (uget a i) (uget b i))))

/-- `a < b` on strings, by code units. -/
def strLt : DefDecl :=
  def2 .bytes .bytes .bool fun a b => call3 "js.lib.strLtFrom" a b (il 0)

/-- The one field of a one-field constructor alternative. -/
def field (fs : List B) : B :=
  match fs with
  | f :: _ => f
  | [] => failB .bytes "js.refused.internal-field"

/-- The numeric comparison of two values: `ToNumber` of each, then `<` or `<=` on binary64 (NaN compares false). -/
def numLt (x y : B) : B := fcmpB .lt (call1 "js.lib.toNumber" x) (call1 "js.lib.toNumber" y)
def numLe (x y : B) : B := fcmpB .le (call1 "js.lib.toNumber" x) (call1 "js.lib.toNumber" y)

/-- `IsLessThan(x, y)` for two values: strings by code units, anything else by numbers. -/
def ltV : DefDecl :=
  def2 valueTy valueTy .bool fun x y =>
    iteB (bor (call1 "js.lib.isBig" x) (call1 "js.lib.isBig" y)) (call2 "js.lib.bigLtV" x y) <|
    valueCase x [(4, 1, fun fs => valueCase y [(4, 1, fun gs => call2 "js.lib.strLt" (field fs) (field gs))] (numLt x y))]
      (numLt x y)

/-- `x <= y` for two values: the negation of `y < x` on strings; numbers compare with `<=` (NaN is false). -/
def leV : DefDecl :=
  def2 valueTy valueTy .bool fun x y =>
    iteB (bor (call1 "js.lib.isBig" x) (call1 "js.lib.isBig" y)) (call2 "js.lib.bigLeV" x y) <|
    valueCase x [(4, 1, fun fs => valueCase y [(4, 1, fun gs => bnot (call2 "js.lib.strLt" (field gs) (field fs)))] (numLe x y))]
      (numLe x y)

/-- The library definitions of this module, by identifier. -/
def defs : List (DefId × DefDecl) :=
  [ ("js.lib.strLtFrom", strLtFrom), ("js.lib.strLt", strLt), ("js.lib.ltV", ltV), ("js.lib.leV", leV) ]

end TypeScriptPlugin.JsCompare
