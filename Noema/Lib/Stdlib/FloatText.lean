import Noema.Lib.Stdlib.Text
/-!
# The standard library: the text of an `f64` (owner decision D2: port ryu)

`std.f64.to_text x` is the shortest text that reads back as `x`, written the way serde_json 1.0.154 writes an `f64`;
`std.json.f64_text x` is serde_json's whole rule for an `f64` (`Serializer::serialize_f64`): that text for a finite
value, `null` for NaN and the infinities.

**The digits** are ryu's (`ryu` 1.0.23, `d2s.rs`, `d2d`): the shortest decimal significand in the rounding interval
(its ends included exactly when the binary significand is even), the one nearest the value when several are that short,
a tie to the even digit. The definitions transcribe `d2d` step for step: the interval `mv - 1 - mm_shift .. mv + 2`
(four times the significand, two more bits), the decimal exponent `q` from `log10_pow2` / `log10_pow5` (ryu's integer
approximations), the trailing-zero flags under ryu's own conditions (`q <= 21`, `q <= 1`, `q < 63`), then its two digit
removal loops (the general one, which tracks the trailing zeros, and the common one, which removes two digits at once
first). The one change is the scaling: ryu computes `vr`, `vp` and `vm` with 128-bit multiplications by tables of
`5^q` and `2^k / 5^q` (`mul_shift_all_64`); here they are the exact floors `floor(m * 2^e2 / 10^q)` on the kernel's
unbounded `int`, which is what the ryu paper proves those multiplications compute (Adams 2018, section 3.4), so no
table is stored.

**The layout** is zmij's (`zmij` 1.0.23, `write`), which serde_json 1.0.146 and later call (`Formatter::write_f64`,
`zmij::Buffer::format_finite`) in place of ryu: with `d` the digits and `e` the decimal exponent of the first digit,

- `-5 <= e <= 15`: positional, `d` with zeros to the point and `.0` when the value is an integer
  (`1.0`, `1000000000000000.0`, `12.34`, `0.00001234`);
- otherwise scientific: the first digit, a point and the rest when there are more digits, `e`, a sign `+` or `-` and the
  exponent without leading zeros (`1e+16`, `1.2345e-7`, `5e-324`, `1.7976931348623157e+308`).

