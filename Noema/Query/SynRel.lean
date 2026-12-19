import Noema.Layer1.Plugin
import Noema.Query.Datalog.Eval
import Std.Data.HashMap
/-!
# Syntax relations: layer-1 trees as rows (NM-22)

The base relations of `docs/design/extractors-as-rules.md` that come from layer 1, the same for every language:

| relation | rows |
|---|---|
| `node(Id, Kind, File, Start, End)` | every syntax node, gaps left out; `Kind` is the grammar's node name, `Start`/`End` byte offsets |
| `child(Parent, Index, Child)` | the `Index`-th child of a node, gaps not counted |
| `text(Id, Token)` | the text of every token node |
| `literal(Id, Value)` | the cooked value of a string literal with no holes (per grammar, `LiteralForm`) |
| `region(Host, Lang, Child)` | a region node of a host tree, the claiming plugin, and the root of its embedded tree |
| `encloses(Construct, Node)` | the innermost construct holding a node, or `file:<path>` when none does |
| `@datapath(Id, Segs)` | the data path of a member or scalar of a data file (per grammar, `DataForm`), read by `data_key` (NM-26) |

**Ids.** A node id is `<path>#<i>`, `i` the node's pre-order index among every node of the file, gaps included: for a
file with no refs this is the NSYN item index. A `Ref` (an item cut out of the file) is walked in place, its leading
nodes, core and trailing bytes (one gap) in order. A region's embedded tree has ids `<host node id>/<j>` and the host
node id as its `File`; its offsets are those of the decoded text the child parsed. A region node's kind is `@region`.

Pure: the caller gives the objects of the snapshot (`fetch`) and the grammars' kind tables.
-/
namespace Noema.Query.SynRel
open Noema Noema.Layer1

/-- One node of a walked tree. `form`: 0 token, 1 branch, 2 gap, 3 missing, 4 region. -/
structure SNode where
  kind : String
  form : Nat
  parent : Option Nat
  /-- one past the last node of its subtree -/
  last : Nat
  bs : Nat
  be : Nat
  sl : Nat
  sc : Nat
  el : Nat
  ec : Nat
  text : ByteArray
  /-- a region's plugin and the object id of its embedded file -/
  region : Option (String × String)
  deriving Inhabited, BEq

def SNode.isSyntax (n : SNode) : Bool := n.form != 2

structure WState where
  ns : Array SNode := #[]
  off : Nat := 0
  line : Nat := 1
  col : Nat := 1
  deriving Inhabited

def WState.advance (w : WState) (b : ByteArray) : WState := Id.run do
  let mut line := w.line
  let mut col := w.col
  for x in b.data do
    if x == 10 then line := line + 1; col := 1 else col := col + 1
  return { w with off := w.off + b.size, line, col }

def WState.leaf (w : WState) (kind : String) (form : Nat) (parent : Option Nat) (b : ByteArray)
    (region : Option (String × String) := none) : WState :=
  let i := w.ns.size
  let w' := w.advance b
  { w' with ns := w.ns.push ⟨kind, form, parent, i + 1, w.off, w'.off, w.line, w.col, w'.line, w'.col, b, region⟩ }

/-- The bytes a region node stands for in its host: the embedded file printed and mapped back. -/
def regionBytes (fetch : String → Option DataVal) (tree : String) (mapB : ByteArray) : Except String ByteArray := do
  let some fv := fetch tree | throw s!"missing region tree {tree}"
  let some fi := fileInfo? fv | throw s!"{tree} is not a syntax file"
  let segs ← decodeMap mapB
  let dec ← printNode fetch 100000 fi.root ByteArray.empty
  applyMap segs dec

