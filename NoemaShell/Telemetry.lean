import Std.Data.HashMap
import Noema.Api.Json
import NoemaShell.Journal
/-!
# Telemetry (imperative shell, WG-6265)

Spans and counters for diagnosis. The package records by default in the run journal.
`--telemetry[=PATH]` selects an explicit file (`withSwitch` strips the switch from the arguments).  The recording itself is C
(`ffi/noema_telemetry.c`): the hot path appends fixed-size records to a per-thread ring, and a
background thread writes them as JSON Lines.  Schema and reading guide: `docs/telemetry.md`.

* `span name act` runs `act` inside a span named `name` (closed with `try ... finally`, so a
  failing action still ends its span);
* `spanPure name f` times a pure computation (`f : Unit → α`, so the computation runs inside the
  span);
* `count name n` adds `n` to a counter event;
* when telemetry is off, each of these costs one read of the flag (`enabledRaw`).

Every extern is `never_extract`: its calls must run at the place they are written, not at
module initialisation (a closed term would otherwise be evaluated before `--telemetry` is read).
-/
namespace NoemaShell.Telemetry
open System (FilePath)
open Noema Noema.Json

@[extern "noema_tel_enabled", never_extract] opaque enabledRaw : Unit → Bool
@[extern "noema_tel_start", never_extract] opaque startRaw : @& String → IO Bool
@[extern "noema_tel_stop", never_extract] opaque stopRaw : IO Unit
@[extern "noema_tel_begin", never_extract] opaque beginRaw : @& String → IO UInt64
@[extern "noema_tel_end", never_extract] opaque endRaw : UInt64 → IO Unit
@[extern "noema_tel_count", never_extract] opaque countRaw : @& String → UInt64 → IO Unit
@[extern "noema_tel_set_run", never_extract] opaque setRunRaw : @& String → IO Unit
@[extern "noema_tel_attr", never_extract] opaque attrRaw : @& String → @& String → IO Unit
@[extern "noema_tel_attr_num", never_extract] opaque attrNumRaw : @& String → UInt64 → IO Unit
/-- The process memory now (WG-6711): 0 working set, 1 private bytes, 2 peak working set, 3 peak private bytes. -/
@[extern "noema_tel_mem", never_extract] opaque memRaw : UInt8 → UInt64
/-- Arms the recorder: records are kept in memory until `openRaw` gives them a file (WG-6760). -/
@[extern "noema_tel_arm", never_extract] opaque armRaw : IO Bool
@[extern "noema_tel_open", never_extract] opaque openRaw : @& String → IO Bool
/-- The peaks (0 working set, 1 private bytes) and CPU time (2, ns) written at stop. -/
@[extern "noema_tel_final", never_extract] opaque finalRaw : UInt8 → IO UInt64

/-- Where `--telemetry` without a path writes. -/
def defaultPath : String := "noema-telemetry.jsonl"

/-- A span around `act`.  Off: `act` alone. -/
@[always_inline, inline] def span {α : Type} (name : String) (act : IO α) : IO α := do
  if enabledRaw () then
    let id ← beginRaw name
    try act finally endRaw id
  else act

/-- A span whose name is computed only when telemetry is on. -/
@[always_inline, inline] def spanWith {α : Type} (name : Unit → String) (act : IO α) : IO α := do
  if enabledRaw () then
    let id ← beginRaw (name ())
    try act finally endRaw id
  else act

/-- A span around the pure computation `f ()`.  The computation runs between the begin and the
end (the `Unit` argument keeps it from being evaluated before the span starts). -/
@[always_inline, inline] def spanPure {α : Type} (name : Unit → String) (f : Unit → α) : IO α := do
  if enabledRaw () then
    let id ← beginRaw (name ())
    let r := f ()
    endRaw id
    pure r
  else pure (f ())

/-- Add `n` to the counter `name`. -/
@[always_inline, inline] def count (name : String) (n : Nat) : IO Unit := do
  if enabledRaw () then countRaw name n.toUInt64 else pure ()

/-- Opens a span that `leave` closes, for a loop body that updates mutable variables (no closure to pass to `span`).
Not closed by an exception: use `span` where the body can throw and the run goes on. -/
@[always_inline, inline] def enter (name : String) : IO UInt64 := do
  if enabledRaw () then beginRaw name else pure 0

@[always_inline, inline] def leave (id : UInt64) : IO Unit := do
  if enabledRaw () then endRaw id else pure ()

/-- Attach `key = value` to the innermost open span of this thread (WG-6711): a file path, a name.  Off: nothing. -/
@[always_inline, inline] def attr (key : String) (value : Unit → String) : IO Unit := do
  if enabledRaw () then attrRaw key (value ()) else pure ()

