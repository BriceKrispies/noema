import NoemaShell.Shell
/-!
# `noema-core`: the shell with no plugins

The core executable (lake target `noemacore`), so the core builds and audits alone.  It offers the generic
methods only; `noema` (`dist/NoemaDist/Main.lean`) is the same shell with every plugin.  A plugin's executable runs the same shell
with its own list, `NoemaShell.mainWith [plugin] args` (see `docs/plugins.md`).
-/

def main (args : List String) : IO UInt32 := mainWith [] args
