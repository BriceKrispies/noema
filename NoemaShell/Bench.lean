import Noema
import NoemaShell.Rpc
import NoemaShell.NativeBuild
import NoemaShell.NativeRun
import NoemaShell.ExecMethods
import NoemaShell.Harness
/-!
# Benchmark harness and per-round scoreboard (WG-6255)

Shell-provided API methods `bench.init`, `bench.list`, `bench.run`, `bench.history`,
`bench.compare`, and the `noema bench` command line over them. Strict experiments
use the separate RPC methods `bench.freeze`, `bench.recordPair` and `bench.replay`.

* **A benchmark is a store object**: a `note` object with id `bench/<name>` whose text is a JSON
  declaration `{noema: "benchmark", backend, entry, reps, warmup, ...}`.  Backends:
  `ref` (the reference IR machine, in process), `native` (generated Lean, elaborated and
  compiled once, then run in the OS sandbox), `incr.check` (`Incr.checkCache` on a generated
  snapshot of `defs` definitions) and the backends plugins add (see `NoemaShell.Plugin`).
  `bench.init` commits the initial benchmark set with the programs it measures.
* **A result is a store object**: `bench.result/<runId>/<name>`, a note whose text records the
  samples (nanoseconds), their summary, the step count, the peak memory and the environment
  (machine, Noema revision, toolchain hashes).  `runId` is `<noema revision, 8 hex>-<n>`, so the
  history is queryable by Noema revision (`bench.history`).
* **Timing**: `warmup` unmeasured repetitions, then `reps` measured ones, each timed with the
  monotonic clock around a strict computation (`IO.lazyPure`, so the work cannot be moved out of
  the timed region).  The statistics (percentiles, noise floor, verdict) are the pure
  `Noema.Bench` functions.
* **Isolation**: with a database, each benchmark runs in a fresh `noema` process (`isolate`), so
  the peak working set is that benchmark's alone.  Without one it runs in this process and the
  peak is the process's high-water mark so far.
* **Scoreboard**: with `scoreboard: {task, round, seq}` the figures (`<name>.p50_ms`, `.p90_ms`,
  `.steps`, `.peak_rss_mb`) are recorded with `workgraph task metrics record`.
-/
namespace NoemaShell.Bench
open Noema Noema.Json Noema.Api Noema.Bench Noema.Compile Noema.Backend NoemaShell NoemaShell.Exec

@[extern "noema_bench_memory"]
private opaque memoryRaw : IO (Array Nat)

/-- (working set, peak working set, private bytes, peak private bytes) of this process. -/
def memory : IO (Nat × Nat × Nat × Nat) := do
  let a ← memoryRaw
  pure (a.getD 0 0, a.getD 1 0, a.getD 2 0, a.getD 3 0)

/-! ## Declarations -/

structure Spec where
  name : String
  backend : String
  entry : String := "main"
  reps : Nat := 10
  warmup : Nat := 1
  fuel : Nat := 2000000000
  defs : Nat := 0
  path : String := ""
  shape : String := "chain"
  /-- incr.check re-run: `leaf` changes the object nothing depends on (the top of the chain,
  or the last wide definition), `root` changes the definition everything depends on (`d0`).
  Empty: a clean check. -/
  change : String := ""
  deriving Inhabited

def natOr (j : J) (k : String) (d : Nat) : Nat := ((j.get? k).bind J.getNat?).getD d
def strOr (j : J) (k : String) (d : String) : String := ((j.get? k).bind J.getStr?).getD d

def specOf (backends : List String) (name : String) (j : J) : Except String Spec := do
  unless strOr j "noema" "" == "benchmark" do throw s!"bench/{name}: not a benchmark declaration"
  let backend := strOr j "backend" ""
  unless (["ref", "native", "incr.check"] ++ backends).contains backend do
    throw s!"bench/{name}: unknown backend '{backend}'"
  let change := strOr j "change" ""
  unless ["", "leaf", "root"].contains change do throw s!"bench/{name}: unknown change '{change}'"
  pure { name, backend, entry := strOr j "entry" "main", reps := natOr j "reps" 10, warmup := natOr j "warmup" 1,
         fuel := natOr j "fuel" 2000000000, defs := natOr j "defs" 0, path := strOr j "path" "", shape := strOr j "shape" "chain",
         change }

def declOf (s : Spec) : J :=
  .obj ([("noema", .str "benchmark"), ("v", .num 1), ("backend", .str s.backend), ("reps", .num s.reps),
         ("warmup", .num s.warmup)] ++
        (if s.backend == "ref" || s.backend == "native" then [("entry", .str s.entry), ("fuel", .num s.fuel)] else []) ++
        (if s.backend == "incr.check" then [("defs", .num s.defs), ("shape", .str s.shape)] else []) ++
        (if s.change != "" then [("change", .str s.change)] else []) ++
        (if s.path != "" then [("path", .str s.path)] else []))

/-- The benchmarks declared in a snapshot (`bench/<name>` notes), sorted by name. -/
def declared (backends : List String) (snap : Snapshot) : List Spec × List String :=
  snap.entries.foldl (fun (ok, bad) (id, o) =>
    match o with
    | .note _ t =>
      if id.startsWith "bench/" then
        let n := (id.drop 6).toString
        match parse t with
        | .error e => (ok, bad ++ [s!"{id}: {e}"])
        | .ok j => match specOf backends n j with
          | .ok s => (ok ++ [s], bad)
          | .error e => (ok, bad ++ [e])
      else (ok, bad)
    | _ => (ok, bad)) ([], [])

/-! ## Measuring -/

structure Measure where
  samples : List Nat
  steps : Option Nat := none
  outcome : String := ""
  extra : List (String × J) := []

/-- What a plugin adds to the harness: backends (a declaration whose `backend` is one of them is
measured by its function), suite entries committed by `bench.init` (from its parameters), and CLI
flags (`--flag VALUE` sets the parameter `key`). -/
structure Extension where
  backends : List (String × (Spec → IO (Except String Measure))) := []
  suite : J → List Spec := fun _ => []
  flags : List (String × String) := []

def timed {α : Type} (f : Unit → α) : IO (α × Nat) := do
  let t0 ← IO.monoNanosNow
  let r ← IO.lazyPure f
  let t1 ← IO.monoNanosNow
  pure (r, t1 - t0)

def litText : IRValue → String
  | .lit l => (encLit l).render
  | _ => "<non-literal value>"

def runRef (sv : Server) (permitted : Authority.Policy) (rv : Nat) (sp : Spec) : IO (Except String Measure) := do
  match ← prepare sv permitted (.obj [("rev", .num rv), ("entry", .str sp.entry)]) with
  | .error (_, m, _) => pure (.error m)
  | .ok (prog, _, _, _, _) =>
    let mut samples := #[]
    let mut steps := 0
    let mut outcome := ""
    for i in [0:sp.warmup + sp.reps] do
      let ((o, st), ns) ← timed fun _ => irDrive prog sp.fuel prog.start 0
      match o with
      | .value v =>
        let t := litText v
        if i == 0 then outcome := t
        else if t != outcome then return .error s!"outcome changed between repetitions: {outcome} then {t}"
      | .failed m => return .error s!"the program failed: {m}"
      | .stuck w => return .error s!"the program got stuck: {w}"
      | .exhausted _ => return .error s!"fuel {sp.fuel} exhausted"
      | .request op _ _ => return .error s!"the program performed effect {op}; benchmarks must be pure"
      steps := st
      if i ≥ sp.warmup then samples := samples.push ns
    pure (.ok { samples := samples.toList, steps := some steps, outcome })

