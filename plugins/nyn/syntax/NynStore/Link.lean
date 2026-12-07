import NynStore.Model
/-!
# Links from syntax items to their meaning (WG-6469)

An NMIR function (`NynPlugin.NMIR.Function`) names its module, its written name, and the source position of its
definition (`file:line:column`, the column of the `fn` keyword for a declared function; for a closure or drop
glue, the position of the code it came from).  A syntax item has a key (`<module>#<name>`) and a position.  The
link of an NMIR function to an item is, in order:

* `1` exact: an item of the function's module is named like the function and its `fn` keyword is at the position;
* `2` name: such an item exists, but the position differs (the source moved since the NMIR was written);
* `3` contained: no item has that name (a closure, drop glue, an entry), so the item whose text contains the
  position;
* `0` none.

The link objects keep the NMIR function's symbol and index in the NMIR module, so the meaning side is addressed
by the module's own order and names.
-/
namespace NynStore
open Noema NynSyntax

def tLink : TypeId := "nyn.syn.Link"
def tEntries : TypeId := "nyn.syn.LinkEntries"
def tLinkSet : TypeId := "nyn.syn.LinkSet"

def entriesTy : Ty := .adt tEntries []

def linkTypeObjects : List (ObjId × SemObject) :=
  [(tLink, .type ⟨0, [⟨"Link", [.str, entriesTy]⟩]⟩),
   (tEntries, .type ⟨0, [⟨"Nil", []⟩, ⟨"Cons", [.str, .int, .int, entriesTy]⟩]⟩),
   (tLinkSet, .type ⟨0, [⟨"LinkSet", [.str, .int, .int, .int, .int, .int, .int, namesTy]⟩]⟩)]

def linkId (key : String) : ObjId := "nyn.link:" ++ key
def linkSetId (name : String) : ObjId := "nyn.linkset:" ++ name

def entriesD (es : List (String × Nat × Nat)) : DataVal :=
  es.foldr (fun (s, i, h) acc => .con tEntries 1 [.lit (.str s), natD i, natD h, acc]) (.con tEntries 0 [])

def linkD (meaning : String) (es : List (String × Nat × Nat)) : DataVal := .con tLink 0 [.lit (.str meaning), entriesD es]

/-- `(line, column)` after `text`: lines from 1, columns in characters from 1. -/
def advance (lc : Nat × Nat) (text : ByteArray) : Nat × Nat := Id.run do
  let mut l := lc.1
  let mut c := lc.2
  for b in text do
    if b == 10 then
      l := l + 1
      c := 1
    else if (b &&& 0xC0) != 0x80 then c := c + 1
  return (l, c)

/-- Where an item sits in its file. -/
structure Pos where
  key : String
  kind : String
  name : String
  sl : Nat
  sc : Nat
  el : Nat
  ec : Nat
  fnLine : Nat
  fnCol : Nat
  generic : Bool

def lc_le (a b : Nat × Nat) : Bool := a.1 < b.1 || (a.1 == b.1 && a.2 ≤ b.2)

/-- The top-level nodes of a node list. -/
def Nodes.toList : Nat → Nodes → List Node → List Node
  | 0, _, acc => acc.reverse
  | _, .nil, acc => acc.reverse
  | f + 1, .cons h t, acc => Nodes.toList f t (h :: acc)

/-- Whether a group node holds the keyword `type` among its direct leaves (a generic parameter list). -/
def hasTypeKeyword : Node → Bool
  | .leaf _ _ => false
  | .branch _ ks => (Nodes.toList 1000000 ks []).any fun n =>
      match n with
      | .leaf k t => k == kKeyword && utf8 t == "type"
      | _ => false

/-- The positions of the items of one file: walk its skeleton, advancing the position over every byte.
`item` gives the stored value of an item id; `pre` is the prefix of item ids (`Layer1.itemId repo ""`). -/
def filePositions (pre : String) (parts : Array (Sum ByteArray String)) (item : String → Option DataVal) : Array Pos := Id.run do
  let mut lc : Nat × Nat := (1, 1)
  let mut res : Array Pos := #[]
  for p in parts do
    match p with
    | .inl g => lc := advance lc g
    | .inr ref =>
      match item ref with
      | none => pure ()
      | some d =>
        match d with
        | .con _ 0 [_, .lit (.str kind), .lit (.str name), a, c, .lit (.bytes tr)] =>
          match nodesOf? (d.size + 1) a, nodesOf? (d.size + 1) c with
          | some an, some cn =>
            lc := advance lc (Nodes.print ByteArray.empty an)
            let start := lc
            let mut fnLine := 0
            let mut fnCol := 0
            let mut generic := false
            let mut seenFn := false
            for n in Nodes.toList (d.size + 1) cn [] do
              if !seenFn then
                match n with
                | .leaf k t =>
                  if k == kKeyword && utf8 t == "fn" then
                    seenFn := true
                    fnLine := lc.1
                    fnCol := lc.2
                | _ => pure ()
              else if !generic then
                -- the first group after `fn` is a generic parameter list when it holds `type`
                match n with
                | .branch _ _ => generic := hasTypeKeyword n
                | _ => pure ()
              lc := advance lc (Node.print ByteArray.empty n)
            res := res.push { key := ref.drop pre.length |>.toString, kind, name, sl := start.1, sc := start.2,
                              el := lc.1, ec := lc.2, fnLine, fnCol, generic }
            lc := advance lc tr
          | _, _ => pure ()
        | _ => pure ()
  return res

/-- The link of an NMIR function at `(line, col)` in a file whose items are `items`, with module `mod`, written
name `written`: the item key and how it was found. -/
def linkOf (items : Array Pos) (mod written : String) (line col : Nat) : Option (String × Nat) := Id.run do
  let key := mod ++ "#" ++ written
  let mut named : Option Pos := none
  let mut exact : Option Pos := none
  for it in items do
    -- a numbered key (`m#f#2`, an overload) is still the name's item
    if (it.key == key || it.key.startsWith (key ++ "#")) && it.kind != "import" then
      if named.isNone then named := some it
      if it.fnLine == line && it.fnCol == col then exact := some it
  match exact with
  | some e => return some (e.key, 1)
  | none =>
    match named with
    | some n => return some (n.key, 2)
    | none =>
      -- the smallest item containing the position
      let mut inner : Option Pos := none
      for it in items do
        if lc_le (it.sl, it.sc) (line, col) && lc_le (line, col) (it.el, it.ec) then
          match inner with
          | some i => if lc_le (i.sl, i.sc) (it.sl, it.sc) && lc_le (it.el, it.ec) (i.el, i.ec) then inner := some it
          | none => inner := some it
      match inner with
      | some i => return some (i.key, 3)
      | none => return none

end NynStore
