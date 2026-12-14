import NoemaShell.Shell
import NynPlugin.Plugin
import LeanElab.Checked
import NlSource.Writer
import DataFormats.TsvStore
import DataFormats.Oracle
/-!
# `noema-dist`: the shell with every plugin (WG-6539)

The distribution executable: the same command line as `noema` (`rpc`, `call`, `ingest`, `checkout`, `census`,
...), with every plugin's methods, benchmark backends and ingest claimers. The core `noema` executable
(`NoemaShell.Main`) stays free of plugins. Plugins are added to the list below as they land.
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

def main (args : List String) : IO UInt32 :=
  match args with
  | ["--check-lean-source", mod, file] => LeanElab.Checked.worker mod file
  | ["--export-lean-module", mod] => LeanElab.exportModule mod none
  | ["--export-lean-module", mod, digest] => LeanElab.exportModule mod (some digest)
  | _ => mainWith [NynPlugin.plugin, LeanElab.plugin, LeanElab.Checked.plugin, NlSource.plugin, tsvPlugin, configOracle] args
