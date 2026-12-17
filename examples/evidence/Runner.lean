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

There is one run and one budget (WG-6324): every fixture runs.  A fixture that tests a rule another
fixture already tests is deleted, not kept behind a flag.  Every Lean launch costs several seconds
(importing the Noema oleans; each file's own elaboration is about 0.1-0.5 s): the fixtures without
their own limits share one Lean process, and a fixture with its own limits (`limits`, or
`"single": true`) takes a process of its own, which runs beside the shared one.  Only the timeout
fixture needs that: the limit belongs to the process.

Usage: `noema-evidence-test [fixture-name ...]` from the repository root.  Without names it runs every
fixture.
-/
open Noema Noema.Json Noema.Api Noema.Evidence NoemaShell.ProofCheck

def decLim (j : J) : Limits := decLimits j

structure Fixture where
  name : String
  o : Noema.Evidence.Obligation
  proof : String
  expect : String
  filter : Bool
  lim : Limits
  /-- own limits or `"single": true`: checked alone, in its own Lean process -/
  single : Bool

def loadFixture (path : System.FilePath) : IO (Except String Fixture) := do
  let txt ← IO.FS.readFile path
  pure (do
    let j ← parse txt
    let name ← fieldStr j "name"
    let o ← decObligation (← field j "obligation")
    let proof ← fieldStr j "proof"
    let expect ← fieldStr j "expect"
    let filter := match j.get? "filter" with | some (.bool b) => b | _ => true
    let single := (match j.get? "single" with | some (.bool b) => b | _ => false) || (j.get? "limits").isSome
    let lim := match j.get? "limits" with | some l => decLim l | none => {}
    pure { name, o, proof, expect, filter, lim, single : Fixture })

def code : Noema.Evidence.Outcome → String
  | .proven .. => "proven"
  | .refused r _ => r.reason.code

def detailOf : Noema.Evidence.Outcome → String
  | .proven _ h axs _ => s!"statement {(h.take 12).toString} axioms [{", ".intercalate axs}]"
  | .refused r _ => ((r.detail.replace "
" " ").take 140).toString

def report (f : Fixture) (out : Noema.Evidence.Outcome) (ms : Nat) : IO Bool := do
  let ok := code out == f.expect
  IO.println s!"{if ok then "PASS" else "FAIL"} {f.name}: expected {f.expect}, got {code out} ({ms} ms) {detailOf out}"
  pure ok

/-- Check the fixtures: those with their own limits (or `"single": true`) each in a Lean process of
their own through `check`, the others together in one process through `checkMany`.  The batched ones
run in file-name order, so the refusals come before the positive ones: a refused file's declarations,
macros and axioms must not reach the next file.  The batch and the single processes run side by side
(each is its own process, so the run waits for the longer, not for the sum; WG-6324). -/
def runFixtures (repo : System.FilePath) (paths : List System.FilePath) : IO Nat := do
  let mut fs : Array Fixture := #[]
  let mut bad := 0
  for p in paths do
    match ← loadFixture p with
    | .error e => IO.println s!"FAIL {p}: bad fixture: {e}"; bad := bad + 1
    | .ok f => fs := fs.push f
  let batched := fs.filter (!·.single)
  let singles := fs.filter (·.single)
  -- Check the shared toolchain stage once before the independent launches.
  -- Only the shared batch needs a dedicated thread. Its blocking process
  -- wait must leave a worker free for the separately limited fixtures.
  if !batched.isEmpty && !singles.isEmpty then
    if let .ok t ← locateCached repo then discard (ensureStage t)
  let batchTask ← IO.asTask (do
    if batched.isEmpty then pure ((#[] : Array Noema.Evidence.Outcome), 0) else
      let t0 ← IO.monoMsNow
      let outs ← checkMany repo (batched.map fun f => (f.o, f.proof, f.filter))
      pure (outs, (← IO.monoMsNow) - t0)) Task.Priority.dedicated
  let singleTasks ← singles.mapM fun f => do
    let t ← IO.asTask (do
      let t0 ← IO.monoMsNow
      let out ← check repo f.o f.proof f.lim f.filter
      pure (out, (← IO.monoMsNow) - t0))
    pure (f, t)
  for (f, t) in singleTasks do
    match ← IO.wait t with
    | .error e => throw e
    | .ok (out, ms) => unless ← report f out ms do bad := bad + 1
  match ← IO.wait batchTask with
  | .error e => throw e
  | .ok (outs, ms) =>
    if !batched.isEmpty then
      IO.println s!"(batch of {batched.size} in one Lean process: {ms} ms)"
      for (f, out) in batched.toList.zip outs.toList do
        unless ← report f out 0 do bad := bad + 1
  pure bad

/-- `--compare`: every fixture checked in a Lean process of its own (`checkUncached`) and through the
batch driver; prints whether verdict code, axioms and detail agree. -/
def compareFixtures (repo : System.FilePath) (paths : List System.FilePath) : IO Nat := do
  let mut fs : Array Fixture := #[]
  for p in paths do
    if let .ok f ← loadFixture p then fs := fs.push f
  let batched := fs.filter (!·.single)
  let outs ← checkMany repo (batched.map fun f => (f.o, f.proof, f.filter)) {} 
  let mut diff := 0
  for (f, b) in batched.toList.zip outs.toList do
    let s ← checkUncached repo f.o f.proof f.lim f.filter
    -- the detail names the nonce directory of its own run: compare with the paths removed
    let strip (t : String) : String :=
      String.intercalate " " ((t.splitOn " ").map fun w => if (w.contains '\\' || w.contains ':') then "<path>" else w)
    let same := code s == code b && (match s, b with
      | .proven _ h a _, .proven _ h' a' _ => h == h' && a == a'
      | .refused r _, .refused r' _ => (strip r.detail).take 300 == (strip r'.detail).take 300
      | _, _ => false)
    IO.println s!"{if same then "SAME" else "DIFF"} {f.name}: single={code s} batch={code b}"
    unless same do
      diff := diff + 1
      IO.println s!"  single: {detailOf s}
  batch:  {detailOf b}"
  pure diff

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
    -- the toolchain's library comes from the persistent staged tree (its private capability), never from a
    -- direct grant on the installed toolchain (WG-6284): a direct grant re-writes the ACL of ~15,000 files per launch
    let toolLib ← ensureStage t
    let noemaLib ← IO.FS.realPath (repo / ".lake" / "build" / "lib" / "lean")
    let work ← IO.FS.realPath (repo / "out" / "evidence")
    let lim : Limits := {}
    let cfg : NoemaShell.Sandbox.SandboxConfig :=
      { memoryLimitBytes := lim.memoryLimitBytes, cpuLimitMs := lim.cpuLimitMs,
        wallTimeoutMs := lim.wallTimeoutMs,
        grants := [{ path := noemaLib.toString }, { path := work.toString, write := true }],
        stage := stagedDlls t, stageCap := stageCapName,
        env := [("LEAN_PATH", toolLib.toString ++ ";" ++ noemaLib.toString)] }
    for i in [0:3] do
      let t0 ← IO.monoMsNow
      let r ← NoemaShell.Sandbox.launch t.lean.toString ["--version"] "" cfg
      IO.println s!"timing: sandboxed lean --version #{i + 1}: exit {r.exitCode}, {(← IO.monoMsNow) - t0} ms"
    let cfgNoGrant := { cfg with grants := [] }
    let cfgWork := { cfg with grants := [{ path := work.toString, write := true }] }
    for (nm, c) in [("staged tree only", cfgNoGrant), ("work only", cfgWork)] do
      for i in [0:2] do
        let t0 ← IO.monoMsNow
        let r ← NoemaShell.Sandbox.launch t.lean.toString ["--version"] "" c
        IO.println s!"timing: sandboxed lean --version, {nm} #{i + 1}: exit {r.exitCode}, {(← IO.monoMsNow) - t0} ms"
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
  if args.contains "--warm" then
    -- scripts/test.sh's untimed build step: build the persistent staged toolchain the timed Lean checks use
    -- (ProofCheck.ensureStage), so that no timed run pays for it (WG-6275).  Runs no Lean.
    match ← locate repo with
    | .error e => IO.println s!"warm: {e}"; return 1
    | .ok t =>
      let dir ← ensureStage t
      IO.println s!"warm: staged toolchain {dir}"
      return 0
  if args.contains "--timing" then
    timeLaunch repo
    return 0
  let dir := repo / "examples" / "evidence"
  let names := args.filter (fun a => a != "--compare")
  let files ← dir.readDir
  let paths := (files.toList.map (·.path)).filter (fun p => p.extension == some "json")
  let paths := (paths.toArray.qsort (fun a b => a.toString < b.toString)).toList
  let paths ← if names.isEmpty then pure paths
    else pure (paths.filter fun p => names.contains (p.fileStem.getD ""))
  if args.contains "--compare" then
    let d ← compareFixtures repo paths
    IO.println s!"{d} differences"
    return (if d == 0 then 0 else 1)
  let failed ← runFixtures repo paths
  IO.println s!"{paths.length - failed}/{paths.length} fixtures passed"
  pure (if failed == 0 then 0 else 1)
