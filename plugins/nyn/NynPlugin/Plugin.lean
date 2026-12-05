import NoemaShell.Plugin
import NynPlugin.Render
import NynPlugin.Bench
/-!
# The nyn plugin's shell contributions

What the nyn plugin adds to the `noema` shell: the render methods (`render.poses`,
`render.compare`, `render.sheet`) and the `nmir.decode` benchmark.  `NynPlugin.Main` runs the shell
with this plugin; the core `noema` executable does not include it.
-/
namespace NynPlugin

def plugin : NoemaShell.Plugin :=
  { name := "nyn"
    methods := Render.methods
    bench := Bench.extension }

end NynPlugin