ryu's layout is the same except that it writes no `+` (`1e16`); zmij's own tests require its digits to equal ryu's.
`-0.0` is `-0.0`. A non-finite value is `NaN`, `inf` or `-inf` in `std.f64.to_text` (zmij's `Buffer::format`, also
`std::fmt`'s words) and `null` in `std.json.f64_text`.

Agreement: `NoemaTests/fixtures/json/serde_json_floats.json`, written by `tools/serde-json-floats` from serde_json
itself, is checked by `noema-lang-test` (`NoemaTests/JsonCorpus.lean`); `Vectors.lean` checks a subset at build time.
-/
namespace Noema.Stdlib

open Noema Noema.Regex.Dsl

namespace FloatText

def call (d : String) (args : List B) : B := callT s!"std.f64.{d}" [] args
def pairT : Ty := tup2T .int .int
def pairI (a b : B) : B := pairB .int .int a b
def two (k : Nat) : B := intB (2 ^ k)
def pow (b n : B) : B := callT "std.int.pow" [] [b, n]
def ofBool (p : B) : B := iteB p (intB 1) (intB 0)
def dv10 (x : B) : B := divB x (intB 10)
def md10 (x : B) : B := modB x (intB 10)

/-- Arguments by position (the library's `aN` helpers stop at five). -/
def an (n : Nat) (f : List B → B) : List B → B := fun xs => if xs.length == n then f xs else failB .unit "std.arity"
def arg (xs : List B) (k : Nat) : B := xs.getD k unitB

/-- `general vr vp vm vm_tz vr_tz last e`: ryu's general loop, while `vp / 10 > vm / 10` (`e`: the exponent so far);
then the loop over `vm`'s trailing zeros, the round to even and the result `(output, exponent)`. -/
def generalDef : DefDecl :=
  gdef 0 [.int, .int, .int, .bool, .bool, .int, .int, .bool] pairT (an 8 fun xs =>
    let vr := arg xs 0; let vp := arg xs 1; let vm := arg xs 2; let vmTz := arg xs 3; let vrTz := arg xs 4
    let last := arg xs 5; let e := arg xs 6; let accept := arg xs 7
    iteB (ltB (dv10 vm) (dv10 vp))
      (call "ryu_general" [dv10 vr, dv10 vp, dv10 vm, andB vmTz (eqB (md10 vm) (intB 0)),
        andB vrTz (eqB last (intB 0)), md10 vr, addB e (intB 1), accept])
      (iteB vmTz (call "ryu_trailing" [vr, vp, vm, vrTz, last, e, accept])
        (call "ryu_round" [vr, vm, falseB, vrTz, last, e, accept])))

/-- `trailing vr vp vm vr_tz last e`: remove the digits while `vm` ends in a zero (`vm_is_trailing_zeros` holds). -/
def trailingDef : DefDecl :=
  gdef 0 [.int, .int, .int, .bool, .int, .int, .bool] pairT (an 7 fun xs =>
    let vr := arg xs 0; let vp := arg xs 1; let vm := arg xs 2; let vrTz := arg xs 3
    let last := arg xs 4; let e := arg xs 5; let accept := arg xs 6
    iteB (eqB (md10 vm) (intB 0))
      (call "ryu_trailing" [dv10 vr, dv10 vp, dv10 vm, andB vrTz (eqB last (intB 0)), md10 vr, addB e (intB 1), accept])
      (call "ryu_round" [vr, vm, trueB, vrTz, last, e, accept]))

/-- The end of the general case: round to even on an exact `...50..0`, then take `vr + 1` if `vr` is outside the
interval or the removed digits round up. -/
def roundDef : DefDecl :=
  gdef 0 [.int, .int, .bool, .bool, .int, .int, .bool] pairT (an 7 fun xs =>
    let vr := arg xs 0; let vm := arg xs 1; let vmTz := arg xs 2; let vrTz := arg xs 3
    let last := arg xs 4; let e := arg xs 5; let accept := arg xs 6
    letB (iteB (andB (andB vrTz (eqB last (intB 5))) (eqB (modB vr (intB 2)) (intB 0))) (intB 4) last) fun l =>
    pairI (addB vr (ofBool (orB (andB (eqB vr vm) (orB (notB accept) (notB vmTz))) (leB (intB 5) l)))) e)

/-- `common vr vp vm round_up e`: ryu's common loop, one digit at a time while `vp / 10 > vm / 10`. -/
def commonDef : DefDecl :=
  gdef 0 [.int, .int, .int, .bool, .int] pairT (a5 fun vr vp vm up e =>
    iteB (ltB (dv10 vm) (dv10 vp))
      (call "ryu_common" [dv10 vr, dv10 vp, dv10 vm, leB (intB 5) (md10 vr), addB e (intB 1)])
      (pairI (addB vr (ofBool (orB (eqB vr vm) up))) e))

/-- `std.f64.ryu m ex`: ryu's `d2d` of the fields of a finite value other than zero (fraction `m`, biased exponent
`ex`): the shortest digits as an `int` and the exponent of their last digit. -/
def ryuDef : DefDecl :=
  gdef 0 [.int, .int] pairT (a2 fun m ex =>
    letB (subB (iteB (eqB ex (intB 0)) (intB 1) ex) (intB 1077)) fun e2 =>
    letB (iteB (eqB ex (intB 0)) m (addB m (two 52))) fun m2 =>
    letB (eqB (modB m2 (intB 2)) (intB 0)) fun accept =>
    letB (mulB (intB 4) m2) fun mv =>
    letB (ofBool (orB (neB m (intB 0)) (leB ex (intB 1)))) fun mmShift =>
    letB (addB mv (intB 2)) fun mp =>
    letB (subB (subB mv (intB 1)) mmShift) fun mm =>
    -- the trailing-zero flags decided, run the general or the common loop
    let finish (vr vp vm vmTz vrTz e10 : B) : B :=
      iteB (orB vmTz vrTz) (call "ryu_general" [vr, vp, vm, vmTz, vrTz, intB 0, e10, accept])
        (iteB (ltB (divB vm (intB 100)) (divB vp (intB 100)))
          (call "ryu_common" [divB vr (intB 100), divB vp (intB 100), divB vm (intB 100),
            leB (intB 50) (modB vr (intB 100)), addB e10 (intB 2)])
          (call "ryu_common" [vr, vp, vm, falseB, e10]))
    let divides (x d : B) : B := eqB (modB x d) (intB 0)
    iteB (leB (intB 0) e2)
      -- q = log10_pow2(e2) - (e2 > 3); vX = floor(mX * 2^e2 / 10^q)
      (letB (subB (divB (mulB e2 (intB 78913)) (two 18)) (ofBool (ltB (intB 3) e2))) fun q =>
        letB (pow (intB 10) q) fun p10 =>
        letB (callT "std.int.pow2" [] [e2]) fun p2 =>
        let scale (x : B) : B := divB (mulB x p2) p10
        letB (pow (intB 5) q) fun p5 =>
        letB (leB q (intB 21)) fun small =>
        letB (andB small (divides mv (intB 5))) fun mv5 =>
        letB (andB mv5 (divides mv p5)) fun vrTz =>
        letB (andB (andB small (notB mv5)) (andB accept (divides mm p5))) fun vmTz =>
        letB (andB (andB small (notB mv5)) (andB (notB accept) (divides mp p5))) fun vpDec =>
        finish (scale mv) (subB (scale mp) (ofBool vpDec)) (scale mm) vmTz vrTz q)
      -- q = log10_pow5(-e2) - (-e2 > 1); e10 = q + e2; vX = floor(mX * 5^(-e2-q) / 2^q)
      (letB (negB e2) fun ne2 =>
        letB (subB (divB (mulB ne2 (intB 732923)) (two 20)) (ofBool (ltB (intB 1) ne2))) fun q =>
        letB (pow (intB 5) (subB ne2 q)) fun p5 =>
        letB (callT "std.int.pow2" [] [q]) fun p2 =>
        let scale (x : B) : B := divB (mulB x p5) p2
        letB (leB q (intB 1)) fun tiny =>
        letB (orB tiny (andB (ltB q (intB 63)) (divides mv p2))) fun vrTz =>
        letB (andB tiny (andB accept (eqB mmShift (intB 1)))) fun vmTz =>
        letB (andB tiny (notB accept)) fun vpDec =>
        finish (scale mv) (subB (scale mp) (ofBool vpDec)) (scale mm) vmTz vrTz (addB q e2)))

def zeros (n : B) : B := sliceB (strB "0000000000000000000000000") (intB 0) n

/-- `std.f64.to_text x`: the shortest round-trip text of `x` as serde_json writes it (zmij's `Buffer::format`). -/
def toTextDef : DefDecl :=
  gdef 0 [.f64] .str (a1 fun x =>
    letB (toIntB .u64 (fbits x)) fun bits =>
    letB (modB bits (two 52)) fun m =>
    letB (modB (divB bits (two 52)) (intB 2048)) fun ex =>
    letB (leB (two 63) bits) fun neg =>
    iteB (eqB ex (intB 2047))
      (iteB (neB m (intB 0)) (strB "NaN") (iteB neg (strB "-inf") (strB "inf")))
      (appendB (iteB neg (strB "-") (strB ""))
        (iteB (andB (eqB ex (intB 0)) (eqB m (intB 0))) (strB "0.0")
          (unpair (call "ryu" [m, ex]) fun digits k =>
            letB (primB .strOfInt [digits]) fun d =>
            letB (byteLenB d) fun len =>
            letB (addB k (subB len (intB 1))) fun e =>
            iteB (andB (leB (intB (-5)) e) (leB e (intB 15)))
              (iteB (leB (subB len (intB 1)) e)
                -- 1234e7 -> 12340000000.0
                (appendB (appendB d (zeros (subB (addB e (intB 1)) len))) (strB ".0"))
                (iteB (leB (intB 0) e)
                  -- 1234e-2 -> 12.34
                  (appendB (appendB (sliceB d (intB 0) (addB e (intB 1))) (strB "."))
                    (sliceB d (addB e (intB 1)) (subB (subB len e) (intB 1))))
                  -- 1234e-6 -> 0.001234
                  (appendB (appendB (strB "0.") (zeros (subB (negB e) (intB 1)))) d)))
              -- 1234e30 -> 1.234e+33
              (appendB
                (appendB (sliceB d (intB 0) (intB 1))
                  (iteB (ltB (intB 1) len) (appendB (strB ".") (sliceB d (intB 1) (subB len (intB 1)))) (strB "")))
                (appendB (iteB (leB (intB 0) e) (strB "e+") (strB "e-"))
                  (primB .strOfInt [iteB (leB (intB 0) e) e (negB e)])))))))

/-- `std.json.f64_text x`: serde_json's text of an `f64` (`Serializer::serialize_f64`): `null` for NaN and the
infinities, else `std.f64.to_text x`. -/
def jsonF64TextDef : DefDecl :=
  gdef 0 [.f64] .str (a1 fun x =>
    iteB (andB (notB (fnan x)) (flt (fabs x) (fB 0x7FF0000000000000))) (call "to_text" [x]) (strB "null"))

end FloatText

open FloatText in
def floatTextDefs : List (DefId × DefDecl) :=
  [ ("std.f64.ryu_general", generalDef), ("std.f64.ryu_trailing", trailingDef), ("std.f64.ryu_round", roundDef),
    ("std.f64.ryu_common", commonDef), ("std.f64.ryu", ryuDef), ("std.f64.to_text", toTextDef),
    ("std.json.f64_text", jsonF64TextDef) ]

end Noema.Stdlib
