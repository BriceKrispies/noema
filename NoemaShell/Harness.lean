import Noema
import NoemaShell.Telemetry
/-!
# Equivalence harness (imperative shell): sandboxed runs of a pinned executable, checked against a manifest

The general part of the golden-comparison machinery.  Nothing here knows what the executable
computes or what its protocol says.  A plugin supplies that as data and functions:

* a `Config`: the pinned executable, the input files copied into the run, the read grants, the
  limits, and the run's `Driver`;
* a `Driver`: either one process started under the sandbox driver (`noema-sandbox-demo`), or a
  supervisor script (PowerShell) that starts the sandbox itself and takes the GPU lock;
* the answer rules: which output lines are the answer and when the answer is good;
* the environment record, as a function returning JSON;
* the file checks: a manifest of `<sha256> *<name>` lines compared with a directory, file by file.

The core owns what every harness needs: SHA-256 of files, fresh run directories that are never
reused, the GPU lock wrapper, the `EXIT` line of the sandbox driver, the `SHUTDOWN` convention of
supervisor scripts, the result object, and the contact sheet made by a trusted script outside
the sandbox.  Plugins register their RPC methods on top (see `docs/plugins.md`).
-/
namespace NoemaShell.Harness
open Noema Noema.Json Noema.Api

/-! ## Hashing and paths -/

def hexOf (bs : ByteArray) : String := Canon.toHex bs.data.toList

def sha256Bytes (b : ByteArray) : String := hexOf (Hash.sha256 b)

def sha256Text (s : String) : String := sha256Bytes s.toUTF8

/-- Lower-case hex SHA-256 of a file, from its bytes with the pure `Noema.Hash.sha256`. -/
def sha256File (p : System.FilePath) : IO String := do
  let bytes ← IO.FS.readBinFile p
  pure (sha256Bytes bytes)

def isHex64 (s : String) : Bool := s.length == 64 && s.all fun c => c.isDigit || ('a' ≤ c && c ≤ 'f')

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

/-! ## Parameters (the JSON params of an RPC method) -/

def optStr (p : J) (k d : String) : String := match p.get? k with | some (.str s) => s | _ => d
def optNat (p : J) (k : String) (d : Nat) : Nat := match p.get? k with | some j => j.getNat?.getD d | none => d
def optBool (p : J) (k : String) (d : Bool) : Bool := match p.get? k with | some (.bool b) => b | _ => d

/-- A string parameter that names an existing file or directory, resolved to an absolute path and
checked to be safe on the command line. -/
def reqPath (p : J) (k : String) : IO (Except String System.FilePath) := do
  match (p.get? k).bind J.getStr? with
  | none => pure (.error s!"missing string field '{k}'")
  | some s =>
    try
      let r ← IO.FS.realPath s
      if safeArg r.toString then pure (.ok r) else pure (.error s!"'{k}': path contains characters not allowed on the sandbox command line")
    catch _ => pure (.error s!"'{k}': '{s}' does not exist")

/-! ## Manifests and file checks -/

structure ManifestEntry where
  hash : String
  name : String
  deriving Repr

/-- The entries of a manifest with the `## <section>` heading each sits under (`""` before any
heading), in file order.  Lines are `<sha256> *<name>`; anything else is skipped. -/
def parseManifest (txt : String) : List (String × ManifestEntry) := Id.run do
  let mut sec := ""
  let mut out : Array (String × ManifestEntry) := #[]
  for raw in txt.splitOn "\n" do
    let line := raw.trimAscii.toString
    if line.startsWith "## " then sec := (line.drop 3).toString
    else
      match line.splitOn " *" with
      | [h, n] => if isHex64 h then out := out.push (sec, ⟨h, n⟩)
      | _ => pure ()
  pure out.toList

