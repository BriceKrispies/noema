import LeanElab.Definition
import NoemaShell.Shell
import NynPlugin.Plugin
import LeanElab.Checked
import LeanElab.Negative
import LeanElab.Grammar
import LeanElab.Closure
import SyntaxLang.Repository
import NlSource.Writer
import DataFormats.TsvStore
import DataFormats.Oracle
import DataFormats.JsonSource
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
  return {name := "syntax", ingestTools := [exe], elaborators := [{
    name := "syntax"
    claims := fun path => (claimFirst plugins path).isSome
    writer
    read := fun _ path bytes => do
      let some grammar := claimFirst plugins path | return .error "unregistered syntax"
      let result ← request exe cache grammar.name bytes
      return do
        let data ← result.mapError fun why => s!"{grammar.name}: {why}"
        return {objects := objects grammar.name bytes data,
                level := .syntax, reason := s!"{grammar.pin}: exact syntax and parser readback"}}]}

end SyntaxLang.Repository

private def jsonLines : NoemaShell.Plugin where
  name := "json-lines"
  formats := [{name := "json-lines", claims := fun p => ["jsonl","ndjson"].contains
                 ((Noema.Layer1.extensionOf p).getD ""), key := ("data.json.lines:" ++ ·),
               types := DataFormats.JsonSource.Lines.types, read := DataFormats.JsonSource.Lines.read,
               write := DataFormats.JsonSource.Lines.write}]

private def tsvPlugin : NoemaShell.Plugin where
  name := "tsv"
  formats := [{name := "tsv", claims := (·.endsWith ".tsv"), key := ("tsv.source:" ++ ·),
               types := DataFormats.TsvStore.types, read := DataFormats.TsvStore.read,
               write := DataFormats.TsvStore.write}]

/-- Plain text denotes Unicode, including its exact line endings. A consumer of
the text can attach a stronger interpretation independently. -/
private def plainText : NoemaShell.Plugin where
  name := "utf8"
  formats := [{
    name := "utf8"
    claims := fun p => Noema.Layer1.extensionOf p == some "txt"
    types := []
    key := ("text.utf8:" ++ ·)
    read := fun b => do
      let some s := String.fromUTF8? b | throw "invalid UTF-8"
      return ⟨.str, .lit (.str s)⟩
    write := fun v => do
      let ⟨.str, .lit (.str s)⟩ := v | none
      return s.toUTF8 }]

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

private def capabilityDocuments : NoemaShell.Plugin where
  name := "capability-documents"
  elaborators := [{
    name := "capability-documents"
    claims := fun p => p.startsWith "manifest/capabilities.d/" && p.endsWith ".json"
    writer := fun snap _ sha => do
      let obj ← snap.get? ("data.json.source:" ++ sha)
      return do
        let .value model := obj | throw "invalid JSON document object"
        let some bytes := DataFormats.JsonSource.write model | throw "invalid JSON source facts"
        unless (← DataFormats.JsonSource.read bytes) == model do throw "JSON source model changed on re-ingestion"
        return bytes
    read := fun _ _ bytes => pure do
      let model ← DataFormats.JsonSource.read bytes
      let key := "data.json.source:" ++ Noema.Hash.sha256HexBA bytes
      return {objects := DataFormats.JsonSource.types ++ [(key,.value model)], level := .syntax,
              reason := "Ordered JSON values and source layout reconstruct the capability document"}}]

def main (args : List String) : IO UInt32 := do
  mainWith [NynPlugin.plugin, LeanElab.plugin, LeanElab.Checked.plugin, LeanElab.Negative.plugin,
            nlSource, tsvPlugin, configOracle, capabilityDocuments, plainText, jsonLines,
            LeanElab.Closure.plugin, LeanElab.Definition.plugin, ← LeanElab.Grammar.plugin, ← SyntaxLang.Repository.plugin] args
