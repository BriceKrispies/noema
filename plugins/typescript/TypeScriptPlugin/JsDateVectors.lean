import Std.Data.HashMap
import TypeScriptPlugin.JsDate
import Noema.Core.Machine
import Noema.Core.Check
/-!
# Test vectors of `Date` (WG-6651)

Each `#guard` runs a Date definition of `TypeScriptPlugin.JsDate` on the reference machine at plugin build time. The
expected values are worked from the calendar (1970-01-01 is a Thursday; 2000-02-29 is a Tuesday) and from ECMA-262 21.4.1.
The Node answers for the same programs are recorded in `plugins/typescript/fixtures/date`.
-/
namespace TypeScriptPlugin.JsDateVectors

open Noema TypeScriptPlugin.JsLib TypeScriptPlugin.JsBuild TypeScriptPlugin.JsLibStd TypeScriptPlugin.JsHeap TypeScriptPlugin.JsDate

/-- The program: the value types and the library definitions the Date vectors call. -/
def P : Program :=
  let m : Std.HashMap DefId DefDecl :=
    (JsLib.defs ++ JsLibStd.defs ++ JsDate.defs).foldl (fun acc p => acc.insert p.1 p.2) {}
  { type? := fun ty =>
      if ty == valueId then some valueDecl else if ty == propId then some propDecl
      else (JsHeap.types.find? (·.1 == ty)).map (·.2)
    eff? := fun _ => none
    def? := fun d => m.get? d }

#guard JsDate.defs.all fun p => (Noema.Check.infer P [] [] p.2.body).toOption.any (fun τ => Ty.beq τ p.2.ty)

/-- A binary64 literal from a Lean `Float`. -/
def lf (x : Float) : B := litB (.f64 x.toBits)

/-- A call of a definition on binary64 literals. -/
def c7 (d : DefId) (xs : List Float) : B := callN d (xs.map lf)

/-- The number a binary64 result denotes (integers and specials). -/
def numText (bits : UInt64) : String :=
  let f := Float.ofBits bits
  if f != f then "NaN"
  else if f == f.floor && f.abs < 1.0e17 then
    (if f < 0.0 then "-" else "") ++ toString f.abs.toUInt64.toNat
  else toString f

/-- The text of a UTF-16LE byte string. -/
def textOf (ba : ByteArray) : String :=
  let rec pairs : List UInt8 → List Char
    | a :: b :: rest => Char.ofNat (a.toNat + 256 * b.toNat) :: pairs rest
    | _ => []
  String.ofList (pairs ba.toList)

/-- Run a binary64 expression and show the number, or the refusal or stuck state. -/
def runN (b : B) : String :=
  match (runFast P 1000000 (.start b.run)).1 with
  | .value (.lit (.f64 bits)) => numText bits
  | .value _ => "non-number"
  | .failed m => "failed:" ++ m
  | .stuck w => "stuck:" ++ w
  | _ => "exhausted"

/-- Run a bytes expression and show the text. -/
def runS (b : B) : String :=
  match (runFast P 1000000 (.start b.run)).1 with
  | .value (.lit (.bytes ba)) => textOf ba
  | .value _ => "non-text"
  | .failed m => "failed:" ++ m
  | .stuck w => "stuck:" ++ w
  | _ => "exhausted"

/-- The time of the seconds-precision components, as the constructor's TimeClip of MakeDate. -/
def nanF : Float := 0.0 / 0.0

-- Calendar: the epoch and the weekday
#guard runN (call1 "js.date.getYear" (lf 0.0)) == "1970"
#guard runN (call1 "js.date.getMonth" (lf 0.0)) == "0"
#guard runN (call1 "js.date.getDate" (lf 0.0)) == "1"
#guard runN (call1 "js.date.getDay" (lf 0.0)) == "4"
#guard runN (call1 "js.date.getHours" (lf 0.0)) == "0"
-- 2000-02-29T00:00:00Z is 951782400000 ms: a Tuesday, the leap day
#guard runN (call1 "js.date.getYear" (lf 951782400000.0)) == "2000"
#guard runN (call1 "js.date.getMonth" (lf 951782400000.0)) == "1"
#guard runN (call1 "js.date.getDate" (lf 951782400000.0)) == "29"
#guard runN (call1 "js.date.getDay" (lf 951782400000.0)) == "2"
-- 2026-12-09T10:00:00.123Z is 1796810400123 ms: a Wednesday
#guard runN (call1 "js.date.getYear" (lf 1796810400123.0)) == "2026"
#guard runN (call1 "js.date.getMonth" (lf 1796810400123.0)) == "11"
#guard runN (call1 "js.date.getDate" (lf 1796810400123.0)) == "9"
#guard runN (call1 "js.date.getDay" (lf 1796810400123.0)) == "3"
#guard runN (call1 "js.date.getHours" (lf 1796810400123.0)) == "10"
#guard runN (call1 "js.date.getMilliseconds" (lf 1796810400123.0)) == "123"
-- one millisecond before the epoch: 1969-12-31T23:59:59.999Z
#guard runN (call1 "js.date.getYear" (lf (-1.0))) == "1969"
#guard runN (call1 "js.date.getMonth" (lf (-1.0))) == "11"
#guard runN (call1 "js.date.getDate" (lf (-1.0))) == "31"
#guard runN (call1 "js.date.getHours" (lf (-1.0))) == "23"
#guard runN (call1 "js.date.getMinutes" (lf (-1.0))) == "59"
#guard runN (call1 "js.date.getSeconds" (lf (-1.0))) == "59"
#guard runN (call1 "js.date.getMilliseconds" (lf (-1.0))) == "999"

