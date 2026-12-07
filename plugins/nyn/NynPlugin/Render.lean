import NoemaShell.ExecMethods
import NoemaShell.Harness
import NoemaShell.TelReport
import NynPlugin.Verdict
/-!
# Render harness of the nyn plugin: `render.poses`, `render.compare`, `render.sheet`, `render.environment`

The nemora renderer's golden check, built on `NoemaShell.Harness` (the general part: sandboxed
runs of a pinned executable, sealed run records, file checks against a manifest, the contact sheet).  This module
holds what is specific to nyn's renderer:

* the arguments of `nemora_render` (`<world> <spv> --path ... --scene-file ... --stills ...`) and
  of its render server (`scripts/render-serve.ps1` under `plugins/nyn/scripts`, the `--serve`
  protocol with its `req-N.txt` / `req-N.result` files and its answer lines `status`, `pose`);
* the environment record of a run (the executable, the shader directory, the world listing, the
  scene and camera, the runtime DLLs, GPU, driver and its display driver files);
* the pins of the harness (`plugins/nyn/pins/render.json`): the launcher and the supervisor by SHA-256, and the
  executables built by nyn, which the Noema-built gate refuses;
* the golden manifest's sections (`## png`, `## exe and spv`) and the golden environment JSON, and
  the verdict rule (`NynPlugin.Verdict`): the golden fixes the environment (world, shaders, scene, camera, size,
  warmup, drivers, GPUs, and staged DLLs if the golden had any); the subject is the run's executable, which must be
  the file the run recorded and carry an accepted Noema provenance record (WG-6330).  `identical` only when every
  golden field is pinned, the environment agrees, the subject is accepted, and every golden pose was compared equal.

Comparison is bound to a run: `render.compare` takes the run directory of a `render.poses` result, whose sealed
record (`NoemaShell.Harness.readRecord`) supplies the PNG hashes and the environment.  Caller-supplied hashes are
not accepted, so a directory of copied golden PNGs is refused.

Method names are kept as they were before the split (`render.poses`, `render.compare`,
`render.sheet`); they are registered by `NynPlugin.plugin`, not by the core `noema` shell.
-/
namespace NynPlugin.Render
open Noema Noema.Json Noema.Api NoemaShell NoemaShell.Exec NoemaShell.Harness NynPlugin.Verdict

/-! ## Argument helpers -/

/-- A request step: a failure is a JSON-RPC error triple. -/
abbrev Step := ExceptT Failure IO

/-- A path argument of a request, checked by the core's `reqPath`. -/
def argPath (p : J) (k : String) : Step System.FilePath := do
  match ← reqPath p k with
  | .ok f => pure f
  | .error e => throw (eParams, e, .null)

/-- The `stage` argument: runtime DLL paths. -/
def stageArgs (p : J) : Step (List System.FilePath) := do
  let mut out : Array System.FilePath := #[]
  for j in (match p.get? "stage" with | some (.arr xs) => xs | _ => []) do
    match j with
    | .str s => out := out.push (← argPath (.obj [("stage", .str s)]) "stage")
    | _ => throw (eParams, "stage entries must be strings", .null)
  pure out.toList

/-- The optional `lightRt` argument (WG-6538): the absolute path of the baked light transfer file (`light_rt.bin`)
that the renderer reads once through `--light-rt`.  Absent or null: none, and the command line is unchanged. -/
def lightRtArg (p : J) : Step (Option System.FilePath) := do
  match p.get? "lightRt" with
  | none | some .null => pure none
  | some (.str s) =>
    unless (System.FilePath.mk s).isAbsolute do throw (eParams, "lightRt must be an absolute path", .null)
    let f ← argPath p "lightRt"
    if ← f.isDir then throw (eParams, s!"lightRt {f} is a directory, not a file", .null)
    -- the sandbox grants directories only, so the file's directory is granted: it must hold that file and nothing
    -- else, so the grant is exactly the one file
    let some dir := f.parent | throw (eParams, s!"lightRt {f} has no directory", .null)
    let others := (← dir.readDir).filter (·.path.fileName != f.fileName)
    unless others.isEmpty do
      throw (eParams, s!"lightRt {f}: its directory must hold only that file (the sandbox grants directories); found {others.size} other entries", .null)
    pure (some f)
  | some _ => throw (eParams, "lightRt must be a string", .null)