/-- One manifest entry checked against a directory. -/
structure FileCheck where
  name : String
  expected : String
  /-- `equal`, `different` (the file's hash is `actual`) or `missing`. -/
  status : String
  actual : Option String := none

/-- Each entry checked against `dir / name`, in order. -/
def checkFiles (dir : System.FilePath) (entries : List ManifestEntry) : IO (List FileCheck) := do
  let mut out : Array FileCheck := #[]
  for e in entries do
    let f := dir / e.name
    if ← f.pathExists then
      let h ← sha256File f
      out := out.push { name := e.name, expected := e.hash, status := if h == e.hash then "equal" else "different", actual := some h }
    else out := out.push { name := e.name, expected := e.hash, status := "missing" }
  pure out.toList

/-! ## Environment and process helpers -/

def runPwsh (args : Array String) (cwd : Option System.FilePath := none) : IO IO.Process.Output :=
  IO.Process.output { cmd := "pwsh", args := #["-NoProfile", "-NonInteractive"] ++ args, cwd }

/-- `Name|DriverVersion` of every video controller, sorted. -/
def gpuInfo : IO (List String) := do
  let o ← runPwsh #["-Command",
    "Get-CimInstance Win32_VideoController | ForEach-Object { $_.Name + '|' + $_.DriverVersion }"]
  if o.exitCode != 0 then pure [s!"unavailable: {o.stderr.trimAscii}"]
  else pure (sortStrings ((o.stdout.splitOn "\n").filterMap fun l =>
    let t := l.trimAscii.toString; if t.isEmpty then none else some t))

/-- The display driver files the video controllers load (`InstalledDisplayDrivers`), sorted and without
repeats, each with the SHA-256 of its copy in `C:\Windows\System32` (`missing` if it is not there). -/
def driverFiles : IO (List (String × String)) := do
  let o ← runPwsh #["-Command",
    "Get-CimInstance Win32_VideoController | ForEach-Object { $_.InstalledDisplayDrivers }"]
  if o.exitCode != 0 then pure [("unavailable", o.stderr.trimAscii.toString)]
  else
    let names := ((o.stdout.replace "\r" "").splitOn "\n").foldl (init := ([] : List String)) fun acc l =>
      (l.splitOn ",").foldl (init := acc) fun acc2 n =>
        let t := n.trimAscii.toString
        if t.isEmpty || acc2.contains t then acc2 else t :: acc2
    let mut out : Array (String × String) := #[]
    for n in sortStrings names do
      -- InstalledDisplayDrivers gives either a full path (DriverStore) or a file name in System32
      let f : System.FilePath := if n.contains '\\' then n else s!"C:\\Windows\\System32\\{n}"
      let present ← f.pathExists
      let h ← if present then sha256File f else pure "missing"
      out := out.push (n, h)
    pure out.toList

/-- SHA-256 of the sorted listing (relative name and byte size of every file) below `root`, and the
number of files. -/
def listingDigest (root : System.FilePath) : IO (String × Nat) := do
  let fs ← filesBelow root
  let mut lines := #[]
  for f in fs do
    let md ← f.metadata
    lines := lines.push s!"{relPath root f} {md.byteSize}\n"
  pure (sha256Text (String.join (sortStrings lines.toList)), fs.length)

/-- `<pfx>/<relative path>` with the SHA-256 of every file below `root`. -/
def fileDigests (pfx : String) (root : System.FilePath) : IO (List (String × String)) := do
  let fs ← filesBelow root
  let mut out := #[]
  for f in fs do
    out := out.push (s!"{pfx}/{relPath root f}", ← sha256File f)
  pure out.toList

/-- Regular files with the given extension below `dir`, as (relative name, SHA-256, bytes), sorted by name. -/
def filesWithExt (ext : String) (dir : System.FilePath) : IO (List (String × String × Nat)) := do
  let fs ← filesBelow dir
  let names := sortStrings ((fs.filter (·.extension == some ext)).map (relPath dir))
  let mut out := #[]
  for n in names do
    let md ← (dir / n).metadata
    out := out.push (n, ← sha256File (dir / n), md.byteSize.toNat)
  pure out.toList

/-- The first `base/<n>` that does not exist yet, created.  An existing directory is never reused, so
stale outputs cannot pass for a result. -/
def freshRunDir (base : System.FilePath) : IO System.FilePath := do
  IO.FS.createDirAll base
  let rec go : Nat → Nat → IO System.FilePath
    | 0, _ => throw (IO.userError "no free run directory")
    | fuel + 1, n => do
      let d := base / toString n
      if ← d.pathExists then go fuel (n + 1) else do IO.FS.createDir d; pure d
  go 100000 0

/-- A `key=value` token's value as JSON: `true`/`false` as bools, digits as a number, anything else (such as the
`?` of a figure the job did not report) as null. -/
def tokenJ : String → J
  | "true" => .bool true
  | "false" => .bool false
  | v => match v.toNat? with
    | some n => .num n
    | none => .null

/-- The `key=value` tokens of a line, as a JSON object. -/
def kvObj (toks : List String) : J :=
  .obj (toks.filterMap fun t => match t.splitOn "=" with
    | [k, v] => some (k, tokenJ v)
    | _ => none)

