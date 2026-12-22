import Lean.Data.Json
import TypeScriptPlugin.Export
import Noema.Query.SemanticIndex
import Std.Data.HashMap
/-!
# The checked program as a tree (WG-6576)

The export (`TSX1`) lists the nodes of the checked AST in pre-order with the id of their parent, so the children of a
node are the records whose parent is its id, in source order. `Tree` indexes them: a node by id, its children, its
literal value (`TEXT`), and the symbols and files its records name.
-/
namespace TypeScriptPlugin.JsTree

open TypeScriptPlugin.Export

/-- What a module-scope name denotes once the import and export tables are followed. -/
inductive Res where
  /-- a declaration node: a function, a variable, a class, an enum or a namespace -/
  | decl (node : Nat)
  /-- a module namespace object: the root node of the module -/
  | ns (sf : Nat)
  /-- a binding of a module outside the project (a package, a library file) -/
  | external
  /-- no such export, an ambiguous star export, or a cycle of re-exports -/
  | missing
  deriving BEq, Repr, Inhabited

/-- The immutable input of all per-tree indexes. An edited input has a
different type of index, even when every file and node ID is unchanged. -/
structure TreeSource where
  /-- Raw records, before resolving lexical shorthand bindings. -/
  records : Array NodeRec
  /-- `none` denotes an older export with no decorator convention. -/
  legacyDecorators : Option Bool := some false
  decoratorMetadata : Bool := false
  /-- Compiler-injected helpers, in evaluation order within each declaration. -/
  metadata : Std.HashMap Nat (List MetadataRec) := {}
  /-- A legacy application whose helper is not the modeled inline helper. -/
  decoratorHelperRefusals : Std.HashMap Nat String := {}
  intrinsics : List (Nat × String) := []
  defineFields : Bool := true
  fieldModeKnown : Bool := true
  nativeFields : Bool := true
  /-- Default parameters stay in the formal list from ES2015 onward. -/
  nativeDefaultParameters : Bool := true
  texts : Std.HashMap Nat JsStr
  syms : Array SymRec
  /-- The checker types, by index minus one (the type field of a node is the index, `0` for none). -/
  types : Array TypeRec := #[]
  files : Array FileRec
  /-- The source text of each file (UTF-16 code units), by file index minus one. The export does not record an
  operator that is not a child node (the `-` of a prefix expression), so the translation reads it here. -/
  srcs : Array (Array UInt16) := #[]
  /-- The project file an import or export declaration (or a dynamic import) names, by the node of the declaration. A
  module reference to a file outside the project (a package, a library file) has no entry. -/
  targetOf : Std.HashMap Nat Nat := {}
  /-- The compiler's decision for a top-level import or re-export. The
  original source target remains available even for erased requests. -/
  runtimeRequests : Std.HashMap Nat Bool := {}
  /-- The import or export declarations whose module is a source file of the project that this program does not export
  (WG-6752): a file of another program of the same ingest, by the node of the declaration (the hex of its file name). A
  declaration-only target cannot provide an implementation either. -/
  otherProgOf : Std.HashMap Nat String := {}
  /-- The declaration file of each symbol declared outside the project's files (`ORIGIN`, WG-6643), by symbol index. -/
  origins : Std.HashMap Nat String := {}

/-- Only this module can construct or update this record. The source is a
type parameter, with no runtime test or structural traversal on a hit. -/
structure TreeIndexes (source : TreeSource) where
  private mk ::
  nodes : Array NodeRec
  kids : Array (Array Nat)
  /-- The root (`SourceFile`) node of each project file, by file index: the module record of the file. -/
  sfOf : Std.HashMap Nat Nat := {}
  /-- Local declarations with captures or observable identity, allocated once per
  activation (`closureFnDecls`), by node and by symbol. -/
  closureFns : Std.HashSet Nat := {}
  closureFnSyms : Std.HashSet Nat := {}
  /-- Hiding optional-chain markers is the only permitted local view edit.
  It can affect child traversal, never declaration or alias bindings. -/
  childEdits : Std.HashMap Nat (Array Nat) := {}
  childLists : Option (Array (List NodeRec)) := none
  walks : Std.HashMap Nat (Thunk (List NodeRec)) := {}
  /-- The texts of the checker's object or primitive types (an object, an enum or a non-primitive flag, not a type
  parameter), once (WG-6734): `memberNonNullish` looked each union member up by a scan of every type of the program.
  `none` for a tree not made by `ofDoc`, whose lookups scan. -/
  nonNullTexts : Option (Std.HashSet String) := none
  /-- The binding each alias node resolves to, computed on first use (`JsModules.withAliasMemo`, WG-6762). Empty for a tree
  without it: lookups resolve afresh. -/
  aliasMemo : Std.HashMap Nat (Thunk Res) := {}
  /-- The smallest start of an identifier node with a given symbol in a given file, by `(symbol, file)`, built on first use
  (WG-6762): "is the name used earlier in its file" was a scan of every node of the program per declaration. `none` for a
  tree not made by `ofDoc`, whose lookups scan. -/
  identMin : Option (Thunk (Std.HashMap (Nat × Nat) Nat)) := none
  /-- Shared by all consumers of this tree. Hand-built trees can omit the index. -/
  semantics : Option (Thunk Noema.Query.SemanticIndex) := none

