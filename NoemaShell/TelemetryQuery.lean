import NoemaShell.TelProfile
import Noema.Query.Datalog.Base

/-! Run-local observations for the same Datalog evaluator as stored code.
No trace is imported into a snapshot or used by the checker. -/
namespace NoemaShell.TelemetryQuery
open Noema.Query.Datalog NoemaShell.TelProfile

/-- Union of complete detail intervals. Overlapping worker threads count once.
The automatic main envelope supplies no evidence about which work was done. -/
private def covered (spans : Array Span) : Nat := Id.run do
  let mut total := 0
  let mut stop := 0
  for d in spans.qsort (·.t0 < ·.t0) do
    if d.truncated || d.name == "process.main" then continue
    let last := d.t0 + d.dur
    total := total + (last - max stop d.t0)
    stop := max stop last
  return total

private def names := ["run", "summary", "process", "gauge", "span", "attr", "count", "coverage",
  "sample", "stack", "frame", "wait", "repeat", "accounting", "allocation", "group", "revision", "test", "phase"]

private abbrev Rows := Std.HashMap String Rel

private def add (rows : Rows) (name : String) (row : Tuple) : Rows :=
  rows.alter name (fun r => some ((r.getD #[]).push row))

private def collect (rows : Rows) (run : String) (p : Proc) (spans : Array Span)
    (counts : Std.HashMap String Nat) : Rows := Id.run do
  let r := s run
  let f := s ((System.FilePath.mk p.file).fileName.getD p.file)
  let mut out := add rows "process" [r, f, s p.name, .nat p.pid, .nat p.epoch, .nat p.tmax]
  let detail := covered spans
  out := add out "coverage" [r, f, .nat detail, .nat (p.tmax - detail), .nat p.truncated,
    .nat p.drops, .nat p.badLines]
  for (key, v) in p.gaugeLast.toList do
    out := add out "gauge" [r, f, s key, .nat v, .nat (p.gaugeMax.getD key v)]
  for (key, v) in counts.toList do
    out := add out "count" [r, f, s key, .nat v]
  let mut sampledBytes := 0
  for st in p.stacks, ix in [:p.stacks.size] do
    let frames := st.frames.map (frameName p)
    out := add out "stack" [r, f, .nat ix, .nat st.tid, .nat st.time, s st.kind, .nat st.weight]
    for name in frames, depth in [:frames.length] do
      out := add out "frame" [r, f, .nat ix, .nat depth, s name]
    if st.kind == "allocation" then sampledBytes := sampledBytes + st.weight
  if sampledBytes > 0 then
    out := add out "allocation" [r,f,s "sample-estimate",.nat sampledBytes]
  if let some bytes := p.gaugeLast.get? "alloc.requested_bytes" then
    out := add out "allocation" [r,f,s "requested",.nat bytes]
  for (t, tid, rva) in p.samples do
    let sym := p.symbols.get? rva
    let kind := if rva == 0 then "outside-image" else if sym.isSome then "named" else "unresolved"
    out := add out "sample" [r, f, .nat tid, .nat t, .nat rva, s kind, s (sym.getD "")]
  for d in spans do
    out := add out "span" [r, f, .nat d.id, .nat d.parent, .nat d.tid, s d.name,
      .nat d.t0, .nat d.dur, .nat d.self, s (if d.truncated then "truncated" else "closed")]
    for (key, v) in d.attrs do
      out := add out "attr" [r, f, .nat d.id, s key, s v.str]
      if d.name == "process.main" then
        if key == "test" then out := add out "group" [r, f, s v.str]
        if key == "revision" then out := add out "revision" [r, f, s v.str]
    if let some kind := waitKind d.name then
      out := add out "wait" [r, f, .nat d.id, s kind, .nat d.dur, s (if d.truncated then "truncated" else "closed")]
    if d.truncated then continue
    if d.name == "test" then
      if let (some name, some lane, some rc) := (d.attr? "name", d.attr? "lane", d.num? "exit") then
        out := add out "test" [r, s lane.str, s name.str, .nat (d.dur / 1000000), .nat rc]
    if d.name.startsWith "phase." then
      out := add out "phase" [r, s (d.name.drop 6).toString, .nat (d.dur / 1000000)]
  return out

/-- A summary-only plan still validates every source, header and event.
Only the detailed relational projection and interval indexes are omitted. -/
def load (args : List String) (summaryOnly := false) : IO (List (String × Rel)) := do
  if args.isEmpty then return []
  let root := (← Journal.runsDir).getD (System.FilePath.mk ".")
  let mut rows : Rows := {}
  let mut seen := #[]
  for arg in args do
    let dir := Journal.resolveRun root arg
    unless ← dir.isDir do throw (IO.userError s!"missing telemetry run: {arg}")
    let run := (← IO.FS.realPath dir).fileName.getD arg
    if seen.contains run then throw (IO.userError s!"duplicate telemetry run name: {run}")
    seen := seen.push run
    let info ← Journal.readRunJson dir
    let status := (info.bind (fStr · "status")).getD "unfinalized"
    let rc := (info.bind (fNat · "exit")).map toString
    rows := add rows "run" [s run, s status, s (rc.getD "unknown")]
    let files ← traceFiles [dir.toString]
    if files.isEmpty then throw (IO.userError s!"no telemetry traces: {arg}")
    let mut account : Attribution := {}
    let mut seenWork : Std.HashMap (String × String × String) (Nat × Nat) := {}
    for path in files do
      let (p, spans, counts, totals) := (← readStream path summaryOnly).finish 0 summaryOnly
      unless p.hasHeader do throw (IO.userError s!"missing telemetry header: {path}")
      let file := (System.FilePath.mk path).fileName.getD path
      for (name, t) in totals.toList do
        rows := add rows "summary" [s run, s file, s name, .nat t.calls, .nat t.elapsed, .nat t.longest, .nat t.truncated]
      if summaryOnly then continue
      account := account.includeTrace p spans
      for d in spans do
        if d.truncated then continue
        for key in ["digest","path","key","unit","file","definition"] do
          if let some value := d.attr? key then
            if !value.str.isEmpty then
              let k := (d.name,key,value.str)
              let (n,elapsed) := seenWork.getD k (0,0)
              seenWork := seenWork.insert k (n+1,elapsed+d.dur)
              break
      rows := collect rows run p spans counts
    if summaryOnly then continue
    for ((name,key,value),(n,elapsed)) in seenWork.toList do
      if n > 1 then rows := add rows "repeat" [s run,s name,s key,s value,.nat n,.nat elapsed]
    let (wall,ops,leaves,waits,gap) := account.totals
    rows := add rows "accounting" [s run,.nat wall,.nat ops,.nat leaves,.nat waits,.nat gap,.nat account.missingClocks]
  return names.map fun key => ("telemetry_" ++ key, rows.getD key #[])

end NoemaShell.TelemetryQuery
