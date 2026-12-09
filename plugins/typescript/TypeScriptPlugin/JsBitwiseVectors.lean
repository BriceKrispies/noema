import TypeScriptPlugin.JsLibStd
import TypeScriptPlugin.JsHeap
import Noema.Core.Machine
import Noema.Core.Check
/-!
# Test vectors of the bitwise operators (WG-6634)

Each `#guard` runs a bitwise definition of `TypeScriptPlugin.JsBitwise` on the reference machine at plugin build time. The
expected numbers are worked by hand from ECMA-262 7.1.6, 7.1.7 and 13.15, 13.5 (`ToInt32`, `ToUint32`, the shift counts
taken modulo 32). The guards also check that every bitwise definition has its declared type.
-/
namespace TypeScriptPlugin.JsBitwiseVectors

open Noema TypeScriptPlugin.JsLib TypeScriptPlugin.JsBuild TypeScriptPlugin.JsLibStd

/-- The program: the value types and every library definition. -/
def P : Program :=
  let m : Std.HashMap DefId DefDecl :=
    (JsLib.defs ++ JsLibStd.defs).foldl (fun acc p => acc.insert p.1 p.2) {}
  { type? := fun ty =>
      if ty == valueId then some valueDecl else if ty == propId then some propDecl
      else (JsHeap.types.find? (·.1 == ty)).map (·.2)
    eff? := fun _ => none
    def? := fun d => m.get? d }

/-- Whether a definition has exactly its declared type under the program. -/
def typed (d : DefDecl) : Bool :=
  match Noema.Check.infer P [] [] d.body with
  | .ok τ => Ty.beq τ d.ty
  | .error _ => false

#guard JsBitwise.defs.all fun p => typed p.2

/-- The binary64 value of a Lean `Float`, as a literal of the kernel. -/
def lf (x : Float) : B := litB (.f64 x.toBits)

/-- The number a binary64 result denotes, for the small integers and the specials the vectors check. -/
def numText (bits : UInt64) : String :=
  let f := Float.ofBits bits
  if f != f then "NaN"
  else if f == f.floor && f.abs < 1.0e15 then
    (if f < 0.0 then "-" else "") ++ toString f.abs.toUInt64.toNat
  else toString f

/-- Run a binary64 expression and show the number it gives, or the refusal or stuck state. -/
def run (b : B) : String :=
  match (runFast P 1000000 (.start b.run)).1 with
  | .value (.lit (.f64 bits)) => numText bits
  | .value _ => "non-number"
  | .failed m => "failed:" ++ m
  | .stuck w => "stuck:" ++ w
  | _ => "exhausted"


