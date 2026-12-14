import Noema.Lib.Stdlib.Build
/-!
# The standard library: bitwise operations and divisions on unbounded integers (WG-6706)

The kernel's `int` is unbounded, with `+ - *`, Euclidean division and remainder (`intDiv`, `intMod`: the remainder is
never negative) and comparisons. The library adds, as definitions over those:

* `std.int.and`, `or`, `xor`, `not`: bitwise operations on the infinite two's-complement representation (so
  `and(-1, x) = x` and `not(x) = -x - 1`, as in Python and in the GMP functions); `shl x n = x * 2^n` and
  `shr x n = floor(x / 2^n)` (an arithmetic shift); a negative count shifts the other way;
* `std.int.div_trunc`, `rem_trunc` (rounding toward zero, the remainder has the sign of the dividend: Rust's `/`
  and `%` on signed integers), `div_floor`, `mod_floor` (rounding down, the remainder has the sign of the divisor),
  `div_euclid`, `rem_euclid` (the kernel's), `div_round_half_even` (the quotient rounded to nearest, ties to even);
  division by zero fails with the kernel's message;
* `std.int.pow2 n`, `std.int.pow b n` (a negative `n` gives `0`), `std.int.abs`, `min`, `max`, `clamp`.

The bitwise operations walk 64-bit limbs: each step takes `x mod 2^64` of both operands (the kernel's remainder is
non-negative, so this is the low limb of the two's-complement form), applies the `u64` operation and loops (a tail call with an accumulator) on
`x div 2^64` (a floor division) until both operands are `0` or `-1`, whose infinite tails decide the sign of the result.
-/
namespace Noema.Stdlib

open Noema Noema.Regex.Dsl

def two64 : Int := 18446744073709551616

/-- `x` is `0` or `-1` (an infinite tail of equal bits). -/
def tailB (x : B) : B := orB (eqB x (intB 0)) (eqB x (intB (-1)))

/-- A bitwise operation on `int` from its `u64` operation and its truth table on the signs: `go x y acc scale` adds the
low limb of the pair times `scale` to `acc` and loops on the higher limbs (a tail call, so a very wide operand is a loop,
not a deep recursion); the infinite tail of equal bits ends it. -/
def bitGoDef (name : String) (op : IntOp) (onSigns : B → B → B) : DefDecl :=
  gdef 0 [.int, .int, .int, .int] .int (a4 fun x y acc scale =>
    iteB (andB (tailB x) (tailB y))
      (addB acc (mulB scale (iteB (onSigns (ltB x (intB 0)) (ltB y (intB 0))) (intB (-1)) (intB 0))))
      (letB (toIntB .u64 (ibin op .u64 (ofIntB .u64 (modB x (intB two64))) (ofIntB .u64 (modB y (intB two64))))) fun lo =>
        callT (name ++ "_go") [] [divB x (intB two64), divB y (intB two64), addB acc (mulB scale lo), mulB scale (intB two64)]))

def bitDef (name : String) : DefDecl :=
  gdef 0 [.int, .int] .int (a2 fun x y => callT (name ++ "_go") [] [x, y, intB 0, intB 1])

def intAndDef : DefDecl := bitDef "std.int.and"
def intOrDef : DefDecl := bitDef "std.int.or"
def intXorDef : DefDecl := bitDef "std.int.xor"
def intAndGoDef : DefDecl := bitGoDef "std.int.and" .and andB
def intOrGoDef : DefDecl := bitGoDef "std.int.or" .or orB
def intXorGoDef : DefDecl := bitGoDef "std.int.xor" .xor fun a b => iteB a (notB b) b
def intNotDef : DefDecl := gdef 0 [.int] .int (a1 fun x => subB (negB x) (intB 1))

/-- `b^n` by squaring with an accumulator: `go n acc b` is `acc * b^n` (a tail call). -/
def powGoDef : DefDecl :=
  gdef 0 [.int, .int, .int] .int (a3 fun n acc b =>
    iteB (leB n (intB 0)) acc
      (callT "std.int.pow_go" [] [divB n (intB 2), iteB (eqB (modB n (intB 2)) (intB 0)) acc (mulB acc b), mulB b b]))

/-- `2^n`; a negative `n` gives `0` (the integer part of `2^n`). -/
def pow2Def : DefDecl :=
  gdef 0 [.int] .int (a1 fun n =>
    iteB (ltB n (intB 0)) (intB 0) (callT "std.int.pow_go" [] [n, intB 1, intB 2]))

/-- `b^n`; a negative `n` gives `0`, the integer part of `b^n` (so `pow 1 n` and `pow (-1) n` of a negative `n` are `0`
too: the library defines no fractional powers). -/
def powDef : DefDecl :=
  gdef 0 [.int, .int] .int (a2 fun b n =>
    iteB (ltB n (intB 0)) (intB 0) (callT "std.int.pow_go" [] [n, intB 1, b]))

/-- `x * 2^n`; a negative `n` shifts right by `-n`. -/
def shlDef : DefDecl :=
  gdef 0 [.int, .int] .int (a2 fun x n =>
    iteB (ltB n (intB 0)) (divB x (callT "std.int.pow2" [] [negB n])) (mulB x (callT "std.int.pow2" [] [n])))

/-- `floor(x / 2^n)`; a negative `n` shifts left by `-n`. -/
def shrDef : DefDecl :=
  gdef 0 [.int, .int] .int (a2 fun x n =>
    iteB (ltB n (intB 0)) (mulB x (callT "std.int.pow2" [] [negB n])) (divB x (callT "std.int.pow2" [] [n])))

/-- `bit_length_go x lo hi`: the least `L` in `lo .. hi` with `x < 2^L` (a bisection by tail calls; `x < 2^hi`). -/
def bitLengthGoDef : DefDecl :=
  gdef 0 [.int, .int, .int] .int (a3 fun x lo hi =>
    iteB (geB lo hi) lo
      (letB (divB (addB lo hi) (intB 2)) fun mid =>
        iteB (ltB x (callT "std.int.pow2" [] [mid]))
          (callT "std.int.bit_length_go" [] [x, lo, mid])
          (callT "std.int.bit_length_go" [] [x, addB mid (intB 1), hi])))

/-- `std.int.bit_length x`: the number of bits of `|x|` (`0` for `0`; at most 16384, beyond which it answers 16384). -/
def bitLengthDef : DefDecl :=
  gdef 0 [.int] .int (a1 fun x =>
    callT "std.int.bit_length_go" [] [iteB (ltB x (intB 0)) (negB x) x, intB 0, intB 16384])

def absB (x : B) : B := iteB (ltB x (intB 0)) (negB x) x

/-- Division by zero fails with the kernel's own message (the primitive is applied to the zero). -/
def guardZero (y : B) (k : B) : B := iteB (eqB y (intB 0)) (divB (intB 1) y) k

/-- Truncating division: `div_euclid` corrected toward zero for a negative dividend with a remainder. -/
def divTruncDef : DefDecl :=
  gdef 0 [.int, .int] .int (a2 fun x y => guardZero y
    (letB (divB (absB x) (absB y)) fun q =>
      iteB (primB .boolEq [ltB x (intB 0), ltB y (intB 0)]) q (negB q)))

def remTruncDef : DefDecl :=
  gdef 0 [.int, .int] .int (a2 fun x y => guardZero y
    (subB x (mulB y (callT "std.int.div_trunc" [] [x, y]))))

/-- Floor division: the Euclidean quotient, one less when the divisor is negative and there is a remainder. -/
def divFloorDef : DefDecl :=
  gdef 0 [.int, .int] .int (a2 fun x y => guardZero y
    (letB (divB x y) fun q =>
      iteB (andB (ltB y (intB 0)) (neB (modB x y) (intB 0))) (subB q (intB 1)) q))

def modFloorDef : DefDecl :=
  gdef 0 [.int, .int] .int (a2 fun x y => guardZero y
    (subB x (mulB y (callT "std.int.div_floor" [] [x, y]))))

def divEuclidDef : DefDecl := gdef 0 [.int, .int] .int (a2 fun x y => divB x y)
def remEuclidDef : DefDecl := gdef 0 [.int, .int] .int (a2 fun x y => modB x y)

/-- `x / y` rounded to the nearest integer, ties to the even one. -/
def divRoundHalfEvenDef : DefDecl :=
  gdef 0 [.int, .int] .int (a2 fun x y => guardZero y
    (letB (callT "std.int.div_floor" [] [x, y]) fun q =>
      letB (subB x (mulB q y)) fun r =>
        -- `r` has the sign of `y`; compare 2|r| with |y|
        letB (mulB (absB r) (intB 2)) fun r2 =>
          iteB (ltB r2 (absB y)) q
            (iteB (ltB (absB y) r2) (addB q (intB 1))
              (iteB (eqB (modB q (intB 2)) (intB 0)) q (addB q (intB 1))))))

def intAbsDef : DefDecl := gdef 0 [.int] .int (a1 absB)
def intMinDef : DefDecl := gdef 0 [.int, .int] .int (a2 fun x y => iteB (leB x y) x y)
def intMaxDef : DefDecl := gdef 0 [.int, .int] .int (a2 fun x y => iteB (leB y x) x y)
def intClampDef : DefDecl :=
  gdef 0 [.int, .int, .int] .int (a3 fun x lo hi => iteB (ltB x lo) lo (iteB (ltB hi x) hi x))

def intDefs : List (DefId × DefDecl) :=
  [ ("std.int.and", intAndDef), ("std.int.or", intOrDef), ("std.int.xor", intXorDef), ("std.int.not", intNotDef),
    ("std.int.and_go", intAndGoDef), ("std.int.or_go", intOrGoDef), ("std.int.xor_go", intXorGoDef), ("std.int.pow_go", powGoDef),
    ("std.int.bit_length_go", bitLengthGoDef), ("std.int.bit_length", bitLengthDef),
    ("std.int.pow2", pow2Def), ("std.int.pow", powDef), ("std.int.shl", shlDef), ("std.int.shr", shrDef),
    ("std.int.div_trunc", divTruncDef), ("std.int.rem_trunc", remTruncDef), ("std.int.div_floor", divFloorDef),
    ("std.int.mod_floor", modFloorDef), ("std.int.div_euclid", divEuclidDef), ("std.int.rem_euclid", remEuclidDef),
    ("std.int.div_round_half_even", divRoundHalfEvenDef), ("std.int.abs", intAbsDef), ("std.int.min", intMinDef),
    ("std.int.max", intMaxDef), ("std.int.clamp", intClampDef) ]

end Noema.Stdlib
