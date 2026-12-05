import Noema
import NoemaShell.Sandbox
import NoemaShell.ExecMethods
/-!
# Render harness: sandboxed GPU renders, compared byte for byte with a golden manifest

Shell-provided API methods `render.poses`, `render.compare`, `render.sheet`.

Design.
* `render.poses` never runs the renderer in this process.  It builds one command line for
  `noema-sandbox-demo.exe` (a thin driver over `Sandbox.launch`: AppContainer, Job Object, no
  network, exact grants) and runs it through the machine-wide GPU lock wrapper
  (`C:\dev\gpu-lock\gpu-run.ps1`) so the lock semantics (queueing, the heavy turnstile, the
  timeout that kills the whole tree) are exactly those every other GPU job has.  `gpuLock:false`
  runs the same sandbox driver directly (still sandboxed, but not queued).
* Grants are exactly: read on the world directory, the spv directory and a fresh inputs
  directory (a copy of the `.ncam` and the scene), write on a fresh output directory.  Pinned
  runtime DLLs are staged next to the staged executable (`--stage`), never granted.
* The run directory is always fresh (`out/render/<n>`, or `out` when given and absent): an
  existing directory is never reused, so stale PNGs cannot pass for a result.
* `render.compare` hashes every PNG with the pure `Noema.Hash.sha256` and compares with the
  manifest.  A verdict of `identical` additionally requires that the recorded environment of
  the run (executable, shaders, world, size, warmup, GPU, driver, staged DLLs) agrees with the
  golden's wherever the golden records a value; otherwise the verdict is `proved-nothing`.
-/
namespace NoemaShell.Render
open Noema Noema.Json Noema.Api NoemaShell.Exec

/-! ## Hashing and files -/

def hexOf (bs : ByteArray) : String := Canon.toHex bs.data.toList

def sha256Bytes (b : ByteArray) : String := hexOf (Hash.sha256 b)

def isHex64 (s : String) : Bool := s.length == 64 && s.all fun c => c.isDigit || ('a' ≤ c && c ≤ 'f')

def sha256Text (s : String) : String := sha256Bytes s.toUTF8