def runNativeBench (repo : System.FilePath) (sv : Server) (permitted : Authority.Policy) (rv : Nat)
    (sp : Spec) : IO (Except String Measure) := do
  match ← prepare sv permitted (.obj [("rev", .num rv), ("entry", .str sp.entry)]) with
  | .error (_, m, _) => pure (.error m)
  | .ok (prog, man, _, _, _) =>
    match genLeanChecked prog man with
    | .error why => pure (.error why)
    | .ok src =>
      let b0 ← IO.monoNanosNow
      match ← NativeBuild.buildNative repo src with
      | .error f => pure (.error f.render)
      | .ok b =>
        let buildNs := (← IO.monoNanosNow) - b0
        let root := repo / "out" / "workspaces" / "bench"
        IO.FS.createDirAll root
        let mut samples := #[]
        let mut outcome := ""
        for i in [0:sp.warmup + sp.reps] do
          let (r, ns) ← do
            let t0 ← IO.monoNanosNow
            let r ← NativeRun.runNative b.exe man.authority root
            pure (r, (← IO.monoNanosNow) - t0)
          if r.exitCode != 0 || r.timedOut || r.outcome.isEmpty then
            return .error s!"native run failed (exit {r.exitCode}, timedOut {r.timedOut}): {r.stderr}"
          if i == 0 then outcome := r.outcome
          else if r.outcome != outcome then return .error "outcome changed between repetitions"
          if i ≥ sp.warmup then samples := samples.push ns
        pure (.ok { samples := samples.toList, outcome,
                    extra := [("buildNs", .num buildNs), ("cachedBuild", .bool b.cached), ("exe", .str b.hash)] })

/-- The `Gen.chain` (or `Gen.wide`) snapshot of `n` definitions with definition `target` changed:
its literal rises by 1000, and for `target = 0` the body of `d0` gains an addition. -/
def changedSnapshot (wide : Bool) (n target : Nat) : Snapshot :=
  Snapshot.ofList <| (List.range n).map fun i =>
    (Noema.Bench.Gen.id i, SemObject.defn
      { params := 0, ty := .arrow .int [] .int,
        body := match i with
          | 0 => if target == 0 then .fn .int [] .int (.prim .intAdd [.var 0, .lit (.int 1000)])
                 else .fn .int [] .int (.var 0)
          | k + 1 =>
            let bump := if i == target then 1000 else 0
            let dep := if wide then Noema.Bench.Gen.id 0 else Noema.Bench.Gen.id k
            .fn .int [] .int (.prim .intAdd [.app (.ref dep []) (.var 0), .lit (.int (k + 1 + bump))]) })

/-- Re-run after one change: a clean check of the base snapshot fills the cache (not timed), then
the changed snapshot is checked against that cache and only the re-run is timed.  `change` leaf
changes the definition nothing depends on; root changes `d0`, which everything depends on. -/
def runRecheck (sp : Spec) : IO (Except String Measure) := do
  let wide := sp.shape == "wide"
  let mut samples := #[]
  let mut recomputed := 0
  let mut errors := 0
  for i in [0:sp.warmup + sp.reps] do
    -- the size varies by one definition between repetitions, so nothing is shared between them
    let m := sp.defs + i % 2
    if m == 0 then return .error "defs must be positive"
    let target := if sp.change == "root" then 0 else m - 1
    let base := if wide then Noema.Bench.Gen.wide m else Noema.Bench.Gen.chain m
    let r0 ← IO.lazyPure fun _ => Incr.checkCache Incr.Cache.empty base
    let changed := changedSnapshot wide m target
    let (r, ns) ← timed fun _ =>
      let r := Incr.checkCache r0.cache changed
      (r.recomputed.length, r.values.countP fun (_, v) => match v with | some (.error _) => true | _ => false)
    recomputed := r.1
    errors := r.2
    if i ≥ sp.warmup then samples := samples.push ns
  if errors != 0 then return .error s!"{errors} changed definitions do not type check"
  pure (.ok { samples := samples.toList, steps := some recomputed,
              outcome := s!"{recomputed} objects re-checked, 0 errors",
              extra := [("defs", .num sp.defs), ("shape", .str sp.shape), ("change", .str sp.change)] })

def runIncr (sp : Spec) : IO (Except String Measure) := do
  if sp.change != "" then return (← runRecheck sp)
  let mut samples := #[]
  let mut recomputed := 0
  let mut errors := 0
  for i in [0:sp.warmup + sp.reps] do
    -- the size varies by one definition between repetitions: nothing can be shared between them
    let snap := if sp.shape == "wide" then Gen.wide (sp.defs + i % 2) else Gen.chain (sp.defs + i % 2)
    if snap.entries.length == 0 then return .error "defs must be positive"
    let (r, ns) ← timed fun _ =>
      let r := Incr.checkCache Incr.Cache.empty snap
      (r.recomputed.length, r.values.countP fun (_, v) => match v with | some (.error _) => true | _ => false)
    recomputed := r.1
    errors := r.2
    if i ≥ sp.warmup then samples := samples.push ns
  if errors != 0 then return .error s!"{errors} generated definitions do not type check"
  pure (.ok { samples := samples.toList, steps := some recomputed,
              outcome := s!"{recomputed} objects checked, 0 errors", extra := [("defs", .num sp.defs), ("shape", .str sp.shape)] })

/-! ## Environment -/

def firstLine (s : String) : String := (s.splitOn "\n").headD "" |>.trimAscii.toString

