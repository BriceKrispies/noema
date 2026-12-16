import LeanElab.Definition
import NoemaShell.Shell
import NynPlugin.Plugin
import LeanElab.Checked
import LeanElab.Negative
import LeanElab.Grammar
import LeanElab.Closure
import SyntaxLang.Document
import NlSource.Writer
import NoemaDist.Data
import NoemaDist.PythonSource
import NoemaDist.Models
import NoemaDist.TypeScript
import NoemaDist.Toolchain
import NoemaDist.ClangSyntax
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

private def archivePath (p : String) := p.endsWith ".nsyn"
private def archiveKey (sha : String) := "syn.archive:" ++ sha

/-- For a serialized syntax tree the data value is the tree itself. Require
the independent exporter to reproduce it from the printed source. This
doesn't certify the behavior of the program described by the tree. -/
private def archive (exe : System.FilePath) (cache : IO.Ref (Option Worker)) : SourceElaborator where
  name := "syntax-archive"
  claims := archivePath
  read := fun _ _ bytes => do
    let .ok t := decode bytes | return .error "invalid NSYN archive"
    unless t.base == 0 && plugins.any (fun g => g.name == t.grammar && g.pin == t.pin) do
      return .error "unknown NSYN grammar, pin or nonzero offset"
    let .ok src := printE 64 t | return .error "invalid NSYN source ranges"
    let some v := fileOfTree t "" "" | return .error "unsupported NSYN tree"
    let some back := dataToTree v | return .error "missing NSYN child or invalid tree"
    unless src.size == t.length && encode back == bytes do return .error "noncanonical NSYN archive"
    let regenerated ← request exe cache t.grammar src
    return do
      unless (← regenerated) == bytes do throw "parser disagrees with archived tree"
      return {
        objects := typeObjects ++ [(archiveKey (Hash.sha256HexBA bytes), .value ⟨.adt tFile [],v⟩)]
        level := .meaning
        reason := s!"{t.pin}: regenerated the archived syntax tree from printed source. Program behavior unverified"}
  writer := fun snap path sha => do
    guard (archivePath path)
    let obj ← snap.get? (archiveKey sha)
    return do
      let .value ⟨.adt ty [],v⟩ := obj | throw "invalid NSYN file"
      unless ty == tFile do throw "wrong NSYN type"
      let some tree := dataToTree v | throw "invalid NSYN tree value"
      let bytes := encode tree
      unless Hash.sha256HexBA bytes == sha do throw "NSYN archive digest mismatch"
      return bytes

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
  let claims := fun path => (claimFirst plugins path).isSome
  return {
    name := "syntax"
    ingestTools := ⟨exe,fun p => claims p || archivePath p⟩ :: NoemaDist.PythonSource.tools ++ ts.tools ++ NoemaDist.ClangSyntax.tools clang
    methods := fun _ => methods ++ NoemaDist.PythonSource.methods ++ NoemaDist.TypeScript.methods
    elaborators := [archive exe cache, {
    name := "syntax"
    claims
    writer := NoemaDist.ClangSyntax.writer (NoemaDist.PythonSource.writer Document.writer)
    read := fun inputs path bytes => do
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

def main (args : List String) : IO UInt32 := do
  mainWith [NynPlugin.plugin, LeanElab.plugin, LeanElab.Checked.plugin, LeanElab.Negative.plugin,
            nlSource, DataFormats.Repository.plugin, configOracle, ← NoemaDist.Models.plugin, NoemaDist.Toolchain.plugin,
            LeanElab.Closure.plugin, LeanElab.Definition.plugin, ← LeanElab.Grammar.plugin, ← SyntaxLang.Repository.plugin] args