/-- A JSON file's value, or none if it is missing or not JSON. -/
def readJsonFile (p : System.FilePath) : IO (Option J) := do
  if ← p.pathExists then
    match parse (← IO.FS.readFile p) with
    | .ok j => pure (some j)
    | .error _ => pure none
  else pure none

/-! ## Pins -/

/-- `plugins/nyn/pins/render.json`: the harness's pinned files and the executables nyn built. -/
structure Pins where
  launcherSha256 : String
  supervisorSha256 : String
  /-- SHA-256 of every executable known to be built by nyn (not by Noema). -/
  nynBuiltExe : List String

def pinsFile (repo : System.FilePath) : System.FilePath := repo / "plugins" / "nyn" / "pins" / "render.json"

def loadPins (repo : System.FilePath) : IO (Except String Pins) := do
  let f := pinsFile repo
  unless ← f.pathExists do return .error s!"no pins file {f}"
  let j ← match parse (← IO.FS.readFile f) with
    | .ok j => pure j
    | .error e => return .error s!"pins file {f} is not JSON: {e}"
  let sha (k : String) : String := ((j.get? k).bind (fun o => o.get? "sha256")).bind J.getStr? |>.getD ""
  let nyn : List String := match j.get? "nynBuiltExe" with
    | some (.arr xs) => xs.filterMap fun x => (x.get? "sha256").bind J.getStr?
    | _ => []
  pure (.ok { launcherSha256 := sha "launcher", supervisorSha256 := sha "supervisor", nynBuiltExe := nyn })

/-- The Noema-built gate: an executable passes only if it is not known to be nyn-built, and a provenance record
beside it (`<exe>.provenance.json`) says that Noema built it, names an artifact, and names this executable's hash.
A claim checked against the repository's list; it is not a signature (see docs/SECURITY.md). -/
def noemaBuiltGate (exeSha : String) (prov : Option J) (nynBuilt : List String) : Except String Unit :=
  if nynBuilt.contains exeSha then
    .error s!"executable {exeSha} is a known nyn-built executable (plugins/nyn/pins/render.json), not Noema-built"
  else match prov with
    | none => .error "no provenance record beside the executable (<exe>.provenance.json)"
    | some j =>
      if (j.get? "builtBy").bind J.getStr? != some "noema" then .error "provenance does not say builtBy noema"
      else if (j.get? "exeSha256").bind J.getStr? != some exeSha then .error "provenance names another executable hash"
      else if (j.get? "artifact").bind J.getStr? |>.isNone then .error "provenance names no Noema artifact"
      else .ok ()

/-! ## Environment record -/

/-- The environment of a run: what the golden records, as the run saw it. -/
def envRecord (exe world spv ncam scene : System.FilePath) (stage : List System.FilePath)
    (size : String) (warmup : Nat) (lightRt : Option System.FilePath) : IO J := do
  let (worldHash, worldCount) ← listingDigest world
  let spvs ← fileDigests "spv" spv
  let mut dlls := #[]
  for d in stage do
    dlls := dlls.push (J.obj [("name", .str (d.fileName.getD "")), ("sha256", .str (← sha256File d))])
  let drivers ← driverFiles
  -- the light transfer is recorded only when the run passes one (WG-6538): a run without it keeps the record it had
  let lightFields : List (String × J) ← match lightRt with
    | some f => pure [("lightRtSha256", .str (← sha256File f))]
    | none => pure []
  pure (.obj ([("exeSha256", .str (← sha256File exe)), ("spvFiles", .obj (spvs.map fun (n, h) => (n, J.str h))),
              ("spvFileCount", .num spvs.length), ("worldFiles", .str worldHash), ("worldFileCount", .num worldCount),
              ("sceneSha256", .str (← sha256File scene)), ("ncamSha256", .str (← sha256File ncam)),
              ("stage", .arr dlls.toList), ("size", .str size), ("warmup", .num warmup),
              ("gpus", .arr ((← gpuInfo).map .str)),
              ("driverFiles", .obj (drivers.map fun (n, h) => (n, J.str h)))] ++ lightFields))