/-- Walk a node in pre-order onto the state. `kindsOf` names a grammar's kind codes. -/
def walk (fetch : String → Option DataVal) (kindsOf : String → Array String) :
    Nat → Array String → DataVal → Option Nat → WState → Except String WState
  | 0, _, _, _, _ => throw "syntax tree too deep"
  | f + 1, ks, d, parent, w =>
    match d with
    | .con t k args =>
      if t != tNode then throw "not a syntax node" else
      match k, args with
      | 0, [kd, .lit (.bytes b)] => pure (w.leaf (ks.getD ((natOf? kd).getD 0) "") 0 parent b)
      | 1, [.lit (.bytes b)] => pure (w.leaf "" 2 parent b)
      | 2, [kd] => pure (w.leaf (ks.getD ((natOf? kd).getD 0) "") 3 parent ByteArray.empty)
      | 3, [kd, kids] => do
        let some cs := nodesList (d.size + 1) kids [] | throw "bad children"
        let i := w.ns.size
        let me : SNode := ⟨ks.getD ((natOf? kd).getD 0) "", 1, parent, i + 1, w.off, w.off, w.line, w.col, w.line, w.col,
          ByteArray.empty, none⟩
        let mut w := { w with ns := w.ns.push me }
        for c in cs do
          w ← walk fetch kindsOf f ks c (some i) w
        let fin := w
        pure { w with ns := w.ns.modify i fun n => { n with last := fin.ns.size, be := fin.off, el := fin.line, ec := fin.col } }
      | 4, [.lit (.str key)] => do
        let some iv := fetch key | throw s!"missing syntax item {key}"
        let some it := itemInfo? iv | throw s!"{key} is not a syntax item"
        let ks' := kindsOf it.grammar
        let mut w := w
        for c in it.leading ++ it.core do
          w ← walk fetch kindsOf f ks' c parent w
        pure (if it.trailing.size == 0 then w else w.leaf "" 2 parent it.trailing)
      | 5, [.lit (.str plugin), .lit (.str tree), _, _, .lit (.bytes mapB)] => do
        let b ← regionBytes fetch tree mapB
        pure (w.leaf "@region" 4 parent b (some (plugin, tree)))
      | _, _ => throw "not a syntax node"
    | _ => throw "not a syntax node"

/-- One walked tree: the prefix of its node ids, the `File` of its node rows, its grammar and its nodes. -/
structure STree where
  pre : String
  file : String
  grammar : String
  ns : Array SNode
  deriving Inhabited, BEq

def STree.id (t : STree) (i : Nat) : String := t.pre ++ toString i

/-- The trees of a stored file: its own, then the embedded tree of every region, depth first. -/
def fileTrees (fetch : String → Option DataVal) (kindsOf : String → Array String) (path : String) (d : DataVal) :
    Except String (List STree) := go 8 (path ++ "#") path d
where
  go : Nat → String → String → DataVal → Except String (List STree)
    | 0, _, _, _ => throw "regions nested too deeply"
    | n + 1, pre, file, d => do
      let some fi := fileInfo? d | throw s!"{file}: not a syntax file"
      let w ← walk fetch kindsOf 100000 (kindsOf fi.head.grammar) fi.root none {}
      let me : STree := ⟨pre, file, fi.head.grammar, w.ns⟩
      let mut out : List STree := [me]
      for i in [0:w.ns.size] do
        match (w.ns[i]?).bind (·.region) with
        | some (_, tree) =>
          let some cv := fetch tree | throw s!"missing region tree {tree}"
          let hostId := me.id i
          out := out ++ (← go n (hostId ++ "/") hostId cv)
        | none => pure ()
      return out

/-! ## Rows -/

