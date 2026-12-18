import LeanElab.Grammar
import Noema.Git.Object

/-! Read-only, byte-exact proposals for one attached Lean definition. A proposal
carries no evidence about the edited program. The consumer must rebuild it. -/
namespace LeanElab.Proposal
open Noema Noema.Layer1 NoemaShell Noema.Ingest
open Noema.Json (J)

private def pinned (snap : Snapshot) (root path : String) : Except String (SourceDecl × ValueDecl) := do
  let some r := (snap.get? root).bind RootRec.ofObject | throw "unknown ingest root"
  let some (.value ⟨.adt ty [],.con con 0 [.lit (.str tool),.lit (.str ver)]⟩) := snap.get? r.tool
    | throw "missing ingest toolchain"
  unless ty == toolTyId && con == ty && ver == Lean.versionString && r.tool == toolId tool &&
      root == rootId r.repo r.tree tool do throw "stale ingest toolchain or root"
  unless safePath path && path.endsWith ".lean" && !path.contains '\x00' &&
      (r.path.isEmpty || (safePath r.path && path.startsWith (r.path ++ "/"))) do
    throw "expected a repository-relative Lean source in this root"
  let rel := if r.path.isEmpty then path else (path.drop (r.path.length + 1)).toString
  let some (.census c) := snap.get? r.census | throw "missing ingest census"
  unless c.repo == r.repo && c.tree == r.tree && censusIdOf c == r.census do throw "stale ingest census"
  let [entry] := c.entries.filter (·.path == rel) | throw "missing or ambiguous census entry"
  let some (.source src) := snap.get? entry.source | throw "missing stored Lean source"
  let bytes := src.bytes.toByteArray
  unless src.repo == r.repo && src.path == rel && ["100644","100755"].contains src.mode &&
      entry.source == sourceId r.repo src.mode src.gitBlob rel && Git.objectName .blob bytes == src.gitBlob &&
      Hash.sha256HexBA bytes == src.sha256 do throw "stored source differs from its Git blob or digest"
  let mut found := none
  for id in r.steps do
    let some s := (snap.get? id).bind StepRec.ofObject | throw "missing ingest step"
    unless s.path == path && s.name == "elaborator:lean-compiler-syntax" do continue
    if found.isSome then throw "ambiguous Lean compiler step"
    unless s.id == id && s.tool == tool && s.mode == src.mode && s.blob == src.gitBlob do
      throw "Lean compiler step disagrees with source"
    let key := Grammar.key src.sha256
    let [(_,h)] := s.outputs.filter (·.1 == key) | throw "missing or ambiguous compiler syntax"
    let some (.value v) := snap.get? key | throw "missing compiler syntax"
    let .adt model [] := v.ty | throw "invalid compiler syntax type"
    let .con tag 0 _ := v.val | throw "invalid compiler syntax value"
    unless model == Grammar.modelId && tag == model && Repo.contentHex (.value v) == h &&
        (← Grammar.render v) == bytes do throw "stale compiler syntax"
    found := some v
  let some v := found | throw "no attached Lean compiler step"
  return (src,v)

/-- Half-open physical byte spans, excluding trivia before the first token.
Compute children and end indices in reverse preorder, without recursive parsing. -/
private structure Node where
  kind : String
  lo : Nat
  hi : Nat
  next : Nat
  kids : Array Nat
  deriving Inhabited

private def index (v : ValueDecl) : Except String (Array Node) := do
  let .con _ 0 [kinds,.lit (.bytes packed)] := v.val | throw "invalid compiler syntax"
  let some entries := SourceSeq.unpack kinds | throw "missing node names"
  let names ← entries.mapM fun e => do
    let .lit (.str n) := e | throw "invalid node name"
    pure n
  let names := names.toArray
  let t ← decode packed
  let mut pos := t.length
  let mut nodes := Array.replicate t.items.size (default : Node)
  for j in [:t.items.size] do
    let i := t.items.size - 1 - j
    let some item := t.items[i]? | throw "invalid node index"
    let some kind := names[item.kind]? | throw "unknown node kind"
    let mut next := i + 1
    let mut lo := 0
    let mut hi := 0
    let mut kids := #[]
    if item.form == .branch then
      for _ in [:item.count] do
        let some child := nodes[next]? | throw "incomplete syntax branch"
        kids := kids.push next
        next := child.next
        if child.lo < child.hi then
          if lo == hi then lo := child.lo
          hi := child.hi
    else
      unless item.text.size ≤ pos do throw "invalid token length"
      pos := pos - item.text.size
      if item.form == .token then
        lo := pos
        hi := pos + item.text.size
    nodes := nodes.set! i ⟨kind,lo,hi,next,kids⟩
  unless pos == 0 && nodes[0]?.any (·.next == nodes.size) do throw "invalid compiler tree extent"
  return nodes

