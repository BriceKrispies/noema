import NoemaShell.Shell
import NynPlugin.Plugin
/-!
# `noema-dist`: the shell with every plugin (WG-6539)

The distribution executable: the same command line as `noema` (`rpc`, `call`, `ingest`, `checkout`, `census`,
...), with every plugin's methods, benchmark backends and ingest claimers. The core `noema` executable
(`NoemaShell.Main`) stays free of plugins. Plugins are added to the list below as they land.
-/

def main (args : List String) : IO UInt32 := mainWith [NynPlugin.plugin] args
