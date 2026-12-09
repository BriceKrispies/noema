import TypeScriptPlugin.JsBuild
import TypeScriptPlugin.JsLib
import TypeScriptPlugin.JsNum
/-!
# BigInt on the `js.Value` model (WG-6635)

A BigInt is the constructor `big` (number 14, the last one) of `js.Value`, holding the kernel's arbitrary-precision integer.
Its operations are kernel definitions over the integer primitives, written once here:

* `js.lib.isBig`, `js.lib.unBig`: the constructor test and the integer of a BigInt value.
* `js.lib.bigOp op a b` on integers: `op` 0 `+`, 1 `-`, 2 `*`, 3 `/` (truncated toward zero), 4 `%` (the remainder of
  the truncated quotient, so it has the sign of `a`), 5 `**` (for a non-negative exponent). A zero divisor is the runtime
  refusal `js.refused.bigint-division-by-zero` (JavaScript throws a RangeError, which the model does not throw; see
  FORMAT.md); a negative exponent is `js.refused.bigint-negative-exponent`.
* `js.lib.arithV op a b` on values: both BigInt is `bigOp`; a BigInt with another operand is the refusal
  `js.refused.bigint-mix` (JavaScript throws a TypeError); otherwise both operands are `ToNumber` (`js.lib.toNumber`) and
  the binary64 operation runs (`+ - * /`, and `%` through `js.lib.fmod`; `**` on numbers is refused as `Math.pow` is).
* `js.lib.bigCode a b` compares two values that include a BigInt: `-1` less, `0` equal, `1` greater, `2` unordered (a
  NaN). BigInt against a number is exact: the number's floor is compared with the integer, and a fraction breaks the
  tie toward less. `js.lib.bigLtV` and `js.lib.bigLeV` are `<` and `<=` on those codes.
* `js.lib.bigFromV`: `BigInt(v)` for a BigInt, an integer-valued number and a boolean; a non-integer number is the refusal
  `js.refused.bigint-not-integer` (a RangeError in JavaScript); a string or another value is refused by name.
* `js.lib.bigToStr` (decimal, a `-` for a negative value) and `js.lib.toStringV` (`x.toString()` for a value that is a
  BigInt, a number, a string or a boolean).
-/
namespace TypeScriptPlugin.JsBigInt

open Noema TypeScriptPlugin.JsLib TypeScriptPlugin.JsBuild

/-! ### Builders -/

def il (n : Int) : B := litB (.int n)
def fl (bits : UInt64) : B := litB (.f64 bits)
def iadd (x y : B) : B := primB .intAdd [x, y]
def isub (x y : B) : B := primB .intSub [x, y]
def imul (x y : B) : B := primB .intMul [x, y]
def idiv (x y : B) : B := primB .intDiv [x, y]
def imod (x y : B) : B := primB .intMod [x, y]
def ilt (x y : B) : B := primB .intLt [x, y]
def ile (x y : B) : B := primB .intLe [x, y]
def ieq (x y : B) : B := primB .intEq [x, y]
def band (x y : B) : B := iteB x y (litB (.bool false))
def bor (x y : B) : B := iteB x (litB (.bool true)) y
def bnot (x : B) : B := primB .boolNot [x]
def bTrue : B := litB (.bool true)
def bFalse : B := litB (.bool false)
def fcmp (c : NumCmp) (x y : B) : B := primB (.fCmp c .f64) [x, y]
def fnanB (x : B) : B := primB (.fUno .f64) [x, x]
def fbin (op : FloatOp) (x y : B) : B := primB (.fBin op .f64) [x, y]
def ftoI (x : B) : B := primB (.fToInt .f64) [x]
def fofI (x : B) : B := primB (.fOfInt .f64) [x]
def numVB (x : B) : B := conB valueId 3 [x]
def bigVB (x : B) : B := conB valueId 14 [x]
def bcat (x y : B) : B := primB .bytesConcat [x, y]
def strB (s : String) : B :=
  litB (.bytes (JsNum.unitsLE (s.toList.map (fun c => UInt16.ofNat c.toNat)).toArray))

/-- The first field of a constructor's fields. -/
def fst (fs : List B) : B := match fs with | x :: _ => x | [] => failB .int "js.refused.internal-field"

/-- A `case` on a `js.Value` with the given alternatives and a default for every other constructor (the arity table of
`JsLibStd.valueCase`, extended to the constructor `big`). -/
def caseV (scrut : B) (alts : List (Nat × Nat × (List B → B))) (dflt : B) : B :=
  caseB scrut ((List.range 16).map fun k =>
    match alts.find? (·.1 == k) with
    | some (_, n, f) => (n, f)
    | none =>
      let n := match k with
        | 2 | 3 | 4 | 5 | 6 | 7 | 9 | 10 | 11 | 12 | 13 | 14 | 15 => 1
        | 8 => 2
        | _ => 0
      (n, fun _ => dflt))

