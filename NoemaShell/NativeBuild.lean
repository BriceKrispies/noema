import Noema.Backend.LeanGen
import Noema.Graph.Hash
import NoemaShell.Telemetry
/-!
# Native builder (imperative shell)

`buildNative repo src` turns a generated Lean module (`Noema.Backend.genLean`) into a
native executable:

1. **runtime** — `lake build Noema:static NoemaShell:static` in the repository (a no-op
   when up to date) provides `noema_Noema.a` and `noema_NoemaShell.a`;
2. **elaborate** — `lean -c Main.c Main.lean` with `LEAN_PATH` = the repository's
   `.lake/build/lib/lean`: the Lean elaborator and kernel check every generated
   definition (the generated functions are `partial`, so the kernel checks their types,
   not termination) and the compiler emits C;
3. **link** — the toolchain's `leanc` compiles the C and links it against the two static
   libraries (archive members are pulled only when referenced, so the SQLite and
   sandbox extern objects never enter user programs).  The result depends only on
   system DLLs, as the sandbox requires.

The source and runtime identifiers label a build. Each call creates an exclusive
child directory and runs both the elaborator and linker. No prior executable
can satisfy a new request. Failures report the stage and its output.
-/
namespace NoemaShell.NativeBuild

structure BuildFailure where
  stage : String
  detail : String

def BuildFailure.render (f : BuildFailure) : String := s!"native build failed at stage '{f.stage}': {f.detail}"

structure Built where
  dir : System.FilePath
  exe : System.FilePath
  hash : String

def run (cmd : String) (args : Array String) (cwd : Option System.FilePath := none)
    (env : Array (String × Option String) := #[]) : IO IO.Process.Output :=
  IO.Process.output { cmd, args, cwd, env }

def outText (o : IO.Process.Output) : String := (o.stdout ++ o.stderr).trimAscii.toString

/-- Toolchain prefix (`lean --print-prefix`, run in the repository so that its
`lean-toolchain` selects the toolchain). -/
def toolchainPrefix (repo : System.FilePath) : ExceptT BuildFailure IO System.FilePath := do
  let o ← run "lean" #["--print-prefix"] (some repo)
  if o.exitCode != 0 then throw ⟨"toolchain", outText o⟩
  pure o.stdout.trimAscii.toString

def libDir (repo : System.FilePath) : System.FilePath := repo / ".lake" / "build" / "lib"

/-- The runtime archives, in link order.  `noemasqlite.a` comes last: its members (the telemetry
runtime, WG-6265; the SQLite and sandbox objects only when referenced) resolve what the shell
archive references, and are linked only when a program references them. -/
def runtimeLibs (repo : System.FilePath) : List System.FilePath :=
  [libDir repo / "noema_NoemaShell.a", libDir repo / "noema_Noema.a", libDir repo / "noemasqlite.a"]

/-- Stage `runtime`: make sure both static libraries are built. -/
def ensureRuntime (repo : System.FilePath) : ExceptT BuildFailure IO Unit := do
  let o ← ExceptT.lift (Telemetry.span "native.runtime" (run "lake" #["build", "Noema:static", "NoemaShell:static"] (some repo)))
  if o.exitCode != 0 then throw ⟨"runtime", outText o⟩
  for l in runtimeLibs repo do
    unless ← l.pathExists do throw ⟨"runtime", s!"missing {l}"⟩

def readOr (p : System.FilePath) : IO String := do
  if ← p.pathExists then IO.FS.readFile p else pure ""

/-- An input label for reporting and grouping artifacts, never evidence of a build. -/
def inputHash (repo : System.FilePath) (src : String) : IO String := do
  let libHashes ← (runtimeLibs repo).mapM fun l => readOr (System.FilePath.mk (l.toString ++ ".hash"))
  return Noema.Hash.sha256Hex (String.intercalate "\n" (src :: libHashes)).toUTF8.data.toList

/-- Compile and link once in a fresh directory. Batch callers prepare the
runtime archives once with `ensureRuntime` and supply their own output root. -/
def buildWithRuntime (repo root : System.FilePath) (src : String) :
    IO (Except BuildFailure Built) := ExceptT.run do
  let repo ← IO.FS.realPath repo
  let hash ← inputHash repo src
  let base := root / hash
  IO.FS.createDirAll base
  let dir := base / Noema.Canon.toHex (← IO.getRandomBytes 16).data.toList
  IO.FS.createDir dir
  let exe := dir / "prog.exe"
  IO.FS.writeFile (dir / "Main.lean") src
  let pfx ← toolchainPrefix repo
  let leanPath := (libDir repo / "lean").toString
  let el ← ExceptT.lift (Telemetry.span "native.elaborate" (run (pfx / "bin" / "lean.exe").toString #["-c", "Main.c", "Main.lean"] (some dir)
    #[("LEAN_PATH", some leanPath)]))
  if el.exitCode != 0 then throw ⟨"elaborate", outText el⟩
  let args := #["-O2", "-o", "prog.exe", "Main.c", "-Wl,--wrap=lean_alloc_object",
      "-Wl,--wrap=lean_alloc_small_object_core"] ++ (runtimeLibs repo).toArray.map (·.toString)
  let lk ← ExceptT.lift (Telemetry.span "native.link" (run (pfx / "bin" / "leanc.exe").toString args (some dir)))
  if lk.exitCode != 0 then throw ⟨"link", outText lk⟩
  unless ← exe.pathExists do throw ⟨"link", "leanc reported success but produced no prog.exe"⟩
  return ⟨dir, exe, hash⟩

/-- Prepare the runtime archives, then build a new executable. -/
def buildNative (repo : System.FilePath) (src : String) : IO (Except BuildFailure Built) := do
  let repo ← IO.FS.realPath repo
  match ← (ensureRuntime repo).run with
  | .error failure => return .error failure
  | .ok () => buildWithRuntime repo (repo / "out" / "native") src

end NoemaShell.NativeBuild
