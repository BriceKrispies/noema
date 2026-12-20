import Std.Data.HashMap
import Std.Data.HashSet
import NoemaShell.Telemetry
/-!
# The profile of a run (WG-6711): `noema telemetry profile TRACE...`

A run of several processes (a driver script's stages, the sandbox launcher, Node, the exporter) writes one trace per
process in the schema of `docs/telemetry.md`. This report reads them all (files, or directories whose `*.jsonl` files
are read) and prints:

1. the processes: name, pid, start and end on the run's timeline (from each header's `epoch_ns`), wall, CPU (the last
   `proc.cpu_ns` gauge), peak working set and peak private bytes (the largest gauge, peaks included), spans, and whether
   the trace ends with open spans (a process killed at its limit: its open spans are closed at its last record and
   marked truncated);
2. the launched jobs (`sandbox.run` spans of the launcher): executable, exit, limits hit, user and kernel CPU, the job's
   peak memory and wall;
3. top spans by self time and by total time over every process;
4. distributions: per span name with at least `--min-calls` calls, p50/p90/p99/max, and for spans with a `bytes`,
   `chars` or `nodes` attribute the time per kilobyte or per node; the slowest instances with their `path`/`key`;
5. memory: the stages (spans with `mem.begin.*`/`mem.end.*` attributes) with private bytes at begin and end, the delta
   and the peak so far; the growth of repeated stages (first and last end value, slope per call); and each process's
   private-bytes timeline;
6. the counters (sums by name: refusals, errors, missing modules);
7. coverage: the distinct `path` attributes per span name (files reached).
-/
namespace NoemaShell.TelProfile
open Noema Noema.Json NoemaShell.Telemetry

inductive V where
  | s (v : String)
  | n (v : Nat)

def V.str : V → String
  | .s v => v
  | .n v => toString v

structure Span where
  name : String
  id : Nat
  parent : Nat
  tid : Nat
  t0 : Nat
  dur : Nat
  self : Nat := 0
  truncated : Bool := false
  proc : Nat
  attrs : Array (String × V) := #[]

def Span.attr? (s : Span) (k : String) : Option V := (s.attrs.find? (·.1 == k)).map (·.2)
def Span.num? (s : Span) (k : String) : Option Nat := match s.attr? k with | some (.n v) => some v | _ => none

structure StackSample where
  kind : String
  tid : Nat
  time : Nat
  weight : Nat
  frames : List V

structure Proc where
  file : String
  name : String
  pid : Nat
  epoch : Nat
  run : String
  tmax : Nat := 0
  spans : Nat := 0
  truncated : Nat := 0
  gaugeMax : Std.HashMap String Nat := {}
  gaugeLast : Std.HashMap String Nat := {}
  /-- (t, private or working-set bytes) samples, for the timeline -/
  memSeries : Array (Nat × Nat) := #[]
  badLines : Nat := 0
  drops : Nat := 0
  samples : Array (Nat × Nat × Nat) := #[]
  symbols : Std.HashMap Nat String := {}
  hasHeader : Bool := false
  stacks : Array StackSample := #[]

def fNat (j : J) (k : String) : Option Nat := (j.get? k).bind J.getNat?
def fStr (j : J) (k : String) : Option String := (j.get? k).bind J.getStr?

def gib (b : Nat) : String :=
  let mb := b / 1048576
  if mb ≥ 1024 then s!"{mb / 1024}.{(mb % 1024) * 10 / 1024} GiB" else s!"{mb} MiB"

def sec (ns : Nat) : String := ms3 (ns / 1000) ++ " s"

/-- Inclusive durations can be aggregated as each span closes, even if
a child ends after its parent. Self time and late attributes require the
whole trace. Keep truncated calls visible, as in the detailed report. -/
structure Totals where
  calls : Nat := 0
  elapsed : Nat := 0
  longest : Nat := 0
  truncated : Nat := 0
  deriving Inhabited

abbrev Summary := Std.HashMap String Totals

def Summary.add (s : Summary) (name : String) (d : Totals) : Summary :=
  s.alter name fun prior =>
    let p := prior.getD {}
    some ⟨p.calls + d.calls, p.elapsed + d.elapsed, max p.longest d.longest, p.truncated + d.truncated⟩

def Summary.record (s : Summary) (d : Span) : Summary :=
  s.add d.name ⟨1, d.dur, d.dur, if d.truncated then 1 else 0⟩

