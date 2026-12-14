import NoemaShell.Shell
import NynPlugin.Plugin
/-!
# `noema`: the shell with every plugin (WG-6539)

The executable people run (lake target `noemacli`): the core command line (`rpc`, `call`, `ingest`, `checkout`,
`census`, ...) with every plugin's methods, benchmark backends and ingest claimers. `noema-core`
(`NoemaShell.Main`) is the same shell with no plugin. Plugins are added to the list below as they land.
-/

def main (args : List String) : IO UInt32 := mainWith [NynPlugin.plugin] args
