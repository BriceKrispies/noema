import Noema.Graph.Object
import RustSyntax.Tree
/-!
# Rust syntax trees as Noema value objects (WG-6419)

A file's lossless syntax tree (`RustSyntax.Tree`, WG-6418) as one value object, so that the code is in the
store, is queried there and is printed back from it.

## Representation

Four algebraic types, committed as `type` objects (`typeObjects`):

```
rust.syn.Node  = Token (kind : int) (text : bytes)        -- a source token
               | Gap (text : bytes)                       -- bytes no token covers: whitespace, comment text
               | Missing (kind : int)                     -- a zero-width token the parser inserted
               | Branch (kind : int) (children : rust.syn.Nodes)
rust.syn.Nodes = Nil | Cons rust.syn.Node rust.syn.Nodes  -- source order
rust.syn.File  = File (abi : int) (kindCount : int) (sourceLen : int) (root : rust.syn.Node)
rust.syn.Names = Nil | Cons str rust.syn.Names            -- kind code -> grammar node name
```

* One value object per file, `rust.file:<path>`, of type `rust.syn.File`.  Its content id is a function of
  the tree, so an unchanged file keeps its id; the revision maps every path to its content id.
* `rust.kinds`, of type `rust.syn.Names`, is the grammar's kind table (the position is the kind code).  A query
  names a kind (`impl_item`) and resolves it in the store, never in code.
* The tree is a real tree of constructors, not a blob: a query walks kinds and children directly.  Token and
  gap text stay `bytes`, so any file bytes (CRLF, a BOM, non-UTF-8) are held exactly.  Gaps are explicit, so the
  tree covers the file and printing is the concatenation of leaf texts.

