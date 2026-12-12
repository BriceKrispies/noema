import Noema.Layer1.Nsyn
import Noema.Layer1.Source
import Noema.Graph.Hash
/-!
# The layer-1 object model: syntax trees as value objects (WG-6475)

One model for every language (`docs/VISION.md`, "Three layers of representation"): Rust, nyn and every
tree-sitter plugin hold their files in these types; the node kinds are the language's own, named by its kind table.

```
syn.Node   = Token (kind : int) (text : bytes)       -- a source token (or a lexer token)
           | Gap (text : bytes)                      -- bytes no token covers: whitespace, comment text
           | Missing (kind : int)                    -- a zero-width token the parser inserted
           | Branch (kind : int) (kids : syn.Nodes)
           | Ref (key : str)                         -- the item object `key` stands here
           | Region (plugin : str) (tree : str) (lo hi : int) (map : bytes)   -- see below
syn.Nodes  = Nil | Cons syn.Node syn.Nodes           -- source order
syn.Item   = Item (grammar kind name : str) (leading core : syn.Nodes) (trailing : bytes)
syn.File   = File (grammar pin : str) (abi kindCount base length : int) (source unit : str) (root : syn.Node)
syn.Names  = Nil | Cons str syn.Names                -- kind code -> grammar node name
syn.Raw    = Raw (source reason : str) (bytes : bytes)  -- a file kept as exact bytes, with its named reason
syn.Config = Config (kind source : str) (bytes : bytes) -- a project-configuration file (Cargo.toml, build.nyn, nyn.package, ...)
```

* A `File` is one source file, or one region of a host file (`base` is where it starts, `length` how long it is);
  printing its root gives exactly `length` bytes.  `source` names the file's source object (`SemObject.source`, `Layer1/Source.lean`), `unit` the
  language's name for the file's unit when it has one (nyn: the module), else empty.
* A file may be cut into items (Rust, nyn): an `Item` holds the comments and attributes before it (`leading`), its
  tree (`core`) and the rest of its last line (`trailing`); the file's tree has a `Ref` where the item stands, so
  printing the file is concatenation through the refs.