#guard run (call2 "js.lib.bitAnd" (lf 5.0) (lf 3.0)) == "1"
#guard run (call2 "js.lib.bitOr" (lf 5.0) (lf 3.0)) == "7"
#guard run (call2 "js.lib.bitXor" (lf 5.0) (lf 3.0)) == "6"
#guard run (call2 "js.lib.bitAnd" (lf (-2147483648.0)) (lf (-1.0))) == "-2147483648"
#guard run (call2 "js.lib.bitOr" (lf 2147483648.0) (lf 0.0)) == "-2147483648"
#guard run (call2 "js.lib.bitOr" (lf 4294967301.0) (lf 0.0)) == "5"
#guard run (call2 "js.lib.bitOr" (lf (-4294967297.0)) (lf 0.0)) == "-1"
#guard run (call2 "js.lib.bitOr" (lf 3.9) (lf 0.0)) == "3"
#guard run (call2 "js.lib.bitOr" (lf (-3.9)) (lf 0.0)) == "-3"
#guard run (call2 "js.lib.bitOr" (lf (0.0 / 0.0)) (lf 0.0)) == "0"
#guard run (call2 "js.lib.bitOr" (lf (1.0 / 0.0)) (lf 0.0)) == "0"
#guard run (call2 "js.lib.bitXor" (lf (-1.0 / 0.0)) (lf 0.0)) == "0"
#guard run (call2 "js.lib.shl" (lf 1.0) (lf 31.0)) == "-2147483648"
#guard run (call2 "js.lib.shl" (lf 1.0) (lf 32.0)) == "1"
#guard run (call2 "js.lib.shl" (lf 1.0) (lf 33.0)) == "2"
#guard run (call2 "js.lib.shl" (lf 1.0) (lf (-1.0))) == "-2147483648"
#guard run (call2 "js.lib.sar" (lf (-16.0)) (lf 2.0)) == "-4"
#guard run (call2 "js.lib.sar" (lf (-1.0)) (lf 0.0)) == "-1"
#guard run (call2 "js.lib.sar" (lf 2147483648.0) (lf 0.0)) == "-2147483648"
#guard run (call2 "js.lib.shr" (lf (-1.0)) (lf 0.0)) == "4294967295"
#guard run (call2 "js.lib.shr" (lf (-1.0)) (lf 1.0)) == "2147483647"
#guard run (call2 "js.lib.shr" (lf (-2.5)) (lf 0.0)) == "4294967294"
#guard run (call2 "js.lib.shr" (lf 4294967295.0) (lf 0.0)) == "4294967295"
#guard run (call2 "js.lib.shr" (lf 5.0) (lf 32.0)) == "5"
#guard run (call1 "js.lib.bitNot" (lf 5.0)) == "-6"
#guard run (call1 "js.lib.bitNot" (lf 0.0)) == "-1"
#guard run (call1 "js.lib.bitNot" (lf (-1.0))) == "0"
#guard run (call1 "js.lib.bitNot" (lf 2147483647.0)) == "-2147483648"

/-! ### Loose equality (`js.lib.looseEq`, IsLooselyEqual) -/

/-- Run a boolean expression and show the truth value. -/
def runB (b : B) : String :=
  match (runFast P 1000000 (.start b.run)).1 with
  | .value (.lit (.bool v)) => if v then "true" else "false"
  | .value _ => "non-bool"
  | .failed m => "failed:" ++ m
  | .stuck w => "stuck:" ++ w
  | _ => "exhausted"

def vnum (x : Float) : B := numVB (lf x)
def vstr (s : String) : B := strVB (strLit s)

#guard runB (call2 "js.lib.looseEq" (vnum 1.0) (vstr "1")) == "true"
#guard runB (call2 "js.lib.looseEq" (vnum 0.0) (vstr "")) == "true"
#guard runB (call2 "js.lib.looseEq" (vnum 0.0) (vstr "x")) == "false"
#guard runB (call2 "js.lib.looseEq" (vstr "10") (vnum 10.0)) == "true"
#guard runB (call2 "js.lib.looseEq" (exB undefV) (exB nullV)) == "true"
#guard runB (call2 "js.lib.looseEq" (exB nullV) (vnum 0.0)) == "false"
#guard runB (call2 "js.lib.looseEq" (exB undefV) (vstr "")) == "false"
#guard runB (call2 "js.lib.looseEq" (boolVB (litB (.bool true))) (vnum 1.0)) == "true"
#guard runB (call2 "js.lib.looseEq" (boolVB (litB (.bool false))) (vstr "0")) == "true"
#guard runB (call2 "js.lib.looseEq" (boolVB (litB (.bool true))) (vstr "1")) == "true"
#guard runB (call2 "js.lib.looseEq" (boolVB (litB (.bool true))) (exB nullV)) == "false"
#guard runB (call2 "js.lib.looseEq" (vnum (0.0 / 0.0)) (vnum (0.0 / 0.0))) == "false"
#guard runB (call2 "js.lib.looseEq" (vstr "a") (vstr "a")) == "true"
#guard runB (call2 "js.lib.looseEq" (vstr "a") (vstr "b")) == "false"

/-! ### Exponentiation (`js.lib.powExact`) -/