-- TimeClip: the limits and NaN
#guard runN (call1 "js.date.clip" (lf 8640000000000000.0)) == "8640000000000000"
#guard runN (call1 "js.date.clip" (lf 8640000000000001.0)) == "NaN"
#guard runN (call1 "js.date.clip" (lf (-8640000000000000.0))) == "-8640000000000000"
#guard runN (call1 "js.date.clip" (lf (-8640000000000001.0))) == "NaN"
#guard runN (call1 "js.date.clip" (lf 1.5)) == "1"
#guard runN (call1 "js.date.clip" (lf (-1.5))) == "-1"
#guard runN (call1 "js.date.clip" (lf (-0.0))) == "0"

-- Overflow normalisation: month 13 of 2020 is February 2021; day 0 of March 2020 is the last day of February
#guard runN (call1 "js.date.getYear" (c7 "js.date.build7" [2020.0, 13.0, 1.0, 0.0, 0.0, 0.0, 0.0])) == "2021"
#guard runN (call1 "js.date.getMonth" (c7 "js.date.build7" [2020.0, 13.0, 1.0, 0.0, 0.0, 0.0, 0.0])) == "1"
#guard runN (call1 "js.date.getDate" (c7 "js.date.build7" [2020.0, 2.0, 0.0, 0.0, 0.0, 0.0, 0.0])) == "29"
#guard runN (call1 "js.date.getDate" (c7 "js.date.build7" [2020.0, 2.0, 0.0, 0.0, 0.0, 0.0, 0.0])) == "29"
#guard runN (call1 "js.date.getHours" (c7 "js.date.build7" [1970.0, 0.0, 1.0, 25.0, 0.0, 0.0, 0.0])) == "1"
#guard runN (call1 "js.date.getDate" (c7 "js.date.build7" [1970.0, 0.0, 1.0, 25.0, 0.0, 0.0, 0.0])) == "2"

-- Two-digit years map to 1900 to 1999 in the constructor only
#guard runN (call1 "js.date.getYear" (c7 "js.date.ctor7" [99.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0])) == "1999"
#guard runN (call1 "js.date.getYear" (c7 "js.date.ctor7" [100.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0])) == "100"
#guard runN (call1 "js.date.getYear" (c7 "js.date.build7" [99.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0])) == "99"

-- Invalid components: NaN propagates through the getters
#guard runN (call1 "js.date.getYear" (c7 "js.date.build7" [nanF, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0])) == "NaN"
#guard runN (call1 "js.date.getYear" (lf nanF)) == "NaN"

-- ISO parse: a date-only form is UTC; a date-time form without a zone is local, which is UTC here
#guard runN (call1 "js.date.parseIso" (codesB ("2026-12-09".toList.map Char.toNat))) == "1796774400000"
#guard runN (call1 "js.date.parseIso" (codesB ("2026-12-09T10:00Z".toList.map Char.toNat))) == "1796810400000"
#guard runN (call1 "js.date.parseIso" (codesB ("2026-12-09T10:00:00.123Z".toList.map Char.toNat))) == "1796810400123"
#guard runN (call1 "js.date.parseIso" (codesB ("2026-12-09T10:00:00.123".toList.map Char.toNat))) == "1796810400123"
#guard runN (call1 "js.date.parseIso" (codesB ("2026-12-09T10:00+05:30".toList.map Char.toNat))) == "1796790600000"
#guard runN (call1 "js.date.parseIso" (codesB ("2026-12".toList.map Char.toNat))) == "1796083200000"
#guard runN (call1 "js.date.parseIso" (codesB ("2026".toList.map Char.toNat))) == "1767225600000"
-- Blank input and out-of-range fields are invalid. Ambiguous formats stay refused (D20).
#guard runN (call1 "js.date.parseIso" emptyBytes) == "NaN"
#guard runN (call1 "js.date.parseIso" (codesB [9, 32, 10])) == "NaN"
#guard runN (call1 "js.date.parseIso" (codesB ("2026-13-01".toList.map Char.toNat))) == "NaN"
#guard runN (call1 "js.date.parseIso" (codesB ("2026/12/09".toList.map Char.toNat))) == "failed:js.refused.date-parse-non-iso"
