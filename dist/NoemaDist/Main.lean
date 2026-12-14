import NoemaShell.Shell
import NynPlugin.Plugin
import LeanElab.Index
import NlSource.Writer
import DataFormats.TsvStore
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

def main (args : List String) : IO UInt32 :=
  match args with
  | ["--export-lean-module", mod] => LeanElab.exportModule mod none
  | ["--export-lean-module", mod, digest] => LeanElab.exportModule mod (some digest)
  | _ => mainWith [NynPlugin.plugin, LeanElab.plugin, NlSource.plugin, tsvPlugin] args