/-- The value of a C-style escape sequence (`\n`, `\x41`, `é`, `\u{1F600}`, a line continuation), or of a doubled
brace (`{{`). -/
def cookEscape (s : String) : String :=
  let cs := s.toList
  let hexVal (ds : List Char) : Option Nat := ds.foldlM (fun acc c =>
    if c.isDigit then some (acc * 16 + (c.toNat - '0'.toNat))
    else if 'a' ≤ c && c ≤ 'f' then some (acc * 16 + (c.toNat - 'a'.toNat + 10))
    else if 'A' ≤ c && c ≤ 'F' then some (acc * 16 + (c.toNat - 'A'.toNat + 10))
    else none) 0
  let ofCode (ds : List Char) : String := match hexVal ds with
    | some n => if n < 0x110000 && !(0xD800 ≤ n && n < 0xE000) then String.singleton (Char.ofNat n) else s
    | none => s
  match cs with
  | ['{', '{'] => "{"
  | ['}', '}'] => "}"
  | '\\' :: rest =>
    match rest with
    | ['n'] => "\n" | ['t'] => "\t" | ['r'] => "\r" | ['0'] => String.singleton (Char.ofNat 0)
    | ['b'] => String.singleton (Char.ofNat 8) | ['f'] => String.singleton (Char.ofNat 12)
    | ['v'] => String.singleton (Char.ofNat 11) | ['a'] => String.singleton (Char.ofNat 7)
    | 'x' :: ds => ofCode ds
    | 'u' :: '{' :: ds => ofCode (ds.filter (· != '}'))
    | 'u' :: ds => ofCode ds
    | 'U' :: ds => ofCode ds
    | '\n' :: _ => ""
    | '\r' :: _ => ""
    | [c] => String.singleton c
    | _ => s
  | _ => s

#guard cookEscape "\\n" == "\n" && cookEscape "\\x41" == "A" && cookEscape "\\u00e9" == "é" &&
  cookEscape "\\u{41}" == "A" && cookEscape "\\\"" == "\"" && cookEscape "{{" == "{" && cookEscape "\\\n" == ""

def utf8 (b : ByteArray) : String := (String.fromUTF8? b).getD ""

/-- The bytes of a node's whole subtree, escape tokens in it cooked. -/
def subtreeText (lf : LiteralForm) (ns : Array SNode) (i : Nat) : String := Id.run do
  let n := ns.getD i default
  let mut out := ""
  for j in [i:n.last] do
    let m := ns.getD j default
    if m.form == 0 || m.form == 2 then
      out := out ++ (if lf.escapes.contains m.kind then cookEscape (utf8 m.text) else utf8 m.text)
  return out

/-- The non-gap children of each node. -/
def childrenOf (ns : Array SNode) : Array (Array Nat) := Id.run do
  let mut cs : Array (Array Nat) := Array.replicate ns.size #[]
  for i in [0:ns.size] do
    let n := ns.getD i default
    if n.isSyntax then
      match n.parent with
      | some p => cs := cs.modify p (·.push i)
      | none => pure ()
  return cs

/-- The cooked value of a string-literal branch: its content cooked, its delimiters dropped; `none` when it has a hole
or a child that is neither content, escape nor a delimiter token. With `holes`, a hole is `{}` instead, and only a
literal that has one gives a value: the text `eval_string` starts from for a template. -/
def literalOf (lf : LiteralForm) (ns : Array SNode) (i : Nat) (holes : Bool := false) : Option String := Id.run do
  let n := ns.getD i default
  if n.form != 1 || !lf.strings.contains n.kind then return none
  let mut out := ""
  let mut seen := false
  let mut j := i + 1
  for _ in [0:n.last] do
    if j ≥ n.last then break
    let m := ns.getD j default
    if lf.holes.contains m.kind then
      if holes then out := out ++ "{}"; seen := true; j := m.last; continue
      else return none
    if lf.content.contains m.kind then out := out ++ subtreeText lf ns j
    else if lf.escapes.contains m.kind then out := out ++ cookEscape (utf8 m.text)
    else if m.form == 2 then out := out ++ utf8 m.text
    else if m.form != 0 then return none
    j := m.last
  return if holes && !seen then none else some out

open Noema.Query.Datalog

