import Noema.Query.Link
/-!
# The nodes of a stored tree (WG-6596)

A layer-1 tree is a pre-order list of items; a branch says how many items are its children.  `nodes` gives every item
its parent, its extent in items and its span in lines and columns from 1 (bytes), so a link step can ask for "the
`call_expression` nodes under this construct" in any tree-sitter language.  Pure; language-agnostic.
-/
namespace Noema.Query
open Noema Noema.Layer1

structure Node where
  kind : String
  /-- gaps (whitespace) are items of the tree and children of their branch, but no syntax -/
  gap : Bool
  parent : Option Nat
  first : Nat
  last : Nat
  sl : Nat
  sc : Nat
  el : Nat
  ec : Nat
  deriving Repr, Inhabited

/-- Every item of the tree as a node.  A tree whose counts do not close (a malformed tree) leaves `last = first`. -/
def nodes (kinds : Array String) (t : Tree) : Array Node := Id.run do
  let mut ns : Array Node := #[]
  let mut stack : Array (Nat × Nat) := #[]
  let mut line := 1
  let mut col := 1
  for i in [0:t.items.size] do
    match t.items[i]? with
    | none => pure ()
    | some it =>
      let parent := stack.back?.map (·.1)
      ns := ns.push ⟨kinds.getD it.kind "", it.form == .gap, parent, i, i, line, col, line, col⟩
      for b in it.text.data do
        if b == 10 then
          line := line + 1
          col := 1
        else col := col + 1
      let mut done : Option Nat := none
      if it.form == .branch && it.count > 0 then stack := stack.push (i, it.count)
      else done := some i
      for _ in [0:stack.size + 2] do
        match done with
        | none => pure ()
        | some d =>
          ns := ns.modify d fun x => { x with last := i + 1, el := line, ec := col }
          match stack.back? with
          | none => done := none
          | some (p, r) =>
            stack := stack.pop
            if r ≤ 1 then done := some p
            else
              stack := stack.push (p, r - 1)
              done := none
  return ns

/-- The children of each node, gaps left out. -/
def children (ns : Array Node) : Array (Array Nat) := Id.run do
  let mut cs : Array (Array Nat) := Array.replicate ns.size #[]
  for i in [0:ns.size] do
    match ns[i]? with
    | some n =>
      match n.parent with
      | some p => if !n.gap then cs := cs.modify p (·.push i)
      | none => pure ()
    | none => pure ()
  return cs

/-- The source text of a node. -/
def nodeText (t : Tree) (n : Node) : String := Id.run do
  let mut b := ByteArray.empty
  for i in [n.first:n.last] do
    match t.items[i]? with
    | some it => b := b ++ it.text
    | none => pure ()
  return (String.fromUTF8? b).getD ""

end Noema.Query
