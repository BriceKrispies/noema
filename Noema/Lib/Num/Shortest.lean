import Noema.Lib.Regex.Dsl
/-!
# Shortest round-trip decimal digits of binary64 (WG-6629)

A language-neutral library of kernel definitions. Every definition here is an expression of the kernel (`Noema.Expr`),
built with the builder `Noema.Regex.Dsl`; none is a Lean-level function a translated program cannot run. Integer
arithmetic is the kernel's unbounded `int`, so the search below is exact.

The digits are those of Burger and Dybvig (free-format printing): for a finite positive binary64 value `v = m * 2^e`,
the rounding interval is the set of reals that read back as `v` (its ends are included exactly when `m` is even, as
round-half-even requires). The result is the shortest digit string `D` (an `int` whose decimal digits are the digits)
and the position `k` of the decimal point, so that `v` is shortest-approximated by `0.D * 10^k`. When several strings of
that length lie in the interval, the one nearest to `v` is taken (the last digit rounds up on a tie), as ECMAScript
`Number::toString` requires.

Definitions (all curried, all over `f64` or `int`):

* `num.mant x`, `num.expo x`: the significand `m` and the binary exponent `e` of a finite positive `x`;
* `num.pow2 k`, `num.pow10 k`: `2^k` and `10^k` for `k >= 0` (1 otherwise);
* `num.shortestDigits x`: the digits `D`; `num.shortestExp x`: the point position `k`.

The number of decimal digits of `D` is `num.ndig D` (in `Decimal.lean`).

The algorithm is the one of `plugins/csharp/CsharpExport/Kernel.lean` (`shortest`), rewritten as kernel definitions and
extended to subnormal values, where the interval is symmetric (the gap below the least normal is the same as above).
-/
namespace Noema.Lib.Num

open Noema Noema.Regex.Dsl

/-- `x % y` on the kernel's integers. -/
def modB (x y : B) : B := primB .intMod [x, y]
/-- `x > y` on the kernel's integers. -/
def gtB (x y : B) : B := ltB y x
/-- `x >= y` on the kernel's integers. -/
def geB (x y : B) : B := leB y x
/-- `x /= y` on the kernel's integers. -/
def neB (x y : B) : B := notB (eqB x y)
/-- `-x` on the kernel's integers. -/
def negB (x : B) : B := subB (intB 0) x
/-- `x` as a binary64 literal. -/
def fLit (bits : UInt64) : B := litB (.f64 bits)

def arrowN : List Ty → Ty → Ty
  | [], c => c
  | t :: ts, c => .arrow t [] (arrowN ts c)

/-- A library definition with curried arguments `tys` and result `cod`; `body` receives the arguments in order. -/
def mk (tys : List Ty) (cod : Ty) (body : List B → B) : DefDecl :=
  { params := 0, ty := arrowN tys cod, body := fnsB tys cod body }

def two52 : B := intB 4503599627370496
def two53 : B := intB 9007199254740992

/-- The 11-bit biased exponent field of the bit pattern `b` (an `int`). -/
def expField (b : B) : B := modB (divB b two52) (intB 2048)
/-- The 52-bit fraction field of the bit pattern `b`. -/
def fracField (b : B) : B := modB b two52
/-- The bit pattern of a binary64 value as an `int`. -/
def bitsInt (x : B) : B := primB .u64ToInt [primB (.fToBits .f64) [x]]

/-- `2^k` for `k >= 0` (by halving, so the number of steps is logarithmic in `k`); `1` for `k <= 0`. -/
def pow2Def : DefDecl :=
  mk [.int] .int fun xs => match xs with
    | [k] => iteB (leB k (intB 0)) (intB 1)
        (letB (callB "num.pow2" [divB k (intB 2)]) fun h =>
          mulB (mulB h h) (iteB (eqB (modB k (intB 2)) (intB 0)) (intB 1) (intB 2)))
    | _ => failB .int "num.arity"

