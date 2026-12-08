import Noema.Query.Index
import Std.Data.HashSet
/-!
# Linking constructs down to layer 1 (WG-6596)

The general step every dialect without an item-cut syntax model needs: given a construct's span in a file and the file's
stored tree, write the `l2.Link` entry the contract asks for.  `how` is `1` (exact) when a node of the tree starts at the
span's start, `3` (contained) when none does but the file holds the span; a construct with no span, or whose file is not
in the store, is `Unlinked` with the contract's named reason (`no-span`, `no-file`).

Positions are lines and columns from 1, columns counted in bytes of the file as stored (the front ends of the dialects
that use this report columns of the same text; a line with non-ASCII text before the construct would differ and is
linked `3`).  Pure.
-/
namespace Noema.Query
open Noema Noema.Layer1 Noema.Layer2

/-- The start `(line, column)` of every token and branch of a tree, in source order. -/
def treeStarts (t : Tree) : Std.HashSet (Nat × Nat) := Id.run do
  let mut s : Std.HashSet (Nat × Nat) := {}
  let mut line := 1
  let mut col := 1
  for it in t.items do
    match it.form with
    | .token | .branch | .missing => s := s.insert (line, col)
    | _ => pure ()
    for b in it.text.data do
      if b == 10 then
        line := line + 1
        col := 1
      else col := col + 1
  return s

/-- The starts of the stored file `id`, when it is a tree without regions or refs. -/
def fileStarts (fetch : ObjId → Option DataVal) (id : ObjId) : Option (Std.HashSet (Nat × Nat)) :=
  (fetch id).bind fun d => (dataToTree d).map treeStarts

/-- The link entry of a construct whose span is `(sl, sc, el, ec)` in `path`. -/
def linkDown (fileId : ObjId) (starts : Option (Std.HashSet (Nat × Nat))) (sl sc el ec : Nat) : Down :=
  if sl == 0 then .unlinked "no-span"
  else
    match starts with
    | none => .unlinked "no-file"
    | some s => .node fileId (if s.contains (sl, sc) then 1 else 3) sl sc el ec

/-- A construct to be written: its object, and where its span lies. -/
structure Spec where
  dialect : String
  kind : String
  key : String
  objId : ObjId
  typeId : TypeId
  value : DataVal
  path : String
  sl : Nat
  sc : Nat
  el : Nat
  ec : Nat

/-- The objects of a list of constructs: each construct's object and its `l2.link`.  `fetch` reads layer 1 and `fileOf`
names the file object of a path. -/
def Spec.objects (fetch : ObjId → Option DataVal) (fileOf : String → ObjId) (specs : List Spec) : List (ObjId × SemObject) := Id.run do
  let mut cache : Std.HashMap String (Option (Std.HashSet (Nat × Nat))) := {}
  let mut out : List (ObjId × SemObject) := []
  for s in specs do
    let fid := fileOf s.path
    let starts ← match cache.get? s.path with
      | some st => pure st
      | none =>
        -- a stored file that is no tree (kept as bytes) holds the span but no node starts it: linked as contained
        let st := match fileStarts fetch fid with
          | some t => some t
          | none => if (fetch fid).isSome then some {} else none
        cache := cache.insert s.path st
        pure st
    let l : Link := ⟨s.dialect, s.kind, s.key, [linkDown fid starts s.sl s.sc s.el s.ec]⟩
    out := out ++ [(s.objId, .value ⟨.adt s.typeId [], s.value⟩), l.object]
  return out

end Noema.Query

namespace Noema.Query
open Noema Noema.Layer1

/-- A leaf of a stored tree: the text of a token with its kind name and its span (lines and columns from 1, bytes). -/
structure Tok where
  kind : String
  text : String
  sl : Nat
  sc : Nat
  el : Nat
  ec : Nat
  deriving Repr, Inhabited

/-- The tokens of a tree in source order (gaps and comments are skipped); `kinds` is the grammar's kind table. -/
def treeTokens (kinds : Array String) (t : Tree) : Array Tok := Id.run do
  let mut out : Array Tok := #[]
  let mut line := 1
  let mut col := 1
  for it in t.items do
    let (sl, sc) := (line, col)
    for b in it.text.data do
      if b == 10 then
        line := line + 1
        col := 1
      else col := col + 1
    match it.form with
    | .token => out := out.push ⟨kinds.getD it.kind "", (String.fromUTF8? it.text).getD "", sl, sc, line, col⟩
    | _ => pure ()
  return out

end Noema.Query
