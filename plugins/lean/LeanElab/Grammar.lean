import LeanElab.Catalog
import NoemaShell.Plugin
import Noema.Api.Codec
import Noema.Layer1.SourceSeq

/-! Lossless compiler syntax for ordinary Lean files. One isolated parser serves
a command's files sequentially with the installed Lean and Lake grammars.
Source commands are parsed without elaboration. -/
namespace LeanElab.Grammar
open Lean Noema NoemaShell Noema.Layer1

def pin := "leanprover/lean4:v" ++ Lean.versionString
def modelId := "lean.grammar.Syntax"
def key (sha : String) := "lean.grammar.source:" ++ sha
def types : List (ObjId × SemObject) :=
  [SourceSeq.object,(modelId,.type ⟨0,[⟨"CompilerTree",[SourceSeq.ty .str,.bytes]⟩]⟩)]

def render (v : ValueDecl) : Except String ByteArray := do
  let .con _ 0 [kinds,.lit (.bytes packed)] := v.val | throw "invalid Lean compiler tree"
  let some entries := SourceSeq.unpack kinds | throw "invalid Lean grammar kinds"
  let names ← entries.mapM fun e => do
    let .lit (.str n) := e | throw "invalid grammar kind"
    pure n
  let tree ← decode packed
  unless tree.grammar == "lean" && tree.pin == pin && tree.abi == 1 && tree.base == 0 &&
      tree.kindCount == names.length && names.head? == some "Lean.Parser.Module.module" do
    throw "invalid compiler grammar or version"
  for x in tree.items do
    unless x.kind < tree.kindCount do throw "unknown compiler node kind"
    if x.form == .region then throw "invalid Lean syntax trivia"
  let bytes ← printE 1 tree
  unless bytes.size == tree.length do throw "invalid compiler tree extent"
  return bytes

/-- Inverse of a direct argument-plus-numeral body. Change one token of
the compiler tree. In particular, intervening comments and physical line
endings remain writer facts. The caller authenticates the binding and the
typed old and new bodies before requesting this inverse. -/
def replaceNatAddend (v : ValueDecl) (lo hi : Nat) (ids : List String) (old new : Nat) :
    Except String ValueDecl := do
  let .con _ 0 [kinds,.lit (.bytes packed)] := v.val | throw "invalid compiler syntax"
  let tree ← decode packed
  let mut pos := 0
  let mut tokens := #[]
  for it in tree.items, i in [:tree.items.size] do
    let stop := pos + it.text.size
    if it.form == .token && pos < hi && lo < stop then
      unless lo ≤ pos && stop ≤ hi do throw "partial token in definition"
      let some text := String.fromUTF8? it.text | throw "invalid token encoding"
      tokens := tokens.push (i,text)
    pos := stop
  let #[(_,arg),(_,"+"),(idx,num)] := tokens | throw "unsupported inverse for Nat addition"
  unless ids.contains arg && num == toString old && old != new do
    throw "Nat addition differs from the checked body"
  let some it := tree.items[idx]? | throw "missing numeral"
  let text := (toString new).toUTF8
  let updated := {tree with
    length := tree.length - it.text.size + text.size
    items := tree.items.modify idx fun token => {token with text}}
  return ⟨.adt modelId [],.con modelId 0 [kinds,bytesD (encode updated)]⟩

private def writer : SourceWriter := fun snap path sha => do
  guard (path.endsWith ".lean")
  let obj ← snap.get? (key sha)
  return do
    let .value v := obj | throw "missing Lean compiler tree"
    let bytes ← render v
    unless Hash.sha256HexBA bytes == sha do throw "Lean syntax writer differs from Git"
    Proof.verifyWriter snap path sha bytes
    return bytes

private abbrev ParserProcess := IO.Process.Child {stdin := .piped,stdout := .piped}

/-- Resolve only unambiguous project modules from the Git tree. The walk and
all imported blobs become dependencies of this file's incremental step. -/
private def sourceOf (inputs : SourceInputs) (files : Array String) (mod : String) : IO Noema.Json.J := do
  let suffix := mod.replace "." "/" ++ ".lean"
  let #[path] := files.filter (fun f => f == suffix || f.endsWith ("/" ++ suffix)) | return .null
  let .ok b ← inputs.bytes path | return .null
  let some text := String.fromUTF8? b | return .null
  return .arr [.str path,.str text]

private def request (inputs : SourceInputs) (ref : IO.Ref (Option ParserProcess)) (path src : String) : IO (Except String SemObject) := do
  try
    let child ← match ← ref.get with
    | some c => pure c
    | none => do
      let spec ← exporterArgs #["--lean-grammar-worker"]
      let c ← IO.Process.spawn {spec with stdin := .piped, stdout := .piped, stderr := .inherit}
      ref.set (some c)
      pure c
    child.stdin.putStrLn (Noema.Json.J.arr [.str path,.str src]).render
    child.stdin.flush
    let mut files := none
    repeat
      let response ← child.stdout.getLine
      if response.isEmpty then throw (IO.userError "Lean parser exited without a response")
      let j ← IO.ofExcept (Noema.Json.parse response)
      if let some (.str mod) := j.get? "import" then
        if files.isNone then files := some (← inputs.list "")
        let reply ← sourceOf inputs (files.getD #[]) mod
        child.stdin.putStrLn reply.render
        child.stdin.flush
      else
        return do
          if let some (.str msg) := j.get? "error" then throw msg
          let some obj := j.get? "tree" | throw "missing Lean parser response"
          Api.decObject obj
    throw (IO.userError "Lean parser stopped")
  catch e =>
    if let some child ← ref.get then
      try child.kill catch _ => pure ()
      try discard child.wait catch _ => pure ()
    ref.set none
    return .error e.toString

def plugin : IO NoemaShell.Plugin := do
  let proc ← IO.mkRef none
  let some bin := (← IO.appPath).parent | throw (IO.userError "missing distribution directory")
  let exe := (bin / "noema-lean-index").addExtension System.FilePath.exeExtension
  let catalog := bin / "lean.catalog"
  let load ← Catalog.loader pin catalog
  let claims := fun (p : String) => p.endsWith ".lean"
  return {name := "lean-compiler-syntax", ingestTools := [⟨exe,claims⟩,⟨catalog,claims⟩], methods := fun _ => Catalog.methods, elaborators := [{
    name := "lean-compiler-syntax"
    claims
    writer
    read := fun inputs path bytes => do
      let some src := String.fromUTF8? bytes | return .error "invalid UTF-8 Lean source"
      let toolchain ← inputs.bytes "lean-toolchain"
      if let .ok b := toolchain then
        unless (String.fromUTF8? b).any (fun s => s.trimAscii == pin.toSlice) do
          return .error "repository Lean toolchain differs from the compiler parser"
      let parsed ← request inputs proc path src
      let .ok obj := parsed | return .error (match parsed with | .error msg => msg | _ => "invalid Lean syntax")
      let sha := Hash.sha256HexBA bytes
      let result : SourceElaboration := {
        objects := types ++ [(key sha,obj)],level := .syntax
        reason := "Pinned Lean parser, exact syntax writer and matching compiler readback"}
      if toolchain.isOk then return .ok (← Catalog.enrich inputs load path sha result)
      return .ok result}]}

end LeanElab.Grammar