def isBigB (v : B) : B := caseV v [(14, 1, fun _ => bTrue)] bFalse
def unBigB (v : B) : B := caseV v [(14, 1, fst)] (failB .int "js.refused.shape-mismatch")

/-- `x` is a BigInt (`js.lib.isBig`). -/
def isBigDef : DefDecl := def1 valueTy .bool isBigB

/-- The integer of a BigInt value (`js.lib.unBig`). -/
def unBigDef : DefDecl := def1 valueTy .int unBigB

/-! ### Integer operations -/

def absB (x : B) : B := iteB (ilt x (il 0)) (isub (il 0) x) x

/-- The quotient of two integers truncated toward zero (the sign is negative exactly when the operands differ in sign). -/
def divTB (a b : B) : B :=
  letB (idiv (absB a) (absB b)) fun q =>
    iteB (bor (band (ilt a (il 0)) (ilt (il 0) b)) (band (ilt b (il 0)) (ilt (il 0) a))) (isub (il 0) q) q

def divTDef : DefDecl := def2 .int .int .int fun a b => divTB a b

/-- `a ** b` on integers for `b >= 0`, by squaring. -/
def powDef : DefDecl :=
  def2 .int .int .int fun b e =>
    iteB (ilt e (il 0)) (failB .int "js.refused.bigint-negative-exponent")
      (iteB (ieq e (il 0)) (il 1)
        (letB (call2 "js.lib.bigPow" b (idiv e (il 2))) fun h =>
          iteB (ieq (imod e (il 2)) (il 0)) (imul h h) (imul b (imul h h))))

/-- The integer operation `op` (0 `+`, 1 `-`, 2 `*`, 3 `/`, 4 `%`, 5 `**`) on two integers. -/
def opDef : DefDecl :=
  def3 .int .int .int .int fun op a b =>
    iteB (ieq op (il 0)) (iadd a b)
      (iteB (ieq op (il 1)) (isub a b)
        (iteB (ieq op (il 2)) (imul a b)
          (iteB (ieq op (il 3)) (iteB (ieq b (il 0)) (failB .int "js.refused.bigint-division-by-zero") (divTB a b))
            (iteB (ieq op (il 4))
              (iteB (ieq b (il 0)) (failB .int "js.refused.bigint-division-by-zero")
                (isub a (imul b (divTB a b))))
              (call2 "js.lib.bigPow" a b)))))

/-- Decimal text of an integer, with a `-` for a negative one. -/
def toStrDef : DefDecl :=
  def1 .int .bytes fun n =>
    iteB (ilt n (il 0)) (bcat (strB "-") (call1 "js.lib.intDigits" (isub (il 0) n))) (call1 "js.lib.intDigits" n)

/-! ### Values -/

/-- The binary64 operation `op` on two numbers (`ToNumber` already applied). -/
def numOp (op x y : B) : B :=
  iteB (ieq op (il 0)) (fbin .add x y)
    (iteB (ieq op (il 1)) (fbin .sub x y)
      (iteB (ieq op (il 2)) (fbin .mul x y)
        (iteB (ieq op (il 3)) (fbin .div x y)
          (iteB (ieq op (il 4)) (call2 "js.lib.fmod" x y)
            (iteB (ieq op (il 5)) (call2 "js.lib.powExact" x y)
              (failB .f64 "js.refused.binary-operator"))))))

/-- A JavaScript error value, thrown: `throw new name(msg)` as the `js.Value` of a thrown completion (constructor 9 over an
error, constructor 8, with the name and the message as byte strings). -/
def throwErr (name msg : String) : B :=
  conB valueId 9 [conB valueId 8 [litB (.bytes (JsNum.unitsLE (name.toList.map (fun c => UInt16.ofNat c.toNat)).toArray)),
    litB (.bytes (JsNum.unitsLE (msg.toList.map (fun c => UInt16.ofNat c.toNat)).toArray))]]