def git (repo : System.FilePath) (args : Array String) : IO String := do
  try
    let o ← IO.Process.output { cmd := "git", args := #["-C", repo.toString] ++ args }
    pure (if o.exitCode == 0 then o.stdout.trimAscii.toString else "")
  catch _ => pure ""

def hashOr (p : System.FilePath) : IO J := do
  try
    if ← p.pathExists then pure (.str (← Harness.sha256File p)) else pure .null
  catch _ => pure .null

def machineScript : String :=
  "$c=Get-CimInstance Win32_Processor|Select-Object -First 1; $m=Get-CimInstance Win32_ComputerSystem; " ++
  "$o=Get-CimInstance Win32_OperatingSystem; [pscustomobject]@{host=$env:COMPUTERNAME;cpu=$c.Name;" ++
  "cores=[int]$c.NumberOfCores;logical=[int]$c.NumberOfLogicalProcessors;maxMHz=[int]$c.MaxClockSpeed;" ++
  "ramBytes=[int64]$m.TotalPhysicalMemory;os=($o.Caption+' '+$o.BuildNumber);" ++
  "time=(Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')} | ConvertTo-Json -Compress"

/-- Machine, Noema revision and toolchain hashes of this run. -/
def environment (repo : System.FilePath) : IO J := do
  let machine ← try
      let o ← IO.Process.output { cmd := "pwsh", args := #["-NoProfile", "-NonInteractive", "-Command", machineScript] }
      pure (match parse o.stdout.trimAscii.toString with | .ok j => j | .error _ => J.obj [("unavailable", .str o.stderr)])
    catch e => pure (J.obj [("unavailable", .str (toString e))])
  let rev ← git repo #["rev-parse", "HEAD"]
  let dirty := !(← git repo #["status", "--porcelain", "-uno"]).isEmpty
  let pfx ← try
      let o ← IO.Process.output { cmd := "lean", args := #["--print-prefix"], cwd := some repo }
      pure o.stdout.trimAscii.toString
    catch _ => pure ""
  let leanVersion ← try
      let o ← IO.Process.output { cmd := "lean", args := #["--version"], cwd := some repo }
      pure (firstLine o.stdout)
    catch _ => pure ""
  let tc : System.FilePath := pfx
  let exe ← try IO.appPath catch _ => pure ""
  let libs := NativeBuild.runtimeLibs repo
  pure (.obj [("machine", machine), ("noemaRevision", .str rev), ("dirty", .bool dirty),
    ("toolchain", .obj ([("lean", .str leanVersion),
      ("lean.exe", ← hashOr (tc / "bin" / "lean.exe")), ("leanc.exe", ← hashOr (tc / "bin" / "leanc.exe")),
      ("noema.exe", ← hashOr exe)] ++
      (← libs.mapM fun l => do pure (l.fileName.getD "lib", (← hashOr l)))))])

/-! ## Results as objects -/

def encSummary (s : Summary) : J :=
  .obj [("n", .num s.n), ("min", .num s.min), ("p10", .num s.p10), ("p25", .num s.p25), ("p50", .num s.p50),
        ("p75", .num s.p75), ("p90", .num s.p90), ("p95", .num s.p95), ("max", .num s.max), ("mean", .num s.mean),
        ("noisePermille", .num (noisePermille s))]

def samplesOf (j : J) : List Nat :=
  ((j.get? "samplesNs").bind J.getArr?).getD [] |>.filterMap J.getNat?

/-- Results recorded in a snapshot: (run id, benchmark name, result). -/
def recorded (snap : Snapshot) : List (String × String × J) :=
  snap.entries.filterMap fun (id, o) =>
    match o with
    | .note _ t =>
      if id.startsWith "bench.result/" then
        match ((id.drop 13).toString).splitOn "/", parse t with
        | [run, name], .ok j => if natOr j "bench" 1 == 1 then some (run, name, j) else none
        | _, _ => none
      else none
    | _ => none

def runIds (rs : List (String × String × J)) : List String :=
  rs.foldl (fun acc (r, _, _) => if acc.contains r then acc else acc ++ [r]) []

def runNumber (r : String) : Nat := ((r.splitOn "-").getLast?.bind String.toNat?).getD 0

/-- A run named by id, or by a Noema revision prefix (its latest run). -/
def resolveRun (rs : List (String × String × J)) (q : String) : Option String :=
  let ids := runIds rs
  if ids.contains q then some q
  else
    let m := ids.filter fun r => (strOr ((rs.find? (·.1 == r)).map (·.2.2) |>.getD .null) "noemaRev" "").startsWith q
    (m.foldl (fun (best : Option String) r => match best with
      | none => some r
      | some b => if runNumber r ≥ runNumber b then some r else some b) none)

/-! ## bench.run -/

def fmtDecimal (ns : Nat) (div : Nat) (places : Nat) : String :=
  let scaled := ns * (10 ^ places) / div
  let whole := scaled / (10 ^ places)
  let frac := toString (scaled % (10 ^ places))
  s!"{whole}.{String.ofList (List.replicate (places - frac.length) '0')}{frac}"

def fmtMs (ns : Nat) : String := fmtDecimal ns 1000000 3

/-- Run one benchmark in this process. -/
def measureHere (repo : System.FilePath) (sv : Server) (permitted : Authority.Policy) (ext : Extension) (rv : Nat) (sp : Spec) :
    IO (Except String (Measure × Nat × Nat)) := do
  let (ws0, _, _, _) ← memory
  let r ← match sp.backend with
    | "ref" => runRef sv permitted rv sp
    | "native" => runNativeBench repo sv permitted rv sp
    | "incr.check" => runIncr sp
    | b => match ext.backends.find? (·.1 == b) with
      | some (_, run) => run sp
      | none => pure (.error s!"unknown backend {b}")
  let (_, peak, _, _) ← memory
  -- a native run happens in another process: this process's memory says nothing about it
  pure (r.map fun m => (m, ws0, if sp.backend == "native" then 0 else peak))

def resultJ (sp : Spec) (runId : String) (env : J) (m : Measure) (ws0 peak : Nat) : J :=
  let s := summarize m.samples
  .obj [("bench", .num 1), ("name", .str sp.name), ("backend", .str sp.backend), ("runId", .str runId),
        ("noemaRev", .str (strOr env "noemaRevision" "")), ("dirty", (env.get? "dirty").getD .null),
        ("time", .str (strOr ((env.get? "machine").getD .null) "time" "")),
        ("reps", .num sp.reps), ("warmup", .num sp.warmup),
        ("wallNs", encSummary s), ("samplesNs", .arr (m.samples.map fun (n : Nat) => J.num n)),
        ("steps", match m.steps with | some n => .num n | none => .null),
        ("outcome", .str m.outcome), ("peakRssBytes", .num peak), ("rssBeforeBytes", .num ws0),
        ("extra", .obj m.extra), ("env", env)]

/-- Run one benchmark in a fresh `noema` process on the same database; its result object. -/
def measureIsolated (db : String) (rv : Nat) (sp : Spec) (env : J) (runId : String) : IO (Except String J) := do
  let exe ← IO.appPath
  let params := J.obj [("only", .arr [.str sp.name]), ("rev", .num rv), ("isolate", .bool false),
                       ("record", .bool false), ("runId", .str runId), ("env", env),
                       ("reps", .num sp.reps), ("warmup", .num sp.warmup)]
  let line := Rpc.request "bench.run" params.render
  let child ← IO.Process.spawn { cmd := exe.toString, args := #["--db", db, "rpc"], stdin := .piped, stdout := .piped,
                                 stderr := .piped }
  let (stdin, child) ← child.takeStdin
  stdin.putStrLn line
  stdin.flush
  let out ← child.stdout.readToEnd
  let _ ← child.wait
  match parse out.trimAscii.toString with
  | .error e => pure (.error s!"isolated run: unreadable answer ({e}): {out.take 300}")
  | .ok r =>
    match r.get? "error" with
    | some e => pure (.error s!"isolated run: {e.render}")
    | none =>
      let rs := (((r.get? "result").bind (·.get? "results")).bind J.getArr?).getD []
      match rs with
      | [x] =>
        match x.get? "error" with
        | some (.str e) => pure (.error e)
        | _ => pure (.ok x)
      | _ => pure (.error "isolated run: no result")

def scoreboardRecord (task round : String) (seq : Nat) (results : List J) (runId : String) : IO J := do
  let fmt (name suffix unit : String) (v : String) : String :=
    s!"\"{name}.{suffix}\":\{\"value\":{v},\"unit\":\"{unit}\"}"
  let entries := results.flatMap fun r =>
    let n := strOr r "name" ""
    let w := (r.get? "wallNs").getD .null
    [fmt n "p50_ms" "ms" (fmtMs (natOr w "p50" 0)), fmt n "p90_ms" "ms" (fmtMs (natOr w "p90" 0))] ++
    (match (r.get? "steps").bind J.getNat? with | some s => [fmt n "steps" "steps" (toString s)] | none => []) ++
    (if natOr r "peakRssBytes" 0 > 0 then [fmt n "peak_rss_mb" "MB" (fmtDecimal (natOr r "peakRssBytes" 0) 1000000 1)] else [])
  let values := "{" ++ ",".intercalate entries ++ "}"
  let dir : System.FilePath := "out" / "bench"
  IO.FS.createDirAll dir
  let f := dir / s!"scoreboard-{runId}.json"
  IO.FS.writeFile f values
  let o ← IO.Process.output { cmd := "workgraph", args := #["task", "metrics", "record", task, "--round", round,
      "--seq", toString seq, "--values", s!"@{f}", "--source", s!"noema bench.run {runId}"] }
  pure (.obj [("task", .str task), ("round", .str round), ("seq", .num seq), ("metrics", .num entries.length),
              ("ok", .bool (o.exitCode == 0)), ("output", .str (o.stdout ++ o.stderr).trimAscii.toString)])

def benchRun (repo : System.FilePath) (db : Option String) (permitted : Authority.Policy)
    (ext : Extension) (sv : Server) (p : J) : IOR := do
  match revOf sv.api p with
  | .error e => pure (.error e)
  | .ok rv =>
  let (specs, bad) := declared (ext.backends.map (·.1)) rv.snapshot
  if specs.isEmpty then
    return .error (eNotFound, "no benchmarks declared in this revision (bench.init commits the initial set)", .arr (bad.map .str))
  let only := ((p.get? "only").bind J.getArr?).map (·.filterMap J.getStr?)
  let chosen := specs.filter fun s => match only with | some l => l.contains s.name | none => true
  if chosen.isEmpty then return .error (eNotFound, "no declared benchmark matches 'only'", .arr (specs.map fun s => J.str s.name))
  let past := recorded rv.snapshot
  let env ← match p.get? "env" with
    | some e@(.obj _) => pure e
    | _ => environment repo
  let rev8 := ((strOr env "noemaRevision" "").take 8).toString
  let nextN := ((runIds past).filter (·.startsWith (rev8 ++ "-"))).foldl (fun m r => Nat.max m (runNumber r)) 0 + 1
  let runId := strOr p "runId" s!"{rev8}-{nextN}"
  if (rv.snapshot.get? s!"bench.experiment/{runId}").isSome then
    return .error (eParams, "run id reserved for a frozen pair", .null)
  let isolate := pBool p "isolate" true && db.isSome
  let mut results : List J := []
  for sp0 in chosen do
    let sp := { sp0 with reps := natOr p "reps" sp0.reps, warmup := natOr p "warmup" sp0.warmup }
    let r ← if isolate then
        let dbp := db.getD ""
        let r0 ← measureIsolated dbp rv.id sp env runId
        pure (r0.map fun j => j)
      else do
        match ← measureHere repo sv permitted ext rv.id sp with
        | .error e => pure (.error e)
        | .ok (m, ws0, peak) => pure (.ok (resultJ sp runId env m ws0 peak))
    results := results ++ [match r with
      | .ok j => j
      | .error e => .obj [("name", .str sp.name), ("backend", .str sp.backend), ("error", .str e)]]
  let good := results.filter fun r => (r.get? "error").isNone
  let record := pBool p "record" true
  let commit : List (String × J) :=
    if record && !good.isEmpty then
      [("_commit", .obj [("message", .str s!"bench.run {runId}"),
        ("ops", .arr (good.map fun r =>
          .obj [("put", .arr [.str s!"bench.result/{runId}/{strOr r "name" ""}",
                .obj [("note", .obj [("target", .str s!"bench/{strOr r "name" ""}"), ("text", .str r.render)])]])]))])]
    else []
  let sb ← match p.get? "scoreboard" with
    | some s@(.obj _) =>
      let task := strOr s "task" ""
      let seq := natOr s "seq" ((runIds past).length + 1)
      let round := strOr s "round" s!"b{seq}"
      pure [("scoreboard", ← scoreboardRecord task round seq good runId)]
    | _ => pure []
  pure (.ok (.obj ([("runId", .str runId), ("rev", .num rv.id), ("isolated", .bool isolate),
                    ("results", .arr results)] ++ sb ++ commit)))

/-! ## Frozen paired experiments (WG-7221)

Version 1 fixes one candidate, development inputs before disjoint confirmation
inputs, alternating AB/BA pairs per workload, and the rule in Noema.Bench. Each
workload has its own p90 and peak RSS regression budgets. All workloads must
stay within budget and every confirmation median must clear the noise floor.

The store is the chronology witness. Reserve both run ids in one revision and
put the entire pair in its direct child. Replay reads both immutable snapshots,
never the latest matching prefix, a caller's environment override, a stored
summary or a new threshold. Evidence objects are pinned by their compact JSON
(including member order). WG-7222 owns collection and attestation of observations.
-/
namespace Experiment

private def fields (j : J) (keys : List String) : Except String Unit := do
  let .obj kv := j | throw "expected object"
  unless kv.length == keys.length && keys.all (fun k => (j.get? k).isSome) do
    throw s!"expected exactly these fields: {String.intercalate ", " keys}"

private def field (j : J) (k : String) : Except String J := do
  let some v := j.get? k | throw s!"missing {k}"
  pure v

private def text (j : J) (k : String) : Except String String := do
  let .str s ← field j k | throw s!"expected string for {k}"
  if s.trimAscii.isEmpty then throw s!"empty {k}"
  pure s

private def number (j : J) (k : String) : Except String Nat := do
  let some n := (j.get? k).bind J.getNat? | throw s!"expected natural number for {k}"
  pure n

private def positive (j : J) (k : String) : Except String Nat := do
  let n ← number j k
  if n == 0 then throw s!"zero {k}"
  pure n

private def array (j : J) (k : String) : Except String (List J) := do
  let .arr xs ← field j k | throw s!"expected array for {k}"
  if xs.isEmpty then throw s!"empty {k}"
  pure xs

private def same (j : J) (k : String) (expected : J) : Except String Unit := do
  unless (← field j k).render == expected.render do throw s!"mismatched {k}"

private def key (j : J) (k : String) : Except String String := do
  let s ← text j k
  unless s.toList.all (fun c => c.isAlphanum || "-_.".toList.contains c) do throw s!"invalid {k}"
  pure s

private def digest (j : J) (k : String) : Except String String := do
  let s ← text j k
  unless s.length == 64 && s.toList.all (fun c => c.isDigit || ('a' ≤ c && c ≤ 'f')) do
    throw s!"expected lower-case SHA-256 for {k}"
  pure s

structure Workload where
  name : String
  work : J
  confirmation : Bool
  p90Budget : Nat
  rssBudget : Nat

structure Plan where
  a : String
  b : String
  env : J
  protocol : J
  warmup : Nat
  reps : Nat
  floorPermille : Nat
  workloads : List Workload
  sha : String

private def workload (confirmation : Bool) (j : J) : Except String Workload := do
  fields j ["name", "work", "p90BudgetPermille", "rssBudgetPermille"]
  let work ← field j "work"
  let hashes := ["inputSha256", "storeSha256", "outputSha256", "effectsSha256", "obligationsSha256"]
  fields work (hashes ++ ["workCount", "workUnit"])
  for k in hashes do discard <| digest work k
  discard <| positive work "workCount"
  discard <| text work "workUnit"
  pure { name := ← key j "name", work, confirmation,
         p90Budget := ← number j "p90BudgetPermille", rssBudget := ← number j "rssBudgetPermille" }

def decode (m : J) : Except String Plan := do
  fields m ["version", "a", "b", "env", "protocol", "warmup", "reps", "minPermille",
            "primary", "noise", "aggregation", "selection", "development", "confirmation"]
  same m "version" (.num 1)
  same m "primary" (.str "wallNs.p50")
  same m "noise" (.str "max-both-noise-and-floor")
  same m "aggregation" (.str "all-confirmations-and-all-budgets")
  same m "selection" (.str "single-candidate-confirm-last")
  let a ← key m "a"
  let b ← key m "b"
  if a == b then throw "identical run ids"
  let env ← field m "env"
  let labels := ["host", "cpu", "os", "leanVersion"]
  let counts := ["cores", "logical", "maxMHz", "ramBytes"]
  let tools := ["leanSha256", "leancSha256", "harnessSha256", "runtimeSha256"]
  fields env (labels ++ counts ++ tools)
  for k in labels do
    let label ← text env k
    if ["unknown", "unavailable", "n/a"].contains label.trimAscii.toString.toLower then
      throw s!"missing environment evidence for {k}"
  for k in counts do discard <| positive env k
  if (← number env "logical") < (← number env "cores") then throw "inconsistent processor counts"
  for k in tools do discard <| digest env k
  let protocol ← field m "protocol"
  fields protocol ["boundary", "processTree", "cache", "order", "wallUnit", "rssUnit"]
  same protocol "boundary" (.str "launch-through-verified-exit")
  same protocol "processTree" (.str "subject-and-descendants")
  same protocol "order" (.str "alternating-ab-ba")
  same protocol "wallUnit" (.str "ns")
  same protocol "rssUnit" (.str "bytes")
  unless ["cold", "warm"].contains (← text protocol "cache") do throw "unsupported cache policy"
  let dev ← (← array m "development").mapM (workload false)
  let confirm ← (← array m "confirmation").mapM (workload true)
  let workloads := dev ++ confirm
  let names := workloads.map (·.name)
  unless names.eraseDups == names do throw "duplicate workload"
  let inputs ← workloads.mapM fun w => digest w.work "inputSha256"
  unless inputs.eraseDups == inputs do throw "reused input"
  let floorPermille ← number m "minPermille"
  if floorPermille ≥ 1000 then throw "unreachable improvement floor"
  pure { a, b, env, protocol, warmup := ← number m "warmup", reps := ← positive m "reps",
         floorPermille, workloads, sha := Hash.sha256HexBA m.render.toUTF8 }

private def reservation (run : String) := s!"bench.experiment/{run}"
private def resultId (run name : String) := s!"bench.result/{run}/{name}"

private def runObject (plan : Plan) (id : String) : Bool :=
  [plan.a, plan.b].any fun r => id.startsWith (resultId r "")

private def putNote (id target : String) (value : J) : J :=
  .obj [("put", .arr [.str id, .obj [("note", .obj [("target", .str target), ("text", .str value.render)])]])]

private def commit (base : Nat) (msg : String) (ops : List J) : String × J :=
  ("_commit", .obj [("base", .num base), ("message", .str msg), ("ops", .arr ops)])

def freeze (s : Store) (p : J) : Except String J := do
  fields p ["manifest"]
  let m ← field p "manifest"
  let plan ← decode m
  let some head := (s.head Store.mainBranch).bind s.getRev | throw "missing branch head"
  if (head.snapshot.get? "bench.suite").isNone then throw "initialize the benchmark store with bench.init"
  if head.snapshot.entries.any (fun (id, _) => runObject plan id) then throw "run id already recorded"
  let runs := [plan.a, plan.b]
  for r in runs do
    if (head.snapshot.get? (reservation r)).isSome then throw s!"run id already frozen: {r}"
  pure (.obj [("manifestSha256", .str plan.sha), commit head.id "bench.freeze"
    (runs.map fun r => putNote (reservation r) "bench.suite" m)])

private def note (snap : Snapshot) (id target : String) : Except String String := do
  let some (.note t body) := snap.get? id | throw s!"missing note {id}"
  unless t == target do throw s!"wrong target for {id}"
  pure body

private def frozen (s : Store) (p : J) : Except String (Revision × Plan) := do
  let some rv := s.getRev (← number p "freezeRev") | throw "unknown freeze revision"
  let a ← key p "a"
  let b ← key p "b"
  let raw ← note rv.snapshot (reservation a) "bench.suite"
  unless raw == (← note rv.snapshot (reservation b) "bench.suite") do throw "different manifests"
  let plan ← decode (← parse raw)
  unless plan.a == a && plan.b == b && plan.sha == (← digest p "manifestSha256") do
    throw "wrong manifest or run ids"
  let [parent] := rv.parents | throw "expected one freeze parent"
  let some base := s.getRev parent | throw "missing freeze parent"
  for r in [a, b] do
    if (base.snapshot.get? (reservation r)).isSome then throw "run id previously reserved"
  if rv.snapshot.entries.any (fun (id, _) => runObject plan id) then throw "results precede freeze"
  pure (rv, plan)

private def measure (plan : Plan) (freezeRev wi : Nat) (w : Workload) (run : String)
    (j : J) : Except String (Summary × Nat) := do
  fields j ["bench", "manifestSha256", "freezeRev", "runId", "name", "env", "protocol", "samples"]
  same j "bench" (.num 2)
  same j "manifestSha256" (.str plan.sha)
  same j "freezeRev" (.num freezeRev)
  same j "runId" (.str run)
  same j "name" (.str w.name)
  same j "env" plan.env
  same j "protocol" plan.protocol
  let xs ← array j "samples"
  let n := plan.warmup + plan.reps
  unless xs.length == n do throw "wrong sample count"
  let mut times := []
  let mut peak := 0
  for x in xs, i in [0:xs.length] do
    fields x ["ordinal", "work", "wallNs", "peakRssBytes"]
    let first := (run == plan.a) == (i % 2 == 0)
    same x "ordinal" (.num (2 * (wi * n + i) + if first then 0 else 1))
    same x "work" w.work
    let ns ← positive x "wallNs"
    let rss ← positive x "peakRssBytes"
    if i ≥ plan.warmup then
      times := ns :: times
      peak := max peak rss
  pure (summarize times, peak)

private def rowId (row : J) : Except String String := do
  pure (resultId (← key row "runId") (← key row "name"))

/-- Validate the entire rectangular pair before returning any statistics.
Budget comparisons use cross products so rounding cannot hide a regression. -/
def evaluate (plan : Plan) (freezeRev : Nat) (rows : List J) : Except String J := do
  unless rows.length == 2 * plan.workloads.length do throw "wrong record count"
  let index ← rows.mapM fun row => do pure (← rowId row, row)
  let mut checks := #[]
  let mut passes := true
  for w in plan.workloads, wi in [0:plan.workloads.length] do
    let read (r : String) := do
      let id := resultId r w.name
      let some row := index.lookup id | throw s!"missing {id}"
      (measure plan freezeRev wi w r row).mapError (fun e => s!"{id}: {e}")
    let (a, ma) ← read plan.a
    let (b, mb) ← read plan.b
    let c := Noema.Bench.compare a b plan.floorPermille
    let p90Ok := b.p90 * 1000 ≤ a.p90 * (1000 + w.p90Budget)
    let rssOk := mb * 1000 ≤ ma * (1000 + w.rssBudget)
    let ok := decide p90Ok && decide rssOk && (!w.confirmation || c.verdict == .faster)
    passes := passes && ok
    checks := checks.push (J.obj [("name", .str w.name), ("confirmation", .bool w.confirmation),
      ("wallNsA", encSummary a), ("wallNsB", encSummary b), ("peakRssBytesA", .num ma),
      ("peakRssBytesB", .num mb), ("deltaPermille", .num c.deltaPermille),
      ("thresholdPermille", .num c.thresholdPermille), ("verdict", .str c.verdict.name),
      ("p90WithinBudget", .bool p90Ok), ("rssWithinBudget", .bool rssOk), ("passes", .bool ok)])
  pure (.obj [("manifestSha256", .str plan.sha), ("freezeRev", .num freezeRev),
    ("a", .str plan.a), ("b", .str plan.b), ("benchmarks", .arr checks.toList),
    ("passes", .bool passes), ("scope", .str "record consistency only")])

private def pins := ["freezeRev", "manifestSha256", "a", "b"]

def recordPair (s : Store) (p : J) : Except String J := do
  fields p ("records" :: pins)
  let (rv, plan) ← frozen s p
  unless s.head Store.mainBranch == some rv.id do throw "freeze must be the current head"
  let rows ← array p "records"
  discard <| evaluate plan rv.id rows
  let ops ← rows.mapM fun row => do
    pure (putNote (← rowId row) (reservation (← key row "runId")) row)
  pure (.obj [("manifestSha256", .str plan.sha), commit rv.id "bench.recordPair" ops])

def replay (s : Store) (p : J) : Except String J := do
  fields p ("rev" :: pins)
  let (rv, plan) ← frozen s p
  let some pair := s.getRev (← number p "rev") | throw "unknown pair revision"
  unless pair.parents == [rv.id] do throw "pair must directly follow freeze"
  for r in [plan.a, plan.b] do
    unless (← note pair.snapshot (reservation r) "bench.suite") ==
        (← note rv.snapshot (reservation r) "bench.suite") do throw "manifest changed after freeze"
  -- Count every key, including non-notes, malformed JSON and unexpected names.
  let rows ← (pair.snapshot.entries.filter (fun (id, _) => runObject plan id)).mapM fun (id, _) => do
    let target := if id.startsWith (resultId plan.a "") then plan.a else plan.b
    let row ← parse (← note pair.snapshot id (reservation target))
    unless (← rowId row) == id do throw s!"wrong record key {id}"
    pure row
  evaluate plan rv.id rows

end Experiment

/-! ## bench.compare, bench.history, bench.list -/

def compareRuns (rs : List (String × String × J)) (qa qb : String) (minP : Nat) : Except String J := do
  let some a := resolveRun rs qa | throw s!"no recorded run or Noema revision matches '{qa}'"
  let some b := resolveRun rs qb | throw s!"no recorded run or Noema revision matches '{qb}'"
  let namesA := rs.filter (·.1 == a) |>.map (·.2.1)
  let rows := namesA.filterMap fun n =>
    match rs.find? (fun (r, m, _) => r == a && m == n), rs.find? (fun (r, m, _) => r == b && m == n) with
    | some (_, _, ja), some (_, _, jb) =>
      let sa := summarize (samplesOf ja)
      let sb := summarize (samplesOf jb)
      let c := Bench.compare sa sb minP
      some (J.obj [("name", .str n), ("a", .num sa.p50), ("b", .num sb.p50), ("deltaPermille", .num c.deltaPermille),
        ("noisePermilleA", .num (noisePermille sa)), ("noisePermilleB", .num (noisePermille sb)),
        ("thresholdPermille", .num c.thresholdPermille), ("verdict", .str c.verdict.name),
        ("stepsA", (ja.get? "steps").getD .null), ("stepsB", (jb.get? "steps").getD .null)])
    | _, _ => none
  pure (.obj [("diagnosticOnly", .bool true), ("a", .str a), ("b", .str b), ("minPermille", .num minP), ("benchmarks", .arr rows),
              ("rule", .str "slower/faster only if |median delta| exceeds max(minPermille, both noise floors); noise = (p90-p10)/(2*p50)")])

def historyJ (rs : List (String × String × J)) (name : Option String) : J :=
  .arr ((rs.filter fun (_, n, _) => match name with | some q => q == n | none => true).map fun (r, n, j) =>
    let w := (j.get? "wallNs").getD .null
    .obj [("runId", .str r), ("name", .str n), ("noemaRev", .str (strOr j "noemaRev" "")),
          ("dirty", (j.get? "dirty").getD .null), ("time", .str (strOr j "time" "")),
          ("p50Ns", .num (natOr w "p50" 0)), ("p90Ns", .num (natOr w "p90" 0)), ("n", .num (natOr w "n" 0)),
          ("steps", (j.get? "steps").getD .null)])

/-! ## bench.init: the initial benchmark set -/

def programsJson : String := r#"[
 {"put":["bench.suite",{"defn":{"params":0,"ty":"unit","body":{"lit":{"unit":null}}}}]},
 {"put":["bench.IntList",{"type":{"arity":0,"ctors":[{"name":"nil","fields":[]},{"name":"cons","fields":["int",{"adt":["bench.IntList",[]]}]}]}}]},
 {"put":["bench.fact",{"defn":{"params":0,"ty":{"arrow":["int",[],"int"]},"body":{"named":{"lam":{"self":"fact","x":"n","dom":"int","eff":[],"cod":"int","body":{"if":[{"prim":["int.le",[{"v":"n"},{"lit":{"int":0}}]]},{"lit":{"int":1}},{"prim":["int.mul",[{"v":"n"},{"app":[{"v":"fact"},{"prim":["int.sub",[{"v":"n"},{"lit":{"int":1}}]]}]}]]}]}}}}}}]},
 {"put":["bench.fact.main",{"defn":{"params":0,"ty":{"arrow":["unit",[],"int"]},"body":{"named":{"lam":{"self":"m","x":"u","dom":"unit","eff":[],"cod":"int","body":{"prim":["int.mod",[{"app":[{"ref":["bench.fact",[]]},{"lit":{"int":FACTN}}]},{"lit":{"int":1000003}}]]}}}}}}]},
 {"put":["bench.list.range",{"defn":{"params":0,"ty":{"arrow":["int",[],{"arrow":[{"adt":["bench.IntList",[]]},[],{"adt":["bench.IntList",[]]}]}]},"body":{"named":{"lam":{"self":"range","x":"n","dom":"int","eff":[],"cod":{"arrow":[{"adt":["bench.IntList",[]]},[],{"adt":["bench.IntList",[]]}]},"body":{"lam":{"self":"go","x":"acc","dom":{"adt":["bench.IntList",[]]},"eff":[],"cod":{"adt":["bench.IntList",[]]},"body":{"if":[{"prim":["int.le",[{"v":"n"},{"lit":{"int":0}}]]},{"v":"acc"},{"app":[{"app":[{"v":"range"},{"prim":["int.sub",[{"v":"n"},{"lit":{"int":1}}]]}]},{"con":{"type":"bench.IntList","targs":[],"ctor":1,"args":[{"v":"n"},{"v":"acc"}]}}]}]}}}}}}}}]},
 {"put":["bench.list.sum",{"defn":{"params":0,"ty":{"arrow":[{"adt":["bench.IntList",[]]},[],{"arrow":["int",[],"int"]}]},"body":{"named":{"lam":{"self":"sum","x":"l","dom":{"adt":["bench.IntList",[]]},"eff":[],"cod":{"arrow":["int",[],"int"]},"body":{"lam":{"self":"go","x":"acc","dom":"int","eff":[],"cod":"int","body":{"case":[{"v":"l"},[[[],{"v":"acc"}],[["h","t"],{"app":[{"app":[{"v":"sum"},{"v":"t"}]},{"prim":["int.add",[{"v":"acc"},{"v":"h"}]]}]}]]]}}}}}}}}]},
 {"put":["bench.list.main",{"defn":{"params":0,"ty":{"arrow":["unit",[],"int"]},"body":{"named":{"lam":{"self":"m","x":"u","dom":"unit","eff":[],"cod":"int","body":{"app":[{"app":[{"ref":["bench.list.sum",[]]},{"app":[{"app":[{"ref":["bench.list.range",[]]},{"lit":{"int":LISTN}}]},{"con":{"type":"bench.IntList","targs":[],"ctor":0,"args":[]}}]}]},{"lit":{"int":0}}]}}}}}}]},
 {"put":["bench.str.build",{"defn":{"params":0,"ty":{"arrow":["int",[],{"arrow":["str",[],"str"]}]},"body":{"named":{"lam":{"self":"build","x":"n","dom":"int","eff":[],"cod":{"arrow":["str",[],"str"]},"body":{"lam":{"self":"go","x":"acc","dom":"str","eff":[],"cod":"str","body":{"if":[{"prim":["int.le",[{"v":"n"},{"lit":{"int":0}}]]},{"v":"acc"},{"app":[{"app":[{"v":"build"},{"prim":["int.sub",[{"v":"n"},{"lit":{"int":1}}]]}]},{"prim":["str.append",[{"v":"acc"},{"prim":["str.ofInt",[{"v":"n"}]]}]]}]}]}}}}}}}}]},
 {"put":["bench.str.main",{"defn":{"params":0,"ty":{"arrow":["unit",[],"int"]},"body":{"named":{"lam":{"self":"m","x":"u","dom":"unit","eff":[],"cod":"int","body":{"prim":["str.len",[{"app":[{"app":[{"ref":["bench.str.build",[]]},{"lit":{"int":STRN}}]},{"lit":{"str":""}}]}]]}}}}}}]}
]"#

def initialSet (nDefs : Nat := 120) : List Spec :=
  [{ name := "fact.ref", backend := "ref", entry := "bench.fact.main", reps := 15 },
   { name := "fact.native", backend := "native", entry := "bench.fact.main", reps := 10 },
   { name := "list-fold.ref", backend := "ref", entry := "bench.list.main", reps := 15 },
   { name := "list-fold.native", backend := "native", entry := "bench.list.main", reps := 10 },
   { name := "string-build.ref", backend := "ref", entry := "bench.str.main", reps := 15 },
   { name := "string-build.native", backend := "native", entry := "bench.str.main", reps := 10 },
   { name := "incr-check.wide", backend := "incr.check", shape := "wide", defs := 3000, reps := 10 },
   { name := "incr-check.chain", backend := "incr.check", shape := "chain", defs := nDefs, reps := 10 }] ++
  -- incremental re-runs: the time of the second check after one definition changed (WG-6269)
  ([400, 800, 1600, 3200].flatMap fun n =>
    ["leaf", "root"].map fun c =>
      { name := s!"incr-recheck.chain-{n}-{c}", backend := "incr.check", shape := "chain", defs := n,
        reps := 5, change := c }) ++
  ["leaf", "root"].map fun c =>
    { name := s!"incr-recheck.wide-3000-{c}", backend := "incr.check", shape := "wide", defs := 3000,
      reps := 5, change := c }


def benchInit (ext : Extension) (p : J) : IOR := do
  let sizes := [("FACTN", natOr p "factN" 30000), ("LISTN", natOr p "listN" 100000), ("STRN", natOr p "strN" 20000)]
  let txt := sizes.foldl (fun (t : String) (k, v) => t.replace k (toString v)) programsJson
  match parse txt with
  | .error e => pure (.error (5, s!"bench.init: internal programs unreadable: {e}", .null))
  | .ok (.arr ops) =>
    let benchOps := (initialSet (natOr p "defs" 120) ++ ext.suite p).map fun s =>
      J.obj [("put", .arr [.str s!"bench/{s.name}", .obj [("note", .obj [("target", .str "bench.suite"), ("text", .str (declOf s).render)])]])]
    pure (.ok (.obj [("declared", .arr ((initialSet (natOr p "defs" 120) ++ ext.suite p).map fun s => J.str s.name)),
                     ("_commit", .obj [("message", .str "bench.init: initial benchmark set"), ("ops", .arr (ops ++ benchOps))])]))
  | .ok _ => pure (.error (5, "bench.init: internal programs unreadable", .null))

def descriptions : List (String × String) :=
  [("bench.init", "Commit the initial benchmark set: the benchmark programs (factorial, list fold, string building) and the benchmark declarations `bench/<name>` (reference machine and native factorial / list fold / string building, incr.check on a generated snapshot). Params: factN, listN, strN (problem sizes); plugins add their own suite entries."),
   ("bench.list", "List the declared benchmarks of a revision (name, backend, entry, repetitions). Params: rev|branch."),
   ("bench.run", "Run declared benchmarks and record the results as store objects `bench.result/<runId>/<name>`. Params: rev|branch, only [names], reps, warmup (override the declarations), isolate (default true with a database: one fresh process per benchmark, so peak memory is per benchmark), record (default true), scoreboard {task, round, seq} (also record p50/p90/steps/peak memory to Workgraph task metrics). Result per benchmark: wall-time percentiles (ns), samples, steps, peak working set, outcome, environment (machine, Noema revision, toolchain hashes)."),
   ("bench.history", "Recorded benchmark results (queryable by Noema revision). Params: name (optional), noemaRev (optional prefix)."),
   ("bench.compare", "Historical diagnostics only. Compare the shared workloads of two runs by id or revision prefix. Params: a, b, minPermille (default 20), rev|branch."),
   ("bench.freeze", "Reserve exact run ids and commit a version 1 manifest after bench.init. Params: manifest. Keep manifestSha256 and commit.rev."),
   ("bench.recordPair", "Validate and commit complete version 2 records together. Params: a, b, manifestSha256, freezeRev, records."),
   ("bench.replay", "Recompute a frozen comparison from stored records. Params: a, b, manifestSha256, freezeRev, rev (pair revision).")]

def methods (repo : System.FilePath) (db : Option String) (permitted : Authority.Policy) (ext : Extension) :
    List (String × String × (Server → J → IOR)) :=
  let d (n : String) := (descriptions.find? (·.1 == n)).map (·.2) |>.getD ""
  [("bench.init", d "bench.init", fun _ p => benchInit ext p),
   ("bench.freeze", d "bench.freeze", fun sv p => pure (liftD (Experiment.freeze sv.api.store p))),
   ("bench.recordPair", d "bench.recordPair", fun sv p => pure (liftD (Experiment.recordPair sv.api.store p))),
   ("bench.replay", d "bench.replay", fun sv p => pure (liftD (Experiment.replay sv.api.store p))),
   ("bench.list", d "bench.list", fun sv p => pure (match revOf sv.api p with
      | .error e => .error e
      | .ok rv =>
        let (specs, bad) := declared (ext.backends.map (·.1)) rv.snapshot
        .ok (.obj [("rev", .num rv.id), ("benchmarks", .arr (specs.map fun s => .obj (("name", J.str s.name) :: (match declOf s with | .obj kv => kv | _ => [])))),
                   ("unreadable", .arr (bad.map .str))]))),
   ("bench.run", d "bench.run", fun sv p => benchRun repo db permitted ext sv p),
   ("bench.history", d "bench.history", fun sv p => pure (match revOf sv.api p with
      | .error e => .error e
      | .ok rv =>
        let rs := recorded rv.snapshot
        let rs := match (p.get? "noemaRev").bind J.getStr? with
          | some q => rs.filter fun (_, _, j) => (strOr j "noemaRev" "").startsWith q
          | none => rs
        .ok (.obj [("runs", .arr ((runIds rs).map .str)), ("results", historyJ rs ((p.get? "name").bind J.getStr?))]))),
   ("bench.compare", d "bench.compare", fun sv p => pure (match revOf sv.api p with
      | .error e => .error e
      | .ok rv =>
        match (p.get? "a").bind J.getStr?, (p.get? "b").bind J.getStr? with
        | some a, some b =>
          match compareRuns (recorded rv.snapshot) a b (natOr p "minPermille" 20) with
          | .ok j => .ok j
          | .error e => .error (eNotFound, e, .null)
        | _, _ => .error (eParams, "bench.compare needs string parameters a and b", .null)))]

/-! ## Command line -/

def pad (s : String) (w : Nat) : String := s ++ String.ofList (List.replicate (w - s.length) ' ')
def lpad (s : String) (w : Nat) : String := String.ofList (List.replicate (w - s.length) ' ') ++ s

def renderRun (r : J) : String := Id.run do
  let rows := ((r.get? "results").bind J.getArr?).getD []
  let mut out := s!"run {strOr r "runId" "?"} (revision {natOr r "rev" 0}, isolated {((r.get? "isolated").bind J.getBool?).getD false})\n"
  out := out ++ s!"{pad "benchmark" 24}{lpad "n" 4}{lpad "p50 ms" 12}{lpad "p90 ms" 12}{lpad "noise %" 9}{lpad "steps" 12}{lpad "peak MB" 10}\n"
  for x in rows do
    match x.get? "error" with
    | some e => out := out ++ s!"{pad (strOr x "name" "?") 24}ERROR {e.render}\n"
    | none =>
      let w := (x.get? "wallNs").getD .null
      let noise := natOr w "noisePermille" 0
      out := out ++ s!"{pad (strOr x "name" "?") 24}{lpad (toString (natOr w "n" 0)) 4}{lpad (fmtMs (natOr w "p50" 0)) 12}{lpad (fmtMs (natOr w "p90" 0)) 12}{lpad (fmtDecimal noise 10 1) 9}{lpad (match (x.get? "steps").bind J.getNat? with | some s => toString s | none => "-") 12}{lpad (if natOr x "peakRssBytes" 0 == 0 then "-" else fmtDecimal (natOr x "peakRssBytes" 0) 1000000 1) 10}\n"
  match r.get? "scoreboard" with
  | some s => out := out ++ s!"scoreboard: {s.render}\n"
  | none => pure ()
  match r.get? "commit" with
  | some c => out := out ++ s!"recorded as store objects: {(c.get? "rev").map (·.render) |>.getD c.render}\n"
  | none => pure ()
  out

def renderCompare (r : J) : String := Id.run do
  let rows := ((r.get? "benchmarks").bind J.getArr?).getD []
  let mut out := s!"historical diagnostic only: baseline {strOr r "a" "?"} -> candidate {strOr r "b" "?"}\n"
  out := out ++ s!"{pad "benchmark" 24}{lpad "a p50 ms" 12}{lpad "b p50 ms" 12}{lpad "delta %" 10}{lpad "floor %" 9}  verdict\n"
  for x in rows do
    let d : Int := ((x.get? "deltaPermille").bind J.getInt?).getD 0
    let ds := (if d < 0 then "-" else "+") ++ fmtDecimal d.natAbs 10 1
    out := out ++ s!"{pad (strOr x "name" "?") 24}{lpad (fmtMs (natOr x "a" 0)) 12}{lpad (fmtMs (natOr x "b" 0)) 12}{lpad ds 10}{lpad (fmtDecimal (natOr x "thresholdPermille" 0) 10 1) 9}  {strOr x "verdict" "?"}\n"
  out

/-- `noema bench init | list | run [NAMES] [flags] | history [NAME] | compare A B [--min-permille N]`;
flags: --rev N, --reps N, --warmup N, --scoreboard TASK, --round R, --seq N, --no-record, --no-isolate,
--json. -/
def cli (extFlags : List (String × String)) (h : Rpc.Hooks) (sv : Server) (args : List String) : IO UInt32 := do
  let rec flags : List String → List String → List (String × J) → Bool → Option (List String × List (String × J) × Bool)
    | [], pos, kv, js => some (pos.reverse, kv, js)
    | "--json" :: r, pos, kv, _ => flags r pos kv true
    | "--no-record" :: r, pos, kv, js => flags r pos (kv ++ [("record", .bool false)]) js
    | "--no-isolate" :: r, pos, kv, js => flags r pos (kv ++ [("isolate", .bool false)]) js
    | f :: v :: r, pos, kv, js =>
      let num (k : String) := (v.toNat?).map fun n => (k, J.num n)
      match f with
      | "--rev" => (num "rev").bind fun x => flags r pos (kv ++ [x]) js
      | "--reps" => (num "reps").bind fun x => flags r pos (kv ++ [x]) js
      | "--warmup" => (num "warmup").bind fun x => flags r pos (kv ++ [x]) js
      | "--min-permille" => (num "minPermille").bind fun x => flags r pos (kv ++ [x]) js
      | "--scoreboard" => flags r pos (kv ++ [("sb.task", .str v)]) js
      | "--round" => flags r pos (kv ++ [("sb.round", .str v)]) js
      | "--seq" => (num "sb.seq").bind fun x => flags r pos (kv ++ [x]) js
      | _ => match extFlags.find? (·.1 == f) with
        | some (_, key) => flags r pos (kv ++ [(key, .str v)]) js
        | none => flags (v :: r) (f :: pos) kv js
    | x :: r, pos, kv, js => flags r (x :: pos) kv js
  let usage := "noema [--db PATH] bench init | list | run [NAMES] | history [NAME] | compare A B\n" ++
    "  flags: --rev N --reps N --warmup N --scoreboard TASK --round R --seq N --no-record --no-isolate --min-permille N --json"
  match flags args [] [] false with
  | none => IO.eprintln usage; pure 2
  | some (pos, kv, js) =>
    let sbKeys := kv.filter (·.1.startsWith "sb.") |>.map fun (k, v) => ((k.drop 3).toString, v)
    let base := kv.filter fun (k, _) => !k.startsWith "sb."
    let call (m : String) (extra : List (String × J)) : IO (Option J) := do
      let params := J.obj (base ++ extra)
      let (_, resp) ← Rpc.step h sv (Rpc.request m params.render)
      match parse resp with
      | .error e => IO.eprintln s!"bench: unreadable answer: {e}"; pure none
      | .ok r =>
        match r.get? "error" with
        | some e => IO.eprintln s!"bench: {e.render}"; pure none
        | none => pure ((r.get? "result"))
    let emit (render : J → String) (r : Option J) : IO UInt32 :=
      match r with
      | none => pure 1
      | some j => do IO.println (if js then j.render else render j); pure 0
    match pos with
    | ["init"] => emit (fun j => s!"committed the initial benchmark set: {j.render}") (← call "bench.init" [])
    | ["list"] => emit (fun j => j.render) (← call "bench.list" [])
    | "run" :: names =>
      let only := if names.isEmpty then [] else [("only", J.arr (names.map .str))]
      let sb := if sbKeys.isEmpty then [] else [("scoreboard", J.obj sbKeys)]
      emit renderRun (← call "bench.run" (only ++ sb))
    | ["history"] => emit (fun j => j.render) (← call "bench.history" [])
    | ["history", n] => emit (fun j => j.render) (← call "bench.history" [("name", .str n)])
    | ["compare", a, b] => emit renderCompare (← call "bench.compare" [("a", .str a), ("b", .str b)])
    | _ => IO.eprintln usage; pure 2

end NoemaShell.Bench