#guard run (call2 "js.lib.powExact" (lf 2.0) (lf 10.0)) == "1024"
#guard run (call2 "js.lib.powExact" (lf (0.0 / 0.0)) (lf 0.0)) == "1"
#guard run (call2 "js.lib.powExact" (lf (-2.0)) (lf 3.0)) == "-8"
#guard run (call2 "js.lib.powExact" (lf 7.0) (lf 1.0)) == "7"
#guard run (call2 "js.lib.powExact" (lf 2.0) (lf 49.0)) == "562949953421312"
#guard run (call2 "js.lib.powExact" (lf 2.0) (lf 53.0)) == "failed:js.refused.power-approximated"
#guard run (call2 "js.lib.powExact" (lf 1.5) (lf 2.0)) == "failed:js.refused.power-approximated"
#guard run (call2 "js.lib.powExact" (lf 2.0) (lf (-1.0))) == "failed:js.refused.power-approximated"

/-! ### BigInt operations (`js.lib.arithV`, the dynamic path of the arithmetic operators) -/

/-- The text of a byte string of ASCII characters (the even bytes of its UTF-16LE form). -/
def asciiOfBytes (b : ByteArray) : String :=
  String.ofList ((b.toList.zipIdx.filter fun p => p.2 % 2 == 0).map fun p => Char.ofNat p.1.toNat)

/-- Run a value expression and show it: a number, a BigInt (`n` suffix) or a thrown error (`throw(name:message)`). -/
def runV (b : B) : String :=
  match (runFast P 1000000 (.start b.run)).1 with
  | .value (.lit (.f64 bits)) => numText bits
  | .value (.con _ 3 [.lit (.f64 bits)]) => numText bits
  | .value (.con _ 9 [.con _ 8 [.lit (.bytes nm), .lit (.bytes msg)]]) => "throw(" ++ asciiOfBytes nm ++ ":" ++ asciiOfBytes msg ++ ")"
  | .value (.con _ 14 [.lit (.int i)]) => toString i ++ "n"
  | .value _ => "value"
  | .failed m => "failed:" ++ m
  | .stuck w => "stuck:" ++ w
  | _ => "exhausted"

def bigB (i : Int) : B := conB valueId 14 [litB (.int i)]

#guard runV (call3 "js.lib.arithV" (litB (.int 3)) (bigB 1) (bigB 0)) == "throw(RangeError:Division by zero)"
#guard runV (call3 "js.lib.arithV" (litB (.int 4)) (bigB 1) (bigB 0)) == "throw(RangeError:Division by zero)"
#guard runV (call3 "js.lib.arithV" (litB (.int 0)) (bigB 1) (vnum 1.0)) == "throw(TypeError:Cannot mix BigInt and other types, use explicit conversions)"
#guard runV (call3 "js.lib.arithV" (litB (.int 0)) (vnum 1.0) (bigB 1)) == "throw(TypeError:Cannot mix BigInt and other types, use explicit conversions)"
#guard runV (call3 "js.lib.arithV" (litB (.int 0)) (bigB 2) (bigB 3)) == "5n"
#guard runV (call3 "js.lib.arithV" (litB (.int 5)) (vnum 2.0) (vnum 10.0)) == "1024"
#guard runV (call3 "js.lib.arithV" (litB (.int 5)) (bigB 2) (bigB 10)) == "1024n"

/-! ### Array rest (`js.lib.arrRest`) -/

/-- The array `[1, 2]` as a value. -/
def arr12 : B := arrVB (arrPushB vTy (arrPushB vTy (arrEmptyB vTy) (vnum 1.0)) (vnum 2.0))

#guard runV (call1 "js.lib.arrLenNum" (call2 "js.lib.arrRest" arr12 (litB (.int 1)))) == "1"
#guard runV (call2 "js.lib.arrAt" (call2 "js.lib.arrRest" arr12 (litB (.int 1))) (lf 0.0)) == "2"
#guard runV (call1 "js.lib.arrLenNum" (call2 "js.lib.arrRest" arr12 (litB (.int 0)))) == "2"
#guard runV (call1 "js.lib.arrLenNum" (call2 "js.lib.arrRest" arr12 (litB (.int 5)))) == "0"

end TypeScriptPlugin.JsBitwiseVectors
