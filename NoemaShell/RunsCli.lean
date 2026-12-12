import NoemaShell.Journal
import NoemaShell.TelProfile
import NoemaShell.Telemetry
/-!
# `noema runs` (WG-6760): the run journal from the command line

* `noema runs list`: one line per run, newest first: id, status (running, done, killed), exit code, start, wall time,
  the largest peak working set of its processes, and the command.
* `noema runs show ID`: the profile of the run's folder, the output of `noema telemetry profile FOLDER`.
* `noema runs path`: the journal folder.
* `noema runs begin PID COMMAND...`: starts a run owned by process PID (a driver script's) and prints its folder.
* `noema runs end FOLDER EXIT`: finishes a run started by `runs begin`.

The journal folder is `NOEMA_RUNS_DIR`, else `%LOCALAPPDATA%\Noema\runs`.  These commands are not recorded.
-/
namespace NoemaShell.RunsCli
open Noema Noema.Json NoemaShell.Journal NoemaShell.Telemetry
open System (FilePath)

def usage : String :=
  "noema runs list                      the runs in the journal, newest first\n" ++
  "noema runs show ID                   the profile of a run (as `noema telemetry profile FOLDER`)\n" ++
  "noema runs path                      the journal folder\n" ++
  "noema runs begin PID COMMAND...      start a run owned by process PID (a driver script); prints its folder\n" ++
  "noema runs end FOLDER EXIT           finish a run started by `runs begin`\n"

def journalRoot : IO FilePath := do
  match ← runsDir with
  | some r => pure r
  | none => throw (IO.userError "no run journal folder: LOCALAPPDATA is not set (or set NOEMA_RUNS_DIR)")

/-- The largest peak working set over the processes of a run (from run.json), if any are recorded. -/
def peakWs (j : Option J) : Option Nat :=
  match j.bind (·.get? "processes") with
  | some (.arr ps) =>
    let vs := ps.filterMap fun p => jNat p "peak_ws_bytes"
    if vs.isEmpty then none else some (vs.foldl max 0)
  | _ => none

def cmdList : IO UInt32 := do
  let root ← journalRoot
  let runs := (← listRuns root).qsort (fun a b => a.1.fileName.getD "" > b.1.fileName.getD "")
  IO.println s!"{padR "run" 26}{padR "status" 9}{padR "exit" 6}{padR "started" 25}{padR "wall s" 9}{padR "peak MB" 9}command"
  for (folder, live, _) in runs do
    -- a live run has no run.json until it ends: its start record is in its lock
    let j ← match ← readRunJson folder with
      | some j => pure (some j)
      | none => lockStart folder
    let status :=
      if live then "running"
      else match j.bind (jStr · "status") with
        | some "done" => "done"
        | some "killed" => "killed"
        | some "running" => "killed"
        | _ => "unknown"
    let exit := match j.bind (jNat · "exit") with | some n => toString n | none => "-"
    let started := (j.bind (jStr · "start")).getD "-"
    let wall := match j.bind (jNat · "start_ms"), j.bind (jNat · "end_ms") with
      | some s, some e => s!"{(e - s) / 1000}.{pad ((e - s) % 1000) 3}"
      | _, _ => "-"
    let peak := match peakWs j with
      | some b => toString (b / 1048576)
      | none => "-"
    let cmd := match j.bind (·.get? "command") with
      | some (.arr xs) => " ".intercalate (xs.filterMap J.getStr?)
      | _ => ""
    IO.println s!"{padR (folder.fileName.getD "") 26}{padR status 9}{padR exit 6}{padR started 25}{padR wall 9}{padR peak 9}{cmd.take 80}"
  pure 0

def cmdShow (id : String) : IO UInt32 := do
  let root ← journalRoot
  let folder := resolveRun root id
  unless ← folder.isDir do
    IO.eprintln s!"noema runs: no run {id} in {root}"
    return 1
  NoemaShell.TelProfile.profile [folder.toString]

def cmdBegin (pidArg : String) (command : List String) : IO UInt32 := do
  let some pid := pidArg.toNat? | IO.eprintln "noema runs begin: PID must be a number" *> pure 2
  let root ← journalRoot
  let (folder, _) ← beginRun root command pid.toUInt32
  IO.println folder.toString
  pure 0

def cmdEnd (folderArg exitArg : String) : IO UInt32 := do
  let some ex := exitArg.toNat? | IO.eprintln "noema runs end: EXIT must be a number" *> pure 2
  let root ← journalRoot
  let folder := resolveRun root folderArg
  unless ← folder.isDir do
    IO.eprintln s!"noema runs end: no run folder {folderArg}"
    return 1
  finishRun folder ((← lockStart folder).getD (J.obj [])) ex.toUInt32 none
  pure 0

def cli : List String → IO UInt32
  | ["list"] => cmdList
  | ["show", id] => cmdShow id
  | ["path"] => do IO.println (← journalRoot).toString; pure 0
  | "begin" :: pid :: command => cmdBegin pid command
  | ["end", folder, ex] => cmdEnd folder ex
  | _ => do IO.eprintln usage; pure 2

end NoemaShell.RunsCli