/-- Attach `key = n` to the innermost open span of this thread: a count or a size. -/
@[always_inline, inline] def attrNat (key : String) (n : Unit → Nat) : IO Unit := do
  if enabledRaw () then attrNumRaw key (n ()).toUInt64 else pure ()

/-- The process memory at this point as attributes of the innermost open span, keys `PREFIX.ws`, `PREFIX.private`. -/
def memAttrs (pfx : String) : IO Unit := do
  if enabledRaw () then
    attrNumRaw (pfx ++ ".ws") (memRaw 0)
    attrNumRaw (pfx ++ ".private") (memRaw 1)
    attrNumRaw (pfx ++ ".peak_private") (memRaw 3)

/-- A stage: a span whose begin and end carry the process memory (`mem.begin.*`, `mem.end.*`), so the profile gives
each stage's memory delta, what it retained, and the peak so far (WG-6711). -/
def stage {α : Type} (name : String) (act : IO α) : IO α := do
  if enabledRaw () then
    let id ← beginRaw name
    memAttrs "mem.begin"
    try act finally do
      memAttrs "mem.end"
      endRaw id
  else act

/-- A pure computation as a stage (`stage` for `spanPure`). -/
def stagePure {α : Type} (name : String) (f : Unit → α) : IO α := do
  if enabledRaw () then
    let id ← beginRaw name
    memAttrs "mem.begin"
    let r := f ()
    memAttrs "mem.end"
    endRaw id
    pure r
  else pure (f ())

/-- Removes `--telemetry-run=ID` (the run id written in the header, shared by the processes of one run, WG-6711); the
arguments after `--` are left alone. -/
def splitRun (args : List String) : Option String × List String :=
  go args none []
where
  go : List String → Option String → List String → Option String × List String
    | [], r, acc => (r, acc.reverse)
    | "--" :: rest, r, acc => (r, acc.reverse ++ ("--" :: rest))
    | a :: rest, r, acc =>
      if a.startsWith "--telemetry-run=" then go rest (some (a.drop 16).toString) acc else go rest r (a :: acc)

/-- Removes the switch from the arguments: `--telemetry` (to `defaultPath`) or `--telemetry=PATH`,
the last one wins; the arguments after a `--` are left alone. -/
def splitSwitch (args : List String) : Except String (Option String × List String) :=
  go args none []