private def Node.child (n : Node) (nodes : Array Node) (i : Nat) : Except String Node := do
  let some c := n.kids[i]?.bind (fun k => nodes[k]?) | throw "missing expected grammar child"
  return c

private def Node.text (n : Node) (bytes : ByteArray) : String :=
  (String.fromUTF8? (bytes.extract n.lo n.hi)).getD ""

private def Node.blank (n : Node) : Bool := n.lo == n.hi

private structure Binding where
  rhs : Node
  signature : String
  inferred : Bool
  identifiers : List String

private def joinName (scope name : String) := if scope.isEmpty then name else scope ++ "." ++ name

private def locate (v : ValueDecl) (bytes : ByteArray) (name : String) (span : J) :
    Except String Binding := do
  let some src := String.fromUTF8? bytes | throw "invalid Lean source encoding"
  let fm := Lean.FileMap.ofString src
  let nodes ← index v
  let some top := nodes[0]? | throw "empty compiler tree"
  unless top.kind == "Lean.Parser.Module.module" && top.kids.size == 2 do throw "expected a Lean module"
  let commands ← top.child nodes 1
  let mut scopes := [""]
  let mut found := none
  for idx in commands.kids do
    let some cmd := nodes[idx]? | throw "invalid command index"
    let scope := scopes.headD ""
    if cmd.kind == "Lean.Parser.Command.namespace" then
      scopes := joinName scope ((← cmd.child nodes 1).text bytes) :: scopes
    else if cmd.kind == "Lean.Parser.Command.section" then
      scopes := scope :: scopes
    else if cmd.kind == "Lean.Parser.Command.end" then
      scopes := scopes.drop 1
    else if cmd.kind == "Lean.Parser.Command.declaration" then
      let d ← cmd.child nodes 1
      unless d.kind == "Lean.Parser.Command.definition" do continue
      let ident ← d.child nodes 1
      let short := (← ident.child nodes 0).text bytes
      unless joinName scope short == name do continue
      if found.isSome then throw "ambiguous source binding"
      let a := fm.toPosition ⟨cmd.lo⟩
      let b := fm.toPosition ⟨cmd.hi⟩
      let positions := J.arr [.num a.line,.num a.column,.num b.line,.num b.column]
      unless positions.render == span.render do throw "compiler range disagrees with syntax"
      let mods ← cmd.child nodes 0
      for i in [1:mods.kids.size] do
        unless (← mods.child nodes i).blank do throw "unsupported declaration modifier"
      let sig ← d.child nodes 2
      let val ← d.child nodes 3
      unless ident.kind == "Lean.Parser.Command.declId" && (← ident.child nodes 1).blank &&
          (← d.child nodes 0).text bytes == "def" && sig.kind == "Lean.Parser.Command.optDeclSig" &&
          val.kind == "Lean.Parser.Command.declValSimple" && (← val.child nodes 0).text bytes == ":=" &&
          (← d.child nodes 4).blank do throw "expected an ordinary simple def"
      let rhs ← val.child nodes 1
      for i in [2:val.kids.size] do
        unless (← val.child nodes i).blank do throw "unsupported termination or where clause"
      unless !rhs.blank && rhs.hi == cmd.hi && (← val.child nodes 0).hi ≤ rhs.lo do
        throw "invalid or incomplete definition body"
      for i in [idx:cmd.next] do
        let some n := nodes[i]? | throw "invalid declaration syntax"
        if ["choice","missing","Lean.includeStr"].contains n.kind then
          throw "ambiguous or unsupported declaration syntax"
      let mut identifiers := []
      let some beginSig := d.kids[2]? | throw "missing signature"
      for i in [beginSig:sig.next] do
        let some n := nodes[i]? | throw "invalid signature syntax"
        if n.kind == "ident" then identifiers := n.text bytes :: identifiers
      found := some (Binding.mk rhs (sig.text bytes) (← sig.child nodes 1).blank identifiers)
  let some target := found | throw "no ordinary def matching the compiler binding"
  return target

