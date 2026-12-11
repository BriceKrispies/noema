import Noema
import NoemaShell.ToolRun
import NoemaShell.Toolchain
import Codegen.Rust
/-!
# The pinned rustc as the compiler of the Rust target (WG-6501)

`Codegen.Rust.rustcPin` pins a toolchain tree: rustc 1.96.0 of the `x86_64-pc-windows-gnu` host, its
standard library, and GNU `ld.exe`.  The manifest of the tree
(`codegen/toolchains/rustc-1.96.0-x86_64-pc-windows-gnu.tree.json`, made by `scripts/toolchain-rust.sh`) carries
a size and a SHA-256 for every file; its canonical text hashes to the pin's key.  Nothing in the manifest says
where the files are: `treeFor` adds source hints from the installed toolchain (`NOEMA_RUSTC_DIR`, else
`~/.rustup/toolchains/stable-x86_64-pc-windows-gnu`), which are never trusted: staging reads every file, checks
its size and hash against the manifest and copies the verified bytes (`NoemaShell.Toolchain`).

A compile is a `tool.run` of the object `tool.rustc` (`ToolRun.runRequest`): rustc starts inside the OS sandbox
in place in the staged tree (no network, a Job Object with the memory and wall limits, a process cap), links
with the tree's own GNU `ld.exe` found through `PATH`, reads one source file and writes one executable.  Nothing
runs the host rustc, cargo or linker.
-/
open Noema Noema.Json Noema.Authority NoemaShell

namespace NoemaTests.PinnedRustc

def manifestFile : String := "codegen/toolchains/rustc-1.96.0-x86_64-pc-windows-gnu.tree.json"

/-- The installed toolchain the source hints point at. -/
def installDir : IO String := do
  match ← IO.getEnv "NOEMA_RUSTC_DIR" with
  | some d => if d.isEmpty then throw (IO.userError "NOEMA_RUSTC_DIR is empty") else pure d
  | none =>
    match ← IO.getEnv "USERPROFILE" with
    | some h => pure (h.replace "\\" "/" ++ "/.rustup/toolchains/stable-x86_64-pc-windows-gnu")
    | none => throw (IO.userError "USERPROFILE is not set")

/-- Where the pinned GNU `ld.exe` is installed (binutils of the mingw-w64 13.2.0 distribution the C target pins). -/
def ldDir : String := "C:/ProgramData/mingw64/mingw64/x86_64-w64-mingw32/bin"

/-- The manifest of the pinned tree with source hints, or why it is not usable (its key is not the pin's). -/
def treeFor (repo : System.FilePath) : IO (Except String ToolTree) := do
  match ← Toolchain.loadTree (repo / manifestFile).toString with
  | .error e => return .error e
  | .ok t =>
    let key := Toolchain.treeKey t
    unless key == Codegen.Rust.rustcTreeKey do
      return .error s!"the manifest hashes to {key}, the Rust target pins {Codegen.Rust.rustcTreeKey}"
    let found := t.files.map fun f => (f.path, f.sha256)
    let off := Codegen.Target.pinMismatches Codegen.Rust.rustcPin found
    unless off.isEmpty do return .error s!"the manifest does not hold the files the pin names: {off}"
    let d ← installDir
    return .ok { t with sources := [("bin", d ++ "/bin"), ("lib", d ++ "/lib"),
      ("lib/rustlib/x86_64-pc-windows-gnu/bin/gcc-ld", ldDir)] }

def linkerDir : String :=
  "{tree}\\lib\\rustlib\\x86_64-pc-windows-gnu\\bin\\gcc-ld;{tree}\\bin;{tree}\\lib\\rustlib\\x86_64-pc-windows-gnu\\bin"

/-- A rustc tool object: the build step's flags, one source file in, one executable out. -/
def rustcTool (name : String) (t : ToolTree) (flags : List String) : ToolDecl :=
  let exeSha := match t.files.find? (·.path == t.exe) with | some f => f.sha256 | none => ""
  { name := name, sha256 := exeSha, paths := [],
    args := flags.map (fun f => [ArgPiece.lit f]) ++ [[ArgPiece.inPath], [ArgPiece.lit "-o"], [ArgPiece.outPath]],
    inputs := ["in"], outputs := ["out"],
    env := [("PATH", linkerDir), ("TMP", "{work}"), ("TEMP", "{work}")],
    readRoots := [], staged := [],
    limits := ⟨8192, 600000, 240000, 64 * 1024 * 1024⟩, maxProcs := 6, children := [],
    tier := .appContainer, tree := some t }

/-- The tool objects of the target's build steps, one per step (`Codegen.Rust.spec.steps`), named by the step. -/
def snapshot (t : ToolTree) : Snapshot :=
  Codegen.Rust.spec.steps.foldl (fun snap st => snap.insert st.name (.tool (rustcTool st.name t st.flags))) Snapshot.empty

/-- One tool run of a step: the executable's bytes, or why it was not built. -/
def compile (repo : System.FilePath) (snap : Snapshot) (step src : String) : IO (Except String ByteArray) := do
  let eff : EffectiveAuthority := ⟨[⟨.toolRun, .any⟩], [⟨.toolRun, .any⟩], [⟨.toolRun, .any⟩]⟩
  let values := (J.arr [.str "in/program.rs", .str "out/program.exe"]).render
  let inputs := (J.obj [("in/program.rs", .str src)]).render
  match ← ToolRun.runRequest repo snap eff step values inputs with
  | .ran r =>
    if r.exitCode != 0 || r.timedOut || r.cpuLimitHit || r.memoryLimitHit then
      return .error s!"rustc exit {r.exitCode}{if r.timedOut then " (timed out)" else ""}: {(r.stderr.drop (r.stderr.length - 900))}"
    match r.outputs.find? (·.path.endsWith ".exe") with
    | some e => return .ok e.bytes
    | none => return .error s!"rustc wrote no executable (missing {r.missing})"
  | .refused r => return .error s!"tool refused: {r.code}: {r.detail}"
  | .denied r => return .error s!"tool denied: {r}"
  | .malformed w => return .error s!"tool request malformed: {w}"

end NoemaTests.PinnedRustc
