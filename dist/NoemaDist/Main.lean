import LeanElab.Definition
import NoemaShell.Shell
import NynPlugin.Plugin
import LeanElab.Checked
import LeanElab.Negative
import LeanElab.Grammar
import LeanElab.Proposal
import LeanElab.Intent
import LeanElab.Regenerate
import LeanElab.RebindLedger
import LeanElab.Closure
import SyntaxLang.Document
import NlSource.Writer
import NoemaDist.Data
import NoemaDist.PythonSource
import NoemaDist.Models
import NoemaDist.TypeScript
import NoemaDist.Toolchain
import NoemaDist.ClangSyntax
import NoemaDist.Archive
import NoemaDist.Datalog
import NoemaDist.DatalogFixture
import DataFormats.Oracle
/-!
# `noema`: the shell with every plugin (WG-6539)

The executable people run (lake target `noemacli`): the core command line (`rpc`, `call`, `ingest`, `checkout`,
`census`, ...) with every plugin's methods, benchmark backends and ingest claimers. `noema-core`
(`NoemaShell.Main`) is the same shell with no plugin. Plugins are added to the list below as they land.
-/

/-! The syntax exporter only receives a grammar tag and bytes. The audited
repository writer checks its response before an ingest transaction can commit. -/
namespace SyntaxLang.Repository
open Noema Noema.Layer1 NoemaShell

private abbrev Worker := IO.Process.Child {stdin := .piped, stdout := .piped}

private def readExactly (h : IO.FS.Handle) (n : Nat) : IO ByteArray := do
  let mut out := ByteArray.empty
  while out.size < n do
    let chunk ← h.read (USize.ofNat (min 65536 (n - out.size)))
    if chunk.isEmpty then throw (IO.userError "truncated syntax worker response")
    out := out.append chunk
  return out

