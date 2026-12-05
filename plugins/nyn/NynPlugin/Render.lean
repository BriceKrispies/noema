import NoemaShell.ExecMethods
import NoemaShell.Harness
/-!
# Render harness of the nyn plugin: `render.poses`, `render.compare`, `render.sheet`

The nemora renderer's golden check, built on `NoemaShell.Harness` (the general part: sandboxed
runs of a pinned executable, file checks against a manifest, the contact sheet).  This module holds
what is specific to nyn's renderer:

* the arguments of `nemora_render` (`<world> <spv> --path ... --scene-file ... --stills ...`) and
  of its render server (`scripts/render-serve.ps1` under `plugins/nyn/scripts`, the `--serve`
  protocol with its `req-N.txt` / `req-N.result` files and its answer lines `status`, `pose`);
* the environment record of a run (the executable, the shader directory, the world listing, the
  scene and camera, the runtime DLLs, GPU and driver);
* the golden manifest's sections (`## png`, `## exe and spv`) and the golden environment JSON, and
  the verdict rule (`identical` only when the recorded environment agrees with the golden's).

Method names are kept as they were before the split (`render.poses`, `render.compare`,
`render.sheet`); they are registered by `NynPlugin.plugin`, not by the core `noema` shell.
-/
namespace NynPlugin.Render
open Noema Noema.Json Noema.Api NoemaShell NoemaShell.Exec NoemaShell.Harness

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

/-! ## Environment record -/

/-- The environment of a run: what the golden records, as the run saw it. -/
def envRecord (exe world spv ncam scene : System.FilePath) (stage : List System.FilePath)
    (size : String) (warmup : Nat) : IO J := do
  let (worldHash, worldCount) ← listingDigest world
  let spvs ← fileDigests "spv" spv
  let mut dlls := #[]
  for d in stage do
    dlls := dlls.push (J.obj [("name", .str (d.fileName.getD "")), ("sha256", .str (← sha256File d))])
  pure (.obj [("exeSha256", .str (← sha256File exe)), ("spvFiles", .obj (spvs.map fun (n, h) => (n, J.str h))),
              ("spvFileCount", .num spvs.length), ("worldFiles", .str worldHash), ("worldFileCount", .num worldCount),
              ("sceneSha256", .str (← sha256File scene)), ("ncamSha256", .str (← sha256File ncam)),
              ("stage", .arr dlls.toList), ("size", .str size), ("warmup", .num warmup),
              ("gpus", .arr ((← gpuInfo).map .str))])

/-! ## render.poses -/

def renderPoses (repo : System.FilePath) (_sv : Server) (p : J) : IOR := ExceptT.run do
  let exe ← argPath p "exe"
  let world ← argPath p "world"
  let spv ← argPath p "spv"
  let ncam ← argPath p "ncam"
  let scene ← argPath p "scene"
  let stage ← stageArgs p
  let size := optStr p "size" "1600x900"
  let warmup := optNat p "warmup" 60
  let mem := optNat p "memoryBytes" 17179869184
  let cpuMs := optNat p "cpuMs" 600000
  let timeoutMin := optNat p "timeoutMin" 30
  let useLock := optBool p "gpuLock" true
  let mode := optStr p "mode" "serve"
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
  let explicitOut : Option System.FilePath := match p.get? "out" with
    | some (.str o) => some (System.FilePath.mk o)
    | _ => none
  let cfg : Harness.Config := {
    name := "render", repo, out := explicitOut,
    launcher, exe, readGrants := [world, spv], inputs := [(ncamName, ncam), (sceneName, scene)], stage,
    memBytes := mem, cpuMs, timeoutMin, gpuLock := useLock, mode,
    answerPrefixes := ["status ", "pose ", "runs ", "request_s "],
    answerOk := fun answer => answer.any (·.startsWith "status ok"),
    environment := envRecord exe world spv ncam scene stage size warmup,
    driver := fun lay =>
      if mode == "serve" then
        .supervisor (["-File", supervisor.toString, "-Run", lay.run.toString, "-Launcher", launcher.toString,
          "-Exe", exe.toString, "-World", world.toString, "-Spv", spv.toString,
          "-Ncam", (lay.inDir / ncamName).toString, "-Scene", (lay.inDir / sceneName).toString,
          "-Size", size, "-Warmup", toString warmup,
          "-Stage", ";".intercalate (stage.map (·.toString)), "-MemBytes", toString mem, "-CpuMs", toString cpuMs,
          "-TimeoutMin", toString timeoutMin] ++ (if useLock then [] else ["-NoLock"]))
      else
        .oneShot [world.toString, spv.toString, "--path", (lay.inDir / ncamName).toString,
          "--scene-file", (lay.inDir / sceneName).toString, "--size", size, "--stills",
          "--warmup", toString warmup, "--ticks", "1000000000", "--out-dir", lay.outDir.toString],
    nextMethods := ["render.compare", "render.sheet"] }
  ExceptT.mk (Harness.run cfg)

/-! ## render.compare -/

def readJsonFile (p : System.FilePath) : IO (Option J) := do
  if ← p.pathExists then
    match parse (← IO.FS.readFile p) with
    | .ok j => pure (some j)
    | .error _ => pure none
  else pure none

/-- Environment fields compared when the golden records them. -/
def envKeys : List String := ["exeSha256", "worldFiles", "sceneSha256", "stage", "size", "warmup", "gpus"]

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

/-- Differences between the golden's environment and the run's. `null` in the golden means not recorded. -/
def envDiffs (golden run : J) : List J :=
  (match golden.get? "spvFiles" with
   | some g => match run.get? "spvFiles" with
     | some r => spvDiff g r
     | none => [J.obj [("field", .str "spvFiles"), ("run", .str "not recorded by the run (pass spv to render.compare)")]]
   | none => []) ++
  envKeys.filterMap fun k =>
    match golden.get? k with
    | none | some .null => none
    | some g =>
      match run.get? k with
      | some r => if r.render == g.render then none else some (.obj [("field", .str k), ("golden", g), ("run", r)])
      | none => some (.obj [("field", .str k), ("golden", g), ("run", .str "not recorded by the run")])

/-- The golden's environment as far as the manifest records it (the `## exe and spv` section). -/
def manifestEnv (others : List ManifestEntry) : List (String × J) :=
  let exe := others.find? (·.name == "nemora_render.exe")
  let spv := others.filter (·.name.startsWith "spv/")
  (match exe with | some e => [("exeSha256", .str e.hash)] | none => []) ++
  (if spv.isEmpty then [] else [("spvFiles", J.obj (spv.map fun e => (e.name, J.str e.hash)))])

def mergeEnv (a b : List (String × J)) : J :=
  .obj (a ++ b.filter fun (k, _) => !a.any (·.1 == k))

/-- `identical` needs at least one comparison and no environment difference; `proved-nothing` when the
environment differs or nothing was compared. -/
def verdictOf (compared different : Nat) (envMismatch : Bool) : String × Nat :=
  if envMismatch || compared == 0 then ("proved-nothing", 2)
  else if different > 0 then ("different", 1) else ("identical", 0)

def renderCompare (p : J) : IOR := do
  let dirS := optStr p "dir" ""
  let manS := optStr p "manifest" ""
  if dirS.isEmpty || manS.isEmpty then return (.error (eParams, "params: dir, manifest (optional: env, spv, exe)", .null))
  let dir := System.FilePath.mk dirS
  unless ← dir.pathExists do return (.error (eNotFound, s!"no such directory {dirS}", .null))
  unless ← (System.FilePath.mk manS).pathExists do return (.error (eNotFound, s!"no such manifest {manS}", .null))
  let entries := parseManifest (← IO.FS.readFile manS)
  let pngs := (entries.filter (·.1 == "png")).map (·.2)
  let others := (entries.filter (·.1 != "png")).map (·.2)
  let goldenFile ← match p.get? "env" with
    | some (.str f) => do
      match ← readJsonFile f with
      | some j => pure j
      | none => return (.error (eParams, s!"env file {f} missing or not JSON", .null))
    | _ => pure (.obj [])
  let golden := mergeEnv (manifestEnv others) (match goldenFile with | .obj kvs => kvs | _ => [])
  let runEnv? ← do
    match ← readJsonFile (dir / "env.json") with
    | some j => pure (some j)
    | none => readJsonFile (dir / ".." / "env.json")
  -- Live check of files the run's record lacks or that the caller wants rechecked: `spv` (directory), `exe`.
  let mut live : List (String × J) := []
  if let some (.str sp) := p.get? "spv" then
    live := live ++ [("spvFiles", J.obj ((← fileDigests "spv" (System.FilePath.mk sp)).map fun (n, h) => (n, J.str h)))]
  if let some (.str ex) := p.get? "exe" then live := live ++ [("exeSha256", J.str (← sha256File (System.FilePath.mk ex)))]
  let runEnv? : Option J :=
    if live.isEmpty then runEnv?
    else some (mergeEnv live (match runEnv? with | some (.obj kvs) => kvs | _ => []))
  let checks ← checkFiles dir pngs
  let equal := (checks.filter (·.status == "equal")).length
  let different := (checks.filter (·.status == "different")).length
  let missing := (checks.filter (·.status == "missing")).length
  let results := checks.map fun c =>
    if c.status == "missing" then J.obj [("pose", .str c.name), ("status", .str "missing"), ("expected", .str c.expected)]
    else J.obj [("pose", .str c.name), ("status", .str c.status), ("expected", .str c.expected),
                ("actual", .str (c.actual.getD ""))]
  let diffs := match runEnv? with | some r => envDiffs golden r | none => []
  let (verdict, code) := verdictOf (equal + different) different (!diffs.isEmpty)
  pure (.ok (.obj [("verdict", .str verdict), ("exitCode", .num code),
    ("equal", .num equal), ("different", .num different), ("missing", .num missing),
    ("complete", .bool (missing == 0 && !pngs.isEmpty)),
    ("environmentChecked", .bool runEnv?.isSome),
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
  [("render.poses", "Render camera poses with a renderer executable inside the OS sandbox, via the GPU lock. Params: exe, world, spv, ncam, scene, mode (\"serve\" default: the render server, one request, every pose starts at frame 0, as golden-1 was captured; or \"stills\": --stills, whose frame counter keeps counting across poses), size (1600x900), warmup (60), stage [dll paths], memoryBytes (16 GiB), cpuMs, timeoutMin (30), out (fresh run dir; default out/render/<n>, never reused), gpuLock (true), launcher. Grants: read world, spv, copied inputs; write the output directory. Returns PNG sha256s, the environment record (exe, spv, world listing, scene, ncam, DLLs, GPU, driver), sandbox flags and the log path. Writes env.json and result.json in the run directory."),
   ("render.compare", "Compare rendered PNGs with a golden manifest (lines '<sha256> *name', section '## png'). Params: dir (pngDir of a run), manifest, env (optional golden environment JSON), spv and exe (optional: hash the shader directory per file / the executable now instead of trusting the run's env.json). Shader files are compared one by one against the manifest's spv/ lines (mismatch, missing, extra), the executable by its line. Verdict identical | different | proved-nothing (environment differs from the golden's, or nothing to compare); exitCode 0 | 1 | 2. CPU only."),
   ("render.sheet", "Contact sheet of a directory of renders by running contact_sheet.py. Params: dir, out (default <dir>/../sheet.png), script.")]

/-- The render methods, as shell methods, for the given repository root. -/
def methods (repo : System.FilePath) :
    List (String × String × (Server → J → IO (Except (Int × String × J) J))) :=
  descriptions.map fun (n, d) =>
    (n, d, fun sv j => if n == "render.poses" then renderPoses repo sv j
                       else if n == "render.compare" then renderCompare j else renderSheet j)

end NynPlugin.Render