/-! ## render.poses -/

/-- The telemetry of a run (WG-6472): the report of the trace the program wrote (`--telemetry`), its Chrome / Perfetto
JSON, both stored in the run directory next to the trace.  The symbols are the executable's own COFF table and the link
map the build wrote beside it (`<name>.link.map`). -/
def telemetryAfter (exe trace : System.FilePath) (lay : Layout) : IO (List (String × J)) := do
  let note (m : String) : IO (List (String × J)) :=
    pure [("telemetry", .obj [("requested", .bool true), ("ok", .bool false), ("note", .str m)])]
  -- the runtime says why on stderr when it ignores or refuses the switch; an executable without the telemetry says nothing
  let why ← do
    let e := lay.run / "sandbox.err"
    if ← e.pathExists then
      let ls := (← IO.FS.readFile e).splitOn "\n" |>.filter (·.startsWith "noema runtime: --telemetry")
      pure (match ls with | l :: _ => l | [] => "no word from the runtime: the executable was probably built from an effects object without the telemetry (NMATEL01)")
    else pure "no sandbox.err"
  unless ← trace.pathExists do
    return ← note s!"TELEMETRY NOT RECORDED: telemetry was requested and the program wrote no trace {trace}. {why}. The run is marked not ok."
  let mapFile := exe.withExtension "link.map"
  let report := lay.run / "telemetry-report.txt"
  let chrome := lay.run / "telemetry.chrome.json"
  let hasMap ← mapFile.pathExists
  let cfg : TelReport.Cfg := { file := trace.toString, exe := some exe.toString, chrome := some chrome.toString, map := (if hasMap then some mapFile.toString else none) }
  match ← TelReport.run cfg with
  | .error e => note e
  | .ok text =>
    IO.FS.writeFile report text
    pure [("telemetry", .obj [("requested", .bool true), ("ok", .bool true), ("trace", .str trace.toString),
      ("traceSha256", .str (← sha256File trace)), ("report", .str report.toString), ("chrome", .str chrome.toString),
      ("symbols", .str (if cfg.map.isSome then "executable and link map" else "executable"))])]

