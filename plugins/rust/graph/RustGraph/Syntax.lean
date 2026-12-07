import RustGraph.Model
import RustSyntax.Tree
import Std.Data.HashMap
/-!
# Rust syntax as one object per item (WG-6446)

A file's lossless tree (`RustSyntax.Tree`) is cut at its items: every function, struct, enum, union, impl, trait,
const, static, type alias, module, `use`, macro call and macro definition of a file (and those inside modules, impls
and traits) is its own object, `rust.g.syn:<file>#<path>`.  An item holds, losslessly, the attributes and doc
comments before it (`leading`) and its own tree (`core`), where the items nested in its body are replaced by `Ref`
nodes naming their objects.  A file object holds the file's tree down to the items: whitespace, comments, and one
`Ref` per item.  Printing a file is the concatenation of the leaves reached through the refs.

The key of an item is its file and the chain of its enclosing items' `<kind>:<name>` segments, a segment repeated in
one parent getting `#<n>`, never a position; moving an item up or down its file keeps its object.
-/
namespace RustGraph
open Noema RustSyntax RustMir

inductive SN where
  | tok (kind : Nat) (text : ByteArray)
  | gap (text : ByteArray)
  | miss (kind : Nat)
  | br (idx : Nat) (kind : Nat) (kids : Array SN)
  | ref (key : String)
  deriving Inhabited

/-- A tree's flat items as nested nodes (each branch remembers its index in the flat array). -/
def buildSN (t : Tree) : Option SN := Id.run do
  let n := t.items.size
  let mut stack : List SN := []
  for j in [0:n] do
    let i := n - 1 - j
    match t.items[i]? with
    | none => return none
    | some it =>
      match it.form with
      | .token => stack := .tok it.kind it.text :: stack
      | .gap => stack := .gap it.text :: stack
      | .missing => stack := .miss it.kind :: stack
      | .branch =>
        let kids := stack.take it.count
        if kids.length != it.count then return none
        stack := .br i it.kind kids.toArray :: stack.drop it.count
  match stack with
  | [root] => return some root
  | _ => return none

/-- The position after `text`: lines from 1, columns in characters from 0. -/
def advance (line col : Nat) (text : ByteArray) : Nat × Nat := Id.run do
  let mut l := line
  let mut c := col
  for b in text do
    if b == 10 then l := l + 1; c := 0
    else if (b &&& 0xC0) != 0x80 then c := c + 1
  return (l, c)

/-- Per flat index: where the node starts and ends (start line, start column, end line, end column). -/
def positions (t : Tree) : Array (Nat × Nat × Nat × Nat) := Id.run do
  let n := t.items.size
  let mut res : Array (Nat × Nat × Nat × Nat) := Array.replicate n (0, 0, 0, 0)
  let mut line := 1
  let mut col := 0
  let mut stack : Array (Nat × Nat) := #[]
  for i in [0:n] do
    match t.items[i]? with
    | none => pure ()
    | some it =>
      res := res.setIfInBounds i (line, col, line, col)
      match it.form with
      | .token | .gap =>
        let (l, c) := advance line col it.text
        line := l; col := c
        res := res.setIfInBounds i (res.getD i (0, 0, 0, 0) |>.1, res.getD i (0, 0, 0, 0) |>.2.1, line, col)
      | .missing => pure ()
      | .branch => if it.count > 0 then stack := stack.push (i, it.count)
      -- a leaf or an empty branch is complete: close the branches it completes
      if it.form != .branch || it.count == 0 then
        let mut closing := true
        for _ in [0:stack.size + 1] do
          if closing then
            match stack.back? with
            | none => closing := false
            | some (j, rem) =>
              if rem > 1 then
                stack := stack.pop.push (j, rem - 1)
                closing := false
              else
                stack := stack.pop
                let (a, b, _, _) := res.getD j (0, 0, 0, 0)
                res := res.setIfInBounds j (a, b, line, col)
  return res

/-! ## The text of a node -/

def snTextF : Nat → SN → ByteArray → ByteArray
  | 0, _, o => o
  | _, .tok _ t, o => o ++ t
  | _, .gap t, o => o ++ t
  | _, .miss _, o => o
  | _, .ref _, o => o
  | f + 1, .br _ _ ks, o => ks.foldl (fun acc k => snTextF f k acc) o

def snText (n : SN) : ByteArray := snTextF 100000 n ByteArray.empty

/-! ## Values -/

def tSNode := G "SNode"
def tSItem := G "SItem"
def tSFile := G "SFile"
def tSLink := G "SLink"

def synId (key : String) : ObjId := "rust.g.syn:" ++ key
def synFileId (path : String) : ObjId := "rust.g.synfile:" ++ path
def synLinkId (key : String) : ObjId := "rust.g.synmir:" ++ key
def synImplsId (trait : String) : ObjId := "rust.g.synimpls:" ++ trait
def kindsId : ObjId := "rust.g.kinds"