/-- A BigInt with another operand that is not one: a TypeError, as in JavaScript (V8's message). -/
def mixFail : B := throwErr "TypeError" "Cannot mix BigInt and other types, use explicit conversions"

/-- `a op b` on two values for the operators `+ - * / %  **` (`op` 0 to 5, as `bigOp`). A BigInt division or remainder by
zero is a RangeError (`Division by zero`), thrown as a completion. -/
def arithDef : DefDecl :=
  def3 .int valueTy valueTy valueTy fun op a b =>
    iteB (isBigB a)
      (iteB (isBigB b)
        (iteB (band (bor (ieq op (il 3)) (ieq op (il 4))) (ieq (unBigB b) (il 0)))
          (throwErr "RangeError" "Division by zero")
          (bigVB (call3 "js.lib.bigOp" op (unBigB a) (unBigB b))))
        mixFail)
      (iteB (isBigB b) mixFail
        (numVB (numOp op (call1 "js.lib.toNumber" a) (call1 "js.lib.toNumber" b))))

/-- Exact comparison of an integer `n` with a binary64 `y`: `-1` if `n < y`, `0` if equal, `1` if greater, `2` if `y` is
NaN. With `f = floor(y)`: `n < f` is less; `n = f` is equal only for an integral `y`, otherwise less; `n > f` is greater. -/
def cmpNumDef : DefDecl :=
  def2 .int .f64 .int fun n y =>
    iteB (fnanB y) (il 2)
      (iteB (fcmp .gt y (fl 0x7FF0000000000000)) (il (-1))
        (iteB (fcmp .lt y (fl 0xFFF0000000000000)) (il 1)
          (letB (ftoI (call1 "js.lib.floor" y)) fun f =>
            iteB (ilt n f) (il (-1))
              (iteB (ieq n f) (iteB (fcmp .eq (fofI f) y) (il 0) (il (-1))) (il 1)))))

def cmpIntDef : DefDecl :=
  def2 .int .int .int fun m n => iteB (ilt m n) (il (-1)) (iteB (ieq m n) (il 0) (il 1))

def negCode (c : B) : B := iteB (ieq c (il 2)) (il 2) (isub (il 0) c)

/-- The comparison code of two values, one of which is a BigInt (see the module comment). -/
def codeDef : DefDecl :=
  def2 valueTy valueTy .int fun x y =>
    caseV x
      [ (14, 1, fun fs =>
          caseV y
            [ (14, 1, fun gs => call2 "js.lib.bigCmpInt" (fst fs) (fst gs)),
              (3, 1, fun gs => call2 "js.lib.bigCmpNum" (fst fs) (fst gs)) ]
            (failB .int "js.refused.bigint-compare")),
        (3, 1, fun fs =>
          caseV y
            [ (14, 1, fun gs => negCode (call2 "js.lib.bigCmpNum" (fst gs) (fst fs))) ]
            (failB .int "js.refused.bigint-compare")) ]
      (failB .int "js.refused.bigint-compare")

def ltDef : DefDecl := def2 valueTy valueTy .bool fun x y => ieq (call2 "js.lib.bigCode" x y) (il (-1))
def leDef : DefDecl := def2 valueTy valueTy .bool fun x y => ile (call2 "js.lib.bigCode" x y) (il 0)

/-- `BigInt(v)`. -/
def fromDef : DefDecl :=
  def1 valueTy valueTy fun v =>
    caseV v
      [ (14, 1, fun fs => bigVB (fst fs)),
        (3, 1, fun fs =>
          iteB (call1 "js.lib.isInteger" (fst fs)) (bigVB (ftoI (fst fs)))
            (failB valueTy "js.refused.bigint-not-integer")),
        (2, 1, fun fs => bigVB (iteB (fst fs) (il 1) (il 0))) ]
      (failB valueTy "js.refused.bigint-conversion")

/-- `x.toString()` for the values that have one with no radix: a BigInt, a number, a string, a boolean. -/
def toStringVDef : DefDecl :=
  def1 valueTy .bytes fun v =>
    caseV v
      [ (14, 1, fun fs => call1 "js.lib.bigToStr" (fst fs)),
        (3, 1, fun fs => call1 "js.lib.numToStr" (fst fs)),
        (4, 1, fun fs => fst fs),
        (2, 1, fun fs => iteB (fst fs) (strB "true") (strB "false")) ]
      (failB .bytes "js.refused.to-string-receiver")

/-- The library definitions of this module, by identifier. -/
def defs : List (DefId × DefDecl) :=
  [ ("js.lib.isBig", isBigDef), ("js.lib.unBig", unBigDef), ("js.lib.bigDivT", divTDef),
    ("js.lib.bigPow", powDef), ("js.lib.bigOp", opDef), ("js.lib.bigToStr", toStrDef),
    ("js.lib.arithV", arithDef), ("js.lib.bigCmpNum", cmpNumDef), ("js.lib.bigCmpInt", cmpIntDef),
    ("js.lib.bigCode", codeDef), ("js.lib.bigLtV", ltDef), ("js.lib.bigLeV", leDef),
    ("js.lib.bigFromV", fromDef), ("js.lib.toStringV", toStringVDef) ]

end TypeScriptPlugin.JsBigInt