/-- Which syntax relations a program reads, and which `node` kinds (`none`: every kind). -/
structure Want where
  node : Bool := false
  kinds : Option (List String) := none
  child : Bool := false
  text : Bool := false
  literal : Bool := false
  region : Bool := false
  encloses : Bool := false
  template : Bool := false
  datapath : Bool := false
  deriving Inhabited

/-- The syntax rows of all trees, by relation. -/
structure Rows where
  node : Array (List Val) := #[]
  child : Array (List Val) := #[]
  text : Array (List Val) := #[]
  literal : Array (List Val) := #[]
  region : Array (List Val) := #[]
  encloses : Array (List Val) := #[]
  template : Array (List Val) := #[]
  /-- `@datapath(Node, Segments)`: a data-tree node's key path, `Datalog.encodeSegs` -/
  datapath : Array (List Val) := #[]
  deriving Inhabited

/-- A construct's span in its file, for `encloses`. -/
structure Span where
  name : String
  sl : Nat
  sc : Nat
  el : Nat
  ec : Nat

def le2 (a b : Nat × Nat) : Bool := a.1 < b.1 || (a.1 == b.1 && a.2 ≤ b.2)

/-- The innermost span holding `(sl, sc)-(el, ec)`. -/
def innermost (cs : Array Span) (sl sc el ec : Nat) : Option String :=
  (cs.foldl (fun (best : Option Span) c =>
    if le2 (c.sl, c.sc) (sl, sc) && le2 (el, ec) (c.el, c.ec) then
      match best with
      | none => some c
      | some b => if le2 (b.sl, b.sc) (c.sl, c.sc) && le2 (c.el, c.ec) (b.el, b.ec) then some c else best
    else best) none).map (·.name)

