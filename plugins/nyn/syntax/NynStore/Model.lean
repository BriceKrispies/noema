import Noema.Graph.Object
import NynSyntax.Keys
/-!
# Nyn syntax as Noema value objects (WG-6469)

A nyn file is held as one object per top-level item and one skeleton object per file.

```
nyn.syn.Node  = Leaf (kind : int) (text : bytes)          -- one token: whitespace, comment, word, punctuator, ...
              | Branch (kind : int) (kids : nyn.syn.Nodes) -- a bracket group: opener, contents, closer
nyn.syn.Nodes = Nil | Cons nyn.syn.Node nyn.syn.Nodes
nyn.syn.Item  = Item (kind : str) (name : str) (attached : Nodes) (core : Nodes) (trailing : bytes)
nyn.syn.Parts = Nil | Gap bytes Parts | Ref str Parts      -- a file's layout between its items, and the items
nyn.syn.File  = File (module : str) (parts : Parts)
nyn.syn.Names = Nil | Cons str Names                       -- token kind code -> name
nyn.syn.Text  = Text bytes                                 -- a non-nyn input (nyn.package)
```

* `nyn.syn:<module>#<name>` is one item (`Keys.lean`): a function, a struct, an import, ...  Its value holds the
  comments attached to it, its tokens and the rest of its last line.  Its id is a function of the item's own text
  and its key, so editing another item, or moving the item, changes nothing about it.
* `nyn.file:<path>` is the file's skeleton: the module it declares and the file's layout, a `Gap` of the bytes
  between items (blank lines, detached comments) and one `Ref` per item, in order.  Printing the file is the
  concatenation of the gaps and, for each `Ref`, the item's attached, core and trailing bytes.
* `nyn.kinds` names the token kinds; `nyn.text:<path>` holds a package file.
-/
namespace NynStore
open Noema NynSyntax

def tNode : TypeId := "nyn.syn.Node"
def tNodes : TypeId := "nyn.syn.Nodes"
def tItem : TypeId := "nyn.syn.Item"
def tParts : TypeId := "nyn.syn.Parts"
def tFile : TypeId := "nyn.syn.File"
def tNames : TypeId := "nyn.syn.Names"
def tText : TypeId := "nyn.syn.Text"

def nodeTy : Ty := .adt tNode []
def nodesTy : Ty := .adt tNodes []
def partsTy : Ty := .adt tParts []
def namesTy : Ty := .adt tNames []

def typeObjects : List (ObjId × SemObject) :=
  [(tNode, .type ⟨0, [⟨"Leaf", [.int, .bytes]⟩, ⟨"Branch", [.int, nodesTy]⟩]⟩),
   (tNodes, .type ⟨0, [⟨"Nil", []⟩, ⟨"Cons", [nodeTy, nodesTy]⟩]⟩),
   (tItem, .type ⟨0, [⟨"Item", [.str, .str, nodesTy, nodesTy, .bytes]⟩]⟩),
   (tParts, .type ⟨0, [⟨"Nil", []⟩, ⟨"Gap", [.bytes, partsTy]⟩, ⟨"Ref", [.str, partsTy]⟩]⟩),
   (tFile, .type ⟨0, [⟨"File", [.str, partsTy]⟩]⟩),
   (tNames, .type ⟨0, [⟨"Nil", []⟩, ⟨"Cons", [.str, namesTy]⟩]⟩),
   (tText, .type ⟨0, [⟨"Text", [.bytes]⟩]⟩)]

def itemId (key : String) : ObjId := "nyn.syn:" ++ key
def fileId (path : String) : ObjId := "nyn.file:" ++ path
def textId (path : String) : ObjId := "nyn.text:" ++ path
def kindsId : ObjId := "nyn.kinds"

def natD (n : Nat) : DataVal := .lit (.int (Int.ofNat n))

/-! ## To values -/

mutual
def nodeD : Node → DataVal
  | .leaf k t => .con tNode 0 [natD k, .lit (.bytes t)]
  | .branch k ks => .con tNode 1 [natD k, nodesD ks]