where
  go : List String → Option String → List String → Except String (Option String × List String)
    | [], p, acc => .ok (p, acc.reverse)
    -- the arguments after `--` belong to the program the tool runs (the sandbox driver's `-- PROGRAM ARGS`): a program of
    -- its own `--telemetry FILE` (`codegen/runtime/noema_tel.c`, WG-6472) must reach it
    | "--" :: rest, p, acc => .ok (p, acc.reverse ++ ("--" :: rest))
    | a :: rest, p, acc =>
      if a == "--telemetry" then go rest (some defaultPath) acc
      else if a.startsWith "--telemetry=" then
        let v := (a.drop 12).toString
        if v.isEmpty then .error "--telemetry=: empty path" else go rest (some v) acc
      else go rest p (a :: acc)
/-- The arguments name the run journal's own commands (`noema runs ...`), which are not recorded. -/
def isRunsCommand (args : List String) : Bool :=
  let rec skip : List String → List String
    | "--db" :: _ :: rest => skip rest
    | "--repo" :: _ :: rest => skip rest
    | "--run" :: _ :: _ => ["telemetry"]
    | "--permit" :: _ :: rest => skip rest
    | "--prim-accept" :: _ :: rest => skip rest
    | l => l
  match skip args with
  | "runs" :: _ | "telemetry" :: _ => true
  | "datalog" :: r => r.contains "--run"
  | _ => false

/-- Records a process into the run journal (WG-6760).  A process with `NOEMA_RUN_DIR` (or with `--telemetry-run=ID` naming
an existing run folder) joins that run; any other is a top-level process: it starts a run folder, prunes the journal, and
exports `NOEMA_RUN_DIR` so its children join.  Best effort: a journal that cannot be written runs the program unrecorded. -/
def recordJournal (run : Option String) (rest : List String) (k : List String → IO UInt32) : IO UInt32 := do
  let some root ← Journal.runsDir | k rest
  let proc ← Journal.processName
  -- the run folder: a process with NOEMA_RUN_DIR (or --telemetry-run=ID naming an existing folder) joins it; any other
  -- process is top level and starts one.  Only the reservation (folder and lock) is on this thread.
  let envDir := ((← IO.getEnv "NOEMA_RUN_DIR").filter (!·.isEmpty)).map FilePath.mk
  let mut folder : Option FilePath := none
  let mut top := false
  let mut start : J := J.obj []
  match envDir with
  | some d => folder := some d
  | none =>
    match run with
    | some id =>
      let f := root / id
      if ← f.isDir then folder := some f
    | none =>
      try
        let (f, _, st) ← Journal.reserveRun root ((← IO.appPath).toString :: rest) (Journal.pidRaw ())
        folder := some f
        top := true
        start := st
      catch _ => pure ()
  let some f := folder | k rest
  if top then
    try Journal.setEnvRaw "NOEMA_RUN_DIR" f.toString catch _ => pure ()
  -- the recorder is armed here, so records from now on are kept in memory; the trace file and (top level) retention
  -- run on a background task, which the exit waits for
  setRunRaw (f.fileName.getD "")
  let armed ← try armRaw catch _ => pure false
  let keep ← if top then some <$> Journal.keepCount else pure none
  let task ← IO.asTask (Journal.startBackground root keep f proc (fun file => openRaw file.toString))
  let finish (code : UInt32) : IO Unit := do
    -- the exit waits for the background start (worst case: the process ends before the trace is open)
    let opened : Option String ← match ← IO.wait task with
      | .ok r => pure r
      | .error _ => pure none
    if armed then stopRaw
    let ws ← finalRaw 0
    let priv ← finalRaw 1
    let cpu ← finalRaw 2
    match opened with
    | none => pure ()
    | some name =>
      if top then
        let own : Journal.ProcSummary := { file := name, peakWs := ws.toNat, peakPrivate := priv.toNat, cpuNs := cpu.toNat, clean := true }
        try Journal.finishRun f start code (some own) catch _ => pure ()
      else
        try Journal.recordStop f name ws.toNat priv.toNat cpu.toNat catch _ => pure ()
    if top && opened.isNone then
      try Journal.finishRun f start code none catch _ => pure ()
  let code ← try k rest catch e => do finish 1; throw e
  finish code
  pure code

/-- Runs `k` on the arguments without the switch.  With the switch, recording runs from before `k`
until after it returns or throws; the file is complete when this returns.  Without the switch, the run is
recorded in the journal (WG-6760) unless `NOEMA_JOURNAL=off`. -/
def withSwitch (args : List String) (k : List String → IO UInt32) : IO UInt32 := do
  -- Existing wrappers also support programs built outside the package.
  if enabledRaw () then return ← k args
  let (run, args) := splitRun args
  match splitSwitch args with
  | .error e =>
    IO.eprintln s!"noema: {e}"
    pure 2
  | .ok (none, rest) =>
    if let some r := run then setRunRaw r
    if (← Journal.enabled) && !isRunsCommand rest then recordJournal run rest k
    else k rest
  | .ok (some path, rest) =>
    if let some r := run then setRunRaw r
    unless ← startRaw path do
      IO.eprintln s!"noema: --telemetry: cannot write {path}"
      return 2
    try k rest finally stopRaw

/-! ## Summary (`noema telemetry summary FILE`) -/

/-- Nanoseconds as milliseconds with three decimals. -/
def ms3 (ns : Nat) : String :=
  let us := (ns + 500) / 1000
  let frac := toString (us % 1000)
  let pad := "".pushn '0' (3 - frac.length)
  toString (us / 1000) ++ "." ++ pad ++ frac

def padR (s : String) (w : Nat) : String := s.pushn ' ' (w - s.length)
def padL (s : String) (w : Nat) : String := "".pushn ' ' (w - s.length) ++ s

/-- Per-name totals. -/
structure Agg where
  calls : Nat := 0
  total : Nat := 0
  self : Nat := 0
  maxDur : Nat := 0

/-- One completed span. -/
structure Done where
  id : Nat
  parent : Nat
  name : String
  tid : Nat
  dur : Nat

def fieldNat (j : J) (k : String) : Option Nat := (j.get? k).bind J.getNat?
def fieldStr (j : J) (k : String) : Option String := (j.get? k).bind J.getStr?

/-- Summary of a telemetry file: top spans by total and self time, counters, per-thread breakdown,
and dropped-record counts.  Spans without a matching end (or end without begin) are counted, not
used. -/
def summary (file : String) (top : Nat := 15) : IO UInt32 := do
  unless ← System.FilePath.pathExists file do
    IO.eprintln s!"noema: telemetry: no such file {file}"
    return 1
  let lines ← IO.FS.lines file
  let mut open_ : Std.HashMap Nat (String × Nat × Nat × Nat) := {}
  let mut dones : Array Done := #[]
  let mut counters : Std.HashMap String (Nat × Nat) := {}
  let mut drops : Std.HashMap Nat Nat := {}
  let mut badLines := 0
  let mut orphanEnds := 0
  let mut tmin : Option Nat := none
  let mut tmax : Nat := 0
  let mut records := 0
  for line in lines do
    if line.trimAscii.isEmpty then continue
    match parse line with
    | .error _ => badLines := badLines + 1
    | .ok j =>
      match fieldStr j "k" with
      | some "b" =>
        records := records + 1
        match fieldNat j "id", fieldStr j "n", fieldNat j "t", fieldNat j "tid" with
        | some id, some n, some t, some tid =>
          let parent := (fieldNat j "p").getD 0
          open_ := open_.insert id (n, parent, t, tid)
          tmin := some (match tmin with | some m => min m t | none => t)
          tmax := max tmax t
        | _, _, _, _ => badLines := badLines + 1
      | some "e" =>
        records := records + 1
        match fieldNat j "id", fieldNat j "t" with
        | some id, some t =>
          tmax := max tmax t
          match open_.get? id with
          | some (n, p, t0, tid) =>
            open_ := open_.erase id
            dones := dones.push { id, parent := p, name := n, tid, dur := t - t0 }
          | none => orphanEnds := orphanEnds + 1
        | _, _ => badLines := badLines + 1
      | some "c" =>
        records := records + 1
        match fieldStr j "n", fieldNat j "v" with
        | some n, some v =>
          let (s, c) := counters.getD n (0, 0)
          counters := counters.insert n (s + v, c + 1)
        | _, _ => badLines := badLines + 1
      | some "drop" =>
        match fieldNat j "tid", fieldNat j "n" with
        | some tid, some n => drops := drops.insert tid (drops.getD tid 0 + n)
        | _, _ => badLines := badLines + 1
      | none => pure ()  -- the header line has no "k"
      | some _ => pure ()  -- attributes, gauges and later kinds: read by `noema telemetry profile`
  -- self time: duration minus the durations of the direct children
  let mut childSum : Std.HashMap Nat Nat := {}
  for d in dones do
    if d.parent != 0 then childSum := childSum.insert d.parent (childSum.getD d.parent 0 + d.dur)
  let mut byName : Std.HashMap String Agg := {}
  let mut byThread : Std.HashMap Nat (Nat × Nat) := {}   -- spans, root-span time
  for d in dones do
    let selfT := d.dur - min d.dur (childSum.getD d.id 0)
    let a := byName.getD d.name {}
    byName := byName.insert d.name { calls := a.calls + 1, total := a.total + d.dur, self := a.self + selfT,
                                     maxDur := max a.maxDur d.dur }
    let (sc, rt) := byThread.getD d.tid (0, 0)
    byThread := byThread.insert d.tid (sc + 1, rt + (if d.parent == 0 then d.dur else 0))
  let rows := byName.toList.toArray
  let wall := match tmin with | some m => tmax - m | none => 0
  let dropTotal := drops.fold (fun acc _ v => acc + v) 0
  IO.println s!"telemetry summary: {file}"
  IO.println s!"records: {records}, completed spans: {dones.size}, unmatched begins: {open_.size}, unmatched ends: {orphanEnds}, bad lines: {badLines}"
  IO.println s!"wall time covered by records: {ms3 wall} ms, threads: {byThread.size}"
  IO.println s!"dropped records: {dropTotal}"
  let showTop (title : String) (key : Agg → Nat) : IO Unit := do
    IO.println ""
    IO.println title
    IO.println s!"  {padR "name" 34} {padL "calls" 8} {padL "total ms" 12} {padL "self ms" 12} {padL "mean ms" 11} {padL "max ms" 11}"
    let sorted := rows.qsort (fun a b => decide (key a.2 > key b.2) || (key a.2 == key b.2 && decide (a.1 < b.1)))
    for (n, a) in sorted.toList.take top do
      let mean := if a.calls == 0 then 0 else a.total / a.calls
      IO.println s!"  {padR n 34} {padL (toString a.calls) 8} {padL (ms3 a.total) 12} {padL (ms3 a.self) 12} {padL (ms3 mean) 11} {padL (ms3 a.maxDur) 11}"
  showTop "top spans by total time (nested spans overlap their parents)" (·.total)
  showTop "top spans by self time (total minus direct children)" (·.self)
  if !counters.isEmpty then
    IO.println ""
    IO.println "counters"
    for (n, (s, c)) in counters.toList.mergeSort (fun a b => decide (a.1 ≤ b.1)) do
      IO.println s!"  {padR n 34} events {padL (toString c) 8}  sum {s}"
  IO.println ""
  IO.println "threads"
  IO.println s!"  {padL "tid" 8} {padL "spans" 10} {padL "root-span ms" 14}  dropped"
  for (tid, (sc, rt)) in byThread.toList.mergeSort (fun a b => decide (a.1 ≤ b.1)) do
    IO.println s!"  {padL (toString tid) 8} {padL (toString sc) 10} {padL (ms3 rt) 14}  {drops.getD tid 0}"
  if drops.contains 0 then IO.println s!"  (tid 0: records from threads that found no ring slot: {drops.getD 0 0})"
  pure 0

end NoemaShell.Telemetry
