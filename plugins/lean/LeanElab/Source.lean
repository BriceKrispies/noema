import Lean
import Noema.Layer1.SourceSeq
import Noema.Graph.Hash

/-! Source forms of the pinned Lean grammar. Grammatical punctuation is printed from
its constructor, names from their parsed identity, and literals from their value.
Trivia belongs to its leaf. Unknown spellings are refused. -/
namespace LeanElab.Source
open Lean Noema Noema.Layer1

/-- Bind a native behavioral oracle to the source it was built with. Only a
digest is embedded. Source reconstruction always goes through the writer. -/
elab "linked_source_inputs% " mod:ident root:str : term => do
  let ctx ← readThe Lean.Core.Context
  let some dir := (System.FilePath.mk ctx.fileName).parent | throwError "no source directory"
  let base := dir / root.getString
  let digest := fun (path : String) => do
    let s ← IO.FS.readFile (base / path)
    pure (Noema.Hash.sha256HexBA s.crlfToLf.toUTF8)
  let env ← getEnv
  let mut todo := [mod.getId]
  let mut seen : NameSet := {}
  let mut inputs : List (String × String) := [("lean-toolchain", ← digest "lean-toolchain")]
  while !todo.isEmpty do
    let n :: rest := todo | break
    todo := rest
    if seen.contains n then continue
    seen := seen.insert n
    if [`Init,`Std,`Lean,`Lake].contains n.getRoot then continue
    let some data := (env.getModuleIdx? n).bind (fun i => env.header.moduleData[i.toNat]?)
      | throwError "missing compiled import {n}"
    let p := n.toString.replace "." "/" ++ ".lean"
    inputs := (p, ← digest p) :: inputs
    todo := data.imports.toList.map (·.module) ++ todo
  return toExpr inputs

def nodeId := "lean.source.Syntax"
def fileId := "lean.source.Module"
private def nodeTy : Ty := .adt nodeId []

def types : List (ObjId × SemObject) :=
  [SourceSeq.object, (nodeId, .type ⟨0, [
    ⟨"Node", [.str, SourceSeq.ty nodeTy]⟩, ⟨"Missing", []⟩,
    ⟨"Symbol", [.str,.str,.str]⟩, ⟨"Name", [.str,.str,.str]⟩,
    ⟨"Natural", [.int,.str,.str]⟩, ⟨"String", [.str,.str,.str]⟩,
    ⟨"Documentation", [.str,.str,.str]⟩, ⟨"Declaration", [.str,nodeTy]⟩]⟩),
   (fileId, .type ⟨0, [⟨"Module", [.str, nodeTy, SourceSeq.ty .bool]⟩]⟩)]

private abbrev Encoder := StateT Nat (Except String)

private def trivia (src : ByteArray) (info : SourceInfo) : Encoder (String × String) := do
  match info with
  | .original _ start _ stop =>
    let prev ← get
    unless prev ≤ start.byteIdx && start.byteIdx ≤ stop.byteIdx && stop.byteIdx ≤ src.size do
      throw s!"overlapping Lean token at {start.byteIdx}, after {prev}"
    let some gap := String.fromUTF8? (src.extract prev start.byteIdx) | throw "invalid trivia encoding"
    unless gap.toList.all Char.isWhitespace do throw s!"unsupported token trivia at {prev}: {gap.quote}"
    set stop.byteIdx
    return (gap, "")
  | _ => return ("", "")