def renderPoses (repo : System.FilePath) (_sv : Server) (p : J) : IOR := ExceptT.run do
  let exe ← argPath p "exe"
  let world ← argPath p "world"
  let spv ← argPath p "spv"
  let ncam ← argPath p "ncam"
  let scene ← argPath p "scene"
  let stage ← stageArgs p
  let lightRt ← lightRtArg p
  let size := optStr p "size" "1600x900"
  let warmup := optNat p "warmup" 60
  let mem := optNat p "memoryBytes" 17179869184
  let cpuMs := optNat p "cpuMs" 600000
  let timeoutMin := optNat p "timeoutMin" 30
  let useLock := optBool p "gpuLock" true
  let mode := optStr p "mode" "serve"
  let requireNoemaBuilt := optBool p "requireNoemaBuilt" true
  -- A program built before default-deny (WG-6426), such as nyn's own exe used as a baseline, takes no
  -- `--allow-*` switches: leave them out for it.  The OS sandbox grants the same roots either way.
  let authoritySwitches := optBool p "authoritySwitches" true
  let telemetry := optBool p "telemetry" false
  let telemetryHz := optNat p "telemetryHz" 1000
  -- an executable built from an effects object without the telemetry ignores the switch without a word: refuse before the run
  if telemetry then
    let bytes ← (IO.FS.readBinFile exe : IO ByteArray)
    let needle := "NMATEL01-telemetry-built-in".toUTF8
    let mut found := false
    for i in [0:bytes.size - needle.size + 1] do
      if !found && bytes[i]? == needle[0]? && bytes.extract i (i + needle.size) == needle then found := true
    unless found do
      throw (eParams, s!"telemetry: true, but {exe} has no telemetry (no NMATEL01-telemetry-built-in marker in the executable): build it with an effects object made from this repository's `noema-fxdevemit bundle` (it carries codegen/runtime/noema_tel.c)", .null)
  unless mode == "serve" || mode == "stills" do throw (eParams, "mode must be \"serve\" or \"stills\"", .null)
  let launcher := match p.get? "launcher" with
    | some (.str s) => System.FilePath.mk s
    | _ => repo / ".lake" / "build" / "bin" / "noema-sandbox-demo.exe"
  unless size.all (fun c => c.isDigit || c == 'x') do throw (eParams, "size must look like 1600x900", .null)
  unless ← launcher.pathExists do
    throw (eRejected, s!"sandbox driver {launcher} not built (lake build noema-sandbox-demo)", .null)
  let ncamName := ncam.fileName.getD "poses.ncam"
  let sceneName := scene.fileName.getD "scene.scene"
  if ncamName == sceneName then throw (eParams, "ncam and scene must have different file names", .null)
  let supervisor := match p.get? "supervisor" with
    | some (.str x) => System.FilePath.mk x
    | _ => repo / "plugins" / "nyn" / "scripts" / "render-serve.ps1"
  if mode == "serve" && !(← supervisor.pathExists) then
    throw (eRejected, s!"supervisor script {supervisor} not found", .null)
  -- the pins: the launcher and the supervisor must be the pinned files; the executable must pass the gate
  let pins ← match ← loadPins repo with
    | .ok x => pure x
    | .error e => throw (eRejected, e, .null)
  if (← sha256File launcher) != pins.launcherSha256 then
    throw (eRejected, s!"sandbox driver {launcher} is not the pinned file (plugins/nyn/pins/render.json); review it, then run plugins/nyn/scripts/pin-render.ps1", .null)
  if mode == "serve" && (← sha256File supervisor) != pins.supervisorSha256 then
    throw (eRejected, s!"supervisor {supervisor} is not the pinned file (plugins/nyn/pins/render.json); review it, then run plugins/nyn/scripts/pin-render.ps1", .null)
  if requireNoemaBuilt then
    let prov ← readJsonFile (System.FilePath.mk (exe.toString ++ ".provenance.json"))
    match noemaBuiltGate (← sha256File exe) prov pins.nynBuiltExe with
    | .ok () => pure ()
    | .error e => throw (eRejected, s!"the Noema-built gate refuses {exe}: {e}", .null)
  let explicitOut : Option System.FilePath := match p.get? "out" with
    | some (.str o) => some (System.FilePath.mk o)
    | _ => none
  let cfg : Harness.Config := {
    name := "render", repo, out := explicitOut,
    launcher, exe, readGrants := [world, spv] ++ (lightRt.toList.filterMap (·.parent)), inputs := [(ncamName, ncam), (sceneName, scene)], stage,
    memBytes := mem, cpuMs, timeoutMin, gpuLock := useLock, mode,
    answerPrefixes := ["status ", "pose ", "runs ", "request_s "],
    answerOk := fun answer => answer.any (·.startsWith "status ok"),
    environment := envRecord exe world spv ncam scene stage size warmup lightRt,
    driver := fun lay =>
      -- the light transfer (WG-6538): read by the program once, through `--light-rt`; its read authority is that one file
      let lightAllow := match lightRt with | some f => ["--allow-read", f.toString] | none => []
      let lightFlag := match lightRt with | some f => ["--light-rt", f.toString] | none => []
      if mode == "serve" then
        .supervisor (["-File", supervisor.toString, "-Run", lay.run.toString, "-Launcher", launcher.toString,
          "-Exe", exe.toString, "-World", world.toString, "-Spv", spv.toString,
          "-Ncam", (lay.inDir / ncamName).toString, "-Scene", (lay.inDir / sceneName).toString,
          "-Size", size, "-Warmup", toString warmup,
          "-Stage", ";".intercalate (stage.map (·.toString)), "-MemBytes", toString mem, "-CpuMs", toString cpuMs,
          "-TimeoutMin", toString timeoutMin] ++ (if useLock then [] else ["-NoLock"]) ++
          (if authoritySwitches then [] else ["-NoAuthoritySwitches"]) ++
          (match lightRt with | some f => ["-LightRt", f.toString] | none => []) ++
          (if telemetry then ["-Telemetry", "-TelemetryHz", toString telemetryHz] else []))
      else
        .oneShot ((if authoritySwitches then ["--allow-read", world.toString, "--allow-read", spv.toString,
          "--allow-read", lay.inDir.toString, "--allow-write", lay.outDir.toString] ++ lightAllow else []) ++ [world.toString, spv.toString, "--path", (lay.inDir / ncamName).toString,
          "--scene-file", (lay.inDir / sceneName).toString, "--size", size, "--stills",
          "--warmup", toString warmup, "--ticks", "1000000000", "--out-dir", lay.outDir.toString] ++
          lightFlag ++
          (if telemetry then ["--telemetry", (lay.outDir / "telemetry.ntel").toString, "--telemetry-hz", toString telemetryHz] else [])),
    afterRun := fun lay =>
      if telemetry then telemetryAfter exe (if mode == "serve" then lay.run / "serve" / "telemetry.ntel" else lay.outDir / "telemetry.ntel") lay
      else pure [],
    nextMethods := ["render.compare", "render.sheet"] }
  ExceptT.mk (Harness.run cfg)