/-- `10^k` for `k >= 0` by halving; `1` for `k <= 0`. -/
def pow10Def : DefDecl :=
  mk [.int] .int fun xs => match xs with
    | [k] => iteB (leB k (intB 0)) (intB 1)
        (letB (callB "num.pow10" [divB k (intB 2)]) fun h =>
          mulB (mulB h h) (iteB (eqB (modB k (intB 2)) (intB 0)) (intB 1) (intB 10)))
    | _ => failB .int "num.arity"

/-- The significand `m` of a finite positive binary64 `x = m * 2^e`: the fraction with the hidden bit, or the fraction
itself for a subnormal value. -/
def mantDef : DefDecl :=
  mk [.f64] .int fun xs => match xs with
    | [x] => letB (bitsInt x) fun b =>
        iteB (eqB (expField b) (intB 0)) (fracField b) (addB (fracField b) two52)
    | _ => failB .int "num.arity"

/-- The binary exponent `e` of a finite positive binary64 `x = m * 2^e` (`-1074` for a subnormal value). -/
def expoDef : DefDecl :=
  mk [.f64] .int fun xs => match xs with
    | [x] => letB (bitsInt x) fun b =>
        iteB (eqB (expField b) (intB 0)) (intB (-1074)) (subB (expField b) (intB 1075))
    | _ => failB .int "num.arity"

/-- `gf m e`: 2 when the lower gap is half the upper gap (a power of two that is not the least normal), else 1. -/
def gfB (m e : B) : B := iteB (andB (eqB m two52) (neB e (intB (-1074)))) (intB 2) (intB 1)
/-- `pe e`: `2^e` for `e >= 0`, else `1`. -/
def peB (e : B) : B := callB "num.pow2" [e]
/-- `ne e`: `2^(-e)` for `e < 0`, else `1`. -/
def neFacB (e : B) : B := callB "num.pow2" [negB e]

/-- The scaled `r` of the interval: `r = m * pe * 2 gf` (times `10^(-k)` when `k < 0`). -/
def rrDef : DefDecl :=
  mk [.int, .int, .int] .int fun xs => match xs with
    | [m, e, k] => letB (mulB (mulB m (peB e)) (mulB (intB 2) (gfB m e))) fun r =>
        iteB (ltB k (intB 0)) (mulB r (callB "num.pow10" [negB k])) r
    | _ => failB .int "num.arity"

/-- The scaled `s` of the interval: `s = ne * 2 gf` (times `10^k` when `k >= 0`). -/
def ssDef : DefDecl :=
  mk [.int, .int, .int] .int fun xs => match xs with
    | [m, e, k] => letB (mulB (neFacB e) (mulB (intB 2) (gfB m e))) fun s =>
        iteB (geB k (intB 0)) (mulB s (callB "num.pow10" [k])) s
    | _ => failB .int "num.arity"

/-- The scaled upper gap `m+ = pe * gf` (times `10^(-k)` when `k < 0`). -/
def mpDef : DefDecl :=
  mk [.int, .int, .int] .int fun xs => match xs with
    | [m, e, k] => letB (mulB (peB e) (gfB m e)) fun mp =>
        iteB (ltB k (intB 0)) (mulB mp (callB "num.pow10" [negB k])) mp
    | _ => failB .int "num.arity"

/-- The scaled lower gap `m- = pe` (times `10^(-k)` when `k < 0`). -/
def mmDef : DefDecl :=
  mk [.int, .int, .int] .int fun xs => match xs with
    | [_, e, k] => letB (peB e) fun mm =>
        iteB (ltB k (intB 0)) (mulB mm (callB "num.pow10" [negB k])) mm
    | _ => failB .int "num.arity"

/-- Whether the high end of the interval, scaled by `10^-k`, is at or past `10^k` (`>=` for an even significand, `>` for
an odd one, since the ends are then excluded). -/
def tooBigB (m e k : B) : B :=
  letB (callB "num.rr" [m, e, k]) fun r =>
  letB (callB "num.ss" [m, e, k]) fun s =>
  letB (addB r (callB "num.mp" [m, e, k])) fun hi =>
    iteB (eqB (modB m (intB 2)) (intB 0)) (geB hi s) (gtB hi s)

