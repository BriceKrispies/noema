import NoemaShell.Telemetry
import Noema
import NoemaShell.ProofCheck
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

def main (args : List String) : IO UInt32 := NoemaShell.Telemetry.withSwitch args fun args => do
  let repo ← IO.currentDir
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
