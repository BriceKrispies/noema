import TypeScriptPlugin.Export
import Noema.Core.Num
/-!
# Numbers and strings of JavaScript: the fixture (WG-6541)

The fixture `plugins/typescript/fixtures/numstr.txt` is the oracle's output (`fixtures/numstr.cjs`, pinned node
24.15.0): for each value, the binary64 bit pattern an engine holds for it, and for each string, its UTF-16 code units.

* `NUM <bits> <label>`: the bits are 16 lowercase hex digits; the label says the class the engine reports (`nan`,
  `inf+`, `inf-`, `zero+`, `zero-`, `fin+`, `fin-`). The check classifies the bits with the kernel's binary64 model
  (`Noema.FFmt.f64`, `Noema.Core.Num`) and requires the same class and the same sign.
* `STR <units> <hex>`: the code units, four lowercase hex digits each, lone surrogates included. The check decodes
  them with the export's own `u16` model and prints them back.

This is the JavaScript side of the exact mapping of numbers and strings (WG-6500 will hold the mapping for every
target). The fixture is its first instance: -0, infinities, NaN payloads, the rounding edge cases and lone
surrogates. A label that disagrees with the bits is refused, and `selfTest` proves the check can fail.
-/
namespace TypeScriptPlugin.NumStr

open Noema TypeScriptPlugin.Export

/-- The 64 bits of a binary64 from its 16 lowercase hex digits. -/
def bitsOfHex (s : String) : Option Nat :=
  if s.length != 16 then none
  else s.foldl (fun acc c => acc.bind fun n => (unhex c).map (fun d => n * 16 + d)) (some 0)

/-- Whether a label names the class the kernel's binary64 classification gives the bits. -/
def agrees (label : String) (bits : Nat) : Bool :=
  match label, FFmt.classify FFmt.f64 bits with
  | "nan", .nan => true
  | "inf+", .inf s => !s
  | "inf-", .inf s => s
  | "zero+", .zero s => !s
  | "zero-", .zero s => s
  | "fin+", .fin s _ _ => !s
  | "fin-", .fin s _ _ => s
  | _, _ => false

/-- The fixture's own self-test: the check accepts the right class and refuses a wrong sign or class. -/
def selfTest : Bool :=
  agrees "zero-" 0x8000000000000000 && agrees "fin-" 0xbff0000000000000 && agrees "nan" 0x7ff8000000000001 &&
  !agrees "fin+" 0x8000000000000001 && !agrees "zero+" 0x8000000000000000 && !agrees "inf+" 0x7ff8000000000000

/-- The result of checking a fixture text: the counts, or the first problem. -/
def check (text : String) : Except String (Nat × Nat) := do
  let mut nums := 0
  let mut strs := 0
  for line in text.splitOn "\n" do
    if line.isEmpty then continue
    match line.splitOn " " with
    | "NUM" :: hex :: label :: [] =>
      match bitsOfHex hex with
      | none => throw s!"NUM bits are not 16 lowercase hex digits: {hex}"
      | some bits =>
        if !agrees label bits then throw s!"NUM {hex} is not class {label}"
        nums := nums + 1
    | "STR" :: n :: hexParts =>
      let hex := " ".intercalate hexParts
      match parseU16 hex with
      | none => throw s!"STR is not canonical UTF-16 hex: {hex}"
      | some units =>
        if toString units.size != n then throw s!"STR declares {n} units, has {units.size}"
        if printU16 units != hex then throw s!"STR does not print back: {hex}"
        strs := strs + 1
    | _ => throw s!"unknown line: {line.take 40}"
  if !selfTest then throw "self-test failed"
  pure (nums, strs)

end TypeScriptPlugin.NumStr
