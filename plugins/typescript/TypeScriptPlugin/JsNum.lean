import Noema.Core.Num
import TypeScriptPlugin.Export
/-!
# Literal values of the JavaScript translation (WG-6576)

Two conversions the translation needs at its edge:

* `literalBits`: the binary64 bit pattern of a decimal numeric literal, correctly rounded (round to nearest, ties to
  even), as an engine reads the literal. Only normal binary64 values are produced; a literal outside that range is
  `none` (a named refusal at the translation, never a rounded guess).
* `unitsLE`: a JavaScript string (UTF-16 code units, lone surrogates kept) as the little-endian byte buffer the kernel
  holds it in (`Ty.bytes`, `docs/proposals/js-layer3-b.md` section 4.2).

The literal check is an agreement fact: the agreement run compares these bits with Node's own reading of every
literal the translated functions use (`plugins/typescript/agreement`).
-/
namespace TypeScriptPlugin.JsNum

open Noema TypeScriptPlugin.Export

/-- Settle the binary exponent `e2` so that `num / (den * 2^e2)` has a 53-bit quotient, then round it (ties to even).
Returns the 53-bit significand and the exponent of its least bit. Fuel bounds the adjustment (the start is within
two steps of the answer). -/
def settle : Nat → Nat → Nat → Int → Option (Nat × Int)
  | 0, _, _, _ => none
  | fuel + 1, num, den, e2 =>
    let n' := if e2 ≥ 0 then num else num * 2 ^ (-e2).toNat
    let d' := if e2 ≥ 0 then den * 2 ^ e2.toNat else den
    let q := n' / d'
    if q ≥ 2 ^ 53 then settle fuel num den (e2 + 1)
    else if q < 2 ^ 52 then settle fuel num den (e2 - 1)
    else
      let r := n' % d'
      let q' := if 2 * r > d' then q + 1
        else if 2 * r == d' && q % 2 == 1 then q + 1
        else q
      if q' == 2 ^ 53 then some (2 ^ 52, e2 + 1) else some (q', e2)

/-- The binary64 bits of `n * 10^k`, correctly rounded; `none` outside the normal range. -/
def decimalBits (n : Nat) (k : Int) : Option UInt64 :=
  if n == 0 then some 0
  else
    let num := if k ≥ 0 then n * 10 ^ k.toNat else n
    let den := if k ≥ 0 then 1 else 10 ^ (-k).toNat
    let e0 : Int := (Nat.log2 num : Int) - (Nat.log2 den : Int) - 52
    match settle 64 num den e0 with
    | none => none
    | some (q, e2) =>
      let biased : Int := e2 + 52 + 1023
      if biased < 1 || biased > 2046 then none
      else some (UInt64.ofNat (biased.toNat * 2 ^ 52 + (q - 2 ^ 52)))

/-- Split a decimal literal's text into its mantissa digits and their power of ten. The text is digits with an optional
fraction and an optional exponent (`e` or `E`, optional sign), with no sign and no separator. -/
def parseDecimal (text : String) : Option (Nat × Int) :=
  let s := text.replace "E" "e"
  let (mant, expPart) :=
    match s.splitOn "e" with
    | [m] => (m, "")
    | [m, e] => (m, e)
    | _ => ("?", "?")
  let (ip, fp) :=
    match mant.splitOn "." with
    | [i] => (i, "")
    | [i, f] => (i, f)
    | _ => ("?", "?")
  let digits := ip ++ fp
  if digits.isEmpty || !digits.all Char.isDigit then none
  else
    match digits.toNat? with
    | none => none
    | some n =>
      let e : Option Int :=
        if expPart.isEmpty then some 0
        else if expPart.startsWith "-" then (expPart.drop 1).toNat?.map (fun v => -(v : Int))
        else if expPart.startsWith "+" then (expPart.drop 1).toNat?.map (fun v => (v : Int))
        else expPart.toNat?.map (fun v => (v : Int))
      e.map (fun v => (n, v - (fp.length : Int)))

/-- The binary64 bits of a decimal numeric literal's text. -/
def literalBits (text : String) : Option UInt64 :=
  match parseDecimal text with
  | none => none
  | some (n, k) => decimalBits n k

/-- A JavaScript string as little-endian UTF-16 code units. -/
def unitsLE (u : JsStr) : ByteArray :=
  let bytes : Array UInt8 := u.foldl (fun (acc : Array UInt8) (c : UInt16) =>
    (acc.push (UInt8.ofNat (c.toNat % 256))).push (UInt8.ofNat (c.toNat / 256))) #[]
  ⟨bytes⟩

end TypeScriptPlugin.JsNum
