import Noema.Layer1.Model
/-!
# Queries over stored layer-1 objects (WG-6475)

Pure queries that answer from stored `syn.File` and `syn.Item` values, the same for every language: the files and
items of a head revision, and how many nodes of a kind a file has.  A kind is named, not numbered: the name is
resolved in the grammar's kind table (`syn.kinds:<grammar>`), never in code.
-/
namespace Noema.Layer1

/-- A listed file. -/
structure FileRow where
  id : ObjId
  grammar : String
  pin : String
  length : Nat
  source : ObjId
  unit : String

/-- A listed item. -/
structure ItemRow where
  id : ObjId
  grammar : String
  kind : String
  name : String
  size : Nat

/-- The listing row of a stored value when its object id names a file. -/
def fileRow? (id : ObjId) (d : DataVal) : Option FileRow :=
  if !id.startsWith "syn.file:" then none else do
    let fi ← fileInfo? d
    some ⟨id, fi.head.grammar, fi.head.pin, fi.head.length, fi.head.source, fi.head.unit⟩

/-- Item size in source bytes, `none` when a node cannot be printed without its refs (nested items). -/
def nodesText (fuel : Nat) (ds : List DataVal) : Nat :=
  ds.foldl (fun n d => match printNode (fun _ => none) fuel d ByteArray.empty with
    | .ok b => n + b.size
    | .error _ => n) 0

def itemRow? (id : ObjId) (d : DataVal) : Option ItemRow :=
  if !id.startsWith "syn.item:" then none else do
    let it ← itemInfo? d
    some ⟨id, it.grammar, it.kind, it.name, nodesText 100000 it.leading + nodesText 100000 it.core + it.trailing.size⟩

/-- How many nodes with kind code `code` a node and its descendants hold (refs are not followed). -/
def countKind (code : Nat) : Nat → DataVal → Nat → Nat
  | 0, _, n => n
  | f + 1, d, n =>
    match d with
    | .con _ 3 [kd, kids] =>
      let n := if natOf? kd == some code then n + 1 else n
      match nodesList (f + 1) kids [] with
      | some cs => cs.foldl (fun a c => countKind code f c a) n
      | none => n
    | .con _ 0 [kd, _] => if natOf? kd == some code then n + 1 else n
    | _ => n

/-- The root of a file value, for `countKind`. -/
def fileRoot? (d : DataVal) : Option DataVal := (fileInfo? d).map (·.root)

end Noema.Layer1
