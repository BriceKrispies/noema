import Noema.Core.Machine
import TypeScriptPlugin.JsLibStd
import TypeScriptPlugin.JsNum
/-!
# Bit-exact test vectors for the JavaScript number layer (checked at build time, WG-6629)

Every `#guard` below runs a kernel definition of `TypeScriptPlugin.JsNumStr` (through the table of `JsLibStd.defs`) on
the reference machine when the library is built. The expected strings and bit patterns are the values Node 24 gives for
`String(x)` and `Number(s)`.
-/
namespace TypeScriptPlugin.JsNumVectors

open Noema TypeScriptPlugin

def prog : Program := ⟨fun _ => none, fun _ => none, fun d => JsLibStd.defs.lookup d, fun _ => none⟩

def run (d : DefId) (args : List Expr) : Outcome :=
  (runFast prog 200000000 (.start (args.foldl Expr.app (.ref d [])))).1

def f (bits : UInt64) : Expr := .lit (.f64 bits)
def str (s : String) : Expr := .lit (.bytes (JsNum.unitsLE (s.toList.map (fun c => UInt16.ofNat c.toNat)).toArray))

/-- The string a kernel outcome holds (UTF-16LE units, all ASCII in these vectors). -/
def strOf : Outcome → Option String
  | .value (.lit (.bytes b)) =>
    let l := b.toList
    some (String.ofList ((List.range (l.length / 2)).map fun i =>
      Char.ofNat ((l.getD (2 * i) 0).toNat + 256 * (l.getD (2 * i + 1) 0).toNat)))
  | _ => none

def bitsOf : Outcome → Option UInt64
  | .value (.lit (.f64 b)) => some b
  | _ => none

/-- `String(x)` for a binary64 bit pattern. -/
def toStr (x : UInt64) : Option String := strOf (run "js.lib.numToStr" [f x])
/-- `Number(s)` for a string. -/
def toNum (s : String) : Option UInt64 := bitsOf (run "js.lib.strToNum" [str s])

/-! ## String(x) -/

#guard toStr 0x0000000000000000 == some "0"
#guard toStr 0x8000000000000000 == some "0"
#guard toStr 0x7FF8000000000000 == some "NaN"
#guard toStr 0x7FF0000000000000 == some "Infinity"
#guard toStr 0xFFF0000000000000 == some "-Infinity"
#guard toStr 0x3FF0000000000000 == some "1"
#guard toStr 0xBFF8000000000000 == some "-1.5"
#guard toStr 0x3FB999999999999A == some "0.1"
#guard toStr 0x3FD3333333333334 == some "0.30000000000000004"
#guard toStr 0x4059000000000000 == some "100"
#guard toStr 0x405EDD2F1A9FBE77 == some "123.456"
-- the plain-notation bounds: 1e20 is plain, 1e21 is exponential
#guard toStr 0x4415AF1D78B58C40 == some "100000000000000000000"
#guard toStr 0x444B1AE4D6E2EF50 == some "1e+21"
-- 1e-6 is plain, 1e-7 is exponential
#guard toStr 0x3EB0C6F7A0B5ED8D == some "0.000001"
#guard toStr 0x3E7AD7F29ABCAF48 == some "1e-7"
#guard toStr 0x3F1A36E2EB1C432D == some "0.0001"
-- subnormals, the least normal, the greatest finite value, 2^53
#guard toStr 0x0000000000000001 == some "5e-324"
#guard toStr 0x0010000000000000 == some "2.2250738585072014e-308"
#guard toStr 0x7FEFFFFFFFFFFFFF == some "1.7976931348623157e+308"
#guard toStr 0x4340000000000000 == some "9007199254740992"
#guard toStr 0x7E41EB2D66005835 == some "1.5e+300"

/-! ## Number(s) -/

#guard toNum "" == some 0x0000000000000000
#guard toNum "   " == some 0x0000000000000000
#guard toNum " 12 " == some 0x4028000000000000
#guard toNum "\n1.5\t" == some 0x3FF8000000000000
#guard toNum "-12.5" == some 0xC029000000000000
#guard toNum "+3" == some 0x4008000000000000
#guard toNum "-0" == some 0x8000000000000000
#guard toNum "1e3" == some 0x408F400000000000
#guard toNum "1E-2" == some 0x3F847AE147AE147B
#guard toNum ".5" == some 0x3FE0000000000000
#guard toNum "5." == some 0x4014000000000000
#guard toNum "0.1" == some 0x3FB999999999999A
#guard toNum "0.30000000000000004" == some 0x3FD3333333333334
#guard toNum "9007199254740993" == some 0x4340000000000000
#guard toNum "4.9e-324" == some 0x0000000000000001
#guard toNum "2.5e-400" == some 0x0000000000000000
#guard toNum "1e400" == some 0x7FF0000000000000
#guard toNum "Infinity" == some 0x7FF0000000000000
#guard toNum "-Infinity" == some 0xFFF0000000000000
#guard toNum "0x1F" == some 0x403F000000000000
#guard toNum "0o17" == some 0x402E000000000000
#guard toNum "0b101" == some 0x4014000000000000
-- text in no numeric form is NaN
#guard toNum "." == some 0xFFF8000000000000
#guard toNum "e5" == some 0xFFF8000000000000
#guard toNum "1e" == some 0xFFF8000000000000
#guard toNum "1e+" == some 0xFFF8000000000000
#guard toNum "--1" == some 0xFFF8000000000000
#guard toNum "infinity" == some 0xFFF8000000000000
#guard toNum "-0x1" == some 0xFFF8000000000000
#guard toNum "0x" == some 0xFFF8000000000000
#guard toNum "1_000" == some 0xFFF8000000000000

end TypeScriptPlugin.JsNumVectors
