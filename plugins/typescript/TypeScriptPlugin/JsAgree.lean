import TypeScriptPlugin.JsCensus
import Noema.Core.Machine
/-!
# Per-function agreement with Node 24.15.0 (WG-6576)

A recorded case is one line: `id TAB key TAB argument TAB ...`, where `key` is the construct key of a translated
function and each argument is one `js.Value` written as `undef`, `null`, `bool:0`, `bool:1`, `num:<16 hex digits of the
binary64 bits>` or `str:<4 hex digits per UTF-16 unit>`. The expected output for a case is the same text the Node driver
(`plugins/typescript/agreement/driver.mjs`) prints for the same call, on a line `id TAB output`:

* `undef`, `null`, `bool:0`, `bool:1`;
* `num:<16 hex digits>` for a number (`num:nan` for any NaN, since NaN payloads are not observable in JavaScript);
* `str:<hex>` for a string; `fail:<name>` for a kernel failure (a runtime todo); `throw:...` for a JavaScript exception.

The run is the reference machine (`Noema.run`) on the translated definition applied to the arguments. Agreement means
the two texts are equal for every case. A disagreement is printed with the case, the expectation and the result.
-/
namespace TypeScriptPlugin.JsAgree

open Noema TypeScriptPlugin.JsLib TypeScriptPlugin.JsTranslate TypeScriptPlugin.JsCensus

/-- The string without its first `k` characters. -/
def dropStr (s : String) (k : Nat) : String := String.ofList (s.toList.drop k)

/-- The first `k` characters. -/
def takeStr (s : String) (k : Nat) : String := String.ofList (s.toList.take k)

/-- The string without trailing carriage returns, spaces and tabs. -/
def rtrimStr (s : String) : String :=
  String.ofList ((s.toList.reverse.dropWhile fun c => c == '' || c == ' ' || c == '	').reverse)

/-- A natural number in `width` lowercase hexadecimal digits. -/
def hexN (n : Nat) (width : Nat) : String :=
  let s := String.ofList (Nat.toDigits 16 n)
  String.ofList (List.replicate (width - s.length) '0') ++ s

def hexVal (c : Char) : Option Nat :=
  if '0' ≤ c && c ≤ '9' then some (c.toNat - 48)
  else if 'a' ≤ c && c ≤ 'f' then some (c.toNat - 87)
  else none

/-- The number a string of hexadecimal digits denotes (`none` on any other character or an empty string). -/
def parseHex (s : String) : Option Nat :=
  if s.isEmpty then none
  else s.foldl (fun (acc : Option Nat) (c : Char) => acc.bind fun n => (hexVal c).map fun d => n * 16 + d) (some 0)

