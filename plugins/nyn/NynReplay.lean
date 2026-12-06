import Noema
import NoemaShell.Telemetry
import NoemaShell.Sandbox
import NoemaShell.Harness
import NoemaShell.Replay
import NynPlugin.HostTrace
import NynPlugin.CommandGate
/-!
# `noema-nyn-replay`: input-side replay of a recorded nyn host trace through an executable (WG-6234, WG-6271)

The definition (docs/plugins.md, "Trace replay"): recorded host responses are fed in, the executable's own emitted
commands are compared with the recorded stream, the full trace is outside the executable's read grants, and the
count and the stream hash are computed by the harness.

An executable built by nyn's toolchain speaks nyn's own replay protocol, not the line protocol of
`NoemaShell.Replay`: its runtime reads the recorded events from a *trace directory* (`NYN_HOST_REPLAY=<dir>`),
performs no command, and records the commands its program returns to another directory (`NYN_HOST_TRACE=<dir>`).
So this harness:

1. parses the recorded trace (`NynPlugin.HostTrace`);
2. writes the **input projection** of it into a fresh directory: the ARGS, EVENTS and END records and exactly the
   blobs those records name.  It contains no command and no command payload, so a program that reads it learns
   only what the host would have told it;
3. runs the executable in the OS sandbox, with the projection granted read-only (no execute) and an empty output
   directory granted read/write, with the recorded arguments, and no GPU (nothing here creates a device or takes a
   GPU lock);
4. reads the commands the runtime recorded, compares them with the recorded commands command by command (the
   fields `NynPlugin.HostTrace.Ent` holds), checks it was fed the recorded events and that the run ended as the
   recording did, and computes the command count and the stream hash from the bytes it read back.

The full recorded trace is never granted, copied into a granted directory or named to the executable.
-/
open Noema Noema.Json NoemaShell NoemaShell.Sandbox NoemaShell.Harness NoemaShell.Replay NynPlugin.HostTrace

namespace NynReplay

structure Cfg where
  trace : String := "C:/dev/nyn-consolidate/golden1/trace"
  exe : String := ""
  out : String := ""
  memoryBytes : Nat := 8 * 1024 * 1024 * 1024
  cpuMs : Nat := 2400000
  wallMs : Nat := 2400000
  /-- project | run | compare | all: each phase leaves its result in the output directory, so a long replay is run in steps -/
  phase : String := "all"

def parseArgs : List String → Cfg → Cfg
  | "--trace" :: f :: r, c => parseArgs r { c with trace := f }
  | "--exe" :: f :: r, c => parseArgs r { c with exe := f }
  | "--out" :: f :: r, c => parseArgs r { c with out := f }
  | "--mem" :: n :: r, c => parseArgs r { c with memoryBytes := n.toNat?.getD c.memoryBytes }
  | "--cpu" :: n :: r, c => parseArgs r { c with cpuMs := n.toNat?.getD c.cpuMs }
  | "--wall" :: n :: r, c => parseArgs r { c with wallMs := n.toNat?.getD c.wallMs }
  | "--phase" :: p :: r, c => parseArgs r { c with phase := p }
  | _ :: r, c => parseArgs r c
  | [], c => c

/-- The digests an events batch names: its payloads and its blocks. -/
def namedShas (bt : Batch) : List String :=
  bt.entries.toList.flatMap fun e => (if e.length == 0 then [] else [e.sha]) ++ e.blocks.map (·.sha)

def readExact (h : IO.FS.Handle) (n : Nat) : IO ByteArray := do
  let mut acc := ByteArray.empty
  while acc.size < n do
    let chunk ← h.read (min 67108864 (n - acc.size)).toUSize
    if chunk.isEmpty then throw (IO.userError "blobs.bin ends inside an entry")
    acc := acc.append chunk
  pure acc

def skipExact (h : IO.FS.Handle) (n : Nat) : IO Unit := do
  let mut left := n
  while left > 0 do
    let chunk ← h.read (min 67108864 left).toUSize
    if chunk.isEmpty then throw (IO.userError "blobs.bin ends inside an entry")
    left := left - chunk.size

/-- Writes the blobs of `need` found in `src` to `dst` (header, then each entry once); returns how many. -/
def projectBlobs (src dst : System.FilePath) (need : Std.HashSet String) : IO Nat := do
  let h ← IO.FS.Handle.mk src .read
  let w ← IO.FS.Handle.mk dst .write
  let header ← readExact h 16
  w.write header
  let mut found : Std.HashSet String := {}
  repeat
    let head ← h.read 40
    if head.isEmpty then break
    if head.size < 40 then throw (IO.userError "blobs.bin ends inside an entry header")
    let sha := hexAt head 0 32
    let len := u64At head 32
    if need.contains sha && !found.contains sha then
      let body ← readExact h len
      w.write head
      w.write body
      found := found.insert sha
    else skipExact h len
  w.flush
  pure found.size

