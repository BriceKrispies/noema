import Noema.Core.Machine
import Noema.Lib.Num.Decimal
/-!
# Bit-exact test vectors for the shared number library (checked at build time, WG-6629)

Every `#guard` below runs a kernel definition of `Noema.Lib.Num` on the reference machine (`runFast`) when the library
is built. The expected digits are the shortest round-trip digits of each binary64 value (ECMAScript and the shortest
form of the value agree on them); the expected bit patterns are the correctly rounded values of each decimal.
-/
namespace Noema.Lib.NumVectors

open Noema Noema.Lib

def table : List (DefId × DefDecl) := Num.shortestDefs ++ Num.decimalDefs

def prog : Program := ⟨fun _ => none, fun _ => none, fun d => table.lookup d, fun _ => none⟩

/-- Apply the library definition `d` to the argument expressions and run it. -/
def run (d : DefId) (args : List Expr) : Outcome :=
  (runFast prog 50000000 (.start (args.foldl Expr.app (.ref d [])))).1

def f (bits : UInt64) : Expr := .lit (.f64 bits)
def n (v : Int) : Expr := .lit (.int v)

def intOf : Outcome → Option Int
  | .value (.lit (.int v)) => some v
  | _ => none

def bitsOf : Outcome → Option UInt64
  | .value (.lit (.f64 b)) => some b
  | _ => none

def digits (x : UInt64) : Option Int := intOf (run "num.shortestDigits" [f x])
def expo (x : UInt64) : Option Int := intOf (run "num.shortestExp" [f x])
def decBits (v k : Int) : Option UInt64 := bitsOf (run "num.decToF64" [n v, n k])

/-! ## Shortest digits: the digits `D` and the point position `k` (value `0.D * 10^k`) -/

-- 1, 0.1, 100, 1.5, 123.456
#guard digits 0x3FF0000000000000 == some 1
#guard expo 0x3FF0000000000000 == some 1
#guard digits 0x3FB999999999999A == some 1
#guard expo 0x3FB999999999999A == some 0
#guard digits 0x4059000000000000 == some 1
#guard expo 0x4059000000000000 == some 3
#guard digits 0x3FF8000000000000 == some 15
#guard expo 0x3FF8000000000000 == some 1
#guard digits 0x405EDD2F1A9FBE77 == some 123456
#guard expo 0x405EDD2F1A9FBE77 == some 3
-- 0.1 + 0.2 = 0.30000000000000004 (17 digits)
#guard digits 0x3FD3333333333334 == some 30000000000000004
#guard expo 0x3FD3333333333334 == some 0
-- 1e21 and 1e-7 (the ECMAScript formatting thresholds)
#guard digits 0x444B1AE4D6E2EF50 == some 1
#guard expo 0x444B1AE4D6E2EF50 == some 22
#guard digits 0x3E7AD7F29ABCAF48 == some 1
#guard expo 0x3E7AD7F29ABCAF48 == some (-6)
-- 2^52 (the boundary where the lower gap halves)
#guard digits 0x4330000000000000 == some 4503599627370496
#guard expo 0x4330000000000000 == some 16
-- the least normal, the least subnormal, the greatest finite
#guard digits 0x0010000000000000 == some 22250738585072014
#guard expo 0x0010000000000000 == some (-307)
#guard digits 0x0000000000000001 == some 5
#guard expo 0x0000000000000001 == some (-323)
#guard digits 0x7FEFFFFFFFFFFFFF == some 17976931348623157
#guard expo 0x7FEFFFFFFFFFFFFF == some 309

/-! ## Correctly rounded decimal to binary64 -/

#guard decBits 1 0 == some 0x3FF0000000000000
#guard decBits 3 0 == some 0x4008000000000000
#guard decBits 3 (-1) == some 0x3FD3333333333333
#guard decBits 1 (-1) == some 0x3FB999999999999A
#guard decBits 30000000000000004 (-17) == some 0x3FD3333333333334
#guard decBits 1 21 == some 0x444B1AE4D6E2EF50
#guard decBits 1 (-7) == some 0x3E7AD7F29ABCAF48
#guard decBits 17976931348623157 292 == some 0x7FEFFFFFFFFFFFFF
-- the subnormal range: 5e-324 is the least subnormal, 1e-324 is below half of it
#guard decBits 5 (-324) == some 0x0000000000000001
#guard decBits 1 (-324) == some 0x0000000000000000
#guard decBits 22250738585072014 (-324) == some 0x0010000000000000
-- ties to even: 2^53 + 1 rounds down, 2^53 + 3 rounds up to 2^53 + 4
#guard decBits 9007199254740993 0 == some 0x4340000000000000
#guard decBits 9007199254740995 0 == some 0x4340000000000002
-- overflow to infinity
#guard decBits 1 309 == some 0x7FF0000000000000
#guard decBits 1 310 == some 0x7FF0000000000000
#guard decBits 0 5 == some 0x0000000000000000

end Noema.Lib.NumVectors
