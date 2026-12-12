import Noema.Api.Json
/-!
# The run journal (WG-6760)

Every Noema executable, and the driver scripts that run them, record their telemetry by default into a
journal: `%LOCALAPPDATA%\Noema\runs\<run-id>\` (`NOEMA_RUNS_DIR` overrides the folder, `NOEMA_JOURNAL=off`
disables recording).  A run is one top-level invocation.  Its folder holds:

* `NN-<process>.jsonl`: the telemetry of each process of the run (the schema of `docs/telemetry.md`);
* `run.json`: the command line, the working directory, the start and end times, the exit code, the peak working
  set and private bytes of each process, and whether the run was killed;
* `lock`: the process id and identity of the top-level process while the run is live.

The top-level process creates the folder and exports `NOEMA_RUN_DIR`; its children (unsandboxed) join the same
folder through that variable, each writing its own `NN-<process>.jsonl`.  Sandboxed children get
`NOEMA_JOURNAL=off` (the sandbox environment is minimal) and record only when they are given an explicit
`--telemetry=PATH`.

Retention runs when a new top-level run starts: it takes the journal lock (`.lock`), keeps the newest
`NOEMA_RUNS_KEEP` folders (default 10), and deletes the older ones, except any whose run is live (its lock
names a live process with the recorded identity).  Deletion is only of direct children of the journal folder,
after resolving real paths.

Everything here is best effort: a journal that cannot be written never fails the run it records.
-/
namespace NoemaShell.Journal
open Noema Noema.Json
open System (FilePath)

@[extern "noema_tel_setenv", never_extract] opaque setEnvRaw : @& String → @& String → IO Unit
@[extern "noema_tel_pid", never_extract] opaque pidRaw : Unit → UInt32
@[extern "noema_tel_wall_ms", never_extract] opaque wallMsRaw : Unit → UInt64
@[extern "noema_proc_ident", never_extract] opaque procIdentRaw : UInt32 → UInt64

def defaultKeep : Nat := 10

/-- Recording into the journal is on unless `NOEMA_JOURNAL=off`. -/
def enabled : IO Bool := do pure ((← IO.getEnv "NOEMA_JOURNAL") != some "off")

/-- The journal folder: `NOEMA_RUNS_DIR`, else `%LOCALAPPDATA%\Noema\runs`. -/
def runsDir : IO (Option FilePath) := do
  if let some d ← IO.getEnv "NOEMA_RUNS_DIR" then
    if !d.isEmpty then return some (FilePath.mk d)
  if let some l ← IO.getEnv "LOCALAPPDATA" then
    if !l.isEmpty then return some (FilePath.mk l / "Noema" / "runs")
  pure none

/-- How many runs are kept: `NOEMA_RUNS_KEEP` (at least 1), default 10. -/
def keepCount : IO Nat := do
  match ← IO.getEnv "NOEMA_RUNS_KEEP" with
  | some s => pure (match s.trimAscii.toString.toNat? with | some n => max 1 n | none => defaultKeep)
  | none => pure defaultKeep

def pad (n width : Nat) : String :=
  let s := toString n
  "".pushn '0' (width - s.length) ++ s

/-- Year, month, day, hour, minute, second and millisecond of a Unix time in milliseconds (UTC). -/
def civilOf (ms : Nat) : Nat × Nat × Nat × Nat × Nat × Nat × Nat :=
  let secs := ms / 1000
  let days := secs / 86400
  let rem := secs % 86400
  let z := days + 719468
  let era := z / 146097
  let doe := z - era * 146097
  let yoe := (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365
  let y0 := yoe + era * 400
  let doy := doe - (365 * yoe + yoe / 4 - yoe / 100)
  let mp := (5 * doy + 2) / 153
  let d := doy - (153 * mp + 2) / 5 + 1
  let m := if mp < 10 then mp + 3 else mp - 9
  let y := if m <= 2 then y0 + 1 else y0
  (y, m, d, rem / 3600, rem % 3600 / 60, rem % 60, ms % 1000)

/-- ISO 8601 UTC time with milliseconds. -/
def isoOf (ms : Nat) : String :=
  let (y, mo, d, h, mi, s, msec) := civilOf ms
  s!"{pad y 4}-{pad mo 2}-{pad d 2}T{pad h 2}:{pad mi 2}:{pad s 2}.{pad msec 3}Z"

/-- The sortable part of a run id: `YYYYMMDDTHHMMSSmmm` (UTC). -/
def compactOf (ms : Nat) : String :=
  let (y, mo, d, h, mi, s, msec) := civilOf ms
  s!"{pad y 4}{pad mo 2}{pad d 2}T{pad h 2}{pad mi 2}{pad s 2}{pad msec 3}"

/-- A run folder name: `YYYYMMDDTHHMMSSmmm-PID`, so folder names sort by start time. -/
def isRunName (n : String) : Bool :=
  match n.splitOn "-" with
  | [t, p] =>
    let cs := t.toList
    cs.length == 18 && (cs.take 8).all Char.isDigit && cs[8]? == some (Char.ofNat 84) && (cs.drop 9).all Char.isDigit &&
      !p.isEmpty && p.all Char.isDigit
  | _ => false

/-- A process name for a file: letters, digits and `-`. -/
def sanitize (s : String) : String :=
  let t := s.map fun c => if c.isAlphanum || c == '-' then c.toLower else '-'
  if t.isEmpty then "process" else t

/-- The name of the running program (its file name without the extension). -/
def processName : IO String := do
  pure (sanitize ((← IO.appPath).fileStem.getD "process"))

def jStr (j : J) (k : String) : Option String := (j.get? k).bind J.getStr?
def jNat (j : J) (k : String) : Option Nat := (j.get? k).bind J.getNat?

/-- A lock: the process id and its identity (creation time), so a reused id is not mistaken for the holder. -/
def lockText (pid : UInt32) : String := s!"{pid} {procIdentRaw pid}"

def lockLive (f : FilePath) : IO Bool := do
  unless ← f.pathExists do return false
  let txt ← IO.FS.readFile f
  match txt.trimAscii.toString.splitOn " " with
  | [p, i] =>
    match p.toNat?, i.toNat? with
    | some pid, some ident => pure (ident != 0 && procIdentRaw pid.toUInt32 == ident.toUInt64)
    | _, _ => pure false
  | _ => pure false

/-- Creates FILE with CONTENT only if it does not exist (returns whether it did). -/
def createExclusive (f : FilePath) (content : String) : IO Bool := do
  try
    let h ← IO.FS.Handle.mk f .writeNew
    h.putStr content
    h.flush
    pure true
  catch _ => pure false

/-- Runs ACT holding the journal lock.  `none` when another live process holds it (the caller goes on without). -/
def withJournalLock {α : Type} (root : FilePath) (act : IO α) : IO (Option α) := do
  let f := root / ".lock"
  let mut ok ← createExclusive f (lockText (pidRaw ()))
  if !ok then
    if !(← lockLive f) then
      try IO.FS.removeFile f catch _ => pure ()
      ok ← createExclusive f (lockText (pidRaw ()))
  unless ok do return none
  try
    let r ← act
    try IO.FS.removeFile f catch _ => pure ()
    pure (some r)
  catch e =>
    try IO.FS.removeFile f catch _ => pure ()
    throw e

/-- The run folders of the journal (names of the form of `isRunName`), each with whether it is live and whether its lock
file is still there (a run that is not live with a lock file was killed: finishRun removes the lock). -/
def listRuns (root : FilePath) : IO (Array (FilePath × Bool × Bool)) := do
  let entries ← try root.readDir catch _ => pure #[]
  let mut out := #[]
  for e in entries do
    if isRunName e.fileName then
      let lock := e.path / "lock"
      let hasLock ← lock.pathExists
      let live ← if hasLock then lockLive lock else pure false
      out := out.push (e.path, live, hasLock)
  pure out

/-- Summary of one process trace: its peak working set and private bytes, its CPU time, and whether it ended
cleanly (a trace with the peak gauges written at stop; a killed process's trace has none). -/
structure ProcSummary where
  file : String
  peakWs : Nat := 0
  peakPrivate : Nat := 0
  cpuNs : Nat := 0
  clean : Bool := false

/-- The name and value of a gauge line `{"k":"g","n":"NAME","v":N,"t":T}` (WG-6760: read as text; the writers emit this
fixed form, and parsing every line with the JSON parser cost more than the rest of the summary). -/
def gaugeOf (line : String) : Option (String × Nat) := do
  let afterN ← (line.splitOn "\"n\":\"")[1]?
  let name := (afterN.splitOn "\"").head!
  let afterV ← (line.splitOn "\"v\":")[1]?
  let digits := (afterV.takeWhile Char.isDigit).toString
  let v ← digits.toNat?
  pure (name, v)

def summariseTrace (f : FilePath) : IO ProcSummary := do
  let fname := f.fileName.getD ""
  let name := (fname.take (fname.length - 6)).toString
  let mut s : ProcSummary := { file := name }
  for line in ← IO.FS.lines f do
    if line.startsWith "{\"k\":\"g\"" then
      if let some (n, v) := gaugeOf line then
        match n with
        | "proc.ws_bytes" => s := { s with peakWs := max s.peakWs v }
        | "proc.private_bytes" => s := { s with peakPrivate := max s.peakPrivate v }
        | "proc.peak_ws_bytes" => s := { s with peakWs := max s.peakWs v, clean := true }
        | "proc.peak_private_bytes" => s := { s with peakPrivate := max s.peakPrivate v }
        | "proc.cpu_ns" => s := { s with cpuNs := max s.cpuNs v }
        | _ => pure ()
  pure s

def traceFiles (folder : FilePath) : IO (Array FilePath) := do
  if !(← folder.isDir) then return #[]
  let fs := (← folder.readDir).filter (·.fileName.endsWith ".jsonl")
  pure ((fs.map (·.path)).qsort (fun a b => a.toString < b.toString))

def summariesJ (folder : FilePath) : IO (Array J) := do
  let mut out := #[]
  for f in ← traceFiles folder do
    let s ← summariseTrace f
    out := out.push (J.obj [("file", J.str s.file), ("peak_ws_bytes", J.num s.peakWs), ("peak_private_bytes", J.num s.peakPrivate),
      ("cpu_ns", J.num s.cpuNs), ("clean", J.bool s.clean)])
  pure out

def readRunJson (folder : FilePath) : IO (Option J) := do
  let f := folder / "run.json"
  unless ← f.pathExists do return none
  match parse (← IO.FS.readFile f) with
  | .ok j => pure (some j)
  | .error _ => pure none

def writeRunJson (folder : FilePath) (j : J) : IO Unit :=
  IO.FS.writeFile (folder / "run.json") (j.render ++ "\n")

/-- The fields of run.json that describe the run as started, kept when the run is finished or found killed. -/
def startFields (j : J) : List (String × J) :=
  ["id", "command", "cwd", "pid", "start_ms", "start"].filterMap fun k => (j.get? k).map fun v => (k, v)

/-- Marks a run folder as finished: exit code, end time, per-process peaks; its lock is removed. -/
def finishRun (folder : FilePath) (exitCode : UInt32) : IO Unit := do
  let nowMs := wallMsRaw () |>.toNat
  let base := (← readRunJson folder).getD (J.obj [])
  let procs ← summariesJ folder
  writeRunJson folder (J.obj (startFields base ++ [("status", J.str "done"), ("killed", J.bool false),
    ("exit", J.num exitCode.toNat), ("end_ms", J.num nowMs), ("end", J.str (isoOf nowMs)), ("processes", J.arr procs.toList)]))
  try IO.FS.removeFile (folder / "lock") catch _ => pure ()

/-- Retention, under the journal lock: keeps the newest KEEP run folders and every live one, deletes the rest.  A
folder that is not live but still says "running" is a killed run: its run.json is rewritten as killed. -/
def prune (root : FilePath) (keep : Nat) : IO (Array String) := do
  let runs := (← listRuns root).qsort (fun a b => a.1.fileName.getD "" > b.1.fileName.getD "")
  let rootReal ← IO.FS.realPath root
  let mut deleted : Array String := #[]
  for i in [0:runs.size] do
    let (folder, live, hasLock) := runs[i]!
    if live then continue
    if i < keep then
      if hasLock then
        -- killed: record it once, then drop the stale lock
        let base := (← readRunJson folder).getD (J.obj [])
        let procs ← summariesJ folder
        writeRunJson folder (J.obj (startFields base ++ [("status", J.str "killed"), ("killed", J.bool true),
          ("processes", J.arr procs.toList)]))
        try IO.FS.removeFile (folder / "lock") catch _ => pure ()
      continue
    unless ← folder.isDir do continue
    -- refuse anything that is not a direct child of the journal folder
    let real ← IO.FS.realPath folder
    unless real.parent == some rootReal do
      throw (IO.userError s!"journal: refusing to delete {real}: not inside {rootReal}")
    IO.FS.removeDirAll folder
    deleted := deleted.push (folder.fileName.getD "")
  pure deleted

/-- Starts a top-level run: creates its folder (and run.json, with the process that owns it), then prunes the
journal.  OWNER is the process whose life the run follows (this process, or a driver script's). -/
def beginRun (root : FilePath) (command : List String) (owner : UInt32) : IO (FilePath × String) := do
  IO.FS.createDirAll root
  let ms := wallMsRaw () |>.toNat
  let id := s!"{compactOf ms}-{owner}"
  let folder := root / id
  IO.FS.createDirAll folder
  let cwd ← IO.currentDir
  unless ← createExclusive (folder / "lock") (lockText owner) do
    throw (IO.userError s!"journal: cannot create the lock of {folder}")
  writeRunJson folder (J.obj [("id", J.str id), ("status", J.str "running"), ("killed", J.bool false),
    ("command", J.arr (command.map J.str)), ("cwd", J.str cwd.toString), ("pid", J.num owner.toNat),
    ("start_ms", J.num ms), ("start", J.str (isoOf ms))])
  let _ ← withJournalLock root (do prune root (← keepCount))
  pure (folder, id)

/-- The trace file a process of a run writes: the first free `NN-PROCESS.jsonl` of the folder (NN counts from 01). -/
def joinFile (folder : FilePath) (proc : String) : IO (Option FilePath) := do
  -- the first free number: a probe with an exclusive create (no listing of the folder, which costs more than a probe)
  for i in [1:65] do
    let p := folder / s!"{pad i 2}-{proc}.jsonl"
    if ← createExclusive p "" then return some p
  pure none

/-- Resolves a run argument (an id or a folder path) to its folder under the journal. -/
def resolveRun (root : FilePath) (arg : String) : FilePath :=
  if arg.contains '/' || arg.contains '\\' then FilePath.mk arg else root / arg

end NoemaShell.Journal
