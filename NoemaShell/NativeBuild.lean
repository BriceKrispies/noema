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

The build directory is content addressed: `out/native/<sha256>/` where the hash covers
the source and runtime build identifiers. Live builds always link a fresh executable
in a private child directory. Differential tests compare their warmed executable against the reference.  Every failure is reported with its stage and output.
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
  cached : Bool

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

/-- Build (or reuse) the executable of a generated module. -/
def buildNative (repo : System.FilePath) (src : String) (ensure : Bool := true) :
    IO (Except BuildFailure Built) := ExceptT.run do
  let repo ← IO.FS.realPath repo
  if ensure then ensureRuntime repo
  let libHashes ← (runtimeLibs repo).mapM fun l => readOr (System.FilePath.mk (l.toString ++ ".hash"))
  let hash := Noema.Hash.sha256Hex (String.intercalate "\n" (src :: libHashes)).toUTF8.data.toList
  let base := repo / "out" / "native" / hash
  IO.FS.createDirAll base
  -- A path, even a content-addressed one, cannot attest mutable output.
  -- Only the differential harness (ensure=false) has a separate oracle.
  let dir ← if ensure then do
      let d := base / Noema.Canon.toHex (← IO.getRandomBytes 16).data.toList
      IO.FS.createDir d
      pure d
    else pure base
  let exe := dir / "prog.exe"
  if !ensure && (← exe.pathExists) && (← readOr (dir / "Main.lean")) == src then
    return ⟨dir, exe, hash, true⟩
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
  return ⟨dir, exe, hash, false⟩

end NoemaShell.NativeBuild