def snNodeTy : NTy' := gT "SNode"

def syntaxTypeObjects : List (ObjId × SemObject) :=
  [gdecl "SNode"
     [("Token", [.int, .bytes]), ("Gap", [.bytes]), ("Missing", [.int]), ("Branch", [.int, lstT (gT "SNode")]),
      ("Ref", [strT])],
   gdecl "SItem" [("SItem", [strT, strT, lstT (gT "SNode"), gT "SNode"])],
   gdecl "SFile" [("SFile", [.int, .int, .int, gT "SNode"])],
   gdecl "SLink" [("SLink", [lstT (pairT strT .int)])]]

def snD : Nat → SN → DataVal
  | 0, _ => .con tSNode 2 [nD 0]
  | _, .tok k t => .con tSNode 0 [nD k, bytesD t]
  | _, .gap t => .con tSNode 1 [bytesD t]
  | _, .miss k => .con tSNode 2 [nD k]
  | f + 1, .br _ k ks => .con tSNode 3 [nD k, lstD (ks.toList.map (snD f))]
  | _, .ref key => .con tSNode 4 [strD key]

/-- The file's text through its refs: `fetch` gives an item object's value. -/
def printNode (fetch : String → Option DataVal) : Nat → DataVal → ByteArray → Except String ByteArray
  | 0, _, _ => .error "tree too deep"
  | f + 1, d, o =>
    match d with
    | .con _ 0 [_, .lit (.bytes b)] => .ok (o ++ b)
    | .con _ 1 [.lit (.bytes b)] => .ok (o ++ b)
    | .con _ 2 _ => .ok o
    | .con _ 3 [_, kids] =>
      match lstOf some kids with
      | none => .error "bad children"
      | some ks => ks.foldlM (fun acc k => printNode fetch f k acc) o
    | .con _ 4 [.lit (.str key)] =>
      match fetch key with
      | some (.con _ 0 [_, _, lead, core]) =>
        match lstOf some lead with
        | none => .error "bad leading"
        | some ls => do
          let o ← ls.foldlM (fun acc k => printNode fetch f k acc) o
          printNode fetch f core o
      | _ => .error s!"missing syntax item {key}"
    | _ => .error "not a syntax node"

/-! ## Cutting a file into items -/

structure SynItem where
  key : String
  kind : String
  name : String
  parent : String
  sl : Nat
  sc : Nat
  el : Nat
  ec : Nat
  value : DataVal

structure SplitState where
  items : Array SynItem := #[]
  counts : Std.HashMap String Nat := {}

structure SplitCx where
  names : Array String
  pos : Array (Nat × Nat × Nat × Nat)
  file : String

def itemKinds : List String :=
  ["function_item", "function_signature_item", "struct_item", "enum_item", "union_item", "impl_item", "trait_item",
   "const_item", "static_item", "type_item", "associated_type", "mod_item", "use_declaration", "macro_invocation",
   "macro_definition", "extern_crate_declaration", "foreign_mod_item"]

def kindName (cx : SplitCx) (k : Nat) : String := cx.names.getD k ""

def nodeKind (n : SN) : Option Nat :=
  match n with
  | .br _ k _ => some k
  | .tok k _ => some k
  | _ => none

/-- Does the node start a doc comment? -/
def isDoc (cx : SplitCx) (n : SN) : Bool :=
  match n with
  | .br _ k _ =>
    let nm := kindName cx k
    if nm == "line_comment" || nm == "block_comment" then
      let t := snText n
      (t.size ≥ 3 && t[0]? == some 47 && t[1]? == some 47 && t[2]? == some 47 && t[3]? != some 47) ||
        (t.size ≥ 4 && t[0]? == some 47 && t[1]? == some 42 && t[2]? == some 42 && t[3]? != some 42 && t[3]? != some 47)
    else false
  | _ => false

def isAttr (cx : SplitCx) (n : SN) : Bool :=
  match n with
  | .br _ k _ => kindName cx k == "attribute_item"
  | _ => false

/-- Is this container child an item?  A macro call at item position is a `macro_invocation`, or (before a `;`) an
expression statement of one. -/
def isItem (cx : SplitCx) (n : SN) : Bool :=
  match n with
  | .br _ k kids =>
    let nm := kindName cx k
    itemKinds.contains nm ||
      (nm == "expression_statement" &&
        (kids.filter fun c => match c with | .gap _ => false | _ => true).any
          (fun c => match c with | .br _ ck _ => kindName cx ck == "macro_invocation" | _ => false))
  | _ => false

def esc (s : String) : String := (s.replace "/" "%2F").replace "#" "%23"

def normWs (b : ByteArray) : String :=
  let s := (String.fromUTF8? b).getD ""
  " ".intercalate ((s.split fun c => c == ' ' || c == '\n' || c == '\t' || c == '\r').filter (· != ""))