/-- The key path of the members and scalars of a data tree (`DataForm`), root first: a member adds its key, an item of
a sequence its position. `none` for every other node, for a member's key node and for what lies inside a key or a
string literal. -/
def dataPaths (lf : LiteralForm) (df : DataForm) (ns : Array SNode) : Array (Option (List String)) := Id.run do
  let kids := childrenOf ns
  let mut out : Array (Option (List String)) := Array.replicate ns.size none
  -- the reversed path of each node walked, whether it is walked, and the items seen so far under each sequence node
  let mut rev : Array (List String) := Array.replicate ns.size []
  let mut walked : Array Bool := Array.replicate ns.size false
  let mut isKey : Array Bool := Array.replicate ns.size false
  let mut items : Array Nat := Array.replicate ns.size 0
  for i in [0:ns.size] do
    let n := ns.getD i default
    if !n.isSyntax || isKey.getD i false then continue
    let (base, skip) := match n.parent with
      | some p => (rev.getD p [], lf.strings.contains (ns.getD p default).kind || !walked.getD p false)
      | none => ([], false)
    if skip then continue
    walked := walked.modify i fun _ => true
    let mut path := base
    match n.parent with
    | some p =>
      match df.sequences.find? (·.1 == (ns.getD p default).kind) with
      | some (_, skip) =>
        if !skip.contains n.kind then
          path := toString (items.getD p 0) :: path
          items := items.modify p (· + 1)
      | none => pure ()
    | none => pure ()
    let member := df.members.find? (·.1 == n.kind)
    match member with
    | some (_, keyAt, pre) =>
      let k := keyAt.foldl (fun (c : Option Nat) j => c.bind fun c => (kids.getD c #[])[j]?) (some i)
      let key := match k with
        | some k => (literalOf lf ns k).getD (subtreeText lf ns k)
        | none => "{}"
      path := (pre ++ key) :: path
      match k with
      | some k => isKey := isKey.modify k fun _ => true
      | none => pure ()
    | none => pure ()
    rev := rev.modify i fun _ => path
    if member.isSome || df.scalars.contains n.kind then out := out.modify i fun _ => some path.reverse
  return out

/-- Add the rows of one tree. `lf` is its grammar's literal form and `df` its data form; `cs` the constructs of its
host file and `host` the host path; `at_` the span that stands for the tree in its host (a region's embedded tree is
held where its region is). -/
def Rows.add (r : Rows) (w : Want) (lf : LiteralForm) (cs : Array Span) (host : String)
    (at_ : Option (Nat × Nat × Nat × Nat)) (t : STree) (df : DataForm := {}) : Rows := Id.run do
  let s (x : String) : Val := .str x
  let mut r := r
  let ns := t.ns
  for i in [0:ns.size] do
    let n := ns.getD i default
    if !n.isSyntax then continue
    let id := t.id i
    if w.node && (w.kinds.map (·.contains n.kind)).getD true then
      r := { r with node := r.node.push [s id, s n.kind, s t.file, .nat n.bs, .nat n.be] }
    if w.text && n.form == 0 then r := { r with text := r.text.push [s id, s (utf8 n.text)] }
    if w.literal && !lf.fromResolver && n.form == 1 then
      match literalOf lf ns i with
      | some v => r := { r with literal := r.literal.push [s id, s v] }
      | none => pure ()
    if w.template && n.form == 1 then
      match literalOf lf ns i (holes := true) with
      | some v => r := { r with template := r.template.push [s id, s v] }
      | none => pure ()
    if w.region && n.form == 4 then
      match n.region with
      | some (plugin, _) => r := { r with region := r.region.push [s id, s plugin, s (id ++ "/0")] }
      | none => pure ()
    if w.encloses then
      let (sl, sc, el, ec) := at_.getD (n.sl, n.sc, n.el, n.ec)
      r := { r with encloses := r.encloses.push [s ((innermost cs sl sc el ec).getD ("file:" ++ host)), s id] }
  if w.child then
    let kids := childrenOf ns
    for i in [0:kids.size] do
      let ks := kids.getD i #[]
      for j in [0:ks.size] do
        r := { r with child := r.child.push [s (t.id i), .nat j, s (t.id (ks.getD j 0))] }
  if w.datapath && (!df.members.isEmpty || !df.sequences.isEmpty) then
    let ps := dataPaths lf df ns
    for i in [0:ps.size] do
      match ps.getD i none with
      | some p => r := { r with datapath := r.datapath.push [s (t.id i), s (encodeSegs p)] }
      | none => pure ()
  return r

/-- The id of the host-file node that holds a node: itself, or the region an embedded tree's node lies in. -/
def topId (id : String) : String :=
  match id.splitOn "#" with
  | p :: rest => p ++ "#" ++ (("#".intercalate rest).splitOn "/").headD ""
  | [] => id

#guard topId "web/a.md#12/3/4" == "web/a.md#12" && topId "web/a.ts#7" == "web/a.ts#7"

/-- The span of a node id `<prefix><i>` within the trees of one file. -/
def spanOf (ts : List STree) (id : String) : Option SNode :=
  ts.findSome? fun t =>
    if id.startsWith (t.pre : String) then
      match (id.drop t.pre.length).toString.toNat? with
      | some i => if i < t.ns.size then t.ns[i]? else none
      | none => none
    else none

/-- The node of a host tree with exactly the byte range `[lo, hi)`, the deepest when several share it; else the smallest
node holding it, and `false`. -/
def nodeAt (t : STree) (lo hi : Nat) : Option (Nat × Bool) := Id.run do
  let mut exact : Option Nat := none
  let mut best : Option Nat := none
  for i in [0:t.ns.size] do
    let n := t.ns.getD i default
    if !n.isSyntax then continue
    if n.bs == lo && n.be == hi then exact := some i
    if n.bs ≤ lo && hi ≤ n.be then
      match best with
      | none => best := some i
      | some b =>
        let m := t.ns.getD b default
        if n.be - n.bs ≤ m.be - m.bs then best := some i
  match exact with
  | some i => return some (i, true)
  | none => return best.map (·, false)

end Noema.Query.SynRel
