import Noema.Layer1.Model
/-!
# Rust queries over layer-1 syntax trees (WG-6419, WG-6475)

A Rust file's lossless tree is held in the shared layer-1 model (`Noema.Layer1`, `syn.File` values of grammar
`rust`; the exporter is `plugins/syntax/exporter`).  This module keeps what is Rust's own: finding the `impl Trait
for Type` items of a stored tree by the names of the grammar's kinds.  Everything here is pure.
-/
namespace RustStore
open Noema Noema.Layer1

/-- The text of a subtree: the concatenation of its leaves. -/
def textOf : Nat → DataVal → ByteArray → ByteArray
  | 0, _, o => o
  | f + 1, d, o =>
    match d with
    | .con _ 0 [_, .lit (.bytes b)] => o ++ b
    | .con _ 1 [.lit (.bytes b)] => o ++ b
    | .con _ 3 [_, kids] =>
      match nodesList (f + 1) kids [] with
      | some cs => cs.foldl (fun acc c => textOf f c acc) o
      | none => o
    | _ => o

/-- `Display` from `fmt::Display`, `From<A>` or `std::convert::From<A>`: the last path segment before the
generic arguments. -/
def baseName (s : String) : String :=
  let noGen := (s.splitOn "<").headD s
  ((noGen.splitOn "::").getLast?.getD noGen).trimAscii.toString

def utf8 (b : ByteArray) : String := (String.fromUTF8? b).getD ""

/-- A leaf's kind code when it is a token. -/
def tokenKind? : DataVal → Option Nat
  | .con t 0 [kd, _] => if t == tNode then natOf? kd else none
  | _ => none

/-- An `impl Trait for Type` found in a file: byte offset, the trait as written, the type as written. -/
structure ImplHit where
  offset : Nat
  trait : String
  selfTy : String

/-- Every `impl <trait> for <type>` of the file whose trait's base name is `trait`.  `name` maps a kind code
to its grammar name (the store's `rust.kinds`).  The impl's children are `impl`, optional generics, the trait,
`for`, the type, optional `where`, the body: the trait is the child before the `for` token. -/
def implsOf (name : Nat → String) (trait : String) (file : DataVal) : List ImplHit :=
  match fileInfo? file with
  | some fi => (go (file.size + 1) fi.root 0 #[]).2.toList
  | none => []
where
  go : Nat → DataVal → Nat → Array ImplHit → Nat × Array ImplHit
    | 0, _, off, acc => (off, acc)
    | f + 1, d, off, acc =>
      match d with
      | .con _ 0 [_, .lit (.bytes b)] => (off + b.size, acc)
      | .con _ 1 [.lit (.bytes b)] => (off + b.size, acc)
      | .con _ 3 [kd, kids] =>
        match natOf? kd, nodesList (f + 1) kids [] with
        | some k, some cs =>
          let real := cs.filter fun c => match c with | .con _ 1 _ => false | _ => true
          let hits :=
            if name k == "impl_item" then
              match real.findIdx? (fun c => (tokenKind? c).map name == some "for") with
              | some i =>
                match real[i - 1]?, real[i + 1]? with
                | some tr, some ty =>
                  let trText := utf8 (textOf (f + 1) tr ByteArray.empty)
                  if i > 0 && baseName trText == trait then
                    #[{ offset := off, trait := trText, selfTy := utf8 (textOf (f + 1) ty ByteArray.empty) }]
                  else #[]
                | _, _ => #[]
              | none => #[]
            else #[]
          cs.foldl (fun (o, a) c => go f c o a) (off, acc ++ hits)
        | _, _ => (off, acc)
      | _ => (off, acc)

end RustStore