/-- SHA-256 of a file with Windows `certutil`.  The pure `Noema.Hash.sha256` is exact but its
inner loop indexes `ByteArray.data` (an array copy per access), so a 5 MB PNG took minutes;
it is kept for the small texts hashed here. -/
def sha256File (p : System.FilePath) : IO String := do
  let o ← IO.Process.output { cmd := "certutil", args := #["-hashfile", p.toString, "SHA256"] }
  let h := ((o.stdout.splitOn "\n").getD 1 "").toList.filter (fun c => c.isAlphanum)
  let s := String.ofList (h.map Char.toLower)
  if o.exitCode == 0 && isHex64 s then pure s
  else throw (IO.userError s!"certutil failed for {p}: {o.stderr.trimAscii} {o.stdout.trimAscii}")

def slashes (s : String) : String := s.map fun c => if c == '\\' then '/' else c

/-- `f` relative to `root`, with forward slashes. -/
def relPath (root f : System.FilePath) : String :=
  let r := slashes root.toString
  let s := slashes f.toString
  let t := if s.startsWith r then (s.drop r.length).toString else s
  (t.dropWhile (· == '/')).toString

/-- Every regular file below `root`. -/
def filesBelow (root : System.FilePath) : IO (List System.FilePath) := do
  let all ← System.FilePath.walkDir root
  let mut out := #[]
  for p in all do
    unless (← p.isDir) do out := out.push p
  pure out.toList

def sortStrings (xs : List String) : List String := (xs.toArray.qsort (· < ·)).toList

/-- Characters that would be reinterpreted by `cmd.exe` or split an argument. -/
def safeArg (s : String) : Bool :=
  !s.isEmpty && !s.any fun c => c == ' ' || c == '"' || c == '&' || c == '|' || c == '<' || c == '>' ||
    c == '^' || c == '%' || c == '\n' || c == '\r' || c == '\t' || c == '(' || c == ')'

def backslashes (s : String) : String := s.map fun c => if c == '/' then '\\' else c

/-! ## Manifest -/

structure ManifestEntry where
  hash : String
  name : String
  deriving Repr

structure Manifest where
  pngs : List ManifestEntry := []
  others : List ManifestEntry := []
  deriving Repr

/-- Parse `<sha256> *<name>` lines; the section `## png` lists the images, any other section
is "other" (executable, shaders). -/
def parseManifest (txt : String) : Manifest := Id.run do
  let mut sec := ""
  let mut m : Manifest := {}
  for raw in txt.splitOn "\n" do
    let line := raw.trimAscii.toString
    if line.startsWith "## " then sec := (line.drop 3).toString
    else
      match line.splitOn " *" with
      | [h, n] =>
        if isHex64 h then
          let e : ManifestEntry := ⟨h, n⟩
          if sec == "png" then m := { m with pngs := m.pngs ++ [e] }
          else m := { m with others := m.others ++ [e] }
      | _ => pure ()
  pure m

/-- Aggregate of a list of `(relative name, sha256)`: SHA-256 over the sorted lines `<sha> *<name>\n`. -/
def aggregate (es : List (String × String)) : String :=
  sha256Text (String.join ((sortStrings (es.map fun (n, h) => s!"{h} *{n}\n"))))

/-- The golden's environment as far as the manifest records it. -/
def manifestEnv (m : Manifest) : List (String × J) :=
  let exe := m.others.find? (·.name == "nemora_render.exe")
  let spv := m.others.filter (·.name.startsWith "spv/")
  (match exe with | some e => [("exeSha256", .str e.hash)] | none => []) ++
  (if spv.isEmpty then [] else [("spvFiles", J.obj (spv.map fun e => (e.name, J.str e.hash)))])

/-! ## Environment record -/

def runPwsh (args : Array String) (cwd : Option System.FilePath := none) : IO IO.Process.Output :=
  IO.Process.output { cmd := "pwsh", args := #["-NoProfile", "-NonInteractive"] ++ args, cwd }

/-- `Name|DriverVersion` of every video controller. -/
def gpuInfo : IO (List String) := do
  let o ← runPwsh #["-Command",
    "Get-CimInstance Win32_VideoController | ForEach-Object { $_.Name + '|' + $_.DriverVersion }"]
  if o.exitCode != 0 then pure [s!"unavailable: {o.stderr.trimAscii}"]
  else pure (sortStrings ((o.stdout.splitOn "\n").filterMap fun l =>
    let t := l.trimAscii.toString; if t.isEmpty then none else some t))

def dirListingHash (root : System.FilePath) : IO (String × Nat) := do
  let fs ← filesBelow root
  let mut lines := #[]
  for f in fs do
    let md ← f.metadata
    lines := lines.push s!"{relPath root f} {md.byteSize}\n"
  pure (sha256Text (String.join (sortStrings lines.toList)), fs.length)

def spvList (spv : System.FilePath) : IO (List (String × String)) := do
  let fs ← filesBelow spv
  let mut out := #[]
  for f in fs do
    out := out.push (s!"spv/{relPath spv f}", ← sha256File f)
  pure out.toList

structure Inputs where
  exe : System.FilePath
  world : System.FilePath
  spv : System.FilePath
  ncam : System.FilePath
  scene : System.FilePath
  stage : List System.FilePath
  size : String
  warmup : Nat

def envRecord (i : Inputs) : IO J := do
  let (worldHash, worldCount) ← dirListingHash i.world
  let spv ← spvList i.spv
  let mut dlls := #[]
  for d in i.stage do
    dlls := dlls.push (J.obj [("name", .str (d.fileName.getD "")), ("sha256", .str (← sha256File d))])
  pure (.obj [("exeSha256", .str (← sha256File i.exe)), ("spvFiles", .obj (spv.map fun (n, h) => (n, J.str h))),
              ("spvFileCount", .num spv.length), ("worldFiles", .str worldHash), ("worldFileCount", .num worldCount),
              ("sceneSha256", .str (← sha256File i.scene)), ("ncamSha256", .str (← sha256File i.ncam)),
              ("stage", .arr dlls.toList), ("size", .str i.size), ("warmup", .num i.warmup),
              ("gpus", .arr ((← gpuInfo).map .str))])

/-! ## render.poses -/

def optStr (p : J) (k d : String) : String := match p.get? k with | some (.str s) => s | _ => d
def optNat (p : J) (k : String) (d : Nat) : Nat := match p.get? k with | some j => j.getNat?.getD d | none => d
def optBool (p : J) (k : String) (d : Bool) : Bool := match p.get? k with | some (.bool b) => b | _ => d

def reqPath (p : J) (k : String) : IO (Except String System.FilePath) := do
  match (p.get? k).bind J.getStr? with
  | none => pure (.error s!"missing string field '{k}'")
  | some s =>
    try
      let r ← IO.FS.realPath s
      if safeArg r.toString then pure (.ok r) else pure (.error s!"'{k}': path contains characters not allowed on the sandbox command line")
    catch _ => pure (.error s!"'{k}': '{s}' does not exist")

/-- The first `out/render/<n>` that does not exist yet, created. -/
def freshRunDir (repo : System.FilePath) : IO System.FilePath := do
  let base := repo / "out" / "render"
  IO.FS.createDirAll base
  let rec go : Nat → Nat → IO System.FilePath
    | 0, _ => throw (IO.userError "no free run directory")
    | fuel + 1, n => do
      let d := base / toString n
      if ← d.pathExists then go fuel (n + 1) else do IO.FS.createDir d; pure d
  go 100000 0

/-- Sandbox driver result line: `EXIT <code> timedOut=.. mem=.. cpu=..`. -/
def parseExitLine (txt : String) : Option J :=
  match (txt.splitOn "\n").find? (·.startsWith "EXIT ") with
  | none => none
  | some l =>
    match (l.trimAscii.toString).splitOn " " with
    | [_, c, t, m, u] =>
      let v := fun (s : String) => (s.splitOn "=").getD 1 "" == "true"
      some (.obj [("exitCode", .num (c.toNat?.getD 0)), ("timedOut", .bool (v t)), ("memoryLimitHit", .bool (v m)),
                  ("cpuLimitHit", .bool (v u))])
    | _ => none

def pngsOf (dir : System.FilePath) : IO (List (String × String × Nat)) := do
  let fs ← filesBelow dir
  let names := sortStrings ((fs.filter (·.extension == some "png")).map (relPath dir))
  let mut out := #[]
  for n in names do
    let md ← (dir / n).metadata
    out := out.push (n, ← sha256File (dir / n), md.byteSize.toNat)
  pure out.toList

def renderPoses (repo : System.FilePath) (_sv : Server) (p : J) : IOR := do
  let rp := fun k => reqPath p k
  let r ← do
    let exe ← rp "exe"; let world ← rp "world"; let spv ← rp "spv"; let ncam ← rp "ncam"; let scene ← rp "scene"
    pure (do pure (← exe, ← world, ← spv, ← ncam, ← scene) : Except String _)
  match r with
  | .error e => failJ eParams e
  | .ok (exe, world, spv, ncam, scene) =>
  let mut stage := #[]
  for j in (match p.get? "stage" with | some (.arr xs) => xs | _ => []) do
    match j with
    | .str s =>
      match ← reqPath (.obj [("stage", .str s)]) "stage" with
      | .ok d => stage := stage.push d
      | .error e => return (.error (eParams, e, .null))
    | _ => return (.error (eParams, "stage entries must be strings", .null))
  let size := optStr p "size" "1600x900"
  let warmup := optNat p "warmup" 60
  let mem := optNat p "memoryBytes" 17179869184
  let cpuMs := optNat p "cpuMs" 600000
  let timeoutMin := optNat p "timeoutMin" 30
  let useLock := optBool p "gpuLock" true
  let mode := optStr p "mode" "serve"
  unless mode == "serve" || mode == "stills" do return (.error (eParams, "mode must be \"serve\" or \"stills\"", .null))
  let launcher := match p.get? "launcher" with
    | some (.str s) => System.FilePath.mk s
    | _ => repo / ".lake" / "build" / "bin" / "noema-sandbox-demo.exe"
  unless (size.all fun c => c.isDigit || c == 'x') do return (.error (eParams, "size must look like 1600x900", .null))
  unless ← launcher.pathExists do
    return (.error (eRejected, s!"sandbox driver {launcher} not built (lake build noema-sandbox-demo)", .null))
  let ncamName := ncam.fileName.getD "poses.ncam"
  let sceneName := scene.fileName.getD "scene.scene"
  if ncamName == sceneName then return (.error (eParams, "ncam and scene must have different file names", .null))
  -- fresh run directory
  let run ← match p.get? "out" with
    | some (.str o) =>
      let d := System.FilePath.mk o
      if ← d.pathExists then return (.error (eRejected, s!"out '{o}' already exists; a run directory is never reused", .null))
      IO.FS.createDirAll d
      IO.FS.realPath d
    | _ => do freshRunDir repo >>= IO.FS.realPath
  unless safeArg run.toString do return (.error (eParams, "run directory path contains characters not allowed on the command line", .null))
  let inDir := run / "in"
  let outDir := run / "out"
  IO.FS.createDirAll inDir
  IO.FS.createDirAll outDir
  IO.FS.writeBinFile (inDir / ncamName) (← IO.FS.readBinFile ncam)
  IO.FS.writeBinFile (inDir / sceneName) (← IO.FS.readBinFile scene)
  let inputs : Inputs := { exe, world, spv, ncam, scene, stage := stage.toList, size, warmup }
  let env ← envRecord inputs
  IO.FS.writeFile (run / "env.json") env.render
  let stageArgs := String.join (stage.toList.map fun d => s!" --stage {d}")
  let wallMs := (timeoutMin * 60000) - 30000
  let sbx := s!"{launcher} {exe} --grant-r {world} --grant-r {spv} --grant-r {inDir} --grant-w {outDir}{stageArgs} --mem {mem} --cpu {cpuMs} --wall {wallMs} -- {world} {spv} --path {inDir / ncamName} --scene-file {inDir / sceneName} --size {size} --stills --warmup {warmup} --ticks 1000000000 --out-dir {outDir}"
  let log := run / "render.log"
  let supervisor := match p.get? "supervisor" with
    | some (.str x) => System.FilePath.mk x
    | _ => repo / "scripts" / "render-serve.ps1"
  let serveArgs : Array String :=
    #["-File", supervisor.toString, "-Run", run.toString, "-Launcher", launcher.toString, "-Exe", exe.toString,
      "-World", world.toString, "-Spv", spv.toString, "-Ncam", (inDir / ncamName).toString,
      "-Scene", (inDir / sceneName).toString, "-Size", size, "-Warmup", toString warmup,
      "-Stage", ";".intercalate (stage.toList.map (·.toString)), "-MemBytes", toString mem, "-CpuMs", toString cpuMs,
      "-TimeoutMin", toString timeoutMin] ++ (if useLock then #[] else #["-NoLock"])
  if mode == "serve" && !(← supervisor.pathExists) then
    return (.error (eRejected, s!"supervisor script {supervisor} not found", .null))
  let (code, text) ← do
    if mode == "serve" then
      -- the supervisor takes the GPU lock itself (the server lives across the whole request)
      let o ← runPwsh serveArgs (some run)
      IO.FS.writeFile log (o.stdout ++ o.stderr)
      pure (o.exitCode.toNat, o.stdout ++ o.stderr)
    else if useLock then
      let o ← runPwsh #["-File", "C:\\dev\\gpu-lock\\gpu-run.ps1", "-Cwd", run.toString, "-Log", log.toString, "-Run", sbx,
                         "-TimeoutMin", toString timeoutMin] (some run)
      let t ← if ← log.pathExists then IO.FS.readFile log else pure ""
      pure (o.exitCode.toNat, t)
    else
      let o ← IO.Process.output { cmd := launcher.toString, args := (sbx.splitOn " ").toArray.extract 1 100000, cwd := some run }
      IO.FS.writeFile log (o.stdout ++ o.stderr)
      pure (o.exitCode.toNat, o.stdout ++ o.stderr)
  let answer := (text.splitOn "\n").filter fun l => l.startsWith "status " || l.startsWith "pose " || l.startsWith "runs " || l.startsWith "request_s "
  let shutdown : String :=
    match (text.splitOn "
").find? (·.startsWith "SHUTDOWN ") with
    | some l => (l.drop 9).toString.trimAscii.toString
    | none => if (parseExitLine text).isSome then "clean" else "unknown"
  let killedAfterQuit := shutdown == "killed-after-quit"
  let sandbox := (parseExitLine text).getD (if killedAfterQuit then .obj [("exitCode", .null), ("killedAfterQuit", .bool true)] else .null)
  let answerOk := answer.any (·.startsWith "status ok")
  let exitOk := match (sandbox.get? "exitCode") with | some (.num 0) => true | _ => false
  let pngs ← pngsOf outDir
  let result : J := .obj [
    ("runDir", .str run.toString), ("pngDir", .str outDir.toString), ("log", .str log.toString),
    ("envFile", .str (run / "env.json").toString),
    ("mode", .str mode), ("commandLine", .str (if mode == "serve" then " ".intercalate ("pwsh" :: "-NoProfile" :: serveArgs.toList) else sbx)),
    ("gpuLock", .bool useLock), ("serverAnswer", .arr (answer.map (fun l => J.str l.trimAscii.toString))),
    ("wrapperExitCode", .num code), ("sandbox", sandbox),
    ("shutdown", .str shutdown), ("killedAfterQuit", .bool killedAfterQuit),
    ("answerOk", .bool (if mode == "serve" then answerOk else code == 0)),
    ("complete", .bool ((if mode == "serve" then answerOk else code == 0) && !pngs.isEmpty)),
    ("ok", .bool ((if mode == "serve" then answerOk && (shutdown == "clean" || shutdown == "pipe-closed") else code == 0) && exitOk && !pngs.isEmpty)),
    ("pngs", .arr (pngs.map fun (n, h, b) => .obj [("name", .str n), ("sha256", .str h), ("bytes", .num b)])),
    ("environment", env),
    ("next", .arr [.str "render.compare", .str "render.sheet"])]
  IO.FS.writeFile (run / "result.json") result.render
  pure (.ok result)

/-! ## render.compare -/

def readJsonFile (p : System.FilePath) : IO (Option J) := do
  if ← p.pathExists then
    match parse (← IO.FS.readFile p) with
    | .ok j => pure (some j)
    | .error _ => pure none
  else pure none

/-- Environment fields compared when the golden records them. -/
def envKeys : List String := ["exeSha256", "worldFiles", "sceneSha256", "stage", "size", "warmup", "gpus"]

/-- Fields the golden records that the run does not match (`null` in the golden means not recorded). -/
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

def mergeEnv (a b : List (String × J)) : J :=
  .obj (a ++ b.filter fun (k, _) => !a.any (·.1 == k))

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
  let m := parseManifest (← IO.FS.readFile manS)
  let goldenFile ← match p.get? "env" with
    | some (.str f) => do
      match ← readJsonFile f with
      | some j => pure j
      | none => return (.error (eParams, s!"env file {f} missing or not JSON", .null))
    | _ => pure (.obj [])
  let golden := mergeEnv (manifestEnv m) (match goldenFile with | .obj kvs => kvs | _ => [])
  let runEnv? ← do
    match ← readJsonFile (dir / "env.json") with
    | some j => pure (some j)
    | none => readJsonFile (dir / ".." / "env.json")
  -- Live check of files the run's record lacks or that the caller wants rechecked: `spv` (directory), `exe`.
  let mut live : List (String × J) := []
  if let some (.str sp) := p.get? "spv" then
    live := live ++ [("spvFiles", J.obj ((← spvList sp).map fun (n, h) => (n, J.str h)))]
  if let some (.str ex) := p.get? "exe" then live := live ++ [("exeSha256", J.str (← sha256File ex))]
  let runEnv? : Option J :=
    if live.isEmpty then runEnv?
    else some (mergeEnv live (match runEnv? with | some (.obj kvs) => kvs | _ => []))
  let mut results := #[]
  let mut equal := 0
  let mut different := 0
  let mut missing := 0
  for e in m.pngs do
    let f := dir / e.name
    if ← f.pathExists then
      let h ← sha256File f
      if h == e.hash then equal := equal + 1 else different := different + 1
      results := results.push (J.obj [("pose", .str e.name), ("status", .str (if h == e.hash then "equal" else "different")),
                                      ("expected", .str e.hash), ("actual", .str h)])
    else
      missing := missing + 1
      results := results.push (J.obj [("pose", .str e.name), ("status", .str "missing"), ("expected", .str e.hash)])
  let diffs := match runEnv? with | some r => envDiffs golden r | none => []
  let (verdict, code) := verdictOf (equal + different) different (!diffs.isEmpty)
  pure (.ok (.obj [("verdict", .str verdict), ("exitCode", .num code),
    ("equal", .num equal), ("different", .num different), ("missing", .num missing),
    ("complete", .bool (missing == 0 && !m.pngs.isEmpty)),
    ("environmentChecked", .bool runEnv?.isSome),
    ("environmentDifferences", .arr diffs),
    ("poses", .arr results.toList)]))

/-! ## render.sheet -/

def renderSheet (p : J) : IOR := do
  let dirS := optStr p "dir" ""
  if dirS.isEmpty then return (.error (eParams, "params: dir (optional: out, script)", .null))
  let dir := System.FilePath.mk dirS
  let out := match p.get? "out" with | some (.str o) => System.FilePath.mk o | _ => dir / ".." / "sheet.png"
  let script := optStr p "script" "C:\\dev\\rho\\tools\\nemora_render\\contact_sheet.py"
  unless ← (System.FilePath.mk script).pathExists do return (.error (eNotFound, s!"no such script {script}", .null))
  let o ← IO.Process.output { cmd := "python", args := #[script, dirS, out.toString] }
  if o.exitCode != 0 then return (.error (eRejected, s!"contact_sheet.py failed: {o.stderr.trimAscii}", .null))
  pure (.ok (.obj [("path", .str out.toString), ("output", .str o.stdout.trimAscii.toString)]))

/-! ## Registration -/

def descriptions : List (String × String) :=
  [("render.poses", "Render camera poses with a renderer executable inside the OS sandbox, via the GPU lock. Params: exe, world, spv, ncam, scene, mode (\"serve\" default: the render server, one request, every pose starts at frame 0, as golden-1 was captured; or \"stills\": --stills, whose frame counter keeps counting across poses), size (1600x900), warmup (60), stage [dll paths], memoryBytes (16 GiB), cpuMs, timeoutMin (30), out (fresh run dir; default out/render/<n>, never reused), gpuLock (true), launcher. Grants: read world, spv, copied inputs; write the output directory. Returns PNG sha256s, the environment record (exe, spv, world listing, scene, ncam, DLLs, GPU, driver), sandbox flags and the log path. Writes env.json and result.json in the run directory."),
   ("render.compare", "Compare rendered PNGs with a golden manifest (lines '<sha256> *name', section '## png'). Params: dir (pngDir of a run), manifest, env (optional golden environment JSON), spv and exe (optional: hash the shader directory per file / the executable now instead of trusting the run's env.json). Shader files are compared one by one against the manifest's spv/ lines (mismatch, missing, extra), the executable by its line. Verdict identical | different | proved-nothing (environment differs from the golden's, or nothing to compare); exitCode 0 | 1 | 2. CPU only."),
   ("render.sheet", "Contact sheet of a directory of renders by running contact_sheet.py. Params: dir, out (default <dir>/../sheet.png), script.")]

def methods (repo : System.FilePath) :
    List (String × String × (Server → J → IO (Except (Int × String × J) J))) :=
  descriptions.map fun (n, d) =>
    (n, d, fun sv j => if n == "render.poses" then renderPoses repo sv j
                       else if n == "render.compare" then renderCompare j else renderSheet j)

end NoemaShell.Render
