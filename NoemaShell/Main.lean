import NoemaShell.Shell
/-!
# `noema`: the shell with no plugins

The core executable.  It offers the generic methods only.  A plugin's executable runs the same shell
with its own list, `NoemaShell.mainWith [plugin] args` (see `docs/plugins.md`).
-/

def main (args : List String) : IO UInt32 := mainWith [] args