/-- The text of the first child whose kind is one of `kinds`. -/
def childText (cx : SplitCx) (kids : Array SN) (kinds : List String) : Option String :=
  (kids.find? fun c => match c with | .br _ k _ => kinds.contains (kindName cx k) | .tok k _ => kinds.contains (kindName cx k) | _ => false).map
    fun c => normWs (snText c)

/-- The name an item is known by. -/
def itemName (cx : SplitCx) (n : SN) : String :=
  match n with
  | .br _ k kids =>
    match kindName cx k with
    | "function_item" | "function_signature_item" | "mod_item" | "const_item" | "static_item" | "macro_definition"
    | "extern_crate_declaration" => (childText cx kids ["identifier"]).getD ""
    | "struct_item" | "enum_item" | "union_item" | "trait_item" | "type_item" | "associated_type" =>
      (childText cx kids ["type_identifier"]).getD ""
    | "impl_item" =>
      -- everything before the body
      let before := kids.takeWhile fun c => match c with | .br _ ck _ => kindName cx ck != "declaration_list" | _ => true
      normWs (before.foldl (fun o c => snTextF 100000 c o) ByteArray.empty)
    | "use_declaration" => (childText cx kids ["scoped_identifier", "identifier", "use_list", "scoped_use_list", "use_as_clause", "use_wildcard"]).getD ""
    | "macro_invocation" => (childText cx kids ["identifier", "scoped_identifier"]).getD ""
    | "expression_statement" =>
      match kids.find? (fun c => match c with | .br _ ck _ => kindName cx ck == "macro_invocation" | _ => false) with
      | some (.br _ _ mk) => (childText cx mk ["identifier", "scoped_identifier"]).getD ""
      | _ => ""
    | "foreign_mod_item" => (childText cx kids ["extern_modifier"]).getD ""
    | _ => ""
  | _ => ""

def hasBody (nm : String) : Bool := nm == "mod_item" || nm == "impl_item" || nm == "trait_item" || nm == "foreign_mod_item"

/-- The index where the leading attributes and doc comments of an item start in `pending`. -/
def leadingStart (cx : SplitCx) (pending : Array SN) : Nat := Id.run do
  let mut start := pending.size
  let mut stopped := false
  for jj in [0:pending.size] do
    if !stopped then
      let j := pending.size - 1 - jj
      match pending[j]? with
      | some (.gap _) => pure ()
      | some n => if isAttr cx n || isDoc cx n then start := j else stopped := true
      | none => stopped := true
  return start

mutual
/-- Cut the children of a container (a file, or a module's, impl's or trait's body). -/
def splitContainer (cx : SplitCx) : Nat → String → Array SN → StateM SplitState (Array SN)
  | 0, _, kids => pure kids
  | fuel + 1, parent, kids => do
    let mut out : Array SN := #[]
    let mut pending : Array SN := #[]
    for kid in kids do
      if isItem cx kid then
        let ls := leadingStart cx pending
        out := out ++ pending.extract 0 ls
        let lead := pending.extract ls pending.size
        pending := #[]
        match kid with
        | .br idx k ks =>
          let nm := kindName cx k
          let name := itemName cx kid
          let seg := esc (nm ++ ":" ++ name)
          let pk := parent ++ "/" ++ seg
          let st ← StateT.get
          let n := st.counts.getD pk 0
          modify fun s => { s with counts := s.counts.insert pk (n + 1) }
          let key := if n == 0 then pk else pk ++ "#" ++ toString n
          let ks' ← splitBody cx fuel key nm ks
          let p := cx.pos.getD idx (0, 0, 0, 0)
          let core := SN.br idx k ks'
          let value := .con tSItem 0 [strD nm, strD name, lstD (lead.toList.map (snD 100000)), snD 100000 core]
          modify fun s => { s with items := s.items.push ⟨key, nm, name, parent, p.1, p.2.1, p.2.2.1, p.2.2.2, value⟩ }
          out := out.push (SN.ref key)
        | _ => out := out.push kid
      else pending := pending.push kid
    return out ++ pending

/-- The children of an item, with the bodies of modules, impls and traits cut. -/
def splitBody (cx : SplitCx) : Nat → String → String → Array SN → StateM SplitState (Array SN)
  | 0, _, _, ks => pure ks
  | fuel + 1, key, nm, ks => do
    if hasBody nm then
      let mut out : Array SN := #[]
      for c in ks do
        match c with
        | .br idx k cs =>
          if kindName cx k == "declaration_list" then
            let cs' ← splitContainer cx fuel key cs
            out := out.push (SN.br idx k cs')
          else out := out.push c
        | _ => out := out.push c
      return out
    else
      -- a macro call written as an expression statement keeps its tree whole
      return ks
end

end RustGraph