`treeToData` and `dataToTree` are inverse (`dataToTree (treeToData t) = t` is checked on every file by the
tool: the re-encoded RSYN blob must equal the exporter's blob).  Everything here is pure.
-/
namespace RustStore
open Noema RustSyntax

def tNode : TypeId := "rust.syn.Node"
def tNodes : TypeId := "rust.syn.Nodes"
def tFile : TypeId := "rust.syn.File"
def tNames : TypeId := "rust.syn.Names"

def nodeTy : Ty := .adt tNode []
def nodesTy : Ty := .adt tNodes []
def fileTy : Ty := .adt tFile []
def namesTy : Ty := .adt tNames []

/-- The type declarations, with their object ids (a type's object id is its type id). -/
def typeObjects : List (ObjId × SemObject) :=
  [(tNode, .type ⟨0, [⟨"Token", [.int, .bytes]⟩, ⟨"Gap", [.bytes]⟩, ⟨"Missing", [.int]⟩,
                      ⟨"Branch", [.int, nodesTy]⟩]⟩),
   (tNodes, .type ⟨0, [⟨"Nil", []⟩, ⟨"Cons", [nodeTy, nodesTy]⟩]⟩),
   (tFile, .type ⟨0, [⟨"File", [.int, .int, .int, nodeTy]⟩]⟩),
   (tNames, .type ⟨0, [⟨"Nil", []⟩, ⟨"Cons", [.str, namesTy]⟩]⟩)]

def fileId (path : String) : ObjId := "rust.file:" ++ path
def kindsId : ObjId := "rust.kinds"

/-! ## Constructors -/

def natD (n : Nat) : DataVal := .lit (.int (Int.ofNat n))
def tokenD (kind : Nat) (text : ByteArray) : DataVal := .con tNode 0 [natD kind, .lit (.bytes text)]
def gapD (text : ByteArray) : DataVal := .con tNode 1 [.lit (.bytes text)]
def missingD (kind : Nat) : DataVal := .con tNode 2 [natD kind]
def nilD : DataVal := .con tNodes 0 []
def consD (h t : DataVal) : DataVal := .con tNodes 1 [h, t]
def branchD (kind : Nat) (kids : DataVal) : DataVal := .con tNode 3 [natD kind, kids]
def fileD (t : Tree) (root : DataVal) : DataVal :=
  .con tFile 0 [natD t.abi, natD t.kindCount, natD t.sourceLen, root]

def namesD (names : List String) : DataVal :=
  names.foldr (fun n acc => .con tNames 1 [.lit (.str n), acc]) (.con tNames 0 [])

/-- A pre-order tree as nested constructors.  Built from the last item backwards with a stack of finished
subtrees (no recursion): a branch takes the `count` subtrees on top of the stack, which are its children in
source order.  `none` when the item stream is not a single tree. -/
def treeToData (t : Tree) : Option DataVal := Id.run do
  let n := t.items.size
  let mut stack : List DataVal := []
  for j in [0:n] do
    match t.items[n - 1 - j]? with
    | none => return none
    | some it =>
      match it.form with
      | .token => stack := tokenD it.kind it.text :: stack
      | .gap => stack := gapD it.text :: stack
      | .missing => stack := missingD it.kind :: stack
      | .branch =>
        if stack.length < it.count then return none
        let kids := (stack.take it.count).foldr consD nilD
        stack := branchD it.kind kids :: stack.drop it.count
  match stack with
  | [root] => return some (fileD t root)
  | _ => return none

/-! ## Reading back (fuel is the value's size, an upper bound on every recursion depth) -/

def natOf? : DataVal → Option Nat
  | .lit (.int i) => if i < 0 then none else some i.toNat
  | _ => none

/-- The children of a `Nodes` chain, in order. -/
def nodesList : Nat → DataVal → List DataVal → Option (List DataVal)
  | 0, _, _ => none
  | _ + 1, .con t 0 [], acc => if t == tNodes then some acc.reverse else none
  | f + 1, .con t 1 [h, tl], acc => if t == tNodes then nodesList f tl (h :: acc) else none
  | _, _, _ => none

/-- Flatten a node (pre-order) onto `acc`. -/
def flattenNode : Nat → DataVal → Array Item → Option (Array Item)
  | 0, _, _ => none
  | f + 1, .con t k args, acc =>
    if t != tNode then none else
    match k, args with
    | 0, [kd, .lit (.bytes b)] => do
      let kind ← natOf? kd
      some (acc.push ⟨kind, .token, 0, b⟩)
    | 1, [.lit (.bytes b)] => some (acc.push ⟨0, .gap, 0, b⟩)
    | 2, [kd] => do
      let kind ← natOf? kd
      some (acc.push ⟨kind, .missing, 0, ByteArray.empty⟩)
    | 3, [kd, kids] => do
      let kind ← natOf? kd
      let cs ← nodesList (f + 1) kids []
      let mut a := acc.push ⟨kind, .branch, cs.length, ByteArray.empty⟩
      for c in cs do
        a ← flattenNode f c a
      some a
    | _, _ => none
  | _, _, _ => none

/-- The tree a `rust.syn.File` value holds. -/
def dataToTree (d : DataVal) : Option Tree :=
  match d with
  | .con t 0 [a, kc, sl, root] =>
    if t != tFile then none else do
      let abi ← natOf? a
      let kindCount ← natOf? kc
      let sourceLen ← natOf? sl
      let items ← flattenNode (d.size + 1) root #[]
      some ⟨abi, kindCount, sourceLen, items⟩
  | _ => none

/-- The names of a `rust.syn.Names` value, in order (the index is the kind code). -/
def namesOf : Nat → DataVal → List String → Option (List String)
  | 0, _, _ => none
  | _ + 1, .con t 0 [], acc => if t == tNames then some acc.reverse else none
  | f + 1, .con t 1 [.lit (.str s), tl], acc => if t == tNames then namesOf f tl (s :: acc) else none
  | _, _, _ => none

/-! ## Queries over the stored trees -/

/-- A node's kind and children, `none` for a leaf. -/
def branchOf? (fuel : Nat) : DataVal → Option (Nat × List DataVal)
  | .con t 3 [kd, kids] => if t == tNode then do
      let k ← natOf? kd
      let cs ← nodesList fuel kids []
      some (k, cs)
    else none
  | _ => none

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
  match file with
  | .con _ 0 [_, _, _, root] =>
    (go (file.size + 1) root 0 #[]).2.toList
  | _ => []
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

/-- How many nodes of kind `code` the file's tree has. -/
def countKind (code : Nat) (file : DataVal) : Nat :=
  match file with
  | .con _ 0 [_, _, _, root] => go (file.size + 1) root 0
  | _ => 0
where
  go : Nat → DataVal → Nat → Nat
    | 0, _, n => n
    | f + 1, d, n =>
      match d with
      | .con _ 3 [kd, kids] =>
        let n := if natOf? kd == some code then n + 1 else n
        match nodesList (f + 1) kids [] with
        | some cs => cs.foldl (fun a c => go f c a) n
        | none => n
      | _ => n

end RustStore