/-- A live trace is an ordered stream, local to one writer. No cache
survives a new read of a possibly replaced file. -/
structure Stream where
  proc : Proc
  openSpans : Std.HashMap Nat (String × Nat × Nat × Nat) := {}
  done : Array Span := #[]
  attrs : Std.HashMap Nat (Array (String × V)) := {}
  counters : Std.HashMap String Nat := {}
  first : Bool := true
  childSum : Std.HashMap Nat Nat := {}
  totals : Summary := {}

def Stream.start (path : String) : Stream :=
  { proc := { file := path, name := (System.FilePath.mk path).fileName.getD path, pid := 0, epoch := 0, run := "" } }

/-- Feed one record. Only discard detail for a query that cannot read it.
All records still go through the same parser and validation. -/
def Stream.feed (st : Stream) (line : String) (summaryOnly : Bool) : Stream := Id.run do
  let l := line.trimAscii.toString
  if l.isEmpty then return st
  let mut p := st.proc
  let mut open_ := st.openSpans
  let mut done := st.done
  let mut attrs := st.attrs
  let mut counters := st.counters
  let mut first := st.first
  let mut childSum := st.childSum
  let mut totals := st.totals
  match parse l with
  | .error _ => p := { p with badLines := p.badLines + 1 }
  | .ok j =>
    if first then
      first := false
      if (fStr j "schema") == some "noema-telemetry" then
        p := { p with hasHeader := true, pid := (fNat j "pid").getD 0, epoch := (fNat j "epoch_ns").getD 0, run := (fStr j "run").getD "",
                      name := (fStr j "process").getD p.name }
        return { st with proc := p, first }
    let t := (fNat j "t").getD 0
    p := { p with tmax := max p.tmax t }
    match fStr j "k" with
    | some "b" =>
      match fNat j "id", fStr j "n" with
      | some id, some n => open_ := open_.insert id (n, (fNat j "p").getD 0, t, (fNat j "tid").getD 0)
      | _, _ => p := { p with badLines := p.badLines + 1 }
    | some "e" =>
      match fNat j "id" with
      | some id =>
        match open_.get? id with
        | some (n, par, t0, tid) =>
          open_ := open_.erase id
          let d : Span := { name := n, id, parent := par, tid, t0, dur := t - min t t0, proc := 0 }
          totals := totals.record d
          if !summaryOnly then
            done := done.push d
            if par != 0 then childSum := childSum.insert par (childSum.getD par 0 + d.dur)
        | none => pure ()
      | none => p := { p with badLines := p.badLines + 1 }
    | some "a" =>
      match fNat j "id", fStr j "n" with
      | some id, some k =>
        let v : V := match fStr j "s" with | some s => .s s | none => .n ((fNat j "v").getD 0)
        if !summaryOnly then attrs := attrs.alter id fun prev => some ((prev.getD #[]).push (k, v))
      | _, _ => pure ()
    | some "c" =>
      match fStr j "n", fNat j "v" with
      | some n, some v => counters := counters.insert n (counters.getD n 0 + v)
      | _, _ => pure ()
    | some "g" =>
      match fStr j "n", fNat j "v" with
      | some n, some v =>
        p := { p with gaugeMax := p.gaugeMax.insert n (max v (p.gaugeMax.getD n 0)), gaugeLast := p.gaugeLast.insert n v }
        if !summaryOnly && (n == "proc.private_bytes" || (n == "proc.ws_bytes" && !p.gaugeMax.contains "proc.private_bytes")) then
          p := { p with memSeries := p.memSeries.push (t, v) }
      | _, _ => pure ()
    | some "stack" =>
      match fNat j "t", fNat j "tid", fStr j "n", j.get? "frames" >>= J.getArr? with
      | some time, some tid, some kind, some fs =>
        let frames := fs.take 64 |>.map fun v =>
          match v.getNat? with
          | some rva => V.n rva
          | none => V.s (v.getStr?.getD "[unknown]")
        let weight := (fNat j "v").getD 0
        if frames.isEmpty || fs.length > 64 then p := { p with badLines := p.badLines + 1 }
        else if !summaryOnly then p := { p with stacks := p.stacks.push { time, tid, kind, weight, frames } }
      | _, _, _, _ => p := { p with badLines := p.badLines + 1 }
    | some "sample" =>
      match fNat j "t", fNat j "tid", fNat j "rva" with
      | some atNs, some tid, some rva => unless summaryOnly do p := { p with samples := p.samples.push (atNs, tid, rva) }
      | _, _, _ => p := { p with badLines := p.badLines + 1 }
    | some "symbol" =>
      match fNat j "rva", fStr j "n" with
      | some rva, some name => unless summaryOnly do p := { p with symbols := p.symbols.insert rva name }
      | _, _ => p := { p with badLines := p.badLines + 1 }
    | some "drop" => p := { p with drops := p.drops + (fNat j "n").getD 0 }
    | _ => pure ()
  return ⟨p, open_, done, attrs, counters, first, childSum, totals⟩

/-- Closing a snapshot of the stream does not consume the open calls of
the running writer. Use the final maximum clock, including late gauges. -/
def Stream.finish (st : Stream) (procIx : Nat) (summaryOnly : Bool) :
    Proc × Array Span × Std.HashMap String Nat × Summary := Id.run do
  let mut done := st.done
  let mut totals := st.totals
  let mut childSum := st.childSum
  for (id, (n, par, t0, tid)) in st.openSpans.toList do
    let d : Span := { name := n, id, parent := par, tid, t0, dur := st.proc.tmax - t0, truncated := true, proc := procIx }
    totals := totals.record d
    if !summaryOnly then
      done := done.push d
      if par != 0 then childSum := childSum.insert par (childSum.getD par 0 + d.dur)
  let spans := done.map fun d => { d with proc := procIx, self := d.dur - childSum.getD d.id 0, attrs := st.attrs.getD d.id #[] }
  let p := { st.proc with spans := totals.fold (fun n _ d => n + d.calls) 0, truncated := st.openSpans.size }
  return (p, spans, st.counters, totals)

private def readTail (h : IO.FS.Handle) (initial : Stream) (summaryOnly : Bool) : IO Stream := do
  let mut state := initial
  repeat
    let line ← h.getLine
    if line.isEmpty then break
    state := state.feed line summaryOnly
  return state

def readStream (path : String) (summaryOnly := false) : IO Stream := do
  readTail (← IO.FS.Handle.mk path .read) (Stream.start path) summaryOnly

def readTrace (path : String) (procIx : Nat) : IO (Proc × Array Span × Std.HashMap String Nat) := do
  let (p, spans, counts, _) := (← readStream path).finish procIx false
  return (p, spans, counts)

/-- The files of the arguments: a file, or every `*.jsonl` file of a directory (sorted). -/
def traceFiles (args : List String) : IO (Array String) := do
  let mut out : Array String := #[]
  for a in args do
    if ← System.FilePath.isDir a then
      let es ← System.FilePath.readDir a
      let fs := (es.filter fun e => e.fileName.endsWith ".jsonl").map (·.path.toString)
      out := out ++ fs.qsort (· < ·)
    else out := out.push a
  return out

/-! A profiler can follow a directory while its writers run. Speculation
only moves work earlier. The final reader still discovers every file, opens
it with current permissions, and rechecks the *bytes* before using any
accumulated state. Never commit a partial line, including a split codepoint.
There is no persistent cache and no authority attached to a timestamp. -/
private structure Cursor where
  -- Include partial records in the scheduling watermark, never in bytes.
  attempted : Nat
  bytes : ByteArray
  stream : Stream

private abbrev Cursors := Std.HashMap String Cursor

private def verifiedTrace (path : String) (cursor : Option Cursor) : IO Stream := do
  if let some c := cursor then
    let h ← IO.FS.Handle.mk path .read
    if (← h.read c.bytes.size.toUSize) == c.bytes then
      return ← readTail h c.stream false
  readStream path

/-- The file size is only a scheduling hint. Include the current prefix
in each speculative read, with geometric growth to bound repeat work. -/
private def advance (path : String) (prev : Option Cursor) (budget : Nat) : IO (Option Cursor) := do
  let n := (prev.map (·.bytes.size)).getD 0
  let hint := (← System.FilePath.metadata path).byteSize.toNat
  let limit := min budget (min hint (128 * 1024 * 1024))
  let tried := (prev.map (·.attempted)).getD 0
  if limit < tried + max 262144 (tried / 8) then return prev
  let h ← IO.FS.Handle.mk path .read
  let bytes ← h.read limit.toUSize
  let mut start := 0
  let mut st := Stream.start path
  if let some c := prev then
    if bytes.extract 0 n == c.bytes then
      st := c.stream
      start := n
  repeat
    let some stop := bytes.findIdx? (· == 10) start | break
    let some line := String.fromUTF8? (bytes.extract start stop) | break
    st := st.feed line false
    start := stop + 1
  return some ⟨limit, bytes.extract 0 start, st⟩

private def follow (args : List String) (signal : System.FilePath) : IO Cursors := do
  let mut cached : Cursors := {}
  let mut left := 256 * 1024 * 1024
  repeat
    if ← signal.pathExists then break
    let files ← try traceFiles args catch _ => pure #[]
    for path in files do
      if ← signal.pathExists then return cached
      let c := cached.get? path
      let budget := left + (c.map (·.bytes.size)).getD 0
      let next ← try advance path c budget catch _ => pure none
      left := budget - (next.map (·.bytes.size)).getD 0
      cached := cached.alter path (fun _ => next)
    IO.sleep 500
  return cached

def pct (xs : Array Nat) (q : Nat) : Nat :=
  if xs.isEmpty then 0 else xs[min (xs.size - 1) (q * xs.size / 1000)]?.getD 0

def label (s : Span) : String :=
  match s.attr? "path", s.attr? "key", s.attr? "exe" with
  | some v, _, _ => v.str
  | _, some v, _ => v.str
  | _, _, some v => v.str
  | _, _, _ => s!"#{s.id}"

/-- Shared wall-clock bounds are meaningful only for writers that supply
an epoch. Use unions across processes as well as threads. Never sum CPU
samples or a parent's wait with a child's work. -/
structure Attribution where
  first : Option Nat := none
  last : Nat := 0
  missingClocks : Nat := 0
  operations : Array (Nat × Nat) := #[]
  leaves : Array (Nat × Nat) := #[]
  waits : Array (Nat × Nat) := #[]

def unionNs (ranges : Array (Nat × Nat)) : Nat := Id.run do
  let mut total := 0
  let mut stop := 0
  for (a,b) in ranges.qsort (·.1 < ·.1) do
    total := total + (b - max a stop)
    stop := max b stop
  return total

def waitKind (name : String) : Option String :=
  if name.startsWith "wait." then some (name.drop 5).toString
  else if name.endsWith ".read" || name.endsWith ".write" then some "io-call"
  else none

def Attribution.includeTrace (a : Attribution) (p : Proc) (spans : Array Span) : Attribution := Id.run do
  if p.epoch == 0 then return { a with missingClocks := a.missingClocks + 1 }
  let mut parents : Std.HashSet Nat := {}
  for d in spans do
    if d.parent != 0 then parents := parents.insert d.parent
  let mut result := { a with
    first := some (min p.epoch (a.first.getD p.epoch))
    last := max a.last (p.epoch + p.tmax) }
  for d in spans do
    if d.truncated || d.dur == 0 then continue
    let interval := (p.epoch + d.t0, p.epoch + d.t0 + d.dur)
    if d.name.startsWith "wait." then
      result := { result with waits := result.waits.push interval }
      continue
    let leaf := !parents.contains d.id
    if d.name == "process.main" || d.name.startsWith "stage." || d.name.startsWith "phase." ||
        ["sandbox.run","sandbox.launch","sandbox.child","test"].contains d.name ||
        (!leaf && d.parent == 0) then continue
    result := { result with operations := result.operations.push interval }
    if leaf then result := { result with leaves := result.leaves.push interval }
  return result

def Attribution.totals (a : Attribution) : Nat × Nat × Nat × Nat × Nat := Id.run do
  let wall := a.last - a.first.getD 0
  let ops := unionNs a.operations
  let waitsOnly := unionNs (a.operations ++ a.waits) - ops
  return (wall, ops, unionNs a.leaves, waitsOnly, wall - ops - waitsOnly)

def frameName (p : Proc) : V → String
  | .s name => name
  | .n 0 => "[outside-image]"
  | .n 1 => "[unknown]"
  | .n addr => p.symbols.getD addr s!"[unresolved +{addr}]"

def profile (args : List String) : IO UInt32 := do
  let top := match args.dropWhile (· != "--top") with | _ :: v :: _ => v.toNat?.getD 25 | _ => 25
  let minCalls := match args.dropWhile (· != "--min-calls") with | _ :: v :: _ => v.toNat?.getD 20 | _ => 20
  let rec plain : List String → List String
    | "--top" :: _ :: r => plain r
    | "--min-calls" :: _ :: r => plain r
    | x :: r => x :: plain r
    | [] => []
  let (paths, cache) ← match plain args with
    | "--follow-until" :: signal :: paths@(_ :: _) => do
      let cache ← follow paths signal
      pure (paths, cache)
    | paths => pure (paths, ({} : Cursors))
  let files ← traceFiles paths
  if files.isEmpty then
    IO.eprintln "usage: noema telemetry profile [--top N] [--min-calls N] [--follow-until FILE] TRACE|DIR..."
    return 2
  let active : Std.HashSet String := Std.HashSet.ofArray files
  let mut cursors := cache.filter fun path _ => active.contains path
  let mut procs : Array Proc := #[]
  let mut spans : Array Span := #[]
  let mut counters : Std.HashMap String Nat := {}
  let mut account : Attribution := {}
  let mut byName : Summary := {}
  let mut selfNs : Std.HashMap String Nat := {}
  let mut groups : Std.HashMap String (Array Span) := {}
  for f in files do
    let cursor := cursors.get? f
    cursors := cursors.erase f
    let (p, ss, cs, totals) := (← verifiedTrace f cursor).finish procs.size false
    byName := totals.fold (fun a name t => Summary.add a name t) byName
    for d in ss do
      selfNs := selfNs.insert d.name (selfNs.getD d.name 0 + d.self)
      -- Keep the bucket uniquely owned. Reading it before inserting
      -- forces an array copy per sample for high frequency operations.
      unless d.truncated do groups := groups.alter d.name fun prev => some ((prev.getD #[]).push d)
    account := account.includeTrace p ss
    procs := procs.push p
    spans := spans ++ ss
    for (k, v) in cs.toList do counters := counters.insert k (counters.getD k 0 + v)
  -- a span without a path or key of its own is labelled by its nearest ancestor's (a file's classification, a batch)
  let mut ix : Std.HashMap (Nat × Nat) Nat := {}
  for i in [0:spans.size] do
    if let some s := spans[i]? then ix := ix.insert (s.proc, s.id) i
  let ancestors := ix
  let labelOf (s : Span) : String := Id.run do
    let mut cur := s
    for _ in [0:64] do
      if (cur.attr? "path").isSome || (cur.attr? "key").isSome || (cur.attr? "exe").isSome then
        return (if cur.id == s.id then label cur else s!"in {label cur}")
      match (ancestors.get? (cur.proc, cur.parent)).bind (spans[·]?) with
      | some p => cur := p
      | none => break
    return label s
  let epoch0 := procs.foldl (fun m p => if p.epoch == 0 then m else min m p.epoch) (procs.foldl (fun m p => max m p.epoch) 0)
  let runs := (procs.map (·.run)).toList.eraseDups.filter (· != "")
  IO.println s!"telemetry profile: {files.size} trace(s), run {", ".intercalate runs}"
  -- 1. processes
  IO.println ""
  IO.println "processes (times on the run's timeline; CPU and memory from the process gauges)"
  IO.println s!"  {padR "process" 34} {padL "pid" 6} {padL "start" 10} {padL "wall" 10} {padL "cpu" 10} {padL "peak ws" 10} {padL "peak priv" 10} {padL "spans" 8}  end"
  for p in procs do
    let start := if p.epoch == 0 then 0 else p.epoch - epoch0
    let peakWs := max (p.gaugeMax.getD "proc.ws_bytes" 0) (p.gaugeMax.getD "proc.peak_ws_bytes" 0)
    let peakPv := max (p.gaugeMax.getD "proc.private_bytes" 0) (p.gaugeMax.getD "proc.peak_private_bytes" 0)
    let fin := if p.truncated > 0 then s!"TRUNCATED ({p.truncated} spans open: killed or stopped inside them)" else "clean"
    IO.println s!"  {padR (p.name.take 34).toString 34} {padL (toString p.pid) 6} {padL (sec start) 10} {padL (sec p.tmax) 10} {padL (sec (p.gaugeLast.getD "proc.cpu_ns" 0)) 10} {padL (gib peakWs) 10} {padL (gib peakPv) 10} {padL (toString p.spans) 8}  {fin}{if p.drops > 0 then s!", {p.drops} dropped" else ""}{if p.badLines > 0 then s!", {p.badLines} bad lines" else ""}"
  let (wall,ops,leaves,waits,gap) := account.totals
  IO.println s!"\nobserved timeline {sec wall}, named operations {sec ops} (leaf calls {sec leaves}), wait only {sec waits}, unaccounted {sec gap}, missing clocks {account.missingClocks}"
  for p in procs do
    let alloc := p.gaugeLast.get? "alloc.requested_bytes"
    if p.stacks.isEmpty && alloc.isNone then continue
    let sampled := p.stacks.foldl (fun n x => if x.kind == "allocation" then n + x.weight else n) 0
    let requested := (alloc.map toString).getD "unavailable"
    IO.println s!"  {p.name}: {p.stacks.size} stack records, requested bytes {requested}, sampled allocation estimate {sampled} B"
  -- 2. jobs
  let jobs := spans.filter (·.name == "sandbox.run")
  if !jobs.isEmpty then
    IO.println ""
    IO.println "launched jobs (the sandbox launcher's figures for its job)"
    IO.println s!"  {padR "executable" 34} {padL "exit" 6} {padL "wall" 10} {padL "user" 10} {padL "kernel" 10} {padL "job peak" 10}  limits"
    for s in jobs do
      let n := fun k => (s.num? k).getD 0
      let exe := (System.FilePath.mk ((s.attr? "exe").map V.str |>.getD "?")).fileName.getD "?"
      let lim := (if n "timed_out" == 1 then ["wall"] else []) ++ (if n "mem_limit_hit" == 1 then ["memory"] else []) ++
        (if n "cpu_limit_hit" == 1 then ["cpu"] else [])
      IO.println s!"  {padR (exe.take 34).toString 34} {padL (toString (n "exit")) 6} {padL (ms3 (n "wall_ms" * 1000000) ++ " ms") 10} {padL (toString (n "user_ms") ++ " ms") 10} {padL (toString (n "kernel_ms") ++ " ms") 10} {padL (gib (n "peak_mem_bytes")) 10}  {if lim.isEmpty then "none" else "HIT " ++ ", ".intercalate lim}"
  -- 3. top spans
  let rows := byName.toList.toArray.map fun (name, t) =>
    (name, (t.calls, t.elapsed, selfNs.getD name 0, t.longest, t.truncated))
  let showTop (title : String) (key : Nat × Nat × Nat × Nat × Nat → Nat) : IO Unit := do
    IO.println ""
    IO.println title
    IO.println s!"  {padR "name" 34} {padL "calls" 8} {padL "total ms" 13} {padL "self ms" 13} {padL "mean ms" 11} {padL "max ms" 12}"
    let sorted := rows.qsort fun a b => key a.2 > key b.2 || (key a.2 == key b.2 && a.1 < b.1)
    for (n, (c, t, sf, mx, tr)) in sorted.toList.take top do
      IO.println s!"  {padR (n.take 34).toString 34} {padL (toString c) 8} {padL (ms3 t) 13} {padL (ms3 sf) 13} {padL (ms3 (t / max c 1)) 11} {padL (ms3 mx) 12}{if tr > 0 then s!"  ({tr} truncated)" else ""}"
  showTop "top spans by self time (total minus direct children; truncated spans end at their process's last record)" (·.2.2.1)
  showTop "top spans by total time" (·.2.1)
  -- 4. distributions
  IO.println ""
  IO.println s!"distributions (span names with at least {minCalls} calls; per-unit columns from the span's bytes/chars/nodes attribute)"
  let gl := (groups.toList.filter (·.2.size ≥ minCalls)).toArray.qsort fun a b =>
    a.2.foldl (fun x s => x + s.dur) 0 > b.2.foldl (fun x s => x + s.dur) 0
  for (n, ss) in gl.toList do
    let ds := (ss.map (·.dur)).qsort (· < ·)
    IO.println s!"  {n}: calls {ss.size}, p50 {ms3 (pct ds 500)} ms, p90 {ms3 (pct ds 900)} ms, p99 {ms3 (pct ds 990)} ms, max {ms3 (pct ds 1000)} ms"
    for unit in ["nodes", "bytes", "chars"] do
      let per := ss.filterMap fun s => match s.num? unit with
        | some u => if u == 0 then none else some ((s.dur * (if unit == "nodes" then 1 else 1024)) / u)
        | none => none
      if per.size * 2 ≥ ss.size then
        let ps := per.qsort (· < ·)
        let u := if unit == "nodes" then "node" else "KiB"
        IO.println s!"    per {u}: p50 {ms3 (pct ps 500)} ms, p90 {ms3 (pct ps 900)} ms, p99 {ms3 (pct ps 990)} ms, max {ms3 (pct ps 1000)} ms"
        break
    let slow := (ss.qsort fun a b => a.dur > b.dur).toList.take 8
    for s in slow do
      let extra := s.attrs.toList.filter (fun (k, _) => k != "path" && k != "key" && !k.startsWith "mem.") |>.map (fun (k, v) => s!"{k}={v.str}")
      IO.println s!"    {padL (ms3 s.dur) 12} ms  {labelOf s}  {" ".intercalate extra}"
  -- 5. memory
  let stages := spans.filter fun s => (s.num? "mem.end.private").isSome || (s.num? "mem.begin.private").isSome
  if !stages.isEmpty then
    IO.println ""
    IO.println "memory by stage (private bytes at the stage's begin and end; delta = retained by the stage; peak = the process's peak so far)"
    IO.println s!"  {padR "stage" 34} {padL "calls" 7} {padL "begin" 10} {padL "end" 10} {padL "max delta" 10} {padL "peak" 10}"
    let mut sg : Std.HashMap String (Array Span) := {}
    for s in stages do sg := sg.alter s.name fun prev => some ((prev.getD #[]).push s)
    for (n, ss) in sg.toList.toArray.qsort (fun a b => a.1 < b.1) do
      let ss := ss.qsort fun a b => a.t0 < b.t0
      let g := fun (s : Span) (k : String) => (s.num? k).getD 0
      let some fst := ss[0]? | continue
      let some lst := ss.back? | continue
      let maxDelta := ss.foldl (fun m s => max m (g s "mem.end.private" - min (g s "mem.end.private") (g s "mem.begin.private"))) 0
      let peak := ss.foldl (fun m s => max m (g s "mem.end.peak_private")) 0
      IO.println s!"  {padR (n.take 34).toString 34} {padL (toString ss.size) 7} {padL (gib (g fst "mem.begin.private")) 10} {padL (gib (g lst "mem.end.private")) 10} {padL (gib maxDelta) 10} {padL (gib peak) 10}{if lst.truncated then "  (truncated)" else ""}"
      if ss.size ≥ 3 then
        let ends := ss.filter (fun s => (s.num? "mem.end.private").isSome)
        if ends.size ≥ 2 then
          let a := (ends[0]?.map (g · "mem.end.private")).getD 0
          let b := (ends.back?.map (g · "mem.end.private")).getD 0
          let grows := b > a
          let per := (if grows then b - a else a - b) / (ends.size - 1)
          IO.println s!"    growth over {ends.size} calls: {gib a} -> {gib b}, {if grows then "+" else "-"}{per / 1024} KiB per call{if grows then " (accumulates: retained between calls)" else " (freed between calls)"}"
  IO.println ""
  IO.println "memory timeline (private bytes, or working set where private bytes are not recorded; ten points per process)"
  for p in procs do
    if p.memSeries.size ≥ 2 then
      let step := max 1 (p.memSeries.size / 10)
      let pts := (List.range ((p.memSeries.size + step - 1) / step)).filterMap fun i => p.memSeries[i * step]?
      let pts := pts ++ (p.memSeries.back?.toList)
      IO.println s!"  {p.name}: {" ".intercalate (pts.map fun (t, v) => s!"{ms3 (t / 1000)}s:{gib v}")}"
  -- 6. counters
  if !counters.isEmpty then
    IO.println ""
    IO.println "counters (sums)"
    for (n, v) in (counters.toList.toArray.qsort fun a b => a.2 > b.2 || (a.2 == b.2 && a.1 < b.1)).toList.take (top * 4) do
      IO.println s!"  {padR n 60} {padL (toString v) 10}"
  -- 7. coverage
  IO.println ""
  IO.println "coverage (distinct `path` attributes per span name: files reached)"
  let mut paths : Std.HashMap String (Std.HashMap String Unit) := {}
  for s in spans do
    if let some (.s v) := s.attr? "path" then
      paths := paths.alter s.name fun prior => some ((prior.getD {}).insert v ())
  for (n, m) in paths.toList.toArray.qsort (fun a b => a.1 < b.1) do
    IO.println s!"  {padR n 34} {padL (toString m.size) 8} files"
  pure 0

end NoemaShell.TelProfile
