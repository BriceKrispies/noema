import NoemaShell.Shell
import NynPlugin.Plugin
import LeanElab.Checked
import LeanElab.Negative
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

private def tsvPlugin : NoemaShell.Plugin where
  name := "tsv"
  formats := [{name := "tsv", claims := (·.endsWith ".tsv"), key := ("tsv.source:" ++ ·),
               types := DataFormats.TsvStore.types, read := DataFormats.TsvStore.read,
               write := DataFormats.TsvStore.write}]

private def configOracle : NoemaShell.Plugin where
  name := "config-oracle"
  elaborators := [{
    claims := fun p => p.startsWith DataFormats.Oracle.root && p.endsWith ".txt"
    writer := fun snap _ sha => DataFormats.Oracle.writer snap sha
    read := fun inputs path expected => do
      match DataFormats.Oracle.inputFor inputs.paths path with
      | .error e => return .error e
      | .ok (format, input) =>
        let b ← inputs.bytes input
        return do
          let (objects, reason) ← DataFormats.Oracle.regenerate format input (← b) expected
          return {objects, level := .meaning, reason}}]

private def nlSource : NoemaShell.Plugin :=
  {NlSource.plugin with elaborators := [NlSource.negativeFixture (linked_source_inputs% Noema.Lang.File "../..")]}

private def capabilityDocuments : NoemaShell.Plugin where
  name := "capability-documents"
  elaborators := [{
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

def main (args : List String) : IO UInt32 :=
  match args with
  | ["--check-lean-source", mod, file] => LeanElab.Checked.worker mod file
  | ["--check-audit-fixture", file] => LeanElab.Negative.worker file
  | ["--audit-reconstructed-fixture"] => LeanElab.Negative.audit
  | ["--export-lean-module", mod] => LeanElab.exportModule mod none
  | ["--export-lean-module", mod, digest] => LeanElab.exportModule mod (some digest)
  | _ => mainWith [NynPlugin.plugin, LeanElab.plugin, LeanElab.Checked.plugin, LeanElab.Negative.plugin,
                   nlSource, tsvPlugin, configOracle, capabilityDocuments] args
