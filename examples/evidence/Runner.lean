import NoemaShell.Telemetry
import Noema
import NoemaShell.ProofCheck
import NoemaShell.Sandbox
/-!
# Evidence fixtures runner (`noema-evidence-test`)

Runs every `examples/evidence/*.json` fixture through `NoemaShell.ProofCheck.check` (pinned `lean`
in the OS sandbox) and prints `PASS`/`FAIL` per fixture.  A fixture is
`{name, obligation, proof, expect, filter?, limits?}`: `expect` is `"proven"` or the refusal reason
code.  `filter: false` switches the token restriction off, so that the second line of defence (the
trailer's own checks, and Lean itself) is exercised on texts the filter would stop first.

`routine: false` marks a fixture that tests a rule another fixture already tests; it runs only in
`--full` mode.  Every Lean launch costs about 7 s (importing the Noema oleans), so the routine run
keeps one fixture per rule.

Usage: `noema-evidence-test [--full] [fixture-name ...]` from the repository root.  Without names,
routine mode runs the routine fixtures and `--full` runs all of them.
-/
open Noema Noema.Json Noema.Api Noema.Evidence NoemaShell.ProofCheck

def decLim (j : J) : Limits := decLimits j

def runFixture (repo : System.FilePath) (path : System.FilePath) : IO Bool := do
  let txt ← IO.FS.readFile path
  match (do
      let j ← parse txt
      let name ← fieldStr j "name"
      let o ← decObligation (← field j "obligation")
      let proof ← fieldStr j "proof"
      let expect ← fieldStr j "expect"
      let filter := match j.get? "filter" with | some (.bool b) => b | _ => true
      let lim := match j.get? "limits" with | some l => decLim l | none => {}
      pure (name, o, proof, expect, filter, lim) : D _) with
  | .error e => IO.println s!"FAIL {path}: bad fixture: {e}"; pure false
  | .ok (name, o, proof, expect, filter, lim) =>
    let t0 ← IO.monoMsNow
    let out ← check repo o proof lim filter
    let ms := (← IO.monoMsNow) - t0
    let got := match out with | .proven .. => "proven" | .refused r _ => r.reason.code
    let detail := match out with
      | .proven _ h axs _ => s!"statement {(h.take 12).toString} axioms [{", ".intercalate axs}]"
      | .refused r _ => ((r.detail.replace "\n" " ").take 140).toString
    let ok := got == expect
    IO.println s!"{if ok then "PASS" else "FAIL"} {name}: expected {expect}, got {got} ({ms} ms) {detail}"
    pure ok

/-- A fixture is routine unless it says `"routine": false`. -/
def isRoutine (path : System.FilePath) : IO Bool := do
  let txt ← IO.FS.readFile path
  pure (match parse txt with
    | .ok j => (match j.get? "routine" with | some (.bool b) => b | _ => true)
    | .error _ => true)

/-- Phase timing of one sandboxed Lean launch (WG-6266 part 2): the same configuration `runLean` uses,
running `lean --version`, so the time is staging the runtime and starting the process, without the
import of Lean and Noema.  Three repetitions. -/
def timeLaunch (repo : System.FilePath) : IO Unit := do
  let tl0 ← IO.monoMsNow
  let loc ← locate repo
  IO.println s!"timing: locate (lean --print-prefix, lean --version, sha256 of lean.exe): {(← IO.monoMsNow) - tl0} ms"
  let ts0 ← IO.monoMsNow
  let _ ← sha256File (repo / ".lake" / "build" / "lib" / "lean" / "Noema.olean")
  IO.println s!"timing: sha256 of Noema.olean: {(← IO.monoMsNow) - ts0} ms"
  match loc with
  | .error e => IO.println s!"timing: {e}"
  | .ok t =>
    let toolLib ← IO.FS.realPath (t.prefixDir / "lib" / "lean")
    let noemaLib ← IO.FS.realPath (repo / ".lake" / "build" / "lib" / "lean")
    let work ← IO.FS.realPath (repo / "out" / "evidence")
    let lim : Limits := {}
    let cfg : NoemaShell.Sandbox.SandboxConfig :=
      { memoryLimitBytes := lim.memoryLimitBytes, cpuLimitMs := lim.cpuLimitMs,
        wallTimeoutMs := lim.wallTimeoutMs,
        grants := [{ path := toolLib.toString }, { path := noemaLib.toString },
                   { path := work.toString, write := true }],
        stage := stagedDlls t,
        env := [("LEAN_PATH", toolLib.toString ++ ";" ++ noemaLib.toString)] }
    for i in [0:3] do
      let t0 ← IO.monoMsNow
      let r ← NoemaShell.Sandbox.launch t.lean.toString ["--version"] "" cfg
      IO.println s!"timing: sandboxed lean --version #{i + 1}: exit {r.exitCode}, {(← IO.monoMsNow) - t0} ms"
    -- the same launch on files of increasing import weight: prelude (no imports), Init, Lean, Noema
    let tdir := work / "timing"
    IO.FS.createDirAll tdir
    for (name, body) in [("prelude", "prelude\n"), ("init", "import Init\n"), ("lean", "import Lean\n"),
                         ("noema", "import Lean\nimport Noema\n")] do
      let f := tdir / s!"{name}.lean"
      IO.FS.writeFile f body
      for i in [0:2] do
        let t0 ← IO.monoMsNow
        let r ← NoemaShell.Sandbox.launch t.lean.toString [f.toString] "" cfg
        IO.println s!"timing: sandboxed lean on `{name}` #{i + 1}: exit {r.exitCode}, {(← IO.monoMsNow) - t0} ms  {(r.stdout ++ r.stderr).take 120}"
    -- baseline: the same sandbox around a tiny executable with no staged runtime and no grants
    let cmdCfg : NoemaShell.Sandbox.SandboxConfig := { wallTimeoutMs := 60000, cpuLimitMs := 60000 }
    -- the same copies of the runtime DLLs with no lean process: the staging cost alone
    let stageCfg : NoemaShell.Sandbox.SandboxConfig := { cmdCfg with stage := stagedDlls t }
    for i in [0:2] do
      let t0 ← IO.monoMsNow
      let r ← NoemaShell.Sandbox.launch "C:/Windows/System32/cmd.exe" ["/c", "exit 0"] "" stageCfg
      IO.println s!"timing: sandboxed cmd.exe with the four runtime DLLs staged #{i + 1}: exit {r.exitCode}, {(← IO.monoMsNow) - t0} ms"
    for i in [0:3] do
      let t0 ← IO.monoMsNow
      let r ← NoemaShell.Sandbox.launch "C:/Windows/System32/cmd.exe" ["/c", "exit 0"] "" cmdCfg
      IO.println s!"timing: sandboxed cmd.exe baseline #{i + 1}: exit {r.exitCode}, {(← IO.monoMsNow) - t0} ms"

def main (args : List String) : IO UInt32 := NoemaShell.Telemetry.withSwitch args fun args => do
  let repo ← IO.currentDir
  if args.contains "--timing" then
    timeLaunch repo
    return 0
  let dir := repo / "examples" / "evidence"
  let full := args.contains "--full"
  let names := args.filter (· != "--full")
  let files ← dir.readDir
  let paths := (files.toList.map (·.path)).filter (fun p => p.extension == some "json")
  let paths := (paths.toArray.qsort (fun a b => a.toString < b.toString)).toList
  let paths ← if names.isEmpty then
      (if full then pure paths else paths.filterM isRoutine)
    else pure (paths.filter fun p => names.contains (p.fileStem.getD ""))
  let mut failed := 0
  for p in paths do
    unless ← runFixture repo p do failed := failed + 1
  IO.println s!"{paths.length - failed}/{paths.length} fixtures passed"
  pure (if failed == 0 then 0 else 1)