private partial def encode (src : ByteArray) (tokens : Parser.TokenTable) (stx : Syntax) (doc := false) : Encoder DataVal := do
  match stx with
  | .missing => return .con nodeId 1 []
  | .node _ kind args =>
    -- Ambiguous alternatives have the same written extent. Pick the parser's first.
    let children := if kind == choiceKind then args.extract 0 1 else args
    return .con nodeId 0 [strD kind.toString, SourceSeq.pack (← children.mapM fun s =>
      encode src tokens s (kind == `Lean.Parser.Command.commentBody))]
  | .ident info spelling n _ =>
    let (l,r) ← trivia src info
    let name := if n.isAnonymous then "" else n.toString
    unless spelling.toString == name do throw s!"unsupported spelling of identifier {n}: {spelling}"
    return .con nodeId 3 [strD name,strD l,strD r]
  | .atom info s =>
    let (l,r) ← trivia src info
    let leaf := fun k x => DataVal.con nodeId k [x,strD l,strD r]
    if tokens.find? s == some s || ["", "/--", "/-!", "-/"].contains s then return leaf 2 (strD s)
    if doc then return leaf 6 (strD s)
    -- Tactic parsers also use unreserved identifiers as contextual keywords.
    if let first :: rest := s.toList then
      if isIdFirst first && rest.all isIdRest then return leaf 2 (strD s)
    if let some n := s.toNat? then
      if toString n == s then return leaf 4 (natD n)
    if let some value := (Syntax.node .none strLitKind #[stx]).isStrLit? then
      if value.quote == s then return leaf 5 (strD value)
    throw s!"unsupported Lean atom {s.quote}"

private partial def printNode : DataVal → Option String
  | .con _ 0 [.lit (.str _), xs] => do
    return String.join (← (← SourceSeq.unpack xs).mapM printNode)
  | .con _ 1 [] => some ""
  | .con _ 7 [.lit (.str _), body] => printNode body
  | .con _ k [v,.lit (.str l),.lit (.str r)] => do
    guard (l.toList.all Char.isWhitespace && r.toList.all Char.isWhitespace)
    let body ← match k, v with
      | 2, .lit (.str n) | 3, .lit (.str n) | 6, .lit (.str n) => some n
      | 4, .lit (.int n) => if n ≥ 0 then some (toString n) else none
      | 5, .lit (.str s) => some s.quote
      | _, _ => none
    return l ++ body ++ r
  | _ => none

private partial def declName? (s : Syntax) : Option Name :=
  if s.isOfKind `Lean.Parser.Command.declId then some s[0].getId
  else s.getArgs.findSome? declName?

/-- Resolve authored declaration commands to the constants from this exact module.
The caller decides which declarations have behavioral or proof evidence. -/
def read (env : Environment) (mod : Name) (text : String) (covered : ConstantInfo → Bool) : IO ValueDecl := do
  let stx ← Parser.testParseModule env mod.toString text.crlfToLf
  let tokens := Parser.getTokenTable env
  let src := text.crlfToLf.toUTF8
  let (header, start) ← IO.ofExcept ((encode src tokens stx[0]).run 0)
  let mut pos := start
  let some idx := env.getModuleIdx? mod | throw (IO.userError s!"missing module {mod}")
  let mut scopes : List Name := [.anonymous]
  let mut commands := #[]
  for cmd in stx[1].getArgs do
    let kind := cmd.getKind
    let scope := scopes.headD .anonymous
    let (body, next) ← IO.ofExcept ((encode src tokens cmd).run pos)
    pos := next
    let mut tree := body
    if kind == `Lean.Parser.Command.namespace then
      scopes := (scope ++ cmd[1].getId) :: scopes
    else if kind == `Lean.Parser.Command.end then
      scopes := scopes.drop 1
    else if kind == `Lean.Parser.Command.declaration then
      let some short := declName? cmd | throw (IO.userError "unresolved declaration")
      let n := scope ++ short
      let some ci := env.find? n | throw (IO.userError s!"unknown declaration {n}")
      unless env.getModuleIdxFor? n == some idx && covered ci do
        throw (IO.userError s!"missing declaration evidence for {n}")
      tree := .con nodeId 7 [strD n.toString, tree]
    else unless [`Lean.Parser.Command.open, `Lean.Parser.Command.moduleDoc, `Lean.Parser.Command.eoi].contains kind do
      throw (IO.userError s!"unsupported top-level command {kind}")
    commands := commands.push tree
  let list := DataVal.con nodeId 0 [strD stx[1].getKind.toString, SourceSeq.pack commands]
  let tree := DataVal.con nodeId 0 [strD stx.getKind.toString, SourceSeq.pack #[header,list]]
  let some raw := printNode tree | throw (IO.userError "invalid parsed Lean token tree")
  let expected := text.crlfToLf
  unless raw == expected do
    let a := raw.toUTF8
    let b := expected.toUTF8
    let end_ := min a.size b.size
    let p := ((List.range end_).find? (fun i => a[i]! != b[i]!)).getD end_
    let near := fun (v : ByteArray) => (String.fromUTF8? (v.extract (p-12) (p+60))).getD "<unicode boundary>"
    throw (IO.userError s!"Lean token tree differs at {p}: rendered {repr (near a)}, expected {repr (near b)}")
  let lines := (text.splitOn "\n").dropLast
  let endings := SourceSeq.pack (lines.toArray.map fun s => .lit (.bool (s.endsWith "\r")))
  return ⟨.adt fileId [], .con fileId 0 [strD mod.toString,tree,endings]⟩

def write (v : ValueDecl) : Option ByteArray := do
  let .con _ 0 [_,tree,endings] := v.val | none
  let text ← printNode tree
  let parts := (text.splitOn "\n").toArray
  let es := (← SourceSeq.unpack endings).toArray
  guard (parts.size == es.size + 1)
  let mut result := ""
  for (line,e) in parts.zip es do
    let .lit (.bool cr) := e | none
    result := result ++ line ++ (if cr then "\r\n" else "\n")
  return (result ++ (← parts.back?)).toUTF8

end LeanElab.Source