/-- Deliberately small expression language for user-supplied edits. No
commands, comments, quotations, tactics, binders or arbitrary identifiers.
A rebuild still has to check grammar extensions, scoping, types and behavior. -/
private def scalarExpression (binding : Binding) (s : String) : Bool := Id.run do
  unless !s.isEmpty && s.utf8ByteSize ≤ 4096 && s.trimAscii.toString == s do return false
  let mut tokens := #[]
  let mut part := ""
  let mut word := false
  for c in s.toList do
    let w := c.isAlphanum || c == '_'
    let sep := c == ' ' || c == '(' || c == ')'
    if sep || word != w then
      if !part.isEmpty then tokens := tokens.push part
      part := ""
    if sep then
      if c != ' ' then tokens := tokens.push (String.singleton c)
    else
      part := part.push c
      word := w
  if !part.isEmpty then tokens := tokens.push part
  let mut depth := 0
  let mut operand := true
  for t in tokens do
    if operand then
      if t == "(" then
        depth := depth + 1
        if depth > 64 then return false
      else if ["-","!"].contains t then continue
      else if t.toList.all Char.isDigit || ["true","false"].contains t ||
          (t.toList.head?.any Char.isAlpha && binding.identifiers.contains t) then
        operand := false
      else return false
    else if t == ")" then
      if depth == 0 then return false
      depth := depth - 1
    else if ["+","-","*","/","%","==","!=","&&","||","<","<=",">",">=","++"].contains t then
      operand := true
    else return false
  return depth == 0 && !operand

private def literal (sig : String) (result : J) : Option String := do
  let ty := String.ofList (sig.toList.filter (!·.isWhitespace))
  match result with
  | .obj [("int",.num n)] =>
    guard (ty == ":Int" || (ty == ":Nat" && n >= 0))
    return toString n
  | .obj [("bool",.bool b)] =>
    guard (ty == ":Bool")
    return toString b
  | _ => none

private def evidence (report : J) (field mn name : String) : Except String (Option J) := do
  let some (.arr rows) := report.get? field | throw s!"missing compiler evidence field {field}"
  if rows.isEmpty then return none
  let [row] := rows | throw s!"ambiguous {field} evidence"
  unless Repo.param? row "module" == some mn && Repo.param? row "name" == some name do
    throw "declaration evidence belongs to a different binding"
  return some row

private structure Edit where
  strategy : String
  replacement : String
  rationale : String

private def synthesize (report : J) (mn name original : String) (binding : Binding) :
    Except String Edit := do
  let checked ← evidence report "checkedDefinitions" mn name
  let witness ← evidence report "kernelLiterals" mn name
  if let some row := checked then
    if let some (.arr [call]) := row.get? "calls" then
      if let some (.arr []) := call.get? "args" then
        if let some value := (call.get? "result").bind (literal binding.signature) then
          return ⟨"checkedLiteral",value,"Replace a closed computation with its replayed Noema value."⟩
  if let some row := witness then
    if let some value := (row.get? "result").bind (literal binding.signature) then
      return ⟨"kernelLiteral",value,"Expose the closed scalar checked against the original body by Lean's kernel."⟩
  if let some row := checked then
    if binding.inferred && Repo.param? row "agreement" == some "kernelDefEq" &&
        scalarExpression binding original then
      let some ty := Repo.param? row "returns" | throw "missing checked return type"
      unless ["Nat","Int","Bool","UInt8","UInt16","UInt32","UInt64"].contains ty do
        throw "unsupported symbolic result type"
      return ⟨"checkedType",s!"show _root_.{ty} from ({original})",
        "Make the inferred scalar result type explicit using the checked symbolic signature."⟩
  throw "no supported synthesis from this declaration's attached evidence"

private def select (snap : Snapshot) (root path name : String) (expected : Option J) :
    Except String (SourceDecl × String × J × J × Binding × ValueDecl) := do
  let (src,syntaxValue) ← pinned snap root path
  if let some expected := expected then
    let .str sha := expected | throw "sourceSha256 must be a string"
    unless src.sha256 == sha do throw "stale sourceSha256"
  let report ← Catalog.query snap (.obj [("root",.str root),("path",.str path),
    ("name",.str name),("impact",.str name)])
  let some (.arr [owner]) := report.get? "sources" | throw "missing or ambiguous compiler source"
  let some mn := Repo.param? owner "module" | throw "missing compiler module"
  unless Repo.param? owner "path" == some path && Repo.param? owner "sha256" == some src.sha256 do
    throw "compiler source mismatch"
  let some decl ← evidence report "matches" mn name | throw "no matching compiler declaration"
  unless Repo.param? decl "kind" == some "definition" && (decl.get? "unsafe").bind J.getBool? == some false &&
      ["typeHash","bodyHash"].all (fun k => ((Repo.param? decl k).bind String.toNat?).isSome) do
    throw "expected a safe definition with a recorded compiler body"
  let some (.arr span) := decl.get? "range" | throw "missing compiler declaration range"
  let bytes := src.bytes.toByteArray
  let binding ← locate syntaxValue bytes name (.arr span)
  return (src,mn,decl,report,binding,syntaxValue)