* **Nested regions** (WG-6540, the owner's choice still open, see `plugins/syntax/FORMAT.md`): a host tree holds a
  `Region` node where another grammar's text sits (the `<script>` of an HTML file).  It names the claiming plugin,
  the object id of the embedded `File` (`regionId`: the content id of the child's NSYN blob; the embedded `File` has
  an empty `source` and `unit`, so its value depends on that blob only, `Regions.lean`), the byte range `[lo, hi)`
  of the host file the region covers and its decoding map (`Seg`, the entities, escapes and placeholders between the
  host bytes and the text the child parsed).  Printing the host prints the embedded file's root through the link and
  maps it back to the host bytes; the map must give exactly `hi - lo` host bytes.  A region no plugin claims is not a
  node of its own: its bytes stay in the host's `Gap` or `Token`.

`treeToData` and `dataToTree` are inverse on trees without refs.  Everything here is pure.
-/
namespace Noema.Layer1

def tNode : TypeId := "syn.Node"
def tNodes : TypeId := "syn.Nodes"
def tItem : TypeId := "syn.Item"
def tFile : TypeId := "syn.File"
def tNames : TypeId := "syn.Names"
def tRaw : TypeId := "syn.Raw"
def tConfig : TypeId := "syn.Config"

def nodeTy : Ty := .adt tNode []
def nodesTy : Ty := .adt tNodes []
def namesTy : Ty := .adt tNames []

/-- The type declarations, with their object ids (a type's object id is its type id). -/
def typeObjects : List (ObjId × SemObject) :=
  [(tNode, .type ⟨0, [⟨"Token", [.int, .bytes]⟩, ⟨"Gap", [.bytes]⟩, ⟨"Missing", [.int]⟩,
                      ⟨"Branch", [.int, nodesTy]⟩, ⟨"Ref", [.str]⟩, ⟨"Region", [.str, .str, .int, .int, .bytes]⟩]⟩),
   (tNodes, .type ⟨0, [⟨"Nil", []⟩, ⟨"Cons", [nodeTy, nodesTy]⟩]⟩),
   (tItem, .type ⟨0, [⟨"Item", [.str, .str, .str, nodesTy, nodesTy, .bytes]⟩]⟩),
   (tFile, .type ⟨0, [⟨"File", [.str, .str, .int, .int, .int, .int, .str, .str, nodeTy]⟩]⟩),
   (tNames, .type ⟨0, [⟨"Nil", []⟩, ⟨"Cons", [.str, namesTy]⟩]⟩),
   (tRaw, .type ⟨0, [⟨"Raw", [.str, .str, .bytes]⟩]⟩),
   (tConfig, .type ⟨0, [⟨"Config", [.str, .str, .bytes]⟩]⟩)]

/-- Object ids.  `repository` names the codebase a file belongs to (no `:`), so two codebases never share an id. -/
def fileId (repository path : String) : ObjId := "syn.file:" ++ repository ++ ":" ++ path
def itemId (repository key : String) : ObjId := "syn.item:" ++ repository ++ ":" ++ key
def rawId (repository path : String) : ObjId := "syn.raw:" ++ repository ++ ":" ++ path
def configId (repository path : String) : ObjId := "syn.config:" ++ repository ++ ":" ++ path
def kindsId (grammar : String) : ObjId := "syn.kinds:" ++ grammar

/-! ## Constructors -/

def natD (n : Nat) : DataVal := .lit (.int (Int.ofNat n))
def strD (s : String) : DataVal := .lit (.str s)
def bytesD (b : ByteArray) : DataVal := .lit (.bytes b)

def tokenD (kind : Nat) (text : ByteArray) : DataVal := .con tNode 0 [natD kind, bytesD text]
def gapD (text : ByteArray) : DataVal := .con tNode 1 [bytesD text]
def missingD (kind : Nat) : DataVal := .con tNode 2 [natD kind]
def branchD (kind : Nat) (kids : DataVal) : DataVal := .con tNode 3 [natD kind, kids]
def refD (key : String) : DataVal := .con tNode 4 [strD key]
/-- A region node: the child plugin, the child's object id, the host range and the encoded decoding map. -/
def regionD (plugin tree : String) (lo hi : Nat) (map : ByteArray) : DataVal :=
  .con tNode 5 [strD plugin, strD tree, natD lo, natD hi, bytesD map]

/-- The object id of a region's child tree: the content id of its NSYN blob, so one child is one object. -/
def regionId (child : ByteArray) : ObjId := "syn.region:" ++ Noema.Hash.sha256HexBA child
def nilD : DataVal := .con tNodes 0 []
def consD (h t : DataVal) : DataVal := .con tNodes 1 [h, t]
def nodesD (xs : List DataVal) : DataVal := xs.foldr consD nilD

def namesD (names : List String) : DataVal :=
  names.foldr (fun n acc => .con tNames 1 [strD n, acc]) (.con tNames 0 [])

/-- An item: its grammar, kind and name, the nodes before it, its own nodes and the rest of its last line. -/
def itemD (grammar kind name : String) (leading core : List DataVal) (trailing : ByteArray) : DataVal :=
  .con tItem 0 [strD grammar, strD kind, strD name, nodesD leading, nodesD core, bytesD trailing]

structure FileHead where
  grammar : String
  pin : String
  abi : Nat
  kindCount : Nat
  base : Nat
  length : Nat
  source : ObjId
  unit : String

def fileD (h : FileHead) (root : DataVal) : DataVal :=
  .con tFile 0 [strD h.grammar, strD h.pin, natD h.abi, natD h.kindCount, natD h.base, natD h.length,
    strD h.source, strD h.unit, root]

def rawD (source reason : String) (bytes : ByteArray) : DataVal := .con tRaw 0 [strD source, strD reason, bytesD bytes]

/-- A project-configuration file: its kind (`cargo`, `nyn-package`, ...), its source object and its exact bytes. -/
def configD (kind source : String) (bytes : ByteArray) : DataVal := .con tConfig 0 [strD kind, strD source, bytesD bytes]

/-- The bytes a `syn.Raw` or `syn.Config` value holds. -/
def bytesOfObject? : DataVal → Option ByteArray
  | .con t 0 [_, _, .lit (.bytes b)] => if t == tRaw || t == tConfig then some b else none
  | _ => none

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
      | .region =>
        match parseRegionBody it.text with
        | .error _ => return none
        | .ok rb => stack := regionD rb.plugin (regionId rb.child) rb.lo rb.hi (encodeMap rb.map) :: stack
      | .branch =>
        if stack.length < it.count then return none
        stack := branchD it.kind (nodesD (stack.take it.count)) :: stack.drop it.count
  match stack with
  | [root] => return some root
  | _ => return none

/-! ## Reading values (fuel is the value's size, an upper bound on every recursion depth) -/

def natOf? : DataVal → Option Nat
  | .lit (.int i) => if i < 0 then none else some i.toNat
  | _ => none

def strOf? : DataVal → Option String
  | .lit (.str s) => some s
  | _ => none

def bytesOf? : DataVal → Option ByteArray
  | .lit (.bytes b) => some b
  | _ => none

/-- The children of a `Nodes` chain, in order. -/
def nodesList : Nat → DataVal → List DataVal → Option (List DataVal)
  | 0, _, _ => none
  | _ + 1, .con t 0 [], acc => if t == tNodes then some acc.reverse else none
  | f + 1, .con t 1 [h, tl], acc => if t == tNodes then nodesList f tl (h :: acc) else none
  | _, _, _ => none

/-- The names of a `syn.Names` value, in order (the index is the kind code). -/
def namesOf : Nat → DataVal → List String → Option (List String)
  | 0, _, _ => none
  | _ + 1, .con t 0 [], acc => if t == tNames then some acc.reverse else none
  | f + 1, .con t 1 [.lit (.str s), tl], acc => if t == tNames then namesOf f tl (s :: acc) else none
  | _, _, _ => none

/-- Flatten a node (pre-order) onto `acc`; `none` for a `Ref` or `Region`, which are not part of a flat tree. -/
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

/-- The read-back of a file value. -/
structure FileInfo where
  head : FileHead
  root : DataVal

def fileInfo? : DataVal → Option FileInfo
  | .con t 0 [g, p, a, kc, b, l, s, u, root] =>
    if t != tFile then none else do
      let grammar ← strOf? g
      let pin ← strOf? p
      let abi ← natOf? a
      let kindCount ← natOf? kc
      let base ← natOf? b
      let length ← natOf? l
      let source ← strOf? s
      let unit ← strOf? u
      some ⟨⟨grammar, pin, abi, kindCount, base, length, source, unit⟩, root⟩
  | _ => none

/-- The tree a `syn.File` value holds, when the root has no refs or regions. -/
def dataToTree (d : DataVal) : Option Tree := do
  let fi ← fileInfo? d
  let items ← flattenNode (d.size + 1) fi.root #[]
  some ⟨fi.head.grammar, fi.head.pin, fi.head.abi, fi.head.kindCount, fi.head.base, fi.head.length, items⟩

/-- The file value of a decoded blob, naming its source object and unit. -/
def fileOfTree (t : Tree) (source : ObjId) (unit : String) : Option DataVal := do
  let root ← treeToData t
  some (fileD ⟨t.grammar, t.pin, t.abi, t.kindCount, t.base, t.length, source, unit⟩ root)

/-- An item's read-back. -/
structure ItemInfo where
  grammar : String
  kind : String
  name : String
  leading : List DataVal
  core : List DataVal
  trailing : ByteArray

def itemInfo? (d : DataVal) : Option ItemInfo :=
  match d with
  | .con t 0 [g, k, n, l, c, .lit (.bytes tr)] =>
    if t != tItem then none else do
      let grammar ← strOf? g
      let kind ← strOf? k
      let name ← strOf? n
      let leading ← nodesList (d.size + 1) l []
      let core ← nodesList (d.size + 1) c []
      some ⟨grammar, kind, name, leading, core, tr⟩
  | _ => none

/-! ## Printing -/

/-- The text of a node.  `fetch` gives an object's value: an item for a `Ref` (printed as its leading nodes, its
core and its trailing bytes), a file for a `Region` (its root, which must have the length the region states).
`fetch` runs in any monad, so a shell can read the objects on demand, each checked when it is read, and a read
that fails stops the print (WG-6616); `printNode` is the pure instance. -/
def printNodeM {m : Type → Type} [Monad m] (fetch : String → m (Option DataVal)) :
    Nat → DataVal → ByteArray → ExceptT String m ByteArray
  | 0, _, _ => throw "tree too deep"
  | f + 1, d, o =>
    match d with
    | .con t 0 [_, .lit (.bytes b)] => if t == tNode then pure (o ++ b) else throw "not a syntax node"
    | .con t 1 [.lit (.bytes b)] => if t == tNode then pure (o ++ b) else throw "not a syntax node"
    | .con t 2 [_] => if t == tNode then pure o else throw "not a syntax node"
    | .con t 3 [_, kids] =>
      if t != tNode then throw "not a syntax node" else
      match nodesList (f + 1) kids [] with
      | none => throw "bad children"
      | some ks => ks.foldlM (fun acc k => printNodeM fetch f k acc) o
    | .con t 4 [.lit (.str key)] =>
      if t != tNode then throw "not a syntax node" else do
      match ← ExceptT.lift (fetch key) with
      | some iv =>
        match itemInfo? iv with
        | none => throw s!"{key} is not a syntax item"
        | some it => do
          let o ← it.leading.foldlM (fun acc k => printNodeM fetch f k acc) o
          let o ← it.core.foldlM (fun acc k => printNodeM fetch f k acc) o
          pure (o ++ it.trailing)
      | none => throw s!"missing syntax item {key}"
    | .con t 5 [_, .lit (.str key), lo, hi, .lit (.bytes mapB)] =>
      if t != tNode then throw "not a syntax node" else do
      let fv? ← ExceptT.lift (fetch key)
      match fv?, natOf? lo, natOf? hi with
      | some fv, some l, some h =>
        match fileInfo? fv with
        | none => throw s!"{key} is not a syntax file"
        | some fi => do
          let segs ← ExceptT.mk (pure (decodeMap mapB))
          let dec ← printNodeM fetch f fi.root ByteArray.empty
          let host ← ExceptT.mk (pure (applyMap segs dec))
          if host.size != h - l || h < l then throw s!"region {key} prints {host.size} bytes for {l}..{h}"
          else pure (o ++ host)
      | _, _, _ => throw s!"missing region tree {key}"
    | _ => throw "not a syntax node"

/-- `printNodeM` with a pure `fetch`. -/
def printNode (fetch : String → Option DataVal) (f : Nat) (d : DataVal) (o : ByteArray) : Except String ByteArray :=
  (printNodeM (m := Id) (fun k => pure (fetch k)) f d o).run

/-- The bytes a file value prints, its objects read through `fetch` in any monad. -/
def printFileM {m : Type → Type} [Monad m] (fetch : String → m (Option DataVal)) (d : DataVal) :
    ExceptT String m ByteArray :=
  match fileInfo? d with
  | none => throw "not a syntax file"
  | some fi => printNodeM fetch 100000 fi.root ByteArray.empty

/-- The bytes a file value prints (its root through its refs and regions). -/
def printFile (fetch : String → Option DataVal) (d : DataVal) : Except String ByteArray :=
  match fileInfo? d with
  | none => .error "not a syntax file"
  | some fi => printNode fetch 100000 fi.root ByteArray.empty

end Noema.Layer1
