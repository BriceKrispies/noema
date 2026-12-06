import Noema.Lib.Text
/-!
# `Codegen.Text`: text building for emitters (target-neutral layer)

Compiled as ordinary Lean (the probe and the speed measurements run these definitions directly).
The rope itself is `Noema.Lib.Text` (WG-6260); this module keeps the `Codegen` printer API.

A `Text` is a rope: building one is O(1) per piece and never copies.  Text is turned into a
string once, at the end.

`render` is the byte-buffer renderer of `Noema.Lib.Text` (WG-6260): one buffer of the output's
size, every byte written once, O(bytes + leaves).  It converts this rope to that one and renders
it.  Two older renderers are kept to measure the difference:

* `renderPairwise` collects the leaves and joins them pairwise in rounds (`joinRounds`), so every
  byte is copied O(log leaves) times;
* `renderLinear` appends leaf by leaf, which is O(bytes x leaves) unless the backend appends in
  place.

This module is not in the `noema-ingest` subset yet: the byte buffer of `render` (`bytes`) has no
ingest translation.  Subset rules still hold for the rest: no `Char`, no `Array`, no type classes,
no `s!`.
-/
namespace Codegen

inductive Text where
  | nil : Text
  | str : String → Text
  | cat : Text → Text → Text

namespace Text

def ofNat (n : Nat) : Text := .str (Nat.repr n)

/-- `a ++ b` for ropes. -/
def app (a b : Text) : Text := .cat a b

/-- Concatenate a list of texts. -/
def join : List Text → Text
  | [] => .nil
  | t :: ts => .cat t (join ts)

/-- Concatenate, with `sep` between consecutive elements. -/
def sepBy (sep : Text) : List Text → Text
  | [] => .nil
  | t :: ts =>
    match ts with
    | [] => t
    | _ :: _ => .cat t (.cat sep (sepBy sep ts))

/-- The leaves of a rope, in order, consed onto `acc`. -/
def leaves : Text → List String → List String
  | .nil, acc => acc
  | .str s, acc => s :: acc
  | .cat a b, acc => leaves a (leaves b acc)

/-- One round of pairwise joining. -/
def pairUp : List String → List String
  | [] => []
  | a :: rest =>
    match rest with
    | [] => [a]
    | b :: rest2 => String.append a b :: pairUp rest2

/-- Left-to-right append of a list of strings. -/
def appendAll : List String → String → String
  | [], acc => acc
  | s :: ss, acc => appendAll ss (String.append acc s)

/-- Pairwise rounds; `fuel` rounds join up to `2^fuel` leaves (64 is never reached). -/
def joinRounds : Nat → List String → String
  | 0, xs => appendAll xs ""
  | n + 1, xs =>
    match xs with
    | [] => ""
    | x :: rest =>
      match rest with
      | [] => x
      | _ :: _ => joinRounds n (pairUp xs)

/-- The rope of `Noema.Lib.Text` with the same leaves. -/
def toLib : Text → Noema.Lib.Text
  | .nil => .nil
  | .str s => .str s
  | .cat a b => .cat (toLib a) (toLib b)

/-- Text to string by the byte-buffer renderer: O(bytes + leaves) (`Noema.Lib.Text.render`). -/
def render (t : Text) : String := Noema.Lib.Text.render (toLib t)

/-- Text to string, O(bytes x log leaves) copying with `strAppend`. -/
def renderPairwise (t : Text) : String := joinRounds 64 (leaves t [])

/-- Text to string by appending leaf after leaf (quadratic without in-place append). -/
def renderLinear (t : Text) : String := appendAll (leaves t []) ""

/-- Number of leaves (a size measure that does not build the string). -/
def leafCount : Text → Nat
  | .nil => 0
  | .str _ => 1
  | .cat a b => leafCount a + leafCount b

/-- Total length in characters, without building the string. -/
def length : Text → Nat
  | .nil => 0
  | .str s => String.length s
  | .cat a b => length a + length b

end Text
end Codegen