structure Tree extends TreeSource where
  copyChildren : Bool := false
  indexes : TreeIndexes toTreeSource

@[inline] def Tree.nodes (t : Tree) := t.indexes.nodes
@[inline] def Tree.kids (t : Tree) := t.indexes.kids
@[inline] def Tree.sfOf (t : Tree) := t.indexes.sfOf
@[inline] def Tree.closureFns (t : Tree) := t.indexes.closureFns
@[inline] def Tree.closureFnSyms (t : Tree) := t.indexes.closureFnSyms

/-- Start an uncached reference evaluation without losing local view edits. -/
def Tree.forScan (t : Tree) : Tree :=
  { t with copyChildren := true, indexes := {
      nodes := t.nodes, kids := t.kids, sfOf := t.sfOf, closureFns := t.closureFns,
      closureFnSyms := t.closureFnSyms, childEdits := t.indexes.childEdits } }

/-- A JavaScript string of ASCII names as a Lean string (code units above 127 are not expected in names). -/
def unitsStr (u : JsStr) : String :=
  String.ofList (u.toList.map (fun (c : UInt16) => Char.ofNat c.toNat))

/-- A Lean string as UTF-16 code units (a supplementary character becomes a surrogate pair). -/
def utf16Units (s : String) : Array UInt16 :=
  s.toList.foldl (fun (acc : Array UInt16) (c : Char) =>
    let v := c.toNat
    if v < 65536 then acc.push (UInt16.ofNat v)
    else
      let w := v - 65536
      (acc.push (UInt16.ofNat (55296 + w / 1024))).push (UInt16.ofNat (56320 + w % 1024))) #[]

/-- The kinds that declare a member of an object, a class or a type, not a binding of a scope: a declaring identifier under
one of them names a property. -/
def memberDeclKinds : List String :=
  ["PropertyAssignment", "ShorthandPropertyAssignment", "PropertyDeclaration", "MethodDeclaration", "PropertySignature",
   "MethodSignature", "GetAccessor", "SetAccessor", "EnumMember"]

def moduleAliasKinds : List String := ["ImportSpecifier", "ImportClause", "NamespaceImport", "NamespaceExport", "ExportSpecifier"]

/-- The kinds between a module-level binding's declaration and its source file. -/
def moduleDeclPathKinds : List String :=
  ["VariableDeclaration", "VariableDeclarationList", "VariableStatement", "ImportSpecifier", "NamedImports", "ImportClause",
   "NamespaceImport", "ImportDeclaration", "ImportEqualsDeclaration", "FunctionDeclaration", "ClassDeclaration",
   "EnumDeclaration"]

