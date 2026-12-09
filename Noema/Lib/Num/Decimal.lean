import Noema.Lib.Num.Shortest
/-!
# Decimal to binary64, correctly rounded (WG-6629)

The kernel definition `num.decToF64 n k` is the binary64 value nearest to `n * 10^k` (round to nearest, ties to even),
for `n >= 0` an `int` of any size and `k` an `int`. Overflow gives `+infinity` and underflow gives `+0`; a value below
the least subnormal's half (`top <= -330` digits) or at least `10^310` is decided by its digit count alone. Results in
the subnormal range are rounded to the grid of `2^-1074`.

The method is exact integer arithmetic (the kernel's unbounded `int`): with `num = n * 10^max(k,0)` and
`den = 10^max(-k,0)`, the scale `s` for which `q = floor(num * 2^s / den)` has 53 bits is found by at most a few
corrections from the binary logarithms of `num` and `den`; `s` is clamped to `1074` so that subnormal results keep the
grid; the remainder decides the rounding. The final value is `q' * 2^(-s)`, a product of two exact binary64 values
(`q' <= 2^53` and a power of two), so the kernel's binary64 multiplication only rounds when it overflows.

Definitions:

* `num.ndig n`: the number of decimal digits of `n >= 1` (`1` for `n = 0`);
* `num.log2 n`: the position of the highest set bit of `n >= 1`;
* `num.decToF64 n k`: the binary64 bits of the value, as an `f64`.
-/
namespace Noema.Lib.Num

open Noema Noema.Regex.Dsl

/-- `2^e` as a binary64 value for `-1074 <= e <= 1023` (exact: a power of two, subnormal below `-1022`). -/
def pow2F (e : B) : B :=
  primB (.fOfBits .f64) [primB .u64OfInt [
    iteB (geB e (intB (-1022)))
      (mulB (addB e (intB 1023)) two52)
      (callB "num.pow2" [addB e (intB 1074)])]]

def ndigDef : DefDecl :=
  mk [.int] .int fun xs => match xs with
    | [n] => iteB (ltB n (intB 10)) (intB 1) (addB (intB 1) (callB "num.ndig" [divB n (intB 10)]))
    | _ => failB .int "num.arity"

def log2Def : DefDecl :=
  mk [.int] .int fun xs => match xs with
    | [n] => iteB (ltB n (intB 2)) (intB 0) (addB (intB 1) (callB "num.log2" [divB n (intB 2)]))
    | _ => failB .int "num.arity"

/-- The numerator of `num * 2^s / den`: `num * 2^s` for `s >= 0`. -/
def scNumDef : DefDecl :=
  mk [.int, .int] .int fun xs => match xs with
    | [num, s] => iteB (geB s (intB 0)) (mulB num (callB "num.pow2" [s])) num
    | _ => failB .int "num.arity"

/-- The denominator of `num * 2^s / den`: `den * 2^(-s)` for `s < 0`. -/
def scDenDef : DefDecl :=
  mk [.int, .int] .int fun xs => match xs with
    | [den, s] => iteB (ltB s (intB 0)) (mulB den (callB "num.pow2" [negB s])) den
    | _ => failB .int "num.arity"

/-- The least `s` (from the estimate) with `floor(num * 2^s / den)` in `[2^52, 2^53)`. The estimate is within one, so
the corrections terminate; the quotient moves by at most a factor of two per step, so the walk cannot oscillate. -/
def fitSDef : DefDecl :=
  mk [.int, .int, .int] .int fun xs => match xs with
    | [num, den, s] =>
      letB (divB (callB "num.scNum" [num, s]) (callB "num.scDen" [den, s])) fun q =>
        iteB (ltB q two52) (callB "num.fitS" [num, den, addB s (intB 1)])
          (iteB (geB q two53) (callB "num.fitS" [num, den, subB s (intB 1)]) s)
    | _ => failB .int "num.arity"

/-- The binary64 value of `n * 10^k` on its normal and subnormal range, given `num` and `den` with `n * 10^k = num/den`
and `top` the digit position (`top` in `[-329, 310]`). -/
def roundDef : DefDecl :=
  mk [.int, .int] .f64 fun xs => match xs with
    | [num, den] =>
      letB (subB (addB (intB 52) (callB "num.log2" [den])) (callB "num.log2" [num])) fun s0 =>
      letB (callB "num.fitS" [num, den, s0]) fun s1 =>
      letB (iteB (gtB s1 (intB 1074)) (intB 1074) s1) fun s =>
      letB (callB "num.scNum" [num, s]) fun nn =>
      letB (callB "num.scDen" [den, s]) fun dd =>
      letB (divB nn dd) fun q =>
      letB (modB nn dd) fun r =>
        letB (orB (gtB (mulB r (intB 2)) dd) (andB (eqB (mulB r (intB 2)) dd) (eqB (modB q (intB 2)) (intB 1))))
          fun up =>
            primB (.fBin .mul .f64) [primB (.fOfInt .f64) [addB q (iteB up (intB 1) (intB 0))], pow2F (negB s)]
    | _ => failB .f64 "num.arity"

/-- `num.decToF64 n k`: the binary64 value nearest to `n * 10^k`. -/
def decToF64Def : DefDecl :=
  mk [.int, .int] .f64 fun xs => match xs with
    | [n, k] =>
      iteB (eqB n (intB 0)) (fLit 0)
        (letB (addB (callB "num.ndig" [n]) k) fun top =>
          iteB (gtB top (intB 310)) (fLit 0x7FF0000000000000)
            (iteB (leB top (intB (-330))) (fLit 0)
              (callB "num.round" [mulB n (callB "num.pow10" [k]), callB "num.pow10" [negB k]])))
    | _ => failB .f64 "num.arity"

def decimalDefs : List (DefId × DefDecl) :=
  [ ("num.ndig", ndigDef), ("num.log2", log2Def), ("num.scNum", scNumDef), ("num.scDen", scDenDef),
    ("num.fitS", fitSDef), ("num.round", roundDef), ("num.decToF64", decToF64Def) ]

end Noema.Lib.Num
