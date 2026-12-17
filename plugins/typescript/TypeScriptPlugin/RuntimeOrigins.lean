import TypeScriptPlugin.JsCensus
import TypeScriptPlugin.ProjectQuery

/-! The checked runtime and the project checker enumerate different constructs.
Join them only at identical declarations. Keep the writer location even when
the checker has no symbol for an anonymous runtime construct. -/
namespace TypeScriptPlugin.RuntimeOrigins
open Noema Noema.Layer1 TypeScriptPlugin.Export TypeScriptPlugin.JsTree

private abbrev J := Lean.Json
private def constructTy := "ts.runtime.Construct"
private def constructPrefix := "ts.runtime.construct:"
private def rule := "ts-runtime.checked"

def dialect : Layer2.Dialect :=
  { name := "ts-runtime", grammar := "typescript"
    kinds := [{ name := "RuntimeDefinition", typeId := constructTy, idPrefix := constructPrefix }]
    rules := [rule]
    keys := "Project, file and AST owner path with declaration names and same-role sibling ordinals." }

private def frame (s : String) : String := toString s.utf8ByteSize ++ ":" ++ s

/-- Name declaration wrappers too, so inserting another variable statement
does not renumber every top-level closure. Never use an initializer's text. -/
private def label (t : JsTree.Tree) (n : NodeRec) : String := Id.run do
  let mut owner := n
  if owner.kind == "VariableStatement" then
    if let some dl := t.childOfKind? owner.id "VariableDeclarationList" then owner := dl
  if owner.kind == "VariableDeclarationList" then
    if let some d := t.childOfKind? owner.id "VariableDeclaration" then owner := d
  if !["FunctionDeclaration","FunctionExpression","ClassDeclaration","ClassExpression",
      "ModuleDeclaration","VariableDeclaration","PropertyDeclaration","PropertyAssignment",
      "MethodDeclaration","SetAccessor","GetAccessor","Parameter","BindingElement"].contains owner.kind then
    return n.kind
  for child in t.children owner.id do
    if ["Decorator","ExportKeyword","DefaultKeyword","DeclareKeyword","StaticKeyword","AsyncKeyword",
        "PublicKeyword","PrivateKeyword","ProtectedKeyword","AbstractKeyword","ReadonlyKeyword",
        "OverrideKeyword","AsteriskToken"].contains child.kind then continue
    if ["Identifier","PrivateIdentifier","StringLiteral","NumericLiteral"].contains child.kind then
      return n.kind ++ ":" ++ (Lean.Json.str (t.srcText child)).compress
    break
  return n.kind

/-- Export IDs are local to this one tree. The persistent key follows
semantic roles, with an ordinal only among indistinguishable siblings.
The edit receipt must still name the revision for any positional sibling. -/
private def structuralPath (t : JsTree.Tree) (node : NodeRec) : Except String String := do
  let mut n := node
  let mut path := ""
  for _ in [:t.nodes.size] do
    if n.kind == "SourceFile" then
      return "source:" ++ frame (Lean.Json.str (t.fileName n.file)).compress ++ path
    let some parent := t.node? n.parent | throw "native.origin.missing-parent"
    unless n.parent != 0 && parent.file == n.file && parent.id < n.id do
      throw "native.origin.invalid-parent"
    let role := label t n
    let mut ordinal := 0
    for other in t.children parent.id do
      if other.id == n.id then break
      if other.kind == n.kind && label t other == role then ordinal := ordinal + 1
    path := "/" ++ frame role ++ "#" ++ toString ordinal ++ path
    n := parent
  throw "native.origin.no-source-file"

private structure Position where
  line : Nat
  column : Nat
  byteLine : Nat
  byteColumn : Nat

/-- The checker counts UTF-16 columns with CR, LF, CRLF, LS and PS.
Source query links count UTF-8 bytes with LF only. Walk each source once. -/
private def positions (t : JsTree.Tree) (wanted : Std.HashSet (Nat × Nat)) :
    Except String (Std.HashMap (Nat × Nat) Position) := do
  let mut found : Std.HashMap (Nat × Nat) Position := {}
  for src in t.srcs, f in [:t.srcs.size] do
    let mut p : Position := ⟨1,1,1,1⟩
    for i in [:src.size + 1] do
      let u := (src[i]?.getD 0).toNat
      if 0xdc00 <= u && u <= 0xdfff then continue
      if wanted.contains (f+1,i) then found := found.insert (f+1,i) p
      let lineBreak := u == 10 || u == 0x2028 || u == 0x2029 ||
        (u == 13 && (src[i+1]?.getD 0).toNat != 10)
      let pair := 0xd800 <= u && u <= 0xdbff
      let bytes := if pair then 4 else if u < 128 then 1 else if u < 2048 then 2 else 3
      p := ⟨if lineBreak then p.line + 1 else p.line,
            if lineBreak then 1 else p.column + (if pair then 2 else 1),
            if u == 10 then p.byteLine + 1 else p.byteLine,
            if u == 10 then 1 else p.byteColumn + bytes⟩
  unless found.size == wanted.size do throw "native.origin.invalid-utf16-boundary"
  return found

private abbrev SiteKey := String × String × List Nat

private structure CheckerIndex where
  symbols : Std.HashMap SiteKey (List String)
  unknowns : Std.HashMap String (Array J)