def main (args : List String) : IO UInt32 := do
  let cfg := parseArgs args {}
  let repo ← IO.currentDir
  let log (s : String) : IO Unit := do IO.println s; (← IO.getStdout).flush
  if cfg.exe.isEmpty then
    log "usage: noema-nyn-replay --exe EXE [--trace DIR] [--out DIR] [--mem BYTES] [--cpu MS] [--wall MS]"
    return 2
  let out : System.FilePath := if cfg.out.isEmpty then repo / "out" / "nyn-replay" else cfg.out
  let doProject := cfg.phase == "project" || cfg.phase == "all"
  let doRun := cfg.phase == "run" || cfg.phase == "all"
  if doProject && (← (out / "in").pathExists) then
    log s!"refused: {out}/in exists; name a fresh directory (--out)"
    return 2
  let traceDir : System.FilePath := cfg.trace
  -- 1. the recorded trace
  let t0 ← IO.monoMsNow
  let stepsBytes ← IO.FS.readBinFile (traceDir / "steps.bin")
  let tr ← match parse stepsBytes with
    | .ok t => pure t
    | .error e => do log s!"refused: the recorded trace does not parse: {e}"; return 2
  let wantSteps := commandSteps tr
  let (wantN, wantSha) := expectedOf (wantSteps.map fun cs => ({ input := "", commands := cs } : TraceStep))
  let t1 ← IO.monoMsNow
  log s!"recorded trace {traceDir}: {tr.commands.size} command lists, {wantN} commands, {tr.events.size} event batches, arguments {tr.args}, end {tr.end_.map fun e => s!"how {e.how} status {e.status} steps {e.steps}"}, expected stream sha256 {wantSha} ({t1 - t0} ms)"
  -- 2. the input projection
  if doProject then
    IO.FS.createDirAll (out / "in")
    IO.FS.createDirAll (out / "trace")
    let mut proj := ByteArray.empty.append (stepsBytes.extract 0 16)
    for (a, b) in tr.inputSpans do proj := proj.append (stepsBytes.extract a b)
    IO.FS.writeBinFile (out / "in" / "steps.bin") proj
    let need : Std.HashSet String := tr.events.foldl (fun s (_, bt) => (namedShas bt).foldl (·.insert ·) s) {}
    let got ← projectBlobs (traceDir / "blobs.bin") (out / "in" / "blobs.bin") need
    let t2 ← IO.monoMsNow
    log s!"input projection {out}/in: {proj.size} bytes of records (ARGS, EVENTS, END), {got} of {need.size} named blobs, {t2 - t1} ms"
    if got != need.size then
      log "refused: the recorded blobs do not hold every blob the events name"; return 2
  if cfg.phase == "project" then return 0
  let t2 ← IO.monoMsNow
  -- 3. the run: read-only projection, empty output directory, no GPU
  let inReal ← IO.FS.realPath (out / "in")
  let outReal ← IO.FS.realPath (out / "trace")
  let traceReal ← IO.FS.realPath traceDir
  let grants : List Grant := [{ path := inReal.toString, data := true }, { path := outReal.toString, write := true, data := true }]
  for g in grants do
    if isInside traceReal.toString g.path then
      log s!"refused: the recorded trace lies inside the read grant {g.path}"; return 2
  let sb : SandboxConfig :=
    { memoryLimitBytes := cfg.memoryBytes, cpuLimitMs := cfg.cpuMs, wallTimeoutMs := cfg.wallMs, grants,
      env := [("NYN_HOST_REPLAY", inReal.toString), ("NYN_HOST_TRACE", outReal.toString)] }
  let exeReal ← IO.FS.realPath cfg.exe
  let exeSha := (← NoemaShell.Harness.sha256File exeReal)
  if doRun then
    log s!"running {exeReal} (sha256 {exeSha}) in the sandbox: memory {cfg.memoryBytes}, cpu {cfg.cpuMs} ms, wall {cfg.wallMs} ms, arguments {tr.args}"
    let r0 ← launch exeReal.toString tr.args "" sb
    let t3 ← IO.monoMsNow
    let rj : J := .obj [("exitCode", .num r0.exitCode.toNat), ("timedOut", .bool r0.timedOut),
      ("memoryLimitHit", .bool r0.memoryLimitHit), ("cpuLimitHit", .bool r0.cpuLimitHit), ("wallMs", .num (t3 - t2)),
      ("stderr", .str (String.ofList (r0.stderr.toList.take 2000)))]
    IO.FS.writeFile (out / "run.json") (rj.render ++ "\n")
  if cfg.phase == "run" then
    log s!"run recorded in {out}/run.json"
    return 0
  let rj ← match parse (← IO.FS.readFile (out / "run.json")) with
    | .ok j => pure j
    | .error _ => do log "refused: no run record (run.json)"; return 2
  let numOf (k : String) : Nat := match rj.get? k with | some (.num n) => n.toNat | _ => 0
  let boolOf (k : String) : Bool := match rj.get? k with | some (.bool b) => b | _ => false
  let errText : String := match rj.get? "stderr" with | some (.str s) => s | _ => ""
  let r : SandboxResult := { exitCode := (numOf "exitCode").toUInt32, timedOut := boolOf "timedOut", memoryLimitHit := boolOf "memoryLimitHit", cpuLimitHit := boolOf "cpuLimitHit", stdout := "", stderr := errText }
  let t3 := t2 + numOf "wallMs"
  let sbJ : J := .obj [("exitCode", .num r.exitCode.toNat), ("timedOut", .bool r.timedOut),
    ("memoryLimitHit", .bool r.memoryLimitHit), ("cpuLimitHit", .bool r.cpuLimitHit)]
  log s!"exit {r.exitCode}, timedOut {r.timedOut}, memory {r.memoryLimitHit}, cpu {r.cpuLimitHit}, {t3 - t2} ms; stderr: {String.ofList (r.stderr.toList.take 600)}"
  let finish (o : Replay.Outcome) : IO UInt32 := do
    let j := J.obj [("exe", .str exeReal.toString), ("exeSha256", .str exeSha), ("trace", .str traceDir.toString),
      ("outcome", o.toJ), ("wallMs", .num (t3 - t2))]
    IO.FS.writeFile (out / "replay-result.json") (j.render ++ "\n")
    log s!"verdict {o.verdict}: {o.reason} steps {o.steps} commands {o.commands} streamSha256 {o.streamSha256} expectedSha256 {o.expectedSha256}"
    if o.divergence.render != "null" then log s!"divergence: {o.divergence.render}"
    return (if o.verdict == "replayed" then 0 else 1)
  if r.exitCode != 0 || r.timedOut || r.memoryLimitHit || r.cpuLimitHit then
    let why := "the run ended abnormally (exit " ++ toString r.exitCode ++ ")"
    let o : Replay.Outcome := { verdict := "refused", reason := why, steps := tr.commands.size, commands := wantN, expectedSha256 := wantSha, sandbox := sbJ }
    return ← finish o
  -- 4. compare
  unless ← (out / "trace" / "steps.bin").pathExists do
    return ← finish { verdict := "refused", reason := "the run recorded no trace", expectedSha256 := wantSha, sandbox := sbJ }
  let gotBytes ← IO.FS.readBinFile (out / "trace" / "steps.bin")
  let gt ← match parse gotBytes with
    | .ok t => pure t
    | .error e => return ← finish { verdict := "refused", reason := s!"the recorded output does not parse: {e}", expectedSha256 := wantSha, sandbox := sbJ }
  let gotSteps := commandSteps gt
  let gotN := commandCount gt
  let (_, gotSha) := expectedOf (gotSteps.map fun cs => ({ input := "", commands := cs } : TraceStep))
  let base : Replay.Outcome := { verdict := "replayed", steps := gt.commands.size, commands := gotN, streamSha256 := gotSha, expectedSha256 := wantSha, sandbox := sbJ }
  -- the run must have been fed exactly the recorded events
  if gt.events != tr.events then
    return ← finish { base with verdict := "divergent", reason := "the run was not fed the recorded events" }
  match divergeSteps 0 wantSteps gotSteps with
  | some d => finish { base with verdict := "divergent", reason := "an emitted command differs from the recorded stream", divergence := d }
  | none =>
    if gt.end_ != tr.end_ then
      finish { base with verdict := "divergent", reason := s!"the run ends differently: recorded {tr.end_.map fun e => (e.how, e.status, e.steps)}, got {gt.end_.map fun e => (e.how, e.status, e.steps)}" }
    else if gotSha != wantSha || gotN != wantN then
      finish { base with verdict := "divergent", reason := "stream hash or count differs" }
    else
      -- the command stream the executable emitted, through the default-deny gate with the valley's grant set
      let (allowed, denied) := gt.commands.foldl (fun (a, d) (_, bt) =>
        let (x, y) := NynPlugin.CommandGate.tally NynPlugin.CommandGate.valleyPolicy bt
        (a + x, d + y)) (0, 0)
      log s!"command gate (NynPlugin.CommandGate.valleyPolicy, Noema.Gate.filter): {allowed} allowed, {denied} denied of {gotN}"
      IO.FS.writeFile (out / "gate-result.json") ((J.obj [("allowed", .num allowed), ("denied", .num denied), ("commands", .num gotN)]).render ++ "\n")
      if denied != 0 then finish { base with verdict := "gate-denied", reason := s!"{denied} commands denied by the gate" }
      else finish base

end NynReplay

def main (args : List String) : IO UInt32 := NoemaShell.Telemetry.withSwitch args NynReplay.main