/-- A typed edit must additionally select a unique replayed executable. -/
def checkedTargetWithImpact (snap : Snapshot) (root path name sha : String) :
    Except String (String × J × J × J) := do
  let (_,mn,decl,report,_,_) ← select snap root path name (some (.str sha))
  let some row ← evidence report "checkedDefinitions" mn name | throw "missing checked definition"
  return (mn,decl,row,report)

def checkedTarget (snap : Snapshot) (root path name sha : String) :
    Except String (String × J × J × String) := do
  let (mn,decl,row,report) ← checkedTargetWithImpact snap root path name sha
  let some impact := Repo.param? report "impactSha256" | throw "missing impact identity"
  return (mn,decl,row,impact)

/-- Recover the scalar change from the two executable objects. Neither
the source span nor replacement text is accepted from the client. -/
def regenerateWithImpact (snap : Snapshot) (root path name sha : String) (before after : DefDecl) :
    Except String (ValueDecl × J) := do
  let ⟨0,.arrow .int [] .int,.fn .int [] .int (.prim .intAdd [.var 0,.lit (.int (.ofNat old))])⟩ := before
    | throw "unsupported original body"
  let ⟨0,.arrow .int [] .int,.fn .int [] .int (.prim .intAdd [.var 0,.lit (.int (.ofNat new))])⟩ := after
    | throw "unsupported edited body"
  let (_,_,_,report,binding,v) ← select snap root path name (some (.str sha))
  let tree ← Grammar.replaceNatAddend v binding.rhs.lo binding.rhs.hi binding.identifiers old new
  return (tree,report)

def regenerate (snap : Snapshot) (root path name sha : String) (before after : DefDecl) :
    Except String ValueDecl := do
  return (← regenerateWithImpact snap root path name sha before after).1

/-- Preview a half-open RHS splice in the selected snapshot. The compiler
graph provides the declaration and its range. The grammar supplies the body
boundary, with original physical offsets even for CRLF and Unicode sources. -/
def preview (snap : Snapshot) (p : J) : Except String J := do
  let .obj fields := p | throw "object parameters required"
  let keys := fields.map Prod.fst
  unless keys.all (["root","path","name","sourceSha256","replacement"].contains ·) &&
      keys.eraseDups.length == keys.length do throw "unknown or duplicate proposal parameter"
  let some root := Repo.param? p "root" | throw "root is required"
  let some path := Repo.param? p "path" | throw "path is required"
  let some name := Repo.param? p "name" | throw "name is required"
  let (src,mn,decl,report,binding,_) ← select snap root path name (p.get? "sourceSha256")
  let bytes := src.bytes.toByteArray
  let rhs := binding.rhs
  let original := rhs.text bytes
  let edit ← match p.get? "replacement" with
    | none => synthesize report mn name original binding
    | some (.str replacement) => do
      unless scalarExpression binding replacement do throw "unsupported scalar replacement expression"
      pure (Edit.mk "explicit" replacement "Caller-supplied scalar expression.")
    | _ => throw "replacement must be a string"
  unless !original.isEmpty && original != edit.replacement do throw "empty or unchanged proposal"
  let fields ← ["impactSha256","unindexedLean","wholeTreeTraceChecked","unindexedImports",
      "affectedDeclarations","affectedProofs"].mapM fun k => do
    let some v := report.get? k | throw s!"missing impact field {k}"
    return (k,v)
  let impact := J.obj (("scope",.str "indexedIngestRoot") :: fields)
  let candidate := bytes.extract 0 rhs.lo ++ edit.replacement.toUTF8 ++ bytes.extract rhs.hi bytes.size
  return .obj [("root",.str root),("path",.str path),("name",.str name),("module",.str mn),
    ("sourceSha256",.str src.sha256),("startByte",.num rhs.lo),("endByte",.num rhs.hi),
    ("original",.str original),("replacement",.str edit.replacement),("strategy",.str edit.strategy),
    ("candidateSha256",.str (Hash.sha256HexBA candidate)),("verified",.bool false),
    ("rationale",.str edit.rationale),("binding",decl),
    ("impact",impact)]

end LeanElab.Proposal
