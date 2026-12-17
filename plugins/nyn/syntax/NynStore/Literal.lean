import NynSyntax.Lex
import NynStore.Layout
/-!
# Decimal scalar literals and exact source coordinates for Nyn write-back (WG-7146)

Only complete tokens are eligible. In particular an immediate equal to the requested
value can also be a register number, an address, a folded expression or a comment.
-/
namespace NynStore.Literal
open NynSyntax

structure Scalar where
  ty : String
  size : Nat
  bits : Nat
  spelling : String

def Scalar.isFloat (s : Scalar) : Bool := s.ty == "f32" || s.ty == "f64"

private def digits (s : String) : Bool := !s.isEmpty && s.toList.all (fun c => '0' ≤ c && c ≤ '9')

/-- Positive decimal rational to IEEE bits, round-to-nearest with even ties.
The exponent is clamped below at the subnormal bin, never above at infinity. -/
def ieee (num den frac bias : Nat) : Except String Nat := do
  if num == 0 then return 0
  let exp := (num <<< bias).log2 - den.log2
  let exp := if (num <<< bias) < (den <<< exp) then exp - 1 else exp
  let e := max 1 exp
  if e > 2 * bias then throw "inverse.range: floating point overflow"
  let a := num <<< (bias + frac)
  let b := den <<< e
  let q := a / b
  let r := 2 * (a % b)
  let sig := if r > b || (r == b && q % 2 == 1) then q + 1 else q
  let bits := ((e - 1) <<< frac) + sig
  if bits == 0 || bits ≥ ((2 * bias + 1) <<< frac) then throw "inverse.range: underflow or overflow"
  return bits

/-- Spellings are restricted to a single unsigned token. A leading minus is a
separate Nyn operator, so editing across a sign is deliberately not implicit. -/
def parse (ty s : String) : Except String Scalar := do
  if s.length > 128 then throw "inverse.range: literal too long"
  let some size := Layout.primSize ty | throw s!"inverse.type: {ty}"
  if ty == "bool" then
    if s != "true" && s != "false" then throw "inverse.literal: expected true or false"
    return ⟨ty, size, if s == "true" then 1 else 0, s⟩
  if ty == "f32" || ty == "f64" then
    let [a,b] := s.splitOn "." | throw "inverse.literal: expected a decimal with a point"
    unless digits a && digits b do throw "inverse.literal: expected decimal digits"
    let n := (a ++ b).toNat?.getD 0
    let bits ← if size == 4 then ieee n (10 ^ b.length) 23 127 else ieee n (10 ^ b.length) 52 1023
    return ⟨ty, size, bits, s⟩
  unless ["i8","i16","i32","i64","isize","u8","u16","u32","u64","usize"].contains ty do
    throw s!"inverse.type: {ty}"
  unless digits s do throw "inverse.literal: expected a nonnegative integer"
  let n := s.toNat?.getD 0
  if n ≥ 2 ^ (size * 8 - (if ty.startsWith "i" then 1 else 0)) then throw s!"inverse.range: {s} in {ty}"
  return ⟨ty, size, n, s⟩

structure Site where
  path : String
  line : Nat
  col : Nat
  offset : Nat
  original : Scalar
  replacement : Scalar

/-- Coordinates in NMIR debug spans are 1-based byte positions. -/
def atToken (path : String) (source : ByteArray) (line col old : Nat) (v : Scalar) : Except String Site := do
  let mut l := 1
  let mut c := 1
  let mut off := 0
  for t in lex source do
    if l == line && c == col then
      let some s := String.fromUTF8? t.text | throw "inverse.encoding"
      let orig ← parse v.ty s
      unless orig.bits == old do throw "inverse.stale: token and instruction differ"
      return ⟨path, line, col, off, orig, v⟩
    for b in t.text do
      if b == 10 then l := l + 1; c := 1 else c := c + 1
    off := off + t.text.size
  throw s!"inverse.position: no literal token at {path}:{line}:{col}"

def splice (b : ByteArray) (off : Nat) (s : Site) : Except String ByteArray := do
  let old := s.original.spelling.toUTF8
  let stop := off + old.size
  unless (b.extract off stop).data == old.data do throw "inverse.stale: source literal"
  return b.extract 0 off ++ s.replacement.spelling.toUTF8 ++ b.extract stop b.size

def writeBits (b : ByteArray) (off : Nat) (v : Scalar) : ByteArray :=
  (List.range v.size).foldl (fun a i =>
    if h : off + i < a.size then a.set (off+i) (v.bits >>> (8*i)).toUInt8 h else a) b

end NynStore.Literal
