import Noema.Core.Machine
import Noema.Lib.Stdlib
import Lean.Data.Json
/-!
# `std.json.parse` against serde_json

`NoemaTests/fixtures/json/serde_json_corpus.json` is written by `tools/serde-json-corpus` (see `SOURCE.txt` beside
it): for every input of its corpus (valid documents, every kind of refusal, deep nesting at the recursion limit,
numbers at the `u64`/`i64`/`f64` limits, escapes and surrogates, control characters, a byte order mark, every ASCII
byte in four positions) the outcome of `serde_json::from_str::<serde_json::Value>` 1.0.154, rendered as one line. Each
input is parsed on the reference machine by `std.json.parse` and its outcome rendered the same way; the two lines must
be identical. The rendering (`ok <tree>` or `err <Display text>`) is described in the generator's source; a number is
shown as its class and value (`u64:N`, `i64:N`, `f64:<bits in hex>`), never as decimal float text.
-/
namespace NoemaTests.JsonCorpus

open Noema Noema.Stdlib Noema.Regex.Dsl

def hex2 (n : Nat) (w : Nat) : String :=
  let s := String.ofList (Nat.toDigits 16 n)
  String.ofList (List.replicate (w - s.length) '0') ++ s

def renderStr (s : String) : String :=
  "\"" ++ String.join (s.toList.map fun c =>
    if ' ' ≤ c && c ≤ '~' && c != '"' && c != '\\' then c.toString
    else "\\u{" ++ (String.ofList (Nat.toDigits 16 c.toNat)).toUpper ++ "}") ++ "\""

/-- The rendering of a `std.json.Value` (fuel bounds the depth). -/
def render : Nat → Value → Option String
  | 0, _ => none
  | n + 1, v => match v with
    | .con "std.json.Value" 0 [] => some "null"
    | .con "std.json.Value" 1 [.lit (.bool b)] => some (if b then "true" else "false")
    | .con "std.json.Value" 2 [.con "std.json.Number" k [.lit l, .lit (.str _)]] =>
      match k, l with
      | 0, .u64 u => some s!"u64:{u.toNat}"
      | 1, .i64 i => some s!"i64:{IntWidth.i64.toInt i.toNat}"
      | 2, .f64 f => some s!"f64:{hex2 f.toNat 16}"
      | _, _ => none
    | .con "std.json.Value" 3 [.lit (.str s)] => some (renderStr s)
    | .con "std.json.Value" 4 [.arr xs] => do
      let parts ← xs.toList.mapM (render n)
      pure ("[" ++ ",".intercalate parts ++ "]")
    | .con "std.json.Value" 5 [.con "std.Map" 0 [.arr es]] => do
      let parts ← es.toList.mapM fun e => match e with
        | .con _ 0 [.lit (.str k), x] => do pure (renderStr k ++ ":" ++ (← render n x))
        | _ => none
      pure ("{" ++ ",".intercalate parts ++ "}")
    | _ => none

/-- The rendered outcome of `std.json.parse input`. -/
def outcome (input : String) : String :=
  match (runFast program 200000000 (.start (callT "std.json.parse" [] [strB input]).run)).1 with
  | .value (.con "std.Result" 0 [v]) => match render 200 v with
    | some r => "ok " ++ r
    | none => "unrenderable " ++ v.fmt
  | .value (.con "std.Result" 1 [.con "std.json.Error" 0 [.con "std.json.ErrorCode" k [], .lit (.int l), .lit (.int c)]]) =>
    -- the message as `std.json.error_text` gives it (checked against this table in `Vectors.lean`)
    s!"err {((Noema.Stdlib.Json.codes[k]?).map (·.2)).getD "?"} at line {l} column {c}"
  | .value v => "unexpected " ++ v.fmt
  | .failed m => "failed " ++ m
  | _ => "no outcome"

def ofHex (h : String) : Option String :=
  let ds := h.toList.map fun c => if '0' ≤ c && c ≤ '9' then c.toNat - 48 else c.toNat - 87
  let rec go : List Nat → List UInt8 → List UInt8
    | a :: b :: rest, acc => go rest ((a * 16 + b).toUInt8 :: acc)
    | _, acc => acc.reverse
  String.fromUTF8? (ByteArray.mk (go ds []).toArray)

/-- Runs every case of the fixture; returns the number of cases. -/
def run (log : IO.Ref (Array String)) (path : System.FilePath) : IO Nat := do
  let txt ← IO.FS.readFile path
  match Lean.Json.parse txt with
  | .error e => log.modify (·.push s!"FAIL json corpus: {e}"); return 0
  | .ok j =>
    let cases := (j.getObjValAs? (Array Lean.Json) "cases").toOption.getD #[]
    if cases.isEmpty then log.modify (·.push "FAIL json corpus: no cases")
    for c in cases do
      let hex := (c.getObjValAs? String "input_hex").toOption.getD ""
      let want := (c.getObjValAs? String "expect").toOption.getD "?"
      match ofHex hex with
      | none => log.modify (·.push s!"FAIL json corpus {hex}: input is not UTF-8")
      | some input =>
        let got := outcome input
        if got != want then
          log.modify (·.push s!"FAIL json corpus {hex}: std.json.parse gives `{got}`, serde_json `{want}`")
    return cases.size

end NoemaTests.JsonCorpus
