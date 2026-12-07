import Lean
import Noema
import NoemaShell.Ingest
import NoemaShell.NativeBuild
import NoemaShell.NativeRun
import Samples.TextSamples
/-!
# Text-builder render measurement (`lake exe noema-text-bench`, WG-6260)

`Samples.Text.renderSize n` renders a balanced rope of `n` leaves of 20 bytes each with
`Noema.Lib.Text.render` (the byte-buffer renderer: one buffer, every byte written once).  The
program is ingested from the Lean definitions (`NoemaShell.Ingest`), type checked, and run

* on the kernel machine (`Noema.runFast`): the machine's step count, and wall time;
* on the native backend (`genLean`, built and run in the sandbox): wall time, which includes process
  start-up.

Each run must return `20 n`, the byte count of the output.  Usage: `noema-text-bench [n ...]`
(default `10000 100000 1000000`); `--native-only` skips the kernel machine, whose wall time is not
linear at the largest sizes.  The render's steps are the entry's steps minus the steps of building
the same rope (`Samples.Text.buildOnly`).
-/
open Noema Noema.Compile Noema.Authority Noema.Backend NoemaShell

namespace TextBench

def pre : String := "lean"

def names : List String := ["Samples.Text.renderSize", "Samples.Text.buildOnly"]

/-- Bytes per leaf (`Samples.Text.leaf`). -/
def leafBytes : Nat := 20

/-- Ingests `Samples.Text.renderSize` and its dependencies into a checked kernel snapshot. -/
def ingestSnapshot : IO Snapshot := do
  unsafe Lean.enableInitializersExecution
  Lean.initSearchPath (← Lean.findSysroot)
  let env ← Lean.importModules #[{ module := `Samples.TextSamples }] {} (loadExts := true)
  let ctx : Lean.Core.Context := { fileName := "<ingest>", fileMap := default }
  let ns := names.map String.toName
  let (ing0, _) ← ((NoemaShell.Ingest.ingest ns).run').toIO ctx { env }
  let ing := ing0.pruneTo (ns.map NoemaShell.Ingest.irName)
  match Ingest.translate pre ing.decls with
  | .error ds => throw (IO.userError s!"translate: {ds.map (·.msg)}")
  | .ok entries =>
    let snap : Snapshot := Snapshot.ofList entries
    match Check.checkSnapshot snap with
    | .ok () => pure snap
    | .error _ => throw (IO.userError "snapshot does not type check")

/-- The entry expression: render `n` leaves. -/
def entry (n : Nat) : Expr := .app (.ref (pre ++ ".Samples.Text.renderSize") []) (.lit (.int n))

/-- Building the same rope without rendering: the cost of the input, subtracted from the render. -/
def buildEntry (n : Nat) : Expr := .app (.ref (pre ++ ".Samples.Text.buildOnly") []) (.lit (.int n))

def ms (t0 t1 : Nat) : String :=
  let us := (t1 - t0) / 1000
  s!"{us / 1000}.{toString (us % 1000 + 1000) |>.drop 1}"

def runCase (repo root : System.FilePath) (s : Snapshot) (n : Nat) (nativeOnly ref noNative : Bool) :
    ExceptT String IO Unit := do
  let e := entry n
  let want : Int := (leafBytes * n : Nat)
  if let .error d := Check.infer s.toProgram [] [] e then throw s!"ill-typed entry: {reprStr d}"
  -- kernel machine: the liveness-trimmed machine by default (`--ref`: the reference machine, whose wall
  -- time is not linear at the largest sizes; `--native-only` skips both)
  let p0 ← IO.monoNanosNow
  let some lp := liveProgram s e | throw "lowering or annotation failed"
  let some lpIn := liveProgram s (buildEntry n) | throw "lowering or annotation failed (input)"
  let p1 ← IO.monoNanosNow
  let t0 ← IO.monoNanosNow
  let (kok, steps) : Bool × Nat := if nativeOnly then (true, 0) else
    if ref then
      match runFast s.toProgram 100000000000 (.eval e [] []) with
      | (.value (.lit (.int v)), k) => (v == want, k)
      | (_, k) => (false, k)
    else
      match liveRun lp 100000000000 with
      | (.value (.lit (.int v)), k) => (v == want, k)
      | (_, k) => (false, k)
  let t1 ← IO.monoNanosNow
  let buildSteps : Nat := if nativeOnly then 0 else
    if ref then (runFast s.toProgram 100000000000 (.eval (buildEntry n) [] [])).2
    else (liveRun lpIn 100000000000).2
  let renderSteps := steps - buildSteps
  if !nativeOnly then
    IO.println s!"n={n}	kernel{if ref then " (reference)" else " (trimmed)"} done: render {renderSteps} steps (input {buildSteps}, {ms t0 t1} ms{if kok then "" else ", WRONG"}; lower+annotate {ms p0 p1} ms; {(t1 - t0) / (max 1 steps)} ns/step)"
  if noNative then return
  -- native backend
  let prog ← match lower s e with
    | .ok p => pure p
    | .error _ => throw "lowering failed"
  let man : AuthorityManifest :=
    { defaultManifest with requested := [], executionPolicy := "measurement", artifactId := s!"text-{n}" }
  let t2 ← IO.monoNanosNow
  let built ← match ← (NativeBuild.buildNative repo (genLean prog man) (ensure := false) : IO _) with
    | .ok b => pure b
    | .error f => throw f.render
  let dir := root / s!"text-{n}"
  IO.FS.createDirAll dir
  let limits : NativeRun.RunLimits :=
    { memoryLimitBytes := 4 * 1024 * 1024 * 1024, cpuLimitMs := 3600000, wallTimeoutMs := 3600000 }
  let t3 ← IO.monoNanosNow
  let r ← (NativeRun.runNative built.exe man.authority dir limits : IO _)
  let t4 ← IO.monoNanosNow
  let nok := (r.outcome.splitOn s!"\"int\":{want}}").length > 1
  IO.println s!"n={n}\tbytes={want}\tkernel render {renderSteps} steps (input {buildSteps}, total {steps}, {ms t0 t1} ms{if kok then "" else ", WRONG"})\tnative render {ms t3 t4} ms (build {ms t2 t3} ms){if nok then "" else s!" (WRONG: {r.outcome} exit {r.exitCode} {r.stderr.take 300})"}"

end TextBench

open TextBench in
def main (args : List String) : IO UInt32 := do
  let nativeOnly := args.contains "--native-only"
  let ref := args.contains "--ref"
  let noNative := args.contains "--no-native"
  let ns := if args.all (fun a => a.startsWith "--") then [10000, 100000, 1000000]
    else args.filterMap String.toNat?
  let repo ← IO.currentDir
  match ← (NativeBuild.ensureRuntime repo).run with
  | .error f => IO.println s!"FAIL runtime: {f.render}"; return 1
  | .ok () => pure ()
  let root := repo / "out" / "text-bench" / toString (← IO.monoMsNow)
  IO.FS.createDirAll root
  let s ← ingestSnapshot
  for n in ns do
    match ← (runCase repo root s n nativeOnly ref noNative).run with
    | .ok () => pure ()
    | .error e => IO.println s!"n={n}\tERROR {e}"
  return 0
