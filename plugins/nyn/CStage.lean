import Lean
import Noema
import NynPlugin.Lower
import NoemaShell.Ingest
import NoemaTests.CBackend
import NoemaTests.PinnedGcc
/-!
# `noema-cstage`: the bootstrap stages of the MIR -> C emitter through the C backend (WG-6274)

Two programs are compiled to C with the Noema-IR backend (`Codegen.Backend.emitC`):

* **the emitter** `NynPlugin.emitC` (MIR functions to C), and
* **the backend** `Codegen.Backend.emitC` itself (an IR program to C).

Both are Noema definitions, ingested as kernel objects, lowered to IR (`Noema.Compile.lower`) and
translated to the backend's mirror; the entry of each is applied to the run-time input (the
compact encoding of a data value, read from standard input by the generated program).

Stage 1 is the backend running on the reference machine (ingested, `Noema.run`); stage 2 is the
backend compiled to C by stage 1 and run natively, over the same programs.  The commands:

* `emit DIR`: ingest both programs, run the ingested backend on the reference machine over each,
  and write `DIR/emitter.1.c`, `DIR/backend.1.c` (the C text of each program, without the runtime)
  and `DIR/emitter.in`, `DIR/backend.in` (the compact encoding of each program's mirror as one
  line of hex: the input of a compiled backend).
* `unwrap OUT TEXT`: the string of an outcome line a generated program printed (`{"outcome":"value",
  "value":{"str":...}}`), written as is.
* `build SRC EXE`: compiles the C file SRC with the pinned gcc tool object (`NoemaTests.PinnedGcc`),
  inside the sandbox, into EXE (WG-6285).

Generated programs are run only through `noema-sandbox-demo` (memory limited), never by this tool.
-/
open Lean Noema Noema.Compile Noema.Authority Noema.Json

namespace CStage

/-- Ingest the constants of `module` (and what they refer to) as kernel objects. -/
def ingestOf (module : Name) (consts : List Name) : IO (Except String (List (ObjId × SemObject))) := do
  unsafe enableInitializersExecution
  initSearchPath (← findSysroot)
  let env ← importModules #[{ module }] {} (loadExts := true)
  let ctx : Core.Context := { fileName := "<cstage>", fileMap := default, maxHeartbeats := 0 }
  let (ing0, _) ← ((NoemaShell.Ingest.ingest consts).run').toIO ctx { env }
  let ing := ing0.pruneTo (consts.map NoemaShell.Ingest.irName)
  unless ing.unsupported.isEmpty do
    return .error ("unsupported: " ++ "; ".intercalate (ing.unsupported.map fun u => s!"{u.name}: {u.head}: {u.reason}"))
  match Noema.Ingest.translate "lean" ing.decls with
  | .ok es => return .ok es
  | .error ds => return .error s!"translate: {ds.length} errors"

def snapshotOfObjs (objs : List (ObjId × SemObject)) : Snapshot :=
  objs.foldl (fun (s : Snapshot) (kv : ObjId × SemObject) => s.insert kv.1 kv.2) Snapshot.empty

/-- The backend's mirror of the program whose entry is the definition `entry`, applied to the input. -/
def mirrorOf (objs : List (ObjId × SemObject)) (entry : String) :
    Except String Codegen.Backend.XProgram := do
  let s := snapshotOfObjs objs
  match lower s (.ref entry []) with
  | .error _ => throw s!"{entry} did not lower"
  | .ok prog => NoemaTests.CBackend.xOfProgramInput prog EffectiveAuthority.none (typeTable s)

def emitCmd (dir : String) : IO UInt32 := do
  let log (s : String) : IO Unit := do IO.println s; (← IO.getStdout).flush
  IO.FS.createDirAll dir
  let t0 ← IO.monoMsNow
  let eobjs ← match ← ingestOf `NynPlugin.Lower [`NynPlugin.emitC] with
    | .ok es => pure es
    | .error e => do log s!"FAIL ingest emitter: {e}"; return 1
  let bobjs ← match ← NoemaTests.CBackend.ingestBackend with
    | .ok es => pure es
    | .error e => do log s!"FAIL ingest backend: {e}"; return 1
  let t1 ← IO.monoMsNow
  log s!"ingested: emitter {eobjs.length} objects, backend {bobjs.length} objects in {t1 - t0} ms"
  for (name, objs, entry) in [("emitter", eobjs, "lean.NynPlugin.emitC"),
      ("backend", bobjs, "lean.Codegen.Backend.emitC")] do
    let a ← IO.monoMsNow
    let xp ← match mirrorOf objs entry with
      | .ok x => pure x
      | .error e => do log s!"FAIL {name}: {e}"; return 1
    let enc := Noema.Persist.hexStr (DataVal.encode (NoemaTests.CBackend.dProgram xp))
    IO.FS.writeFile s!"{dir}/{name}.in" (enc ++ "\n")
    let b ← IO.monoMsNow
    log s!"{name}: lowered, {enc.length / 2} bytes of encoded mirror in {b - a} ms"
    let text ← match NoemaTests.CBackend.emitOf bobjs xp with
      | .ok t => pure t
      | .error e => do log s!"FAIL {name}: backend: {e}"; return 1
    let c ← IO.monoMsNow
    IO.FS.writeFile s!"{dir}/{name}.1.c" text
    log s!"{name}: stage 1 C text {text.utf8ByteSize} bytes in {c - b} ms"
  return 0


def unwrapCmd (out text : String) : IO UInt32 := do
  let s ← IO.FS.readFile out
  -- the program prints the outcome line, then nothing else; strip a trailing newline
  match parse (s.trimAscii.toString) with
  | .error e => IO.println s!"FAIL parse: {e}"; return 1
  | .ok j =>
    match (j.get? "value").bind (·.get? "str") with
    | some (.str c) => IO.FS.writeFile text c; return 0
    | _ => IO.println s!"FAIL: not a string outcome: {(s.take 300)}"; return 1

/-- WG-6285: compile a C file (the runtime followed by a program) with the pinned gcc tool object,
inside the sandbox, into `exe`.  Runs on the host: the sandboxed part is gcc itself. -/
def buildCmd (src exe : String) : IO UInt32 := do
  let repo ← IO.currentDir
  let text ← IO.FS.readFile src
  let snap ← match ← NoemaTests.PinnedGcc.driverSnapshot repo [("tool.cstage", [])] with
    | .ok s => pure s
    | .error e => do IO.println s!"FAIL build: {e}"; return 1
  -- the build's last step is the byte-level check of the executable (WG-6428); its verdict is kept beside it
  let built : Except String ByteArray ← NoemaTests.PinnedGcc.compileC repo snap "tool.cstage" text
    (some Noema.Pe.cBackend) (some (System.FilePath.mk (exe ++ ".pecheck.json")))
  match built with
  | .ok b => IO.FS.writeBinFile exe b; return 0
  | .error e => IO.println s!"FAIL build {src}: {e}"; return 1

end CStage

def main (args : List String) : IO UInt32 :=
  match args with
  | ["emit", dir] => CStage.emitCmd dir
  | ["unwrap", out, text] => CStage.unwrapCmd out text
  | ["build", src, exe] => CStage.buildCmd src exe
  | _ => do IO.println "usage: noema-cstage emit DIR | unwrap OUT TEXT | build SRC EXE"; return 2
