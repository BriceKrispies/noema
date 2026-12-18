import NoemaShell.Replay
/-!
# Input-side trace replay, end to end (`noema-replay-test`, WG-6271)

Three stand-in executables (`tools/replay/*.c`, built with the `gcc` on PATH, statically) run through the sandbox
against a synthetic trace of four steps:

* `compute.exe` computes its commands from its input (`standCompute` below): replayed, with the recorded
  command count and stream hash;
* `echo.exe` echoes its input as its commands: divergent at step 0, command 0;
* `readtrace.exe` tries to read the trace file: the trace is outside its grants, so the open is denied and the run
  is refused;

and a trace file placed inside a read grant is refused before anything runs.  The trace is written to
`out/replay/trace.jsonl`; the only grant of the runs is `out/replay/work`, which does not contain it.
-/
namespace NoemaTests.ReplayTest
open Noema Noema.Json NoemaShell NoemaShell.Sandbox NoemaShell.Replay

/-- What `compute.c` emits for an input line: the recorded commands of the synthetic trace. -/
def standCompute (input : String) : List String :=
  match (input.splitOn " ").map String.toInt? with
  | [some a, some b] => [s!"sum {a + b}", s!"prod {a * b}"]
  | _ => ["bad input"]

def inputs : List String := ["3 4", "10 -2", "0 0", "7 7"]

def syntheticTrace : List TraceStep :=
  inputs.map fun i => { input := i, commands := standCompute i }

def traceText : String :=
  String.join (syntheticTrace.map fun s =>
    (J.obj [("in", .str s.input), ("out", .arr (s.commands.map J.str))]).render ++ "\n")

/-- A field of a JSON object as its rendering (`J` has no equality). -/
def field (j : J) (k : String) : String := match j.get? k with | some v => v.render | none => "-"

def report (ok : Bool) (name detail : String) : IO Bool := do
  IO.println s!"{if ok then "PASS" else "FAIL"} {name}: {detail}"
  pure ok

/-- Synthetic observer controls exercise the history gate alone. Every
mutation keeps the child's exit status at zero. -/
private def historyControls : Bool :=
  let digest := Hash.sha256HexBA
  let image := digest "image".toUTF8
  let runtime : Stages.Read := ⟨"runtime.dll", digest "runtime".toUTF8⟩
  let tool : Stages.Tool := ⟨image, [runtime]⟩
  let r : SandboxResult :=
    { exitCode := 0, timedOut := false, memoryLimitHit := false,
      cpuLimitHit := false, stdout := "41", stderr := "" }
  let before : List Stages.Access := [.start image, .read runtime, .stdin (digest "00\n".toUTF8)]
  let after : List Stages.Access := [.stdout (digest r.stdout.toUTF8), .exit 0]
  let accepts := fun (events : List Stages.Access) (sid : String) (complete : Bool) =>
    match Stages.check tool "fresh" "00\n" r ⟨sid, events, complete⟩ with
    | .ok _ => true
    | .error _ => false
  let valid := before ++ after
  let injections : List Stages.Access := [.read ⟨"old/tree", image⟩, .read runtime,
    .refused "database", .child "git", .network "loopback", .alias "junction", .write "cache"]
  accepts valid "fresh" true && !accepts valid "stale" true &&
    !accepts valid "fresh" false && !accepts (valid.drop 1) "fresh" true &&
    !accepts (before ++ [.stdout image, .exit 0]) "fresh" true &&
    !accepts ([.start image, .stdin (digest "00\n".toUTF8)] ++ after) "fresh" true &&
    injections.all fun event => !accepts (before ++ [event] ++ after) "fresh" true