/-! ## render.environment -/

/-- The environment record of the given inputs, without a run (the same record `render.poses` writes). -/
def renderEnvironment (p : J) : IOR := ExceptT.run do
  let exe ← argPath p "exe"
  let world ← argPath p "world"
  let spv ← argPath p "spv"
  let ncam ← argPath p "ncam"
  let scene ← argPath p "scene"
  let stage ← stageArgs p
  let lightRt ← lightRtArg p
  let size := optStr p "size" "1600x900"
  let warmup := optNat p "warmup" 60
  envRecord exe world spv ncam scene stage size warmup lightRt

/-! ## render.compare -/

/-- Environment fields compared with the golden's.  Every one must be pinned in the golden (see `unpinnedFields`).
The executable is not here: it is the subject under test, checked by `subjectOf`.  The staged DLLs are compared
only when the golden lists some (see `goldenStaged`). -/
def envKeys : List String := ["worldFiles", "worldFileCount", "sceneSha256", "ncamSha256", "size",
  "warmup", "gpus", "driverFiles"]

def objKvs : J → List (String × J)
  | .obj kvs => kvs
  | _ => []

/-- Per-file comparison of the shader directory: every file the golden lists must exist in the run with the
same hash; files only the run has are listed too. -/
def spvDiff (golden run : J) : List J :=
  let g := objKvs golden
  let r := objKvs run
  let bad := g.filterMap fun (n, h) => match r.find? (·.1 == n) with
    | some (_, h') => if h'.render == h.render then none else some (J.obj [("file", .str n), ("golden", h), ("run", h')])
    | none => none
  let missing := (g.filter fun (n, _) => !r.any (·.1 == n)).map fun (n, _) => J.str n
  let extra := (r.filter fun (n, _) => !g.any (·.1 == n)).map fun (n, _) => J.str n
  if bad.isEmpty && missing.isEmpty && extra.isEmpty then []
  else [J.obj [("field", .str "spvFiles"), ("goldenFiles", .num g.length), ("runFiles", .num r.length),
               ("hashMismatch", .arr bad), ("missingInRun", .arr missing), ("extraInRun", .arr extra)]]

/-- One pinned field of the golden against the run's record: a difference, or none (absent or null golden fields
are not compared here; `unpinnedFields` reports them). -/
def fieldDiff (golden run : J) (k : String) : Option J :=
  match golden.get? k with
  | none | some .null => none
  | some g =>
    match run.get? k with
    | some r => if r.render == g.render then none else some (.obj [("field", .str k), ("golden", g), ("run", r)])
    | none => some (.obj [("field", .str k), ("golden", g), ("run", .str "not recorded by the run")])

/-- The golden lists staged DLLs (a non-empty `stage`).  An empty list means the golden run staged nothing, so the
run's staged DLLs are not part of the fixed environment. -/
def goldenStaged (golden : J) : Bool :=
  match golden.get? "stage" with
  | some (.arr (_ :: _)) => true
  | _ => false

/-- Differences between the golden's environment and the run's, for the fields the golden pins. -/
def envDiffs (golden run : J) : List J :=
  (match golden.get? "spvFiles" with
   | some (.obj _) => match run.get? "spvFiles" with
     | some r => spvDiff (golden.get? "spvFiles" |>.getD .null) r
     | none => [J.obj [("field", .str "spvFiles"), ("run", .str "not recorded by the run")]]
   | _ => []) ++
  (if goldenStaged golden then (fieldDiff golden run "stage").toList else []) ++
  -- the light transfer (WG-6538): absent on both sides is equal; a run with another lightRt (or without one) differs
  (let g := (golden.get? "lightRtSha256").getD .null
   let r := (run.get? "lightRtSha256").getD .null
   if g.render == r.render then [] else [J.obj [("field", .str "lightRtSha256"), ("golden", g), ("run", r)]]) ++
  envKeys.filterMap (fieldDiff golden run)

/-- The golden's fields that are not pinned (absent or null): a comparison against them proves nothing. -/
def unpinnedFields (golden : J) : List String :=
  (envKeys.filter fun k => match golden.get? k with | none | some .null => true | _ => false) ++
  (match golden.get? "stage" with | some (.arr _) => [] | _ => ["stage"]) ++
  (match golden.get? "spvFiles" with | some (.obj _) => [] | _ => ["spvFiles"])

/-- The golden's environment as far as the manifest records it (the `## exe and spv` section's shader files).
The executable line of that section is not an environment field: the subject is checked by `subjectOf`. -/
def manifestEnv (others : List ManifestEntry) : List (String × J) :=
  let spv := others.filter (·.name.startsWith "spv/")
  if spv.isEmpty then [] else [("spvFiles", J.obj (spv.map fun e => (e.name, J.str e.hash)))]

def mergeEnv (a b : List (String × J)) : J :=
  .obj (a ++ b.filter fun (k, _) => !a.any (·.1 == k))

/-- The PNGs a sealed run record lists, as (name, SHA-256). -/
def recordedPngs (rj : J) : List (String × String) :=
  match rj.get? "pngs" with
  | some (.arr xs) => xs.filterMap fun x =>
      match (x.get? "name").bind J.getStr?, (x.get? "sha256").bind J.getStr? with
      | some n, some h => some (n, h)
      | _, _ => none
  | _ => []

/-- The executable a sealed run record names: its `exe` member; for a record written before that member existed,
the `-Exe` argument of its supervisor command line, or the second word of a one-shot launcher line.  Either way the
hash the run recorded must match the file on disk (see `subjectOf`), so a wrong path is refused, not trusted. -/
def recordedExe (rj : J) : Option System.FilePath :=
  match (rj.get? "exe").bind J.getStr? with
  | some e => some (System.FilePath.mk e)
  | none =>
    match (rj.get? "commandLine").bind J.getStr? with
    | none => none
    | some cl =>
      let ws := (cl.splitOn " ").toArray
      match ws.findIdx? (· == "-Exe") with
      | some i => (ws[i + 1]?).map System.FilePath.mk
      | none => (ws[1]?).map System.FilePath.mk

/-- The subject of a comparison: the run's executable, as the run recorded it.  It must be the file on disk, and it
must carry an accepted Noema provenance record beside it (`noemaBuiltGate`: builtBy noema, an artifact, the same
hash, not a known nyn-built executable).  Returns a summary, or the reason it is refused. -/
def subjectOf (repo : System.FilePath) (rj : J) : IO (Except String J) := do
  let some exe := recordedExe rj | return .error "the run record names no executable"
  let some recSha := ((rj.get? "environment").bind (·.get? "exeSha256")).bind J.getStr?
    | return .error "the run record names no executable hash"
  unless ← exe.pathExists do return .error s!"executable {exe} is not on disk"
  let diskSha ← sha256File exe
  unless diskSha == recSha do
    return .error s!"executable {exe} is not the one the run recorded (sha256 {diskSha}, run recorded {recSha})"
  let pins ← match ← loadPins repo with
    | .ok x => pure x
    | .error e => return .error e
  let prov ← readJsonFile (System.FilePath.mk (exe.toString ++ ".provenance.json"))
  match noemaBuiltGate diskSha prov pins.nynBuiltExe with
  | .error e => pure (.error e)
  | .ok () =>
    let artifact := ((prov.bind (·.get? "artifact")).bind J.getStr?).getD ""
    pure (.ok (.obj [("exe", .str exe.toString), ("exeSha256", .str diskSha), ("provenance", .str "accepted"),
                     ("artifact", .str artifact)]))

def renderCompare (repo : System.FilePath) (p : J) : IOR := do
  if (p.get? "dir").isSome || (p.get? "spv").isSome || (p.get? "exe").isSome then
    return (.error (eParams, "render.compare takes run (the run directory of a render.poses result) and manifest; dir, spv and exe are not accepted (WG-6271): the run's record supplies the hashes and the environment", .null))
  let runS := optStr p "run" ""
  let manS := optStr p "manifest" ""
  if runS.isEmpty || manS.isEmpty then return (.error (eParams, "params: run, manifest (optional: env)", .null))
  let runDir := System.FilePath.mk runS
  unless ← runDir.pathExists do return (.error (eNotFound, s!"no such run directory {runS}", .null))
  unless ← (System.FilePath.mk manS).pathExists do return (.error (eNotFound, s!"no such manifest {manS}", .null))
  let recJ ← match ← readRecord "render" runDir with
    | .ok j => pure j
    | .error e => return (.error (eRejected, s!"not a render.poses run record: {e}", .null))
  let pngDir := match (recJ.get? "pngDir").bind J.getStr? with
    | some d => System.FilePath.mk d
    | none => runDir / "out"
  -- the outputs must still be the ones the run recorded
  let recorded := recordedPngs recJ
  let mut changed : Array String := #[]
  for (n, h) in recorded do
    let f := pngDir / n
    if !(← f.pathExists) then changed := changed.push s!"{n} (missing)"
    else if (← sha256File f) != h then changed := changed.push s!"{n} (changed since the run)"
  unless changed.isEmpty do
    return (.error (eRejected, s!"the run's outputs no longer match its record: {", ".intercalate changed.toList}", .null))
  let entries := parseManifest (← IO.FS.readFile manS)
  let pngs := (entries.filter (·.1 == "png")).map (·.2)
  let others := (entries.filter (·.1 != "png")).map (·.2)
  let goldenFile ← match p.get? "env" with
    | some (.str f) => do
      match ← readJsonFile (System.FilePath.mk f) with
      | some j => pure j
      | none => return (.error (eParams, s!"env file {f} missing or not JSON", .null))
    | _ => pure (.obj [])
  let golden := mergeEnv (manifestEnv others) (match goldenFile with | .obj kvs => kvs | _ => [])
  let runEnv : J := (recJ.get? "environment").getD .null
  let checks ← checkFiles pngDir pngs
  let equal := (checks.filter (·.status == "equal")).length
  let different := (checks.filter (·.status == "different")).length
  let missing := (checks.filter (·.status == "missing")).length
  let results := checks.map fun c =>
    if c.status == "missing" then J.obj [("pose", .str c.name), ("status", .str "missing"), ("expected", .str c.expected)]
    else J.obj [("pose", .str c.name), ("status", .str c.status), ("expected", .str c.expected),
                ("actual", .str (c.actual.getD ""))]
  let diffs := envDiffs golden runEnv
  let unpinned := unpinnedFields golden
  let subject ← subjectOf repo recJ
  let subjectRefused := match subject with | .error _ => true | .ok _ => false
  let subjectJ := match subject with
    | .ok j => j
    | .error e => .obj [("refused", .str e)]
  let (verdict, code) := verdictOf (equal + different) different missing (!diffs.isEmpty) (!unpinned.isEmpty) subjectRefused
  -- why the verdict is not identical or different, one line per cause
  let reasons : List String :=
    (match subject with | .error e => [s!"subject: {e}"] | .ok _ => []) ++
    (if diffs.isEmpty then [] else
      [s!"environment differs: {", ".intercalate (diffs.map fun d => (d.get? "field").bind J.getStr? |>.getD "?")}"]) ++
    (if unpinned.isEmpty then [] else [s!"unpinned golden fields: {", ".intercalate unpinned}"]) ++
    (if equal + different == 0 then ["nothing compared"] else []) ++
    (if missing > 0 then [s!"{missing} pose(s) missing"] else [])
  pure (.ok (.obj [("verdict", .str verdict), ("exitCode", .num code),
    ("run", .str runDir.toString),
    ("equal", .num equal), ("different", .num different), ("missing", .num missing),
    ("complete", .bool (missing == 0 && !pngs.isEmpty)),
    ("subject", subjectJ),
    ("reasons", .arr (reasons.map J.str)),
    ("unpinnedGoldenFields", .arr (unpinned.map J.str)),
    ("environmentDifferences", .arr diffs),
    ("poses", .arr results)]))

/-! ## render.sheet -/

def renderSheet (p : J) : IOR := do
  let dirS := optStr p "dir" ""
  if dirS.isEmpty then return (.error (eParams, "params: dir (optional: out, script)", .null))
  let dir := System.FilePath.mk dirS
  let out := match p.get? "out" with | some (.str o) => System.FilePath.mk o | _ => dir / ".." / "sheet.png"
  let script := optStr p "script" "C:\\dev\\rho\\tools\\nemora_render\\contact_sheet.py"
  Harness.contactSheet (System.FilePath.mk script) dir out

/-! ## Registration -/

def descriptions : List (String × String) :=
  [("render.poses", "Render camera poses with a renderer executable inside the OS sandbox, via the GPU lock. Params: exe, world, spv, ncam, scene, telemetry (false; true passes --telemetry to the program and stores the trace, a report and a Chrome/Perfetto JSON in the run directory: telemetry-report.txt, telemetry.chrome.json, serve/telemetry.ntel; telemetryHz 1000 is the sampling rate), mode (\"serve\" default: the render server, one request, every pose starts at frame 0, as golden-1 was captured; or \"stills\": --stills, whose frame counter keeps counting across poses), size (1600x900), warmup (60), stage [dll paths], lightRt (an absolute file path: the baked light transfer, read once by the program through --light-rt, with read authority for that file only; omitted: no flag, no grant, unchanged command line; its sha256 is recorded as lightRtSha256 in env.json), memoryBytes (16 GiB), cpuMs, timeoutMin (30), out (fresh run dir; default out/render/<n>, never reused), gpuLock (true), launcher, requireNoemaBuilt (true: the executable needs a provenance record <exe>.provenance.json naming Noema as its builder and not a known nyn-built hash). The launcher and the supervisor must be the files pinned in plugins/nyn/pins/render.json. Returns PNG sha256s, the environment record (exe, spv, world listing, scene and camera, DLLs, GPU, driver files), sandbox flags and the log path. Writes the sealed record result.json (with env.json) in the run directory."),
   ("render.compare", "Compare the PNGs of a render.poses run with a golden manifest (lines '<sha256> *name', section '## png'). Params: run (the run directory returned by render.poses), manifest, env (optional golden environment JSON; a golden field that is absent or null is unpinned). The hashes and the environment come only from the run's sealed record; a directory that is not a run record (for example copied golden PNGs) is refused, and so is a run whose PNGs changed since it was recorded. Verdict identical | different | proved-nothing (an environment difference, an unpinned golden field, a subject without accepted Noema provenance, a missing pose or nothing compared); the reasons are listed; exitCode 0 | 1 | 2. The golden fixes the environment; the run's executable is the subject: it must be the recorded file and carry <exe>.provenance.json naming Noema and its hash. CPU only."),
   ("render.sheet", "Contact sheet of a directory of renders by running contact_sheet.py. Params: dir, out (default <dir>/../sheet.png), script."),
   ("render.environment", "The environment record of given inputs without a run (the record render.poses writes). Params: exe, world, spv, ncam, scene, stage [dll paths], size, warmup, lightRt (as render.poses). CPU only.")]

/-- The render methods, as shell methods, for the given repository root. -/
def methods (repo : System.FilePath) :
    List (String × String × (Server → J → IO (Except (Int × String × J) J))) :=
  descriptions.map fun (n, d) =>
    (n, d, fun sv j => if n == "render.poses" then renderPoses repo sv j
                       else if n == "render.compare" then renderCompare repo j
                       else if n == "render.environment" then renderEnvironment j else renderSheet j)

end NynPlugin.Render