private def request (exe : System.FilePath) (cache : IO.Ref (Option Worker))
    (grammar : String) (src : ByteArray) : IO (Except String ByteArray) := do
  try
    let child ← match ← cache.get with
      | some c => pure c
      | none => do
        unless ← exe.pathExists do throw (IO.userError "nsyn-export is not installed")
        let c ← IO.Process.spawn {cmd := exe.toString, args := #["serve"], stdin := .piped, stdout := .piped}
        cache.set (some c)
        pure c
    child.stdin.putStrLn s!"{grammar} {src.size}"
    child.stdin.write src
    child.stdin.flush
    let [status,size] := (← child.stdout.getLine).trimAscii.toString.splitOn " "
      | throw (IO.userError "malformed syntax worker header")
    let some n := size.toNat? | throw (IO.userError "invalid syntax response size")
    let data ← readExactly child.stdout n
    if status == "error" then return .error ((String.fromUTF8? data).getD "invalid syntax diagnostic")
    unless status == "ok" do throw (IO.userError "unknown syntax worker status")
    return .ok data
  catch e =>
    if let some c ← cache.get then
      try c.kill catch _ => pure ()
      try discard c.wait catch _ => pure ()
    cache.set none
    return .error e.toString

def plugin : IO Plugin := do
  let some bin := (← IO.appPath).parent | throw (IO.userError "missing distribution directory")
  let exe := (bin / "nsyn-export").addExtension System.FilePath.exeExtension
  let cache ← IO.mkRef none
  let ts ← NoemaDist.TypeScript.create
  let clang ← NoemaDist.ClangSyntax.resolve
  let methods : List ShellMethod := [("markdown.document",
    "Read ordered CommonMark events, byte ranges, link targets and table alignment by sha256. Optional kind filter.",
    fun sv p => pure do
      let some sha := Repo.param? p "sha256" | Repo.errOf Api.eParams "sha256 is required"
      let some snap := Repo.headSnapshot sv | Repo.errOf Api.eNotFound "missing snapshot"
      (Document.query snap sha ((Repo.param? p "kind").getD "*")).mapError (fun m => (Api.eRejected,m,.null)))]
  let claims := fun path => (claimFirst plugins path).isSome || (templateGrammar? path).isSome
  return {
    name := "syntax"
    ingestTools := ⟨exe,fun p => claims p || NoemaDist.Archive.claims p⟩ :: NoemaDist.PythonSource.tools ++ ts.tools ++ NoemaDist.ClangSyntax.tools clang
    methods := fun _ => methods ++ NoemaDist.PythonSource.methods ++ NoemaDist.TypeScript.methods ++ NoemaDist.Archive.methods ++ NoemaDist.Datalog.methods
    elaborators := [NoemaDist.Datalog.elaborator, NoemaDist.DatalogFixture.elaborator,
      NoemaDist.Archive.elaborator (request exe cache), {
    name := "syntax"
    claims
    writer := NoemaDist.ClangSyntax.writer (NoemaDist.PythonSource.writer Document.writer)
    read := fun inputs path bytes => do
      -- Templates never enter a compiler project, a document elaborator
      -- or the C raw-token fallback. Request the unchanged Git bytes.
      if let some grammar := templateGrammar? path then
        let result ← request exe cache grammar.name bytes
        return do
          let data ← result.mapError fun why => s!"unexpanded {grammar.name} template: {why}"
          return {objects := templateObjects path grammar.name bytes data, level := .syntax,
                  reason := s!"Unexpanded template, {grammar.pin}: exact syntax and parser readback"}
      let some grammar := claimFirst plugins path | return .error "unregistered syntax"
      let result ← request exe cache grammar.name bytes
      if grammar.name == "c" then
        if let .error why := result then return ← NoemaDist.ClangSyntax.read inputs exe clang bytes why
      if ["typescript","tsx","javascript"].contains grammar.name then
        if let .ok data := result then
          return .ok (← NoemaDist.TypeScript.read ts inputs grammar.name path bytes data)
      if grammar.name == "python" then
        if let .ok data := result then
          return .ok (← NoemaDist.PythonSource.read path bytes data)
      if grammar.name == "markdown" then
        if let .ok data := result then
          let sha := Hash.sha256HexBA bytes
          let syntaxObjects := objects grammar.name bytes data
          let events ← request exe cache "markdown-document" bytes
          let parsed := events.bind fun b => do
            let objs := syntaxObjects ++ (← Document.read sha b data)
            let doc ← Document.replay (Snapshot.ofList objs) sha bytes
            return (objs,doc)
          match parsed with
          | .ok (objs,doc) =>
            return .ok {
              objects := objs, level := if doc.complete then .meaning else .semantics
              reason := if doc.complete then "Checked CommonMark, tables, text runs and all embedded data against exact syntax"
                        else "Checked Markdown document. Embedded language behavior remains unverified"}
          | .error why =>
            return .ok {objects := syntaxObjects, level := .syntax, reason := s!"Markdown document: {why}"}
      return do
        let data ← result.mapError fun why => s!"{grammar.name}: {why}"
        return {objects := objects grammar.name bytes data,
                level := .syntax, reason := s!"{grammar.pin}: exact syntax and parser readback"}}]}

end SyntaxLang.Repository

private def configOracle : NoemaShell.Plugin where
  name := "config-oracle"
  elaborators := [{
    name := "config-oracle"
    claims := fun p => p.startsWith DataFormats.Oracle.root && p.endsWith ".txt"
    writer := fun snap _ sha => DataFormats.Oracle.writer snap sha
    read := fun inputs path expected => do
      match DataFormats.Oracle.inputFor (← inputs.list "corpus/") path with
      | .error e => return .error e
      | .ok (format, input) =>
        let b ← inputs.bytes input
        return do
          let (objects, reason) ← DataFormats.Oracle.regenerate format input (← b) expected
          return {objects, level := .meaning, reason}}]

private def nlSource : NoemaShell.Plugin :=
  {NlSource.plugin with elaborators := [NlSource.negativeFixture (linked_source_inputs% Noema.Lang.File "../.."), NlSource.program]}

private def leanEdits : NoemaShell.Plugin where
  name := "lean-proposals"
  editRules := [LeanElab.Intent.rule]
  storeReads := LeanElab.Regenerate.methods ++ LeanElab.RebindLedger.methods ++ [("lean.proposeEdit",
    "Preview an unverified Lean definition body edit. Params root, path, name, optional sourceSha256 and replacement. Omit replacement to synthesize a candidate. Never writes or runs the proposed code.",
    fun sv p => do
      let some snap := NoemaShell.Repo.headSnapshot sv | NoemaShell.Repo.errOf Noema.Api.eNotFound "no snapshot"
      (LeanElab.Proposal.preview snap p).mapError (fun msg => (Noema.Api.eRejected,msg,.null)))]

def main (args : List String) : IO UInt32 := do
  mainWith [NynPlugin.plugin, LeanElab.plugin, LeanElab.Checked.plugin, LeanElab.Negative.plugin,
            nlSource, DataFormats.Repository.plugin, configOracle, ← NoemaDist.Models.plugin, NoemaDist.Toolchain.plugin,
            LeanElab.Closure.plugin, LeanElab.Definition.plugin, ← LeanElab.Grammar.plugin, leanEdits,
            ← SyntaxLang.Repository.plugin] args