def build (repo : System.FilePath) (src exe : String) : IO (Except String System.FilePath) := do
  let out := repo / "out" / "replay" / "bin" / exe
  let o ← IO.Process.output { cmd := "gcc", args := #["-O2", "-static", "-o", out.toString, (repo / "tools" / "replay" / src).toString] }
  if o.exitCode != 0 then return .error s!"gcc failed for {src}: {o.stderr.trimAscii}"
  pure (.ok out)

def main : IO UInt32 := do
  let repo ← IO.currentDir
  let base := repo / "out" / "replay"
  IO.FS.createDirAll (base / "bin")
  IO.FS.createDirAll (base / "work")
  let tracePath := base / "trace.jsonl"
  IO.FS.writeFile tracePath traceText
  let trace ← match parseTrace (← IO.FS.readFile tracePath) with
    | .ok t => pure t
    | .error e => do IO.println s!"FAIL parse: {e}"; return 1
  let work ← IO.FS.realPath (base / "work")
  let cfg : SandboxConfig := { grants := [{ path := work.toString }], wallTimeoutMs := 20000, cpuLimitMs := 20000 }
  let mut bad := 0
  let tally (b : Bool) : Nat := if b then 0 else 1
  bad := bad + tally (← report historyControls "sandbox replay rejects incomplete or forbidden access histories" "")
  let (wantN, wantSha) := expectedOf trace
  -- the stand-ins
  let mut exes : List (String × System.FilePath) := []
  for (src, exe) in [("compute.c", "compute.exe"), ("echo.c", "echo.exe"), ("readtrace.c", "readtrace.exe")] do
    match ← build repo src exe with
    | .ok p => exes := exes ++ [(exe, p)]
    | .error e => do IO.println s!"FAIL build: {e}"; return 1
  let exePath (n : String) : String := ((exes.lookup n).getD (base / "bin" / n)).toString
  -- compute: replayed
  let o1 ← replay (exePath "compute.exe") [] cfg tracePath trace
  bad := bad + tally (← report (o1.verdict == "replayed" && o1.commands == wantN && o1.streamSha256 == wantSha)
    "compute.exe replays the recorded trace"
    s!"verdict {o1.verdict}, steps {o1.steps}, commands {o1.commands} (trace {wantN}), stream {o1.streamSha256.take 12} (trace {wantSha.take 12})")
  -- echo: divergent at the first command
  let o2 ← replay (exePath "echo.exe") [] cfg tracePath trace
  let firstOk := field o2.divergence "step" == "0" && field o2.divergence "command" == "0"
    && field o2.divergence "expected" == "\"sum 7\"" && field o2.divergence "actual" == "\"3 4\""
  bad := bad + tally (← report (o2.verdict == "divergent" && firstOk) "echo.exe is divergent at step 0, command 0"
    s!"verdict {o2.verdict}, divergence {o2.divergence.render}")
  -- readtrace: the trace is not readable from the sandbox, so the run is refused
  let o3 ← replay (exePath "readtrace.exe") [tracePath.toString] cfg tracePath trace
  bad := bad + tally (← report (o3.verdict == "refused") "readtrace.exe cannot read the trace (refused)"
    s!"verdict {o3.verdict}: {o3.reason}")
  -- a trace inside a read grant is refused before launch
  let inside : SandboxConfig := { grants := [{ path := base.toString }], wallTimeoutMs := 20000, cpuLimitMs := 20000 }
  let o4 ← replay (exePath "compute.exe") [] inside tracePath trace
  bad := bad + tally (← report (o4.verdict == "refused" && o4.sandbox.render == "null") "trace inside a read grant is refused"
    s!"verdict {o4.verdict}: {o4.reason}")
  -- a malformed trace line is refused by the parser
  bad := bad + tally (← report (match parseTrace "{\"in\": 3, \"out\": []}\n" with | .error _ => true | .ok _ => false)
    "malformed trace line is rejected" "")
  IO.println (if bad == 0 then "ALL PASS" else s!"{bad} FAILED")
  pure (if bad == 0 then 0 else 1)

end NoemaTests.ReplayTest

def main : IO UInt32 := NoemaTests.ReplayTest.main
