import NoemaShell.Bench
import Noema.Ingest.PluginContract
/-!
# Shell plugins

A plugin is a package of shell-side contributions that a `noema`-style executable takes as a list
(`NoemaShell.mainWith`, in `NoemaShell.Shell`).  Core registers none of them: the core shell offers the generic
methods only, and each plugin's executable adds its own.  A plugin contributes:

* `methods`: RPC methods, given the repository root the shell runs in;
* `bench`: benchmark backends, suite entries committed by `bench.init`, and CLI flags.

A plugin's Lean modules live in its own lean library and import the core's; the core never imports
a plugin.  See `docs/plugins.md`.
-/
namespace NoemaShell

/-- A shell method as the RPC dispatcher registers it: name, description and handler. -/
abbrev ShellMethod :=
  String × String × (Noema.Api.Server → Noema.Json.J → IO (Except (Int × String × Noema.Json.J) Noema.Json.J))

structure Plugin where
  name : String
  /-- The plugin's RPC methods, given the repository root the shell runs in. -/
  methods : System.FilePath → List ShellMethod := fun _ => []
  /-- The plugin's benchmark backends, suite entries and CLI flags. -/
  bench : Bench.Extension := {}
  /-- The plugin's claims on repository files for `noema ingest` (WG-6539; the files it owns). -/
  claimers : List Noema.Ingest.Claimer := []

/-- The benchmark extension of a list of plugins. -/
def Plugin.benchExtension (ps : List Plugin) : Bench.Extension :=
  { backends := ps.flatMap (·.bench.backends)
    suite := fun p => ps.flatMap (·.bench.suite p)
    flags := ps.flatMap (·.bench.flags) }

/-- The ingest claimers of a list of plugins, in order. -/
def Plugin.claimersOf (ps : List Plugin) : List Noema.Ingest.Claimer :=
  ps.flatMap (·.claimers)

/-- The RPC methods of a list of plugins. -/
def Plugin.methodsOf (ps : List Plugin) (repo : System.FilePath) : List ShellMethod :=
  ps.flatMap (·.methods repo)

end NoemaShell