def nodesD : Nodes → DataVal
  | .nil => .con tNodes 0 []
  | .cons h t => .con tNodes 1 [nodeD h, nodesD t]
end

def namesD (names : List String) : DataVal :=
  names.foldr (fun n acc => .con tNames 1 [.lit (.str n), acc]) (.con tNames 0 [])

def utf8 (b : ByteArray) : String := (String.fromUTF8? b).getD ""

def itemD (it : ItemSlice) : DataVal :=
  .con tItem 0 [.lit (.str it.kind), .lit (.str it.name), nodesD (nodesOf it.attached), nodesD (nodesOf it.core),
    .lit (.bytes it.trailing)]

/-- The skeleton of a file: `parts` alternate `Gap` and `Ref` (the final `Gap` is the tail). -/
def partsD (items : Array ItemSlice) (keys : Array String) (tail : ByteArray) : DataVal :=
  let rec go (i : Nat) (fuel : Nat) : DataVal :=
    match fuel with
    | 0 => .con tParts 0 []
    | f + 1 =>
      if h : i < items.size then
        .con tParts 1 [.lit (.bytes items[i].gap), .con tParts 2 [.lit (.str (itemId (keys.getD i ""))), go (i + 1) f]]
      else .con tParts 1 [.lit (.bytes tail), .con tParts 0 []]
  go 0 (items.size + 1)

def fileD (module : String) (parts : DataVal) : DataVal := .con tFile 0 [.lit (.str module), parts]

/-! ## From values (fuel is the value's size, an upper bound on every recursion depth) -/

def natOf? : DataVal → Option Nat
  | .lit (.int i) => if i < 0 then none else some i.toNat
  | _ => none

mutual
def nodeOf? : Nat → DataVal → Option Node
  | 0, _ => none
  | _ + 1, .con t 0 [kd, .lit (.bytes b)] => if t == tNode then (natOf? kd).map (Node.leaf · b) else none
  | f + 1, .con t 1 [kd, ks] => if t == tNode then do
      let k ← natOf? kd
      let kids ← nodesOf? f ks
      some (Node.branch k kids)
    else none
  | _, _ => none
def nodesOf? : Nat → DataVal → Option Nodes
  | 0, _ => none
  | _ + 1, .con t 0 [] => if t == tNodes then some .nil else none
  | f + 1, .con t 1 [h, tl] => if t == tNodes then do
      let a ← nodeOf? f h
      let b ← nodesOf? f tl
      some (.cons a b)
    else none
  | _, _ => none
end

/-- A stored item's bytes: attached, core, trailing. -/
def itemBytes? (d : DataVal) : Option ByteArray :=
  match d with
  | .con t 0 [_, _, a, c, .lit (.bytes tr)] =>
    if t != tItem then none else do
      let an ← nodesOf? (d.size + 1) a
      let cn ← nodesOf? (d.size + 1) c
      some (Nodes.print (Nodes.print ByteArray.empty an) cn ++ tr)
  | _ => none

/-- The parts of a stored file skeleton: each part is bytes (a gap) or the id of an item. -/
def partsOf? : Nat → DataVal → Array (Sum ByteArray String) → Option (Array (Sum ByteArray String))
  | 0, _, _ => none
  | _ + 1, .con t 0 [], acc => if t == tParts then some acc else none
  | f + 1, .con t 1 [.lit (.bytes b), tl], acc => if t == tParts then partsOf? f tl (acc.push (.inl b)) else none
  | f + 1, .con t 2 [.lit (.str s), tl], acc => if t == tParts then partsOf? f tl (acc.push (.inr s)) else none
  | _, _, _ => none

def fileParts? (d : DataVal) : Option (String × Array (Sum ByteArray String)) :=
  match d with
  | .con t 0 [.lit (.str m), p] =>
    if t != tFile then none else (partsOf? (d.size + 1) p #[]).map (m, ·)
  | _ => none

end NynStore
