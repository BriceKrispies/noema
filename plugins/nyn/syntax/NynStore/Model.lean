import Noema.Layer1.Model
import NynSyntax.Keys
/-!
# Nyn syntax as layer-1 objects (WG-6469, WG-6475)

A nyn file is held in the shared layer-1 model (`Noema.Layer1`): one `syn.Item` per top-level item and one
`syn.File` skeleton per file, tokens as `syn.Node` values (a lexer token is a `Token`, a bracket group a `Branch`).

```
syn.Item  = Item "nyn" kind name attached core trailing       -- the item's comments, tokens and rest of its line
syn.File  = File "nyn" pin 0 kindCount 0 length source module root
            root = Branch 0 [Gap | Ref item-id, ...]           -- the file's layout between its items, and the items
syn.Names                                                       -- `syn.kinds:nyn`: token kind code -> name
syn.Config                                                      -- a non-nyn input (nyn.package)
```

* `syn.item:<repo>:<module>#<name>` is one item (`Keys.lean`): a function, a struct, an import, ...  Its value
  holds the comments attached to it, its tokens and the rest of its last line.  Its id is a function of the item's
  own text and its key, so editing another item, or moving the item, changes nothing about it.
* `syn.file:<repo>:<path>` is the file's skeleton: the module it declares (the `unit`) and the file's layout, a
  `Gap` of the bytes between items (blank lines, detached comments) and one `Ref` per item, in order.  Printing the
  file is the concatenation of the gaps and, for each `Ref`, the item's attached, core and trailing bytes.
* `syn.config:<repo>:<path>` holds a package file.
-/
namespace NynStore
open Noema NynSyntax

/-- The grammar tag and pin of nyn files in the shared model. -/
def grammar : String := "nyn"
def pin : String := "NynSyntax.Lex (WG-6469)"

def typeObjects : List (ObjId × SemObject) := Layer1.typeObjects
def namesTy : Ty := Layer1.namesTy
def namesD : List String → DataVal := Layer1.namesD
def natD : Nat → DataVal := Layer1.natD

def itemId (repo key : String) : ObjId := Layer1.itemId repo key
def fileId (repo path : String) : ObjId := Layer1.fileId repo path
def kindsId : ObjId := Layer1.kindsId grammar

/-! ## To values -/

mutual
def nodeD : Node → DataVal
  | .leaf k t => Layer1.tokenD k t
  | .branch k ks => Layer1.branchD k (nodesD ks)
def nodesD : Nodes → DataVal
  | .nil => Layer1.nilD
  | .cons h t => Layer1.consD (nodeD h) (nodesD t)
end

def utf8 (b : ByteArray) : String := (String.fromUTF8? b).getD ""

def itemD (it : ItemSlice) : DataVal :=
  .con Layer1.tItem 0 [.lit (.str grammar), .lit (.str it.kind), .lit (.str it.name), nodesD (nodesOf it.attached),
    nodesD (nodesOf it.core), .lit (.bytes it.trailing)]

/-- The skeleton's root: `parts` alternate `Gap` and `Ref` (the final `Gap` is the tail). -/
def partsD (repo : String) (items : Array ItemSlice) (keys : Array String) (tail : ByteArray) : DataVal :=
  let rec go (i : Nat) (fuel : Nat) : List DataVal :=
    match fuel with
    | 0 => []
    | f + 1 =>
      if h : i < items.size then
        Layer1.gapD items[i].gap :: Layer1.refD (itemId repo (keys.getD i "")) :: go (i + 1) f
      else [Layer1.gapD tail]
  Layer1.branchD 0 (Layer1.nodesD (go 0 (items.size + 1)))

/-- The file value of a nyn file of `length` bytes: its source object (`source`, an object id), its module and its skeleton root. -/
def fileD (source module : String) (length : Nat) (root : DataVal) : DataVal :=
  Layer1.fileD ⟨grammar, pin, 0, kindNames.length, 0, length, source, module⟩ root

/-! ## From values (fuel is the value's size, an upper bound on every recursion depth) -/

def natOf? : DataVal → Option Nat := Layer1.natOf?

mutual
def nodeOf? : Nat → DataVal → Option Node
  | 0, _ => none
  | _ + 1, .con t 0 [kd, .lit (.bytes b)] => if t == Layer1.tNode then (natOf? kd).map (Node.leaf · b) else none
  | f + 1, .con t 3 [kd, ks] => if t == Layer1.tNode then do
      let k ← natOf? kd
      let kids ← nodesOf? f ks
      some (Node.branch k kids)
    else none
  | _, _ => none
def nodesOf? : Nat → DataVal → Option Nodes
  | 0, _ => none
  | _ + 1, .con t 0 [] => if t == Layer1.tNodes then some .nil else none
  | f + 1, .con t 1 [h, tl] => if t == Layer1.tNodes then do
      let a ← nodeOf? f h
      let b ← nodesOf? f tl
      some (.cons a b)
    else none
  | _, _ => none
end

/-- A stored item's bytes: attached, core, trailing. -/
def itemBytes? (d : DataVal) : Option ByteArray :=
  match d with
  | .con t 0 [_, _, _, a, c, .lit (.bytes tr)] =>
    if t != Layer1.tItem then none else do
      let an ← nodesOf? (d.size + 1) a
      let cn ← nodesOf? (d.size + 1) c
      some (Nodes.print (Nodes.print ByteArray.empty an) cn ++ tr)
  | _ => none

/-- The parts of a stored file skeleton: each part is bytes (a gap) or the id of an item. -/
def fileParts? (d : DataVal) : Option (String × Array (Sum ByteArray String)) := do
  let fi ← Layer1.fileInfo? d
  match fi.root with
  | .con t 3 [_, kids] =>
    if t != Layer1.tNode then none else do
      let ks ← Layer1.nodesList (d.size + 1) kids []
      let parts ← ks.foldlM (fun (acc : Array (Sum ByteArray String)) k =>
        match k with
        | .con _ 1 [.lit (.bytes b)] => some (acc.push (.inl b))
        | .con _ 4 [.lit (.str s)] => some (acc.push (.inr s))
        | _ => none) #[]
      some (fi.head.unit, parts)
  | _ => none

end NynStore
