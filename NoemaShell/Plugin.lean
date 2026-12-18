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

/-- A writer locates its stored model by source provenance. No source bytes are passed to it.
An applicable model that cannot be written returns a reason. -/
abbrev SourceWriter := Noema.Ingest.WriterFn

/-- A format which can read a Git blob directly into a typed model and write
that model back. Repository ingest checks the writer before storing a result. -/
structure SourceFormat where
  name : String
  claims : String → Bool
  key : String → Noema.ObjId
  types : List (Noema.ObjId × Noema.SemObject)
  read : ByteArray → Except String Noema.ValueDecl
  write : Noema.ValueDecl → Option ByteArray

def SourceFormat.writer (f : SourceFormat) : SourceWriter := fun snap path sha => do
  guard (f.claims path)
  let obj ← snap.get? (f.key sha)
  return do
    let .value v := obj | throw s!"{f.name}: invalid file object"
    let some bytes := f.write v | throw s!"{f.name}: invalid stored model"
    let rebuilt ← f.read bytes
    unless rebuilt == v do throw s!"{f.name}: written source does not recover the stored model"
    return bytes

/-- Compiler-backed source models may contribute executable objects and checked
evidence as well as layout. The repository checks their writer against Git before
committing any objects or advancing the file's census entry. -/
structure SourceElaboration where
  objects : List (Noema.ObjId × Noema.SemObject)
  level : Noema.Ingest.Level
  reason : String

/-- The repository at the ingested commit, as an elaborator may read it (WG-7042). Paths are repository-relative
even when only a subtree is ingested. Every read is recorded in the step's trace with the value it saw, so the
step is reused only while all of them still hold: `list pre` (the paths under `pre`, sorted) and `bytes path` (a
missing path is a read too, recorded as absent). An elaborator reads the repository only through these. -/
structure SourceInputs where
  /-- Content digests of the installed tools contributing to this ingest. -/
  toolDigest : System.FilePath → Option String
  list : String → IO (Array String)
  bytes : String → IO (Except String ByteArray)
  /-- A traced read of a UTF-8 blob, hashing CRLF as LF. Shared across
  dependency closures, with an independent read receipt for every caller. -/
  textDigest : String → IO (Option String)

structure SourceElaborator where
  /-- The step's name: part of every step identity, so two elaborators never share a cached result. -/
  name : String
  claims : String → Bool
  /-- Repository inputs the compiler's oracle was built against, relative to the Git root. -/
  inputs : List (String × (ByteArray → Bool)) := []
  read : SourceInputs → String → ByteArray → IO (Except String SourceElaboration)
  writer : SourceWriter

/-- Only tools used by a matching source step contribute to this tree's
identity. Missing tools are still dependencies of their claimed paths. -/
structure IngestTool where
  path : System.FilePath
  claims : String → Bool

structure Plugin where
  name : String
  /-- Installed compiler workers whose identities affect repository ingestion, including their absence. -/
  ingestTools : List IngestTool := []
  /-- The plugin's RPC methods, given the repository root the shell runs in. -/
  methods : System.FilePath → List ShellMethod := fun _ => []
  /-- Typed candidate constructors, registered separately from arbitrary JSON responses. -/
  editRules : List Noema.Api.Candidate.Rule := []
  /-- Pure store queries whose responses require a fresh session. -/
  storeReads : List Rpc.StoreRead := []
  /-- The plugin's benchmark backends, suite entries and CLI flags. -/
  bench : Bench.Extension := {}
  /-- The plugin's claims on repository files for `noema ingest` (WG-6539; the files it owns). -/
  claimers : List Noema.Ingest.Claimer := []
  /-- Independent registrations must name the objects made outside an ingest step. -/
  writers : List Noema.Ingest.IndependentWriter := []
  formats : List SourceFormat := []
  elaborators : List SourceElaborator := []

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
