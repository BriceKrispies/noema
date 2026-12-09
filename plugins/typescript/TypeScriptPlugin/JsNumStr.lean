import TypeScriptPlugin.JsBuild
import TypeScriptPlugin.JsNum
import Noema.Lib.Num.Decimal
/-!
# Number to string and string to number of JavaScript (WG-6629)

The JavaScript layer of the shared number library (`Noema.Lib.Num`, which holds the shortest round-trip digits and the
correctly rounded decimal reading, in any language's use):

* `js.lib.numToStr`: `ToString` of a number (ECMAScript `Number::toString`). The digits and the point position come from
  `num.shortestDigits` and `num.shortestExp`; the formatting follows the specification: plain notation when the point
  is within 21 places to the right of the first digit or within 6 places to the left of it, otherwise exponential
  notation (`1e+21`, `1e-7`); `NaN`, `Infinity`, `-Infinity` and `0` (for both zeros) are the special cases.
* `js.lib.strToNum`: `ToNumber` of a string (ECMAScript `StringToNumber`): white space is removed, the empty string is
  `0`, `Infinity` takes an optional sign, `0x`, `0o` and `0b` give an unsigned integer in their radix, and a decimal
  literal is an optional sign, digits with an optional fraction (at least one digit), and an optional exponent. The
  value is `n * 10^k` rounded correctly to binary64 (`num.decToF64`), so every decimal text reads as Node reads it.
  Any other text is `NaN`.

Every definition is a kernel expression, built with the builders of `JsBuild`; the helpers `js.num.*` are the digit
scanners of the string grammar. The agreement run checks both functions against Node on recorded inputs.
-/
namespace TypeScriptPlugin.JsNumStr

open Noema TypeScriptPlugin.JsBuild

/-! ### Builders -/

def il (n : Int) : B := litB (.int n)
def strLit (s : String) : B :=
  litB (.bytes (JsNum.unitsLE (s.toList.map (fun c => UInt16.ofNat c.toNat)).toArray))
def fLitB (bits : UInt64) : B := litB (.f64 bits)
def fNaNB : B := fLitB 0xFFF8000000000000
def fInfB : B := fLitB 0x7FF0000000000000
def fZeroB : B := fLitB 0

def iadd (x y : B) : B := primB .intAdd [x, y]
def isub (x y : B) : B := primB .intSub [x, y]
def imul (x y : B) : B := primB .intMul [x, y]
def idiv (x y : B) : B := primB .intDiv [x, y]
def imod (x y : B) : B := primB .intMod [x, y]
def ilt (x y : B) : B := primB .intLt [x, y]
def ile (x y : B) : B := primB .intLe [x, y]
def ieq (x y : B) : B := primB .intEq [x, y]
def ineg (x : B) : B := isub (il 0) x
def band (x y : B) : B := iteB x y (litB (.bool false))
def bor (x y : B) : B := iteB x (litB (.bool true)) y
def bnot (x : B) : B := primB .boolNot [x]
def fcmpB (c : NumCmp) (x y : B) : B := primB (.fCmp c .f64) [x, y]
def fabsB (x : B) : B := primB (.fUn .abs .f64) [x]
def fnegB (x : B) : B := primB (.fUn .neg .f64) [x]
def fnanB (x : B) : B := primB (.fUno .f64) [x, x]
def bcat (x y : B) : B := primB .bytesConcat [x, y]
def emptyB : B := strLit ""

/-- The code unit at index `i` of a string, as an `int`. -/
def uget (s i : B) : B := primB (.iToInt .u16) [primB (.bytesGet (.int .u16)) [s, imul i (il 2)]]
/-- The length of a string in code units. -/
def ulen (s : B) : B := idiv (primB .bytesLen [s]) (il 2)
/-- `n` code units of `s` from unit `from`. -/
def usub (s from_ n : B) : B := primB .bytesSlice [s, imul from_ (il 2), imul n (il 2)]

/-- A curried library definition over `tys` with result `cod`; `body` receives the arguments in order. -/
def defN (tys : List Ty) (cod : Ty) (body : List B → B) : DefDecl :=
  { params := 0, ty := arrowN tys cod, body := (fnsOf tys cod [] body).run }
where
  fnsOf : List Ty → Ty → List B → (List B → B) → B
    | [], _, acc, body => body acc.reverse
    | t :: ts, cod, acc, body => fnB t [] (arrowN ts cod) fun x _ => fnsOf ts cod (x :: acc) body

/-- A call of a library definition with its curried arguments. -/
def callL (d : DefId) (args : List B) : B := args.foldl appB (refB d)

/-! ### Digits of a string -/

/-- The value of the code unit `u` as a digit of radix `r`, or `-1` when it is not one. -/
def digOfDef : DefDecl :=
  defN [.int, .int] .int fun xs => match xs with
    | [u, r] =>
      letB (iteB (band (ile (il 48) u) (ile u (il 57))) (isub u (il 48))
            (iteB (band (ile (il 97) u) (ile u (il 102))) (isub u (il 87))
              (iteB (band (ile (il 65) u) (ile u (il 70))) (isub u (il 55)) (il (-1))))) fun dv =>
        iteB (band (ile (il 0) dv) (ilt dv r)) dv (il (-1))
    | _ => failB .int "js.refused.internal-arity"

/-- The index of the first unit at or after `i` (before `n`) that is not a digit of radix `r`. -/
def digEndDef : DefDecl :=
  defN [.bytes, .int, .int, .int] .int fun xs => match xs with
    | [t, i, n, r] =>
      iteB (ile n i) i
        (iteB (ile (il 0) (callL "js.num.digOf" [uget t i, r])) (callL "js.num.digEnd" [t, iadd i (il 1), n, r]) i)
    | _ => failB .int "js.refused.internal-arity"

/-- The value of the digits of `t` in `[i, j)` in radix `r`, after the accumulated value `acc`. -/
def digAccDef : DefDecl :=
  defN [.bytes, .int, .int, .int, .int] .int fun xs => match xs with
    | [t, i, j, r, acc] =>
      iteB (ile j i) acc
        (callL "js.num.digAcc" [t, iadd i (il 1), j, r, iadd (imul acc r) (callL "js.num.digOf" [uget t i, r])])
    | _ => failB .int "js.refused.internal-arity"

/-! ### Number to string -/

/-- `c` zeros. -/
def zerosDef : DefDecl :=
  defN [.int] .bytes fun xs => match xs with
    | [c] => iteB (ile c (il 0)) emptyB (bcat (strLit "0") (callL "js.num.zeros" [isub c (il 1)]))
    | _ => failB .bytes "js.refused.internal-arity"

/-- The ECMAScript layout of the digits `ds` (one unit each) with the point at `k` (the value is `0.ds * 10^k`). -/
def fmtDef : DefDecl :=
  defN [.bytes, .int] .bytes fun xs => match xs with
    | [ds, k] =>
      letB (ulen ds) fun n =>
      letB (isub k (il 1)) fun e =>
      iteB (band (ile n k) (ile k (il 21))) (bcat ds (callL "js.num.zeros" [isub k n]))
        (iteB (band (ilt (il 0) k) (ile k (il 21)))
          (bcat (usub ds (il 0) k) (bcat (strLit ".") (usub ds k (isub n k))))
          (iteB (band (ilt (il (-6)) k) (ile k (il 0)))
            (bcat (strLit "0.") (bcat (callL "js.num.zeros" [ineg k]) ds))
            (bcat (usub ds (il 0) (il 1))
              (bcat (iteB (ilt (il 1) n) (bcat (strLit ".") (usub ds (il 1) (isub n (il 1)))) emptyB)
                (bcat (strLit "e")
                  (bcat (iteB (ilt e (il 0)) (strLit "-") (strLit "+"))
                    (callL "js.lib.intDigits" [iteB (ilt e (il 0)) (ineg e) e])))))))
    | _ => failB .bytes "js.refused.internal-arity"

/-- `ToString` of a number. -/
def numToStrDef : DefDecl :=
  defN [.f64] .bytes fun xs => match xs with
    | [x] =>
      let pos (y : B) : B :=
        letB (callL "num.shortestDigits" [y]) fun d =>
          callL "js.num.fmt" [callL "js.lib.intDigits" [d], callL "num.shortestExp" [y]]
      iteB (fnanB x) (strLit "NaN")
        (iteB (fcmpB .eq x fInfB) (strLit "Infinity")
          (iteB (fcmpB .eq x (fnegB fInfB)) (strLit "-Infinity")
            (iteB (fcmpB .eq x fZeroB) (strLit "0")
              (iteB (fcmpB .lt x fZeroB) (bcat (strLit "-") (pos (fabsB x))) (pos x)))))
    | _ => failB .bytes "js.refused.internal-arity"

/-! ### String to number -/

/-- `ToNumber` of a string. -/
def strToNumDef : DefDecl :=
  defN [.bytes] .f64 fun xs => match xs with
    | [s] =>
      letB (callL "js.lib.trim" [s]) fun t =>
      letB (ulen t) fun n =>
      iteB (ieq n (il 0)) fZeroB
        (letB (uget t (il 0)) fun c0 =>
        letB (iteB (bor (ieq c0 (il 45)) (ieq c0 (il 43))) (il 1) (il 0)) fun st =>
        letB (ieq c0 (il 45)) fun neg =>
        let sgn (v : B) : B := iteB neg (fnegB v) v
        -- the radix of a `0x`, `0o` or `0b` prefix (unsigned only), 0 when there is none
        letB (iteB (band (ieq st (il 0)) (band (ile (il 3) n) (ieq c0 (il 48))))
                (iteB (bor (ieq (uget t (il 1)) (il 120)) (ieq (uget t (il 1)) (il 88))) (il 16)
                  (iteB (bor (ieq (uget t (il 1)) (il 111)) (ieq (uget t (il 1)) (il 79))) (il 8)
                    (iteB (bor (ieq (uget t (il 1)) (il 98)) (ieq (uget t (il 1)) (il 66))) (il 2) (il 0))))
                (il 0)) fun radix =>
        iteB (ilt (il 0) radix)
          (letB (callL "js.num.digEnd" [t, il 2, n, radix]) fun j =>
            iteB (ieq j n)
              (callL "num.decToF64" [callL "js.num.digAcc" [t, il 2, n, radix, il 0], il 0])
              fNaNB)
          (iteB (callL "js.lib.bytesEq" [usub t st (isub n st), strLit "Infinity"]) (sgn fInfB)
            (letB (callL "js.num.digEnd" [t, st, n, il 10]) fun ie =>
            letB (band (ilt ie n) (ieq (uget t ie) (il 46))) fun hasDot =>
            letB (iteB hasDot (iadd ie (il 1)) ie) fun fs =>
            letB (callL "js.num.digEnd" [t, fs, n, il 10]) fun fe =>
            letB (band (ilt fe n) (bor (ieq (uget t fe) (il 101)) (ieq (uget t fe) (il 69)))) fun hasE =>
            letB (iadd fe (il 1)) fun es =>
            letB (band (ilt es n) (bor (ieq (uget t es) (il 45)) (ieq (uget t es) (il 43)))) fun hasSignE =>
            letB (iteB hasSignE (iadd es (il 1)) es) fun xs =>
            letB (callL "js.num.digEnd" [t, xs, n, il 10]) fun xe =>
            letB (callL "js.num.digAcc" [t, xs, xe, il 10, il 0]) fun expMag =>
            letB (iteB (band hasSignE (ieq (uget t es) (il 45))) (ineg expMag) expMag) fun expSigned =>
            letB (iteB hasE expSigned (il 0)) fun expVal =>
            letB (isub fe fs) fun nFrac =>
            letB (isub ie st) fun nInt =>
            letB (iteB hasE (band (ilt xs xe) (ieq xe n)) (ieq fe n)) fun tailOk =>
            iteB (band (ilt (il 0) (iadd nInt nFrac)) tailOk)
              (letB (iadd (imul (callL "js.num.digAcc" [t, st, ie, il 10, il 0]) (callL "num.pow10" [nFrac]))
                          (callL "js.num.digAcc" [t, fs, fe, il 10, il 0])) fun mant =>
                sgn (callL "num.decToF64" [mant, isub expVal nFrac]))
              fNaNB)))
    | _ => failB .f64 "js.refused.internal-arity"

/-- The library definitions of the JavaScript number layer, by identifier, with the shared number library they use. -/
def defs : List (DefId × DefDecl) :=
  Noema.Lib.Num.shortestDefs ++ Noema.Lib.Num.decimalDefs ++
  [ ("js.num.digOf", digOfDef), ("js.num.digEnd", digEndDef), ("js.num.digAcc", digAccDef),
    ("js.num.zeros", zerosDef), ("js.num.fmt", fmtDef),
    ("js.lib.numToStr", numToStrDef), ("js.lib.strToNum", strToNumDef) ]

end TypeScriptPlugin.JsNumStr