/-- A string of hexadecimal digits as UTF-16 code units, four digits each. -/
def parseUnits (s : String) : Option (Array UInt16) :=
  if s.length % 4 != 0 then none
  else
    let groups := (List.range (s.length / 4)).map fun i => takeStr (dropStr s (4 * i)) 4
    groups.foldl (fun (acc : Option (Array UInt16)) (g : String) =>
      acc.bind fun a => (parseHex g).map fun v => a.push (UInt16.ofNat v)) (some #[])

/-- One argument of a case as a kernel expression of type `js.Value`. -/
def parseArg (s : String) : Option Expr :=
  if s == "undef" then some undefV
  else if s == "null" then some nullV
  else if s == "bool:1" then some (boolV (boolLit true))
  else if s == "bool:0" then some (boolV (boolLit false))
  else if s.startsWith "num:" then
    (parseHex (dropStr s 4)).bind fun v => if v < 2 ^ 64 && (dropStr s 4).length == 16 then some (numV (f64 (UInt64.ofNat v))) else none
  else if s.startsWith "str:" then
    (parseUnits (dropStr s 4)).map fun u => strV (.lit (.bytes (JsNum.unitsLE u)))
  else none

/-- The UTF-16 code units of a little-endian byte list. -/
def bytesUnits : List UInt8 → List Nat
  | a :: b :: rest => (a.toNat + 256 * b.toNat) :: bytesUnits rest
  | _ => []

/-- A `js.Value` in the textual form of the expectations. -/
def renderValue (v : Value) : String :=
  match v with
  | .con _ 0 _ => "undef"
  | .con _ 1 _ => "null"
  | .con _ 2 [.lit (.bool b)] => if b then "bool:1" else "bool:0"
  | .con _ 3 [.lit (.f64 bits)] =>
    if FFmt.f64.isNaN bits.toNat then "num:nan" else "num:" ++ hexN bits.toNat 16
  | .con _ 4 [.lit (.bytes b)] => "str:" ++ String.join ((bytesUnits b.toList).map fun u => hexN u 4)
  | _ => "?"

/-- The outcome of one call, in the textual form. -/
def renderOutcome (o : Outcome) : String :=
  match o with
  | .value v => renderValue v
  | .failed msg => "fail:" ++ msg
  | .stuck w => "stuck:" ++ w
  | .exhausted _ => "fuel"
  | .request op _ _ => "effect:" ++ op

/-- Run a translated function on the reference machine with the given arguments. -/
def runCall (P : Program) (key : String) (args : List Expr) : String :=
  let e := args.foldl Expr.app (Expr.ref (defId key) [])
  renderOutcome (Noema.run P 1000000 (Config.start e)).1

/-- One case: its id, its construct key and its arguments; `none` when an argument does not parse. -/
structure Case where
  id : String
  key : String
  args : List Expr
  raw : String

def parseCase (line : String) : Option Case :=
  match line.splitOn "\t" with
  | id :: key :: rest =>
    (rest.mapM parseArg).map fun args => { id := id, key := key, args := args, raw := line }
  | _ => none

/-- Agreement of the reference machine with the expectations: the count of agreeing cases and one line per disagreement. -/
def agreeAll (P : Program) (cases : List String) (expected : List (String × String)) : Nat × List String :=
  cases.foldl (fun (acc : Nat × List String) (line : String) =>
    match parseCase line with
    | none => (acc.1, acc.2 ++ [s!"UNPARSED {line}"])
    | some c =>
      let actual := runCall P c.key c.args
      match expected.find? (·.1 == c.id) with
      | none => (acc.1, acc.2 ++ [s!"MISSING {c.id} actual={actual}"])
      | some (_, want) =>
        if want == actual then (acc.1 + 1, acc.2)
        else (acc.1, acc.2 ++ [s!"DISAGREE {c.id} {c.key} expected={want} actual={actual}"]))
    (0, [])

/-- The expectations: `id TAB output` lines. -/
def parseExpected (text : String) : List (String × String) :=
  (text.splitOn "\n").filterMap fun (l : String) =>
    match (rtrimStr l).splitOn "\t" with
    | [id, out] => some (id, out)
    | _ => none

/-- The cases: nonempty lines, with a trailing carriage return removed. -/
def caseLines (text : String) : List String :=
  ((text.splitOn "\n").map rtrimStr).filter (!·.isEmpty)

/-- Literal values: `text TAB hex` lines from Node (`Number(text)`), checked against the translation's decimal reading. -/
def literalCheck (lines : List String) : Nat × List String :=
  lines.foldl (fun (acc : Nat × List String) (l : String) =>
    match (rtrimStr l).splitOn "\t" with
    | [text, hex] =>
      let mine := match JsNum.literalBits text with
        | some b => hexN b.toNat 16
        | none => "none"
      if mine == hex then (acc.1 + 1, acc.2)
      else (acc.1, acc.2 ++ [s!"LITERAL-DISAGREE {text} node={hex} translation={mine}"])
    | _ => (acc.1, acc.2 ++ [s!"UNPARSED {l}"]))
    (0, [])

end TypeScriptPlugin.JsAgree
