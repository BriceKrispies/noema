import NynSyntax.Codec
/-!
# The name-and-structure model (WG-6480)

An addition to the decoder pinned with the general-purpose coder: five more contexts and a mixer selector that know
the stream is a token sequence (one token per line, `Seed.lean`).  Names are predicted from the token prefix and the
previous token or name; structure from the statement's first token, the open bracket kind and the nesting depth.
The source of this file is what is charged to the seed that uses it.
-/
namespace NynSyntax.Model

open Codec

structure S where
  tok : UInt32 := 0
  len : Nat := 0
  first : UInt8 := 0
  p1 : UInt32 := 0
  p2 : UInt32 := 0
  name : UInt32 := 0
  head : UInt32 := 0
  stack : UInt64 := 0
  depth : Nat := 0

def mix (a b : UInt32) : UInt32 := ((a + 0x61C88647) * 0x2F0B4C27 + b) * 0x9E3779B1

def top (s : S) : UInt32 := (s.stack &&& 3).toUInt32

def update (s : S) (c : UInt8) : S :=
  if c == 0 then { s with tok := 0, len := 0, first := 0 }
  else if c == 10 then
    let isName := (s.first ≥ 65 && s.first ≤ 90) || (s.first ≥ 97 && s.first ≤ 122) || s.first == 95
    let one := s.len == 1
    let (stack, depth) :=
      if one && (s.first == 40) then ((s.stack <<< 2) ||| 1, s.depth + 1)
      else if one && (s.first == 91) then ((s.stack <<< 2) ||| 2, s.depth + 1)
      else if one && (s.first == 123) then ((s.stack <<< 2) ||| 3, s.depth + 1)
      else if one && (s.first == 41 || s.first == 93 || s.first == 125) && s.depth > 0 then (s.stack >>> 2, s.depth - 1)
      else (s.stack, s.depth)
    let head :=
      if one && (s.first == 59 || s.first == 123 || s.first == 125) then 0
      else if s.head == 0 then s.tok else s.head
    { tok := 0, len := 0, first := 0, p1 := s.tok, p2 := s.p1, name := if isName then s.tok else s.name, head,
      stack, depth }
  else
    { s with tok := mix s.tok c.toUInt32, len := s.len + 1, first := if s.len == 0 then c else s.first }

instance : Extra S where
  init := {}
  update := update
  ctx s := #[mix s.tok s.p1, mix (mix s.tok s.p1) s.p2, mix s.tok s.name, mix (mix s.tok s.head) (top s),
    mix (mix s.tok (top s)) (mix (UInt32.ofNat (min s.depth 7)) s.p1)]
  sel s :=
    let k := if s.len == 0 then 0
      else if (s.first ≥ 65 && s.first ≤ 90) || (s.first ≥ 97 && s.first ≤ 122) || s.first == 95 then 1
      else if s.first ≥ 48 && s.first ≤ 57 then 2
      else if s.first == 34 || s.first == 39 then 3 else 4
    k + 5 * (s.stack &&& 3).toNat + 20 * min s.depth 3

def params : Params := { nExtra := 5, useMatch := true }

end NynSyntax.Model