/-- The least `k` (from above) with the high end below `10^k`. -/
def kUpDef : DefDecl :=
  mk [.int, .int, .int] .int fun xs => match xs with
    | [m, e, k] => iteB (tooBigB m e k) (callB "num.kUp" [m, e, addB k (intB 1)]) k
    | _ => failB .int "num.arity"

/-- Lower `k` while the high end stays below `10^(k-1)`. -/
def kDownDef : DefDecl :=
  mk [.int, .int, .int] .int fun xs => match xs with
    | [m, e, k] => iteB (notB (tooBigB m e (subB k (intB 1)))) (callB "num.kDown" [m, e, subB k (intB 1)]) k
    | _ => failB .int "num.arity"

/-- The decimal position `k` of the shortest digits of `m * 2^e`. The starting estimate is within one of the answer,
and the two searches fix it exactly. -/
def kOfDef : DefDecl :=
  mk [.int, .int] .int fun xs => match xs with
    | [m, e] => letB (callB "num.kUp" [m, e, divB (mulB (addB e (intB 52)) (intB 30103)) (intB 100000)]) fun k =>
        callB "num.kDown" [m, e, k]
    | _ => failB .int "num.arity"

/-- The digits of the shortest representation, generated from the scaled interval `(s, r, mp, mm)` with `d` the digits
so far. `ev` is whether the significand is even (the interval ends are then included). -/
def genDef : DefDecl :=
  mk [.int, .int, .int, .int, .int, .bool] .int fun xs => match xs with
    | [s, r, mp, mm, d, ev] =>
      letB (mulB r (intB 10)) fun r10 =>
      letB (divB r10 s) fun dig =>
      letB (modB r10 s) fun r2 =>
      letB (mulB mp (intB 10)) fun mp2 =>
      letB (mulB mm (intB 10)) fun mm2 =>
      letB (iteB ev (leB r2 mm2) (ltB r2 mm2)) fun tc1 =>
      letB (iteB ev (geB (addB r2 mp2) s) (gtB (addB r2 mp2) s)) fun tc2 =>
      iteB (andB (notB tc1) (notB tc2))
        (callB "num.gen" [s, r2, mp2, mm2, addB (mulB d (intB 10)) dig, ev])
        (addB (mulB d (intB 10))
          (iteB (andB tc1 (notB tc2)) dig
            (iteB (andB (notB tc1) tc2) (addB dig (intB 1))
              (iteB (ltB (mulB r2 (intB 2)) s) dig (addB dig (intB 1))))))
    | _ => failB .int "num.arity"

/-- The shortest digits `D` of a finite positive binary64 `x`: the digits of `D` in decimal, with `num.shortestExp x`
the position of the decimal point (`x` is approximately `0.D * 10^k`). -/
def shortestDigitsDef : DefDecl :=
  mk [.f64] .int fun xs => match xs with
    | [x] => letB (callB "num.mant" [x]) fun m =>
        letB (callB "num.expo" [x]) fun e =>
        letB (callB "num.kOf" [m, e]) fun k =>
          callB "num.gen" [callB "num.ss" [m, e, k], callB "num.rr" [m, e, k], callB "num.mp" [m, e, k],
            callB "num.mm" [m, e, k], intB 0, eqB (modB m (intB 2)) (intB 0)]
    | _ => failB .int "num.arity"

def shortestExpDef : DefDecl :=
  mk [.f64] .int fun xs => match xs with
    | [x] => callB "num.kOf" [callB "num.mant" [x], callB "num.expo" [x]]
    | _ => failB .int "num.arity"

/-- The library definitions, by identifier. -/
def shortestDefs : List (DefId × DefDecl) :=
  [ ("num.pow2", pow2Def), ("num.pow10", pow10Def), ("num.mant", mantDef), ("num.expo", expoDef),
    ("num.rr", rrDef), ("num.ss", ssDef), ("num.mp", mpDef), ("num.mm", mmDef),
    ("num.kUp", kUpDef), ("num.kDown", kDownDef), ("num.kOf", kOfDef), ("num.gen", genDef),
    ("num.shortestDigits", shortestDigitsDef), ("num.shortestExp", shortestExpDef) ]

end Noema.Lib.Num