/-- The sandbox driver's result line `EXIT <code> timedOut=.. mem=.. cpu=.. userMs=.. kernelMs=.. peakMemBytes=.. wallMs=..`
as `exitCode`, `timedOut`, `memoryLimitHit`, `cpuLimitHit` and the job's accounting (`userMs`, `kernelMs`,
`peakMemBytes`, `wallMs`; null where the job could not report). -/
def parseExitLine (txt : String) : Option J :=
  match (txt.splitOn "
").find? (·.startsWith "EXIT ") with
  | none => none
  | some l =>
    match (l.trimAscii.toString).splitOn " " with
    | _ :: c :: rest =>
      let kv := kvObj rest
      let g := fun (k : String) => (kv.get? k).getD .null
      some (.obj [("exitCode", .num (c.toNat?.getD 0)), ("timedOut", g "timedOut"), ("memoryLimitHit", g "mem"),
                  ("cpuLimitHit", g "cpu"), ("userMs", g "userMs"), ("kernelMs", g "kernelMs"),
                  ("peakMemBytes", g "peakMemBytes"), ("wallMs", g "wallMs")])
    | _ => none

/-- The accounting line `<tag> key=value ...` a supervisor script printed (`READY` at server ready, `KILLED` when it
ended the sandbox driver), as a JSON object. -/
def tagLine (tag txt : String) : Option J :=
  (txt.splitOn "
").find? (·.startsWith (tag ++ " ")) |>.map fun l =>
    kvObj ((l.trimAscii.toString.splitOn " ").drop 1)

/-- The `SHUTDOWN <how>` line of a supervisor script, if it printed one. -/
def shutdownLine (text : String) : Option String :=
  (text.splitOn "\n").find? (·.startsWith "SHUTDOWN ") |>.map fun l => (l.drop 9).toString.trimAscii.toString

/-! ## Runs -/

/-- Where a run's files live. -/
structure Layout where
  /-- The fresh run directory (holds `env.json`, the log and `result.json`). -/
  run : System.FilePath
  /-- Input files, copied in before the run; read-only to the executable. -/
  inDir : System.FilePath
  /-- The only directory the executable may write to. -/
  outDir : System.FilePath

/-- How the executable is started. -/
inductive Driver where
  /-- One process under the sandbox driver, through the GPU lock wrapper (when the config asks for
  it) or directly.  The list is the executable's arguments after `--`. -/
  | oneShot (tail : List String)
  /-- A supervisor script that starts the sandbox itself and takes the GPU lock.  The list is its whole
  argument list (for `pwsh`, after `-NoProfile -NonInteractive`).  The script ends its output with
  `SHUTDOWN <how>` and the sandbox driver's `EXIT` line. -/
  | supervisor (args : List String)

/-- A pinned run, as the plugin describes it. -/
structure Config where
  /-- Names the run: spans `<name>.env` and `<name>.run`, the run directory `out/<name>/<n>` and the
  log `<name>.log`. -/
  name : String
  repo : System.FilePath
  /-- An explicit run directory (must not exist yet); none means a fresh one. -/
  out : Option System.FilePath := none
  /-- The sandbox driver (`noema-sandbox-demo`). -/
  launcher : System.FilePath
  /-- The pinned executable; the driver stages it into the sandbox. -/
  exe : System.FilePath
  /-- Read-only grants beyond the input directory. -/
  readGrants : List System.FilePath := []
  /-- Input files: (name in the input directory, source file). -/
  inputs : List (String × System.FilePath) := []
  /-- Runtime libraries copied next to the staged executable; read-only, never granted. -/
  stage : List System.FilePath := []
  memBytes : Nat
  cpuMs : Nat
  timeoutMin : Nat
  /-- Queue on the machine-wide GPU lock (`gpu-run.ps1`) for a one-shot run. -/
  gpuLock : Bool
  /-- Label reported as `mode`. -/
  mode : String
  /-- Output line prefixes that make up the answer, reported as `serverAnswer`. -/
  answerPrefixes : List String := []
  /-- Whether the answer lines say the request succeeded (supervisor runs). -/
  answerOk : List String → Bool := fun _ => false
  /-- The environment record, written to `env.json`. -/
  environment : IO J
  driver : Layout → Driver
  /-- Work after the run (the report of a program's telemetry trace, WG-6472): extra fields of the sealed record. -/
  afterRun : Layout → IO (List (String × J)) := fun _ => pure []
  /-- Methods to call next, reported as `next`. -/
  nextMethods : List String := []

/-- The machine-wide GPU lock wrapper every heavy GPU job goes through. -/
def gpuLockScript : String := "C:\\dev\\gpu-lock\\gpu-run.ps1"

abbrev Failure := Int × String × J

/-! ## Sealed run records (WG-6271)

A run's `result.json` is the record a comparison reads.  It carries `producedBy` (the harness and config that
wrote it), `runDir` (the run directory, as realPath), the outputs with their SHA-256, the environment, and a
`seal`: the SHA-256 of the rendering of the record without `seal`.  `readRecord` accepts only a record whose seal,
producer and run directory all check out. -/

/-- `body` with its seal: the SHA-256 of the body's rendering, as the last member `seal`. -/
def sealRecord (body : J) : J :=
  match body with
  | .obj kvs => .obj (kvs ++ [("seal", .str (sha256Text body.render))])
  | j => j

/-- The record without its `seal` member. -/
def unsealed : J → J
  | .obj kvs => .obj (kvs.filter fun kv => kv.1 != "seal")
  | j => j

/-- The record in `<runDir>/result.json` written by `run` for the config named `name`, if it is one.  This is
tamper evidence, not authentication: whoever can write the file can compute a seal.  The trust boundary is the
account that owns the run directory; what the check adds is that copies of outputs or of a record into another
directory are refused (the record names its own run directory). -/
def readRecord (name : String) (runDir : System.FilePath) : IO (Except String J) := do
  let f := runDir / "result.json"
  unless ← f.pathExists do return .error s!"no result.json in {runDir}: not a run record"
  let j ← match parse (← IO.FS.readFile f) with
    | .ok j => pure j
    | .error e => return .error s!"result.json is not JSON: {e}"
  let sealText := match j.get? "seal" with | some (.str s) => s | _ => ""
  let body := unsealed j
  unless sealText != "" && sha256Text body.render == sealText do return .error "result.json: seal does not match its contents"
  unless (body.get? "producedBy").bind J.getStr? == some s!"harness:{name}" do
    return .error s!"result.json was not written by the {name} harness"
  let real := (← IO.FS.realPath runDir).toString
  unless (body.get? "runDir").bind J.getStr? == some real do return .error "result.json names another run directory"
  pure (.ok body)

/-- Run the pinned executable as configured and return the result object.  The result says whether the
run completed and whether it is ok; the files it wrote are in `pngs` (PNG outputs with their hashes). -/
def run (cfg : Config) : IO (Except Failure J) := do
  let run ← match cfg.out with
    | some o =>
      let d := o
      if ← d.pathExists then return .error (eRejected, s!"out '{o}' already exists; a run directory is never reused", .null)
      IO.FS.createDirAll d
      IO.FS.realPath d
    | none => do freshRunDir (cfg.repo / "out" / cfg.name) >>= IO.FS.realPath
  unless safeArg run.toString do
    return .error (eParams, "run directory path contains characters not allowed on the command line", .null)
  let layout : Layout := { run, inDir := run / "in", outDir := run / "out" }
  IO.FS.createDirAll layout.inDir
  IO.FS.createDirAll layout.outDir
  for (n, src) in cfg.inputs do
    IO.FS.writeBinFile (layout.inDir / n) (← IO.FS.readBinFile src)
  let env ← Telemetry.span s!"{cfg.name}.env" cfg.environment
  IO.FS.writeFile (run / "env.json") env.render
  let log := run / s!"{cfg.name}.log"
  let drv := cfg.driver layout
  let stageArgs := String.join (cfg.stage.map fun d => s!" --stage {d}")
  let grants := String.join (cfg.readGrants.map fun g => s!" --grant-r {g}")
  let wallMs := (cfg.timeoutMin * 60000) - 30000
  let sbx := match drv with
    | .oneShot tail =>
      s!"{cfg.launcher} {cfg.exe}{grants} --grant-r {layout.inDir} --grant-w {layout.outDir}{stageArgs} --mem {cfg.memBytes} --cpu {cfg.cpuMs} --wall {wallMs} -- {" ".intercalate tail}"
    | .supervisor args => " ".intercalate ("pwsh" :: "-NoProfile" :: args)
  let (code, text) ← Telemetry.span s!"{cfg.name}.run" do
    match drv with
    | .supervisor args =>
      -- the supervisor takes the GPU lock itself (the server lives across the whole request)
      let o ← runPwsh args.toArray (some run)
      IO.FS.writeFile log (o.stdout ++ o.stderr)
      pure (o.exitCode.toNat, o.stdout ++ o.stderr)
    | .oneShot _ =>
      if cfg.gpuLock then
        let o ← runPwsh #["-File", gpuLockScript, "-Cwd", run.toString, "-Log", log.toString, "-Run", sbx,
                           "-TimeoutMin", toString cfg.timeoutMin] (some run)
        let t ← if ← log.pathExists then IO.FS.readFile log else pure ""
        pure (o.exitCode.toNat, t)
      else
        let o ← IO.Process.output { cmd := cfg.launcher.toString, args := (sbx.splitOn " ").toArray.extract 1 100000, cwd := some run }
        IO.FS.writeFile log (o.stdout ++ o.stderr)
        pure (o.exitCode.toNat, o.stdout ++ o.stderr)
  let answer := (text.splitOn "\n").filter (fun l => cfg.answerPrefixes.any (fun p => String.startsWith l p)) |>.map fun l => l.trimAscii.toString
  let shutdown : String :=
    match shutdownLine text with
    | some s => s
    | none => if (parseExitLine text).isSome then "clean" else "unknown"
  let killedAfterQuit := shutdown == "killed-after-quit"
  let sandbox := (parseExitLine text).getD (if killedAfterQuit then .obj [("exitCode", .null), ("killedAfterQuit", .bool true)] else .null)
  let isSupervisor := match drv with | .supervisor _ => true | .oneShot _ => false
  let answerOk := if isSupervisor then cfg.answerOk answer else code == 0
  let exitOk := match (sandbox.get? "exitCode") with | some (.num 0) => true | _ => false
  let pngs ← filesWithExt "png" layout.outDir
  let extra ← cfg.afterRun layout
  -- a field of the after-run hook that is an object with `ok: false` fails the run (a requested telemetry that was not recorded)
  let extraOk := extra.all fun kv => match kv.2.get? "ok" with | some (.bool false) => false | _ => true
  let good := if isSupervisor then answerOk && (shutdown == "clean" || shutdown == "pipe-closed") else answerOk
  let body : J := .obj ([
    ("producedBy", .str s!"harness:{cfg.name}"),
    ("runDir", .str run.toString), ("pngDir", .str layout.outDir.toString), ("log", .str log.toString),
    ("envFile", .str (run / "env.json").toString),
    ("mode", .str cfg.mode), ("exe", .str cfg.exe.toString), ("commandLine", .str sbx),
    ("gpuLock", .bool cfg.gpuLock), ("serverAnswer", .arr (answer.map J.str)),
    ("wrapperExitCode", .num code), ("sandbox", sandbox),
    ("serverReady", (tagLine "READY" text).getD .null), ("sandboxAtKill", (tagLine "KILLED" text).getD .null),
    ("shutdown", .str shutdown), ("killedAfterQuit", .bool killedAfterQuit),
    ("answerOk", .bool answerOk),
    ("complete", .bool (answerOk && !pngs.isEmpty)),
    ("ok", .bool (good && exitOk && !pngs.isEmpty && extraOk)),
    ("extraOk", .bool extraOk),
    ("pngs", .arr (pngs.map fun (n, h, b) => .obj [("name", .str n), ("sha256", .str h), ("bytes", .num b)])),
    ("environment", env),
    ("next", .arr (cfg.nextMethods.map J.str))] ++ extra)
  let result := sealRecord body
  IO.FS.writeFile (run / "result.json") result.render
  pure (.ok result)

/-- A contact sheet of a directory of images, made by a trusted script run as `python <script> <dir>
<out>` outside the program sandbox.  Returns the sheet's path and the script's output. -/
def contactSheet (script dir out : System.FilePath) : IO (Except Failure J) := do
  unless ← script.pathExists do return .error (eNotFound, s!"no such script {script}", .null)
  let o ← IO.Process.output { cmd := "python", args := #[script.toString, dir.toString, out.toString] }
  if o.exitCode != 0 then
    return .error (eRejected, s!"{script.fileName.getD script.toString} failed: {o.stderr.trimAscii}", .null)
  pure (.ok (.obj [("path", .str out.toString), ("output", .str o.stdout.trimAscii.toString)]))

end NoemaShell.Harness
