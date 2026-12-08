import Noema.Query.Model
import Std.Data.HashMap
/-!
# The index a query reads (WG-6596)

Built from the entries of one snapshot and nothing else: the layer-2 constructs (through their `l2.link` objects: name,
kind and the layer-1 node with its span), the files of layer 1, and the `q.Fact` objects.  Pure.
-/
namespace Noema.Query
open Noema Noema.Layer1 Noema.Layer2

/-- A construct as a query sees it: its name `<dialect>:<key>`, kind, and where its first layer-1 node lies. -/
structure Construct where
  name : String
  dialect : String
  kind : String
  key : String
  /-- the file path of the first layer-1 node, empty when the construct is unlinked -/
  file : String
  how : Nat
  sl : Nat
  sc : Nat
  el : Nat
  ec : Nat
  /-- the named reason when the construct has no layer-1 node, else empty -/
  reason : String
  deriving Repr, Inhabited

structure Index where
  constructs : Array Construct := #[]
  byName : Std.HashMap String Nat := {}
  facts : Array Fact := #[]
  files : Array String := #[]

/-- The path of a `syn.file:<repo>:<path>` id, or of a `syn.raw:` one (a file kept as bytes: its tree has parse errors). -/
def pathOfFileId (id : String) : Option String :=
  let rest := if id.startsWith "syn.file:" then some (id.drop 9).toString
    else if id.startsWith "syn.raw:" then some (id.drop 8).toString else none
  match rest with
  | none => none
  | some r =>
    match r.splitOn ":" with
    | _ :: t :: ts => some (":".intercalate (t :: ts))
    | _ => none

/-- The file path of a layer-1 node id: a file's own path, or the longest file path an item's key starts with. -/
def pathOfItem (files : Array String) (item : String) : Option String :=
  match pathOfFileId item with
  | some p => some p
  | none =>
    if !item.startsWith "syn.item:" then none else
      match (item.drop 9).toString.splitOn ":" with
      | _ :: t :: ts =>
        let rest := ":".intercalate (t :: ts)
        files.foldl (fun best p =>
          if (rest == p || rest.startsWith (p ++ "/")) && p.length > (best.map String.length).getD 0 then some p else best) none
      | _ => none

def constructOfLink (files : Array String) (l : Link) : Construct :=
  let base : Construct := ⟨l.dialect ++ ":" ++ l.key, l.dialect, l.kind, l.key, "", 0, 0, 0, 0, 0, ""⟩
  match l.down.findSome? fun d => match d with | .node i h a b c e => some (i, h, a, b, c, e) | _ => none with
  | some (i, h, a, b, c, e) =>
    match pathOfItem files i with
    | some p => { base with file := p, how := h, sl := a, sc := b, el := c, ec := e }
    | none => { base with reason := "layer-1 node " ++ i ++ " is not a file of the store" }
  | none =>
    let why := (l.down.findSome? fun d => match d with | .unlinked r => some r | _ => none).getD "no entry"
    { base with reason := why }

/-- The index of a snapshot's entries. -/
def Index.ofEntries (es : List (ObjId × SemObject)) : Index := Id.run do
  let files : Array String := (es.filterMap fun (id, _) => pathOfFileId id).toArray
  let mut cs : Array Construct := #[]
  let mut byN : Std.HashMap String Nat := {}
  let mut fs : Array Fact := #[]
  for (id, o) in es do
    match o with
    | .value vd =>
      if id.startsWith "l2.link:" then
        match Link.ofD vd.val with
        | some l =>
          let c := constructOfLink files l
          byN := byN.insert c.name cs.size
          cs := cs.push c
        | none => pure ()
      else if isFactId id then
        match Fact.ofD vd.val with
        | some f => fs := fs.push f
        | none => pure ()
    | _ => pure ()
  return { constructs := cs, byName := byN, facts := fs, files := files }

def Index.get? (ix : Index) (name : String) : Option Construct :=
  (ix.byName.get? name).bind fun i => ix.constructs[i]?

end Noema.Query