private def checkerSymbols (project : String) (query : J) :
    Except String CheckerIndex := do
  let mut bySite : Std.HashMap SiteKey (List String) := {}
  let mut names : Std.HashMap String String := {}
  for s in ← query.getObjValAs? (Array J) "symbols" do
    let id ← s.getObjValAs? String "id"
    let name ← s.getObjValAs? String "name"
    let file ← s.getObjValAs? String "file"
    let kind ← s.getObjValAs? String "kind"
    let span ← s.getObjValAs? (List Nat) "span"
    let key := "ts-project:" ++ project ++ ":" ++ frame id ++ ":" ++ name
    let at_ := (file,kind,span)
    bySite := bySite.insert at_ (key :: bySite.getD at_ [])
    names := names.insert id key
  let mut unknowns : Std.HashMap String (Array J) := {}
  for f in ← query.getObjValAs? (Array J) "facts" do
    if f.getObjValD "rel" != .str "calls" then continue
    let .ok _ := f.getObjVal? "reason" | continue
    let id ← f.getObjValAs? String "src"
    let some key := names[id]? | throw s!"native.origin.unknown-call-owner {id}"
    unknowns := unknowns.insert key ((unknowns.getD key #[]).push f)
  return ⟨bySite,unknowns⟩

/-- Preserve the translator's local key for the inverse, separately from
the persistent identity. A matching symbol is a project query construct.
An absent checker symbol never grants permission to edit by name. -/
def rows (project : String) (t : JsTree.Tree) (defs : List (JsCensus.Construct × DefDecl)) (query : J) :
    Except String (List J × List (ObjId × SemObject)) := do
  unless ProjectQuery.validName project do throw "native.origin.invalid-project"
  let syms ← checkerSymbols project query
  let mut wanted : Std.HashSet (Nat × Nat) := {}
  for (c,_) in defs do
    wanted := (wanted.insert (c.node.file,c.node.start)).insert (c.node.file,c.node.stop)
  let pos ← positions t wanted
  let mut seen : Std.HashSet String := {}
  let mut paths : Std.HashMap String String := {}
  for (c,_) in defs do
    let stable ← structuralPath t c.node
    let id := JsTranslate.defId c.key
    if paths.contains id || seen.contains stable then throw s!"native.origin.ambiguous-identity {stable}"
    seen := seen.insert stable
    paths := paths.insert id stable
  let schema : SemObject := .type ⟨0,[⟨"RuntimeDefinition",[.str,.str,.str,.str,.int,.int]⟩]⟩
  let mut objs := (Layer2.typeObjects ++ Noema.Query.typeObjects ++ [(constructTy,schema)]).toArray
  let mut result : Array J := #[]
  for (c,d) in defs do
    let n := c.node
    let file := t.fileName n.file
    let id := JsTranslate.defId c.key
    let some stable := paths[id]? | throw s!"native.origin.missing-path {id}"
    let key := project ++ ":" ++ stable
    if let some why := Layer2.keyProblem key then throw s!"native.origin.invalid-key {why}"
    let scopedId := "ts.runtime:" ++ key
    let some a := pos[(n.file,n.start)]? | throw "native.origin.missing-start"
    let some b := pos[(n.file,n.stop)]? | throw "native.origin.missing-end"
    unless n.start <= n.stop && a.line == n.line && a.column == n.col do
      throw s!"native.origin.source-mismatch {c.key}"
    let symbol ← match syms.symbols.getD (file,n.kind,[a.line,a.column,b.line,b.column]) [] with
      | [] => pure ""
      | [s] => pure s
      | _ => throw s!"native.origin.ambiguous-checker-symbol {c.key}"
    let writer := ProjectQuery.fileKey project file
    let site : Noema.Query.Site := ⟨writer,file,a.byteLine,a.byteColumn,b.byteLine,b.byteColumn⟩
    let construct := dialect.name ++ ":" ++ key
    let host := JsHost.performsHost d.ty
    let unresolved := if symbol.isEmpty then Lean.Json.null else Lean.Json.arr (syms.unknowns.getD symbol #[])
    let value := DataVal.con constructTy 0
      [strD c.key,strD file,strD n.kind,strD symbol,natD n.start,natD n.stop]
    let link : Layer2.Link := ⟨dialect.name,"RuntimeDefinition",key,
      [.node writer 3 a.byteLine a.byteColumn b.byteLine b.byteColumn]⟩
    let up : Layer2.Translation := ⟨dialect.name,key,[.defined scopedId rule]⟩
    objs := (objs.push (constructPrefix ++ key,.value ⟨.adt constructTy [],value⟩)).push link.object
    objs := objs.push up.object
    objs := objs.push (Noema.Query.Fact.edge "translation" construct scopedId rule site).object
    if !symbol.isEmpty then
      objs := objs.push (Noema.Query.Fact.edge "origin" construct symbol "ts-runtime.checker-span" site).object
    if host then
      objs := objs.push (Noema.Query.Fact.edge "effect" construct ("effect:" ++ JsHost.hostEff)
        "ts-runtime.possible" site).object
    -- A dependency can simply pass a function as a value. It never proves
    -- invocation, nor does it close the checker's unknown dispatch frontier.
    for target in d.body.refs.eraseDups do
      if let some other := paths[target]? then
        let dest := dialect.name ++ ":" ++ project ++ ":" ++ other
        objs := objs.push (Noema.Query.Fact.edge "dependency" construct dest "ts-runtime.reference" site).object
    result := result.push (Lean.Json.mkObj [
      ("key",.str c.key),("file",.str file),("kind",.str n.kind),
      ("start",Lean.toJson n.start),("end",Lean.toJson n.stop),
      ("id",.str id),("stable",.str stable),("scoped",.str scopedId),
      ("host",Lean.toJson host),("symbol",.str symbol),("unresolved",unresolved),
      ("symbolStatus",.str (if symbol.isEmpty then "no-checker-symbol" else "exact")),
      ("construct",.str construct),("writer",.str writer),("rule",.str rule),
      ("span",Lean.toJson [a.byteLine,a.byteColumn,b.byteLine,b.byteColumn])])
  return (result.toList,objs.toList)

end TypeScriptPlugin.RuntimeOrigins