/-- The expression tree uses the checker's lexical symbol for a shorthand identifier. The raw export
retains the property symbol on the name and records its value binding on the parent. Older exports
can resolve a unique module binding. An unresolved or ambiguous name keeps its property symbol. -/
def resolveShorthands (ns : Array NodeRec) (kids : Array (Array Nat)) (syms : Array SymRec) : Array NodeRec := Id.run do
  let node? (id : Nat) : Option NodeRec := ns[id - 1]?
  let nameOf (sym : Nat) : String := match syms[sym - 1]? with | some r => unitsStr r.name | none => ""
  -- the declaring identifiers of each (file, name): an identifier whose symbol is declared at its parent
  let mut decl : Std.HashMap (Nat × String) (Array (Nat × Nat)) := {}
  let mut shorts : Array (Nat × Nat) := #[]
  for n in ns do
    if n.kind == "ShorthandPropertyAssignment" then
      match (kids[n.id - 1]?.getD #[]).toList.filterMap node? with
      | [nm] => if nm.kind == "Identifier" && nm.sym != 0 then shorts := shorts.push (n.id, nm.id)
      | _ => pure ()
    if n.kind == "Identifier" && n.sym != 0 then
      match syms[n.sym - 1]?, node? n.parent with
      | some r, some p =>
        if r.declFile == n.file && p.file == n.file && r.declPos == p.start && !memberDeclKinds.contains p.kind then
          let key := (n.file, nameOf n.sym)
          let xs := decl.getD key #[]
          if !xs.any (·.1 == n.sym) then decl := decl.insert key (xs.push (n.sym, p.id))
      | _, _ => pure ()
  let atModule (d : Nat) : Bool := Id.run do
    let mut cur := d
    for _ in [0:16] do
      match node? cur with
      | none => return false
      | some x =>
        if x.kind == "SourceFile" then return true
        if !moduleDeclPathKinds.contains x.kind then return false
        cur := x.parent
    return false
  let mut out := ns
  for (mId, nmId) in shorts do
    match node? mId, node? nmId with
    | some m, some nm =>
      if m.sym != 0 then
        if m.sym != nm.sym && (syms[m.sym - 1]?).map (·.name) == (syms[nm.sym - 1]?).map (·.name) then
          out := out.modify (nmId - 1) fun r => { r with sym := m.sym }
      else
        match (decl.getD (nm.file, nameOf nm.sym) #[]).toList with
        | [(s, d)] => if atModule d then out := out.modify (nmId - 1) fun r => { r with sym := s }
        | _ => pure ()
    | _, _ => pure ()
  return out

def fnLikeKindsT : List String :=
  ["FunctionDeclaration", "FunctionExpression", "ArrowFunction", "MethodDeclaration", "Constructor", "GetAccessor", "SetAccessor"]

/-- The function declarations that translate as closures (WG-6752): a function declared as a statement of a function body
that uses a variable (or parameter) of a function around it, or such a function declaration, is a closure over those
bindings. The same applies when the declaration escapes as a value, even without captures.
References before the declaration require a binding at function entry. The translator
checks that its environment exists then, rather than capturing an uninitialized local.
This includes async functions and excludes generators. Returns the declarations by
node and their names' symbols. -/
def closureFnDecls (ns : Array NodeRec) (kids : Array (Array Nat)) (syms : Array SymRec) :
    Std.HashSet Nat × Std.HashSet Nat := Id.run do
  let node? (id : Nat) : Option NodeRec := ns[id - 1]?
  let kidsOf (id : Nat) : List NodeRec := (kids[id - 1]?.getD #[]).toList.filterMap node?
  -- the identifiers of each symbol, by start (for the use-before-declaration test)
  let mut refs : Std.HashMap Nat (Array NodeRec) := {}
  for n in ns do
    if n.kind == "Identifier" && n.sym != 0 then refs := refs.insert n.sym ((refs.getD n.sym #[]).push n)
  let inside (n : NodeRec) (f p : Nat) : Bool := f == n.file && n.start ≤ p && p < n.stop
  -- the candidates: a non-generator declaration with a body, directly in the body block of a function
  let mut cands : Array (NodeRec × Nat × Array NodeRec × Array NodeRec) := #[]
  for n in ns do
    if n.kind == "FunctionDeclaration" then
      let ks := kidsOf n.id
      let okShape := ks.any (·.kind == "Block") && !ks.any (·.kind == "AsteriskToken")
      let inBody := match node? n.parent with
        | some b => b.kind == "Block" && (node? b.parent).any (fun f => fnLikeKindsT.contains f.kind)
        | none => false
      let nameSym := match ks.find? (·.kind == "Identifier") with | some i => i.sym | none => 0
      if okShape && inBody && nameSym != 0 then
        -- the functions around it, and the identifiers below it
        let mut fns : Array NodeRec := #[]
        let mut cur := n.parent
        for _ in [0:256] do
          match node? cur with
          | some x =>
            if fnLikeKindsT.contains x.kind then fns := fns.push x
            cur := x.parent
          | none => break
        let mut ids : Array NodeRec := #[]
        let mut todo : Array Nat := #[n.id]
        while true do
          let some x := todo.back? | break
          todo := todo.pop
          for k in kidsOf x do
            if k.kind == "Identifier" && k.sym != 0 then ids := ids.push k
            todo := todo.push k.id
        cands := cands.push (n, nameSym, fns, ids)
  let mut out : Std.HashSet Nat := {}
  let mut outSyms : Std.HashSet Nat := {}
  for _ in [0:8] do
    let mut changed := false
    for (n, nameSym, fns, ids) in cands do
      if out.contains n.id then continue
      let mut caps := false
      let mut ok := true
      for d in ids do
        match syms[d.sym - 1]? with
        | some s =>
          -- A block-local class is a lexical binding, allocated on each activation.
          let isVar := s.flags &&& 35 != 0 || outSyms.contains d.sym
          if s.declFile != 0 && isVar && !inside n s.declFile s.declPos && fns.any (fun f => inside f s.declFile s.declPos) then
            caps := true
            if !(s.declFile == n.file && s.declPos < n.start) then ok := false
        | none => pure ()
      -- a reference inside its own body is a recursive call before the binding is made: not this case
      let selfRef := (refs.getD nameSym #[]).any fun r => inside n r.file r.start && r.start != (kidsOf n.id |>.find? (·.kind == "Identifier") |>.map (·.start) |>.getD 0)
      -- A returned or otherwise exposed local declaration has one identity
      -- per activation, even with an empty environment. Direct calls alone
      -- need no function object. Ignore the name on the declaration itself.
      let escapes := (refs.getD nameSym #[]).any fun r =>
        r.file == n.file && !inside n r.file r.start && !(node? r.parent).any fun p =>
          p.kind == "CallExpression" && (kidsOf p.id).head?.any (·.id == r.id)
      if (caps || escapes) && ok && !selfRef then
        out := out.insert n.id
        outSyms := outSyms.insert nameSym
        changed := true
    if !changed then break
  return (out, outSyms)

/-- Keep the historical OPTIONS representation. Decode the key/value pairs
without treating strings in nested arrays such as compiler libraries as flags. -/
private def classOptions (d : Doc) : List (String × Bool) := Id.run do
  for line in d.lines do
    if let ⟨"OPTIONS", [.h text]⟩ := line then
      let .ok (.arr entries) := Lean.Json.parse (unitsStr text) | return []
      return entries.toList.filterMap fun e =>
        match e with
        | .arr #[.str key, .bool value] => some (key, value)
        | _ => none
  return []

/-- Canonical semantic order is the original TSX1 TypeFlags ABI.
The document retains the compiler's raw bitsets, including any bits the
native interpreter cannot classify. Historical TS6 documents predate the
layout header and used the following different order. -/
private def historicalSix : List Nat :=
  [0, 1, 5, 6, 8, 16, 7, 10, 11, 13, 15, 12, 9, 14, 4, 2, 3, 18, 19, 20, 27, 28,
    21, 25, 26, 24, 17, 22, 23].map (fun i => 1 <<< i)

private def semanticFlags (layout : List Nat) : Nat → Nat :=
  let pairs := layout.zipIdx.map fun (raw, i) => (raw, 1 <<< i)
  let known := layout.foldl (· ||| ·) 0
  fun raw =>
    if raw &&& known != raw then 1 -- unknown bits cannot establish a precise type
    else pairs.foldl (fun f p => if raw &&& p.1 != 0 then f ||| p.2 else f) 0

private def semanticTypes (d : Doc) : Array TypeRec := Id.run do
  let hdr := d.lines.takeWhile fun l => phase l.tag == some 0
  let version := hdr.findSome? fun l => match l with
    | ⟨"TOOL", [.w "typescript", .h v]⟩ => some (unitsStr v)
    | _ => none
  let layout := (hdr.findSome? typeMasks?).getD
    (if version.any (·.startsWith "6.") then historicalSix
     else if version.any (fun v => !v.startsWith "5." && !v.startsWith "4.") then []
     else (List.range 29).map (fun i => 1 <<< i))
  let normalize := semanticFlags layout
  return d.types.toArray.map fun ty => { ty with flags := normalize ty.flags }

#guard semanticFlags historicalSix 1048576 == 524288
#guard semanticFlags historicalSix (32768 ||| 2048) == 1280
#guard semanticFlags historicalSix 134217728 == 1048576
#guard semanticFlags historicalSix 4096 == 2048
#guard semanticFlags historicalSix 1073741824 == 1

private def TreeSource.ofDoc (d : Doc) (srcs : Array (Array UInt16)) : TreeSource :=
  let texts := d.texts.foldl (fun (m : Std.HashMap Nat JsStr) (t : Nat × JsStr × JsStr) => m.insert t.1 t.2.1) {}
  let targetOf := d.imports.foldl (fun (m : Std.HashMap Nat Nat) (im : ImportRec) =>
    if im.target.startsWith "F" then
      match (im.target.drop 1).toNat? with
      | some f => m.insert im.node f
      | none => m
    else m) {}
  -- A checked project request needs a runtime provider. Never convert an
  -- out-of-unit declaration into an implicit host implementation.
  let otherProgOf := d.imports.foldl (fun (m : Std.HashMap Nat String) (im : ImportRec) =>
    if im.target.startsWith "E" then m.insert im.node (im.target.drop 1).toString
    else m) {}
  let origins := d.origins.foldl (fun (m : Std.HashMap Nat String) (o : Nat × JsStr) => m.insert o.1 (unitsStr o.2)) {}
  let opts := classOptions d
  let decoratorMetadata := (opts.lookup "emitDecoratorMetadata").getD false
  let metadata : Std.HashMap Nat (List MetadataRec) :=
    if decoratorMetadata && opts.lookup "experimentalDecorators" == some true then
      d.metadata.foldl (fun m p => m.insert p.1 (m.getD p.1 [] ++ [p.2])) {}
    else {}
  { records := d.nodes.toArray, texts, syms := d.syms.toArray, types := semanticTypes d,
    legacyDecorators := opts.lookup "experimentalDecorators"
    decoratorMetadata, metadata, intrinsics := d.intrinsics
    decoratorHelperRefusals := d.decoratorGuards.foldl (fun m p => m.insert p.1 p.2) {}
    defineFields := (opts.lookup "useDefineForClassFields").getD true
    fieldModeKnown := (opts.lookup "useDefineForClassFields").isSome && (opts.lookup "nativeClassFields").isSome
    nativeFields := (opts.lookup "nativeClassFields").getD false
    nativeDefaultParameters := (opts.lookup "nativeDefaultParameters").getD true
    runtimeRequests := d.requests.foldl (fun m r => m.insert r.1 r.2) {}
    files := d.files.toArray, srcs, targetOf, otherProgOf, origins }

private def Tree.prepare (source : TreeSource) : Tree :=
  let ns := source.records
  let kids := ns.foldl (fun (acc : Array (Array Nat)) n =>
    if n.parent == 0 then acc else acc.modify (n.parent - 1) (·.push n.id))
    (Array.replicate ns.size #[])
  let sfOf := ns.foldl (fun (m : Std.HashMap Nat Nat) n => if n.parent == 0 then m.insert n.file n.id else m) {}
  let nonNull := source.types.foldl (fun (s : Std.HashSet String) (ty : TypeRec) =>
    if ty.flags &&& (524288 ||| 67108864 ||| 2097152) != 0 && ty.flags &&& 262144 == 0 then s.insert (unitsStr ty.text) else s) {}
  let ns := resolveShorthands ns kids source.syms
  let (closureFns, closureFnSyms) := closureFnDecls ns kids source.syms
  { toTreeSource := source, indexes := {
    nodes := ns, kids, sfOf, closureFns, closureFnSyms,
    nonNullTexts := some nonNull, identMin := some (Thunk.mk fun _ => ns.foldl (fun (m : Std.HashMap (Nat × Nat) Nat) n =>
      if n.kind == "Identifier" then
        match m.get? (n.sym, n.file) with
        | some s => if n.start < s then m.insert (n.sym, n.file) n.start else m
        | none => m.insert (n.sym, n.file) n.start
      else m) {}) } }

/-- Whether `m` is the text of a type of the program that the checker gives an object or primitive kind (and that is not a
type parameter). -/
def Tree.nonNullishTypeText (t : Tree) (m : String) : Bool :=
  match t.indexes.nonNullTexts with
  | some s => s.contains m
  | none => t.types.any fun ty => unitsStr ty.text == m && ty.flags &&& (524288 ||| 67108864 ||| 2097152) != 0 &&
      ty.flags &&& 262144 == 0

/-- TSX1 references are one-based. Zero is the absent reference. Nat
subtraction saturates, so indexing before discriminating aliases entry one. -/
def Tree.node? (t : Tree) : Nat → Option NodeRec
  | 0 => none
  | i + 1 => t.nodes[i]?

def Tree.symbol? (t : Tree) : Nat → Option SymRec
  | 0 => none
  | i + 1 => t.syms[i]?

/-- Whether an identifier with symbol `sym` starts before `start` in file `file`: the same answer as a scan of every node
(WG-6762), from the index when the tree has one. -/
def Tree.identBefore (t : Tree) (sym file start : Nat) : Bool :=
  match t.indexes.identMin with
  | some th => ((th.get).get? (sym, file)).any (· < start)
  | none => t.nodes.any fun m => m.kind == "Identifier" && m.sym == sym && m.file == file && m.start < start

def Tree.childIds (t : Tree) (id : Nat) : Array Nat :=
  let i := id - 1
  if !t.indexes.childEdits.isEmpty then t.indexes.childEdits.getD i (t.kids.getD i #[])
  else t.kids.getD i #[]

/-- The children of a node, in source order. -/
def Tree.children (t : Tree) (id : Nat) : List NodeRec :=
  if let some lists := t.indexes.childLists then
    if t.indexes.childEdits.isEmpty || !t.indexes.childEdits.contains (id - 1) then lists.getD (id - 1) []
    else (t.childIds id).toList.filterMap t.node?
  else (t.childIds id).toList.filterMap t.node?

/-- The tree with the `?.` token of one optional-chain link hidden from its children (ECMA-262 OptionalChain): the
translation tests the receiver of the link itself, then translates the link as an ordinary access under this tree. -/
def Tree.hideQDot (t : Tree) (id : Nat) : Tree :=
  let ks := (t.childIds id).filter fun i => (t.node? i).all fun n => n.kind != "QuestionDotToken"
  if t.copyChildren then
    { t with indexes := { t.forScan.indexes with
        kids := t.kids.modify (id - 1) (fun _ => ks),
        childEdits := t.indexes.childEdits.erase (id - 1) } }
  else { t with indexes := { t.indexes with childEdits := t.indexes.childEdits.insert (id - 1) ks } }

/-- Pre-order traversal with an exact depth bound on a checked tree. -/
def Tree.descend : Nat → Tree → Nat → List NodeRec
  | 0, _, _ => []
  | n + 1, t, id => (t.children id).flatMap fun c => c :: Tree.descend n t c.id

def Tree.withWalks (t : Tree) (roots : List Nat) : Tree := Id.run do
  if !t.indexes.childEdits.isEmpty || t.copyChildren then return t
  let lists := t.kids.map fun ids => ids.toList.filterMap t.node?
  let base := { t with indexes := { t.indexes with childLists := some lists, walks := {} } }
  let walks := roots.foldl (fun (m : Std.HashMap Nat (Thunk (List NodeRec))) id =>
    m.insert id (Thunk.mk fun _ => Tree.descend base.nodes.size base id)) {}
  return { base with indexes := { base.indexes with walks } }

/-- Build lazy bindings from this tree. No alias table from another source
can be assigned to the tree by a record update. -/
def Tree.withAliases (t : Tree) (resolve : Tree → NodeRec → Res) : Tree :=
  let memo := t.nodes.foldl (fun (m : Std.HashMap Nat (Thunk Res)) n =>
    if moduleAliasKinds.contains n.kind then m.insert n.id (Thunk.mk fun _ => resolve t n) else m) {}
  { t with indexes := { t.indexes with aliasMemo := memo } }

def Tree.symName (t : Tree) (sym : Nat) : String :=
  if sym == 0 then "" else
  match t.symbol? sym with
  | some s => unitsStr s.name
  | none => ""

/-- The source text of a node. -/
def Tree.srcText (t : Tree) (n : NodeRec) : String :=
  match t.srcs[n.file - 1]? with
  | some src => unitsStr (src.extract n.start n.stop)
  | none => ""

/-- The name a name node spells: its symbol's name, or its source text when the checker gave it no symbol (a property of
an index signature, `r.a` on a `Record<string, number>`). -/
def Tree.nameOf (t : Tree) (n : NodeRec) : String := if n.sym == 0 then t.srcText n else t.symName n.sym

def Tree.fileName (t : Tree) (idx : Nat) : String :=
  match t.files[idx - 1]? with
  | some f => unitsStr f.path
  | none => "?"

/-- The checker's type of a node, if it has one. -/
def Tree.typeOf? (t : Tree) (n : NodeRec) : Option TypeRec := if n.ty == 0 then none else t.types[n.ty - 1]?

/-- Whether the checker's type of a node may be an object (a reference with identity): an object, intersection,
type-parameter or non-primitive type, or a union with a member that is not a primitive or a literal. A claim of the
checker, used only to decide that a function must observe identity through the heap. -/
def Tree.mayBeObject (t : Tree) (n : NodeRec) : Bool :=
  match t.typeOf? n with
  | none => false
  | some ty =>
    if ty.flags &&& (32 ||| 1024) != 0 then false   -- an enum or an enum member
    else if ty.flags &&& 3 != 0 then true          -- any or unknown: may be an object
    else if ty.flags &&& (524288 ||| 2097152 ||| 262144 ||| 67108864 ||| 8388608 ||| 16777216 ||| 33554432) != 0 then true
    else if ty.flags &&& 1048576 != 0 then
      let prims := ["number", "string", "boolean", "true", "false", "null", "undefined", "bigint", "void"]
      let isPrim (m : String) : Bool :=
        prims.contains m || m.startsWith "\"" || (!m.isEmpty && (m.front.isDigit || m.front == '-'))
      ((unitsStr ty.text).splitOn " | ").any fun m => !isPrim m
    else false

/-- The value of a literal node (its `TEXT` record's value). -/
def Tree.literal? (t : Tree) (id : Nat) : Option JsStr := t.texts.get? id

/-- Primitive string, string literal, template literal or string mapping.
The execution still checks the value tag. A cast alone cannot establish it. -/
def Tree.primitiveString (t : Tree) (n : NodeRec) : Bool :=
  (t.typeOf? n).any fun ty =>
    let strings := 4 ||| 128 ||| 134217728 ||| 268435456
    ty.flags != 0 && ty.flags &&& strings == ty.flags

def checkedStringNames : List String :=
  ["toLowerCase", "toUpperCase", "charAt", "at", "lastIndexOf"]

private def erasedView (k : String) : Bool :=
  ["ParenthesizedExpression", "AsExpression", "TypeAssertionExpression",
   "SatisfiesExpression", "NonNullExpression"].contains k

private def possiblyString : Nat → Tree → NodeRec → Bool
  | 0, _, _ => true
  | fuel + 1, t, r =>
    if erasedView r.kind then (t.children r.id).head?.all (possiblyString fuel t)
    else match t.typeOf? r with
      | none => true
      | some ty =>
        t.primitiveString r || unitsStr ty.text == "String" ||
          ty.flags &&& (1 ||| 2 ||| 262144 ||| 1048576 ||| 2097152 ||| 8388608 ||| 16777216 ||| 33554432) != 0

private def propertyWrite : Nat → Tree → NodeRec → Bool
  | 0, _, _ => true
  | fuel + 1, t, n =>
    match t.node? n.parent with
    | none => false
    | some p =>
      if erasedView p.kind then propertyWrite fuel t p
      else if p.kind == "BinaryExpression" then
        match t.children p.id with
        | [lhs, op, _] => lhs.id == n.id && op.kind.endsWith "EqualsToken" &&
            !["EqualsEqualsToken", "EqualsEqualsEqualsToken", "ExclamationEqualsToken",
              "ExclamationEqualsEqualsToken", "LessThanEqualsToken", "GreaterThanEqualsToken"].contains op.kind
        | _ => true
      else ["DeleteExpression", "PrefixUnaryExpression", "PostfixUnaryExpression",
            "ForInStatement", "ForOfStatement"].contains p.kind

/-- Ways to obtain the string prototype without referring to the ambient
constructor. A reflective function escaping as a value also loses the guard.
Run once when establishing the realm, before translating any callers. -/
def Tree.stringPrototypeExposed (t : Tree) : Bool := Id.run do
  for n in t.nodes do
    if n.kind == "BindingElement" then
      if (t.children n.id).head?.any (fun k =>
          ["getPrototypeOf", "__proto__"].contains ((t.literal? k.id).map unitsStr |>.getD (t.nameOf k))) then return true
    if n.kind != "PropertyAccessExpression" && n.kind != "ElementAccessExpression" then continue
    let kids := t.children n.id
    let some key := kids.getLast? | continue
    let nm := if n.kind == "PropertyAccessExpression" then t.nameOf key
      else ((t.literal? key.id).map unitsStr).getD ""
    if n.kind == "ElementAccessExpression" && (t.literal? key.id).isNone then
      -- A computed key can expose __proto__ just as a direct read can.
      -- Preserve numeric indexing, which cannot name a prototype member.
      let numeric := (t.typeOf? key).any fun ty =>
        ty.flags != 0 && ty.flags &&& (8 ||| 256) == ty.flags
      if !numeric && kids.head?.any (possiblyString t.nodes.size t) then return true
    else if checkedStringNames.contains nm then
      if propertyWrite t.nodes.size t n then return true
    else if nm == "__proto__" || nm == "constructor" then
      if kids.head?.any (possiblyString t.nodes.size t) then return true
    else if nm == "getPrototypeOf" then
      let some p := t.node? n.parent | return true
      let args := t.children p.id
      if p.kind != "CallExpression" || !args.head?.any (·.id == n.id) then return true
      if (args.drop 1).head?.all (possiblyString t.nodes.size t) then return true
  return false

/-- The UTF-16 code unit at a node's start in its file (`none` when the source was not given). -/
def Tree.startUnit? (t : Tree) (n : NodeRec) : Option UInt16 :=
  match t.srcs[n.file - 1]? with
  | some src => src[n.start]?
  | none => none

/-- The first child of a kind. -/
def Tree.childOfKind? (t : Tree) (id : Nat) (kind : String) : Option NodeRec :=
  (t.children id).find? (·.kind == kind)

/-- The identifier child of a node (a declaration's name), with its symbol. -/
def Tree.nameSym? (t : Tree) (id : Nat) : Option Nat :=
  match t.childOfKind? id "Identifier" with
  | some n => if n.sym == 0 then none else some n.sym
  | none => none

/-- Bindings consulted by translation, including aliases and anonymous nodes.
A later node at the same location wins, as in the original declaration fold. -/
def bindingKind (k : String) : Bool :=
  k == "FunctionDeclaration" || k == "VariableDeclaration" || k == "EnumDeclaration" ||
  k == "ClassDeclaration" || k == "ModuleDeclaration" || k == "MethodDeclaration" ||
  k == "PropertyAssignment" || moduleAliasKinds.contains k

/-- Only these predicates know the adapter's declaration and containment rules.
The old interface check searched all descendants, including signatures inside
type literals. Keep every matching enclosing owner, not just the direct parent. -/
def Tree.semanticIndex (t : Tree) : Noema.Query.SemanticIndex := Id.run do
  let mut ix : Noema.Query.SemanticIndex := {}
  for n in t.nodes do
    let binding := bindingKind n.kind
    if binding then ix := ix.bindAt n.file n.start n.id
    let member := n.kind == "MethodSignature" || n.kind == "PropertySignature" ||
      n.kind == "MethodDeclaration" || n.kind == "PropertyDeclaration"
    if binding || member || n.kind == "InterfaceDeclaration" || n.kind == "Parameter" then
      if let some sym := t.nameSym? n.id then
        let name := t.symName sym
        ix := ix.declare n.id n.kind name sym
        if member then
          let mut current := n.parent
          for _ in [0:t.nodes.size] do
            if current == 0 then break
            let some owner := t.node? current | break
            if owner.kind == "InterfaceDeclaration" || owner.kind == "ClassDeclaration" then
              ix := ix.addMember owner.id n.kind name n.id
            current := owner.parent
  return ix

/-- Attach a fresh lazy index after the node, child and symbol tables are final. -/
def Tree.withSemanticIndex (t : Tree) : Tree :=
  let base := { t with indexes := { t.indexes with semantics := none } }
  { base with indexes := { base.indexes with semantics := some (Thunk.mk fun _ => base.semanticIndex) } }

/-- Build a tree for a new set of checked input records. No indexes carry
over, including previously empty lookups or child edits. -/
def Tree.ofSource (source : TreeSource) : Tree :=
  (Tree.prepare source).withSemanticIndex

def Tree.ofDoc (d : Doc) (srcs : Array (Array UInt16) := #[]) : Tree :=
  Tree.ofSource (TreeSource.ofDoc d srcs)

def Tree.hasParameter (t : Tree) (file pos sym : Nat) : Bool :=
  let isParam := fun (p : NodeRec) => p.kind == "Parameter" && p.file == file &&
    p.start == pos && t.nameSym? p.id == some sym
  match t.indexes.semantics with
  | some ix => (ix.get.declarations sym).any fun id => (t.node? id).any isParam
  | none => t.nodes.any isParam

/-- Whether the program declares a class or an interface with this name (WG-6762: from the index when the tree has one). -/
def Tree.declaresTypeNamed (t : Tree) (txt : String) : Bool :=
  match t.indexes.semantics with
  | some ix => ix.get.byName.contains ("ClassDeclaration", txt) || ix.get.byName.contains ("InterfaceDeclaration", txt)
  | none => t.nodes.any fun d => (d.kind == "ClassDeclaration" || d.kind == "InterfaceDeclaration") &&
      (t.nameSym? d.id).map t.symName == some txt

/-- The node's text as written: its kind and the names of its identifier children, for diagnostics. -/
def Tree.label (t : Tree) (n : NodeRec) : String :=
  let name := if n.kind == "Identifier" then t.symName n.sym else ""
  s!"{n.kind}{if name.isEmpty then "" else " " ++ name}"

/-- Whether a function declaration has a body (an overload signature or an ambient declaration has none). -/
def Tree.hasBody (t : Tree) (f : NodeRec) : Bool := (t.children f.id).any (·.kind == "Block")

/-- The implementation of an overloaded function: for an overload signature (no body), the declaration with the same
name in the same scope that has a body; any other declaration is its own implementation. -/
def Tree.implOf (t : Tree) (d : NodeRec) : NodeRec :=
  if d.kind != "FunctionDeclaration" || t.hasBody d then d
  else
    match t.node? d.parent, t.nameSym? d.id with
    | some p, some s =>
      match (t.children p.id).find? (fun x => x.kind == "FunctionDeclaration" && t.hasBody x && t.nameSym? x.id == some s) with
      | some impl => impl
      | none => d
    | _, _ => d

end TypeScriptPlugin.JsTree
