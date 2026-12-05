import NoemaShell.Shell
import NynPlugin.Plugin
/-!
# `noema-nyn`: the `noema` shell with the nyn plugin

The same command line as `noema` (`rpc`, `call`, `bench`, ...), plus the nyn plugin's methods
(`render.poses`, `render.compare`, `render.sheet`) and its benchmark backend.
-/

def main (args : List String) : IO UInt32 := mainWith [NynPlugin.plugin] args
