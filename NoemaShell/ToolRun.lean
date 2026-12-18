import Noema
import NoemaShell.Sandbox
import NoemaShell.Container
import NoemaShell.Toolchain
import NoemaShell.Telemetry
/-!
# Running external tools (imperative shell)

`runRequest` is the one path by which a tool runs, whether the request comes from the
`tool.run` API method or from a program's `host.tool.run` effect (`brokerRun`):

1. **authority** — the pure `Noema.Authority.authorize` on the run's effective authority, for
   the request value `Noema.Tool.reqValue`.  A denial ends here; nothing is read or started;
2. **the tool object** — `tool` object of the revision under the request's id, and the request
   decoded (`Noema.Tool.decRequest`);
3. **arguments** — `Noema.Tool.instantiate`, the single argument gate;
4. **the tier** (`ToolDecl.tier`):
   * `appContainer` — **the binary**: each declared candidate location is read; the bytes are
     hashed with the pure `Noema.Hash.sha256`; only a file whose hash is the object's `sha256` is
     used, and the very bytes that were hashed are what is copied into a private directory and
     run (no check-then-use gap).  Otherwise the structured refusal `binaryMismatch` (or
     `binaryMissing`).  Declared companion files are checked the same way.  **The sandbox**: the
     OS sandbox (`NoemaShell.Sandbox`: AppContainer without capabilities, Job Object, no network,
     exact handle list, minimal environment) with exactly these grants: the fresh work directory
     (read/write) and the tool's declared `readRoots` (read-only); limits and environment from the
     object.  Inputs are written into the work directory first;
   * `container image digest` (WG-6277) — the image must be present under its digest
     (`imageMissing` otherwise); the run is `podman run` with no network, a read-only root and the
     work directory as the only mount (`NoemaShell.Container`, argument vector
     `Noema.Tool.ContainerRun.args`).  The in-image binary's SHA-256 is checked inside the image
     before the tool starts (exit 126 on a difference).  The shell starts the engine from outside
     the AppContainer, because the engine needs the WSL2 VM;
5. **results** — the exit code, limit flags, stdout and stderr, and every output file named by
   an `outPath` hole: read back (size-capped, path confined to the work directory), hashed
   (SHA-256) and stored content-addressed under `out/tools/blobs/<sha256>`.  The result carries
   the tier, and for a container the image reference and digest (provenance).

Process trees (WG-6245, appContainer tier).  The object's `maxProcs` is the Job Object's ActiveProcessLimit (default
1: the binary alone); a tool that starts children (a `gcc` driver starts `cc1`, `as`, `collect2`,
`ld`) declares them in `children` (path hint + sha256).  Each child is hashed before launch
(`childMismatch` on any difference) and only the verified bytes are copied into the run's private
staging tree, at the same place relative to the binary as on disk; only that tree (and the
`staged` companions) is executable.  A child may be written `SRC>DEST`: SRC is read and
hashed and staged where DEST would be in the original layout (a DLL a child loads from its own
directory, which on disk lives elsewhere).  The work directory and `readRoots` are granted *without*
execute, so nothing a tool writes, and nothing in a data root, can be started or loaded.
Memory and CPU limits cover the whole process tree; the wall limit kills the whole Job.
A tool that may start children gets a private temp directory (`temp`; a compiler driver writes
intermediate files there).  In the container tier `maxProcs` is the container's pids limit
(processes and threads), and the image's own processes are its pinned contents.
-/
namespace NoemaShell.ToolRun

open Noema Noema.Json Noema.Authority Noema.Tool Noema.Backend Noema.Compile NoemaShell

def sha256Hex (b : ByteArray) : String := Noema.Canon.toHex (Hash.sha256 b).data.toList

structure OutFile where
  path : String
  sha256 : String
  size : Nat
  blob : String
  bytes : ByteArray

structure Ran where
  tool : String
  /-- the binary that ran: a host path (appContainer) or the in-image path (container) -/
  binaryPath : String
  binarySha256 : String
  argv : List String
  workDir : String
  exitCode : Nat
  timedOut : Bool
  memoryLimitHit : Bool
  cpuLimitHit : Bool
  stdout : String
  stderr : String
  outputs : List OutFile
  missing : List String
  /-- the pinned process tree actually staged: (path relative to the tree root, sha256) -/
  tree : List (String × String) := []
  maxProcs : Nat := 1
  /-- where it ran (WG-6277) -/
  tier : ToolTier := .appContainer
  /-- the key of the staged toolchain tree it ran from ("" = none; WG-6575) -/
  toolchain : String := ""

inductive Reply where
  | denied (reason : String)
  | refused (r : Refusal)
  | malformed (why : String)
  | ran (r : Ran)

def hexOfBytes (b : ByteArray) : String := Noema.Persist.hexStr b.data.toList

/-- Result JSON.  `withBytes` includes each output's bytes (hex) up to `maxHex` bytes. -/
def Reply.toJ (withBytes : Bool) : Reply → J
  | .denied r => .obj [("outcome", .str "denied"), ("op", .str "host.tool.run"),
                       ("message", .str ("authority denied: " ++ r))]
  | .refused r => .obj [("outcome", .str "refused"), ("code", .str r.code), ("message", .str r.detail)]
  | .malformed w => .obj [("outcome", .str "malformed"), ("message", .str w)]
  | .ran r =>
    .obj [("outcome", .str "ran"), ("tool", .str r.tool),
          ("binary", .obj [("path", .str r.binaryPath), ("sha256", .str r.binarySha256)]),
          ("tier", Api.encToolTierJ r.tier),
          ("argv", .arr (r.argv.map .str)), ("workDir", .str r.workDir),
          ("exitCode", .num r.exitCode),
          ("limits", .obj [("timedOut", .bool r.timedOut), ("memory", .bool r.memoryLimitHit), ("cpu", .bool r.cpuLimitHit)]),
          ("stdout", .str r.stdout), ("stderr", .str r.stderr),
          ("outputs", .arr (r.outputs.map fun o =>
            .obj ([("path", .str o.path), ("sha256", .str o.sha256), ("size", .num o.size), ("blob", .str o.blob)] ++
                  (if withBytes && o.size ≤ 65536 then [("hex", .str (hexOfBytes o.bytes))] else [])))),
          ("missingOutputs", .arr (r.missing.map .str)),
          ("maxProcs", .num r.maxProcs),
          ("toolchain", if r.toolchain.isEmpty then .null else .str r.toolchain),
          ("tree", .arr (r.tree.map fun (p, h) => .obj [("path", .str p), ("sha256", .str h)]))]

def freshNonce : IO String := do
  pure (Noema.Persist.hexStr (← IO.getRandomBytes 8).data.toList)

def joinPath (root : System.FilePath) (cs : List String) : System.FilePath :=
  cs.foldl (fun (acc : System.FilePath) (c : String) => acc / c) root

/-- Find the binary: the first declared location whose bytes hash to `d.sha256`. -/
def locateBinary (d : ToolDecl) : IO (Except Refusal (System.FilePath × ByteArray)) := do
  let mut firstActual : Option String := none
  for p in d.paths do
    let fp : System.FilePath := p
    if (← fp.pathExists) && !(← fp.isDir) then
      let bytes ← IO.FS.readBinFile fp
      let h := sha256Hex bytes
      if h == d.sha256 then return .ok (fp, bytes)
      if firstActual.isNone then firstActual := some h
  match firstActual with
  | some a => return .error (.binaryMismatch d.sha256 a)
  | none => return .error (.binaryMissing d.name)

/-- The non-empty components of a path written with either separator. -/
def pathComps (p : String) : List String := ((p.replace "\\" "/").splitOn "/").filter (· ≠ "")

/-- Longest common prefix of two component lists (case-insensitive, as Windows paths are). -/
def commonPrefix : List String → List String → List String
  | x :: xs, y :: ys => if x.toLower == y.toLower then x :: commonPrefix xs ys else []
  | _, _ => []

def readConfined (work : System.FilePath) (rel : String) (cap : Nat) : IO (Option ByteArray) := do
  let f := joinPath work ((rel.splitOn "/").filter (· ≠ ""))
  unless ← f.pathExists do return none
  if ← f.isDir then return none
  let real ← IO.FS.realPath f
  let wreal ← IO.FS.realPath work
  let pre := wreal.toString ++ "\\"
  unless real.toString.startsWith pre || real.toString.startsWith (wreal.toString ++ "/") do
    return none
  let md ← real.metadata
  if md.byteSize.toNat > cap then return none
  return some (← IO.FS.readBinFile real)

/-- The work directory of a run, with the inputs written into it and the output directories made.
Returns the real path of the work directory (refused if it resolves elsewhere). -/
def prepareWork (repoReal work : System.FilePath) (d : ToolDecl) (req : Request) :
    IO (Except Refusal System.FilePath) := do
  IO.FS.createDirAll work
  for sc in d.outputs do
    if let .ok cs := parsePath sc then IO.FS.createDirAll (joinPath work cs)
  -- A blob names immutable bytes, unlike a worktree path. Retain only repeated
  -- ids, only inside this authorized request, and still verify every materialization.
  let mut seen : Std.HashSet String := {}
  let mut repeats : Std.HashSet String := {}
  for (_, src) in req.inputs do
    if let .blob sha := src then
      if seen.contains sha then repeats := repeats.insert sha
      seen := seen.insert sha
  let mut inputs : Std.HashMap String ByteArray := {}
  let mut retained := 0
  for (name, src) in req.inputs do
    let f := joinPath work ((parsePath name).toOption.getD [])
    if let some par := f.parent then IO.FS.createDirAll par
    match src with
    | .bytes bytes => IO.FS.writeBinFile f ⟨bytes.toArray⟩
    | .blob sha =>
      let bp := repoReal / "out" / "tools" / "blobs" / sha
      unless ← bp.pathExists do return .error (.badInput name s!"no stored blob {sha}")
      let b ← match inputs.get? sha with
        | some data =>
          Telemetry.count "input.blob_hits" 1
          Telemetry.count "input.bytes_reused" data.size
          pure data
        | none => IO.FS.readBinFile bp
      if sha256Hex b != sha then return .error (.badInput name s!"stored blob {sha} does not hash to its name")
      if repeats.contains sha && !inputs.contains sha && retained + b.size ≤ 32 * 1024 * 1024 then
        inputs := inputs.insert sha b
        retained := retained + b.size
      IO.FS.writeBinFile f b
  let workReal ← IO.FS.realPath work
  if workReal.toString.replace "\\" "/" != work.toString.replace "\\" "/" then
    return .error (.environment "the work directory resolved to a different path (links under out/); refusing")
  return .ok workReal

/-- Read back the output files named by the plan (confined, size-capped), store them
content-addressed, and report the ones that were not written. -/
def collectOutputs (repoReal work : System.FilePath) (d : ToolDecl) (plan : Plan) :
    IO (List OutFile × List String) := do
  let blobs := repoReal / "out" / "tools" / "blobs"
  IO.FS.createDirAll blobs
  let mut outs : List OutFile := []
  let mut missing : List String := []
  for o in plan.outputs.eraseDups do
    match ← readConfined work o d.limits.maxOutputBytes with
    | none => missing := missing ++ [o]
    | some b =>
      let h := sha256Hex b
      let bp := blobs / h
      unless ← bp.pathExists do IO.FS.writeBinFile bp b
      outs := outs ++ [{ path := o, sha256 := h, size := b.size, blob := bp.toString, bytes := b }]
  return (outs, missing)

/-- The appContainer tier: steps 4-5 for a host binary. -/
def runHosted (repoReal root work : System.FilePath) (tool : String) (d : ToolDecl) (plan : Plan)
    (req : Request) : IO Reply := do
  -- the binary, companion files and pinned children are checked before anything is written
  match ← locateBinary d with
  | .error r => return .refused r
  | .ok (binPath, binBytes) =>
  let binDir := binPath.parent.getD "."
  let mut staged : List (String × ByteArray) := []
  for (n, h) in d.staged do
    let sp := binDir / n
    unless ← sp.pathExists do return .refused (.stagedMismatch n h "(missing)")
    let b ← IO.FS.readBinFile sp
    let a := sha256Hex b
    if a != h then return .refused (.stagedMismatch n h a)
    staged := staged ++ [(n, b)]
  let mut kids : List (List String × String × ByteArray) := []
  for (p0, h) in d.children do
    -- `SRC>DEST`: read (and hash) SRC, stage it where DEST would be in the original layout
    let (p, dest) := match p0.splitOn ">" with | [a, b] => (a, b) | _ => (p0, p0)
    let fp : System.FilePath := p
    unless (← fp.pathExists) && !(← fp.isDir) do return .refused (.childMismatch p h "(missing)")
    let b ← IO.FS.readBinFile fp
    let a := sha256Hex b
    if a != h then return .refused (.childMismatch p h a)
    kids := kids ++ [(pathComps dest, h, b)]
  let binComps := pathComps binPath.toString
  let treeRoot : List String :=
    kids.foldl (fun acc (cs, _, _) => commonPrefix acc (cs.dropLast)) binComps.dropLast
  if !kids.isEmpty && treeRoot.length < 2 then
    return .refused (.environment "the binary and its pinned children share no directory below the drive root")
  let relOf (cs : List String) : String := "/".intercalate (cs.drop treeRoot.length)
  IO.FS.createDirAll (root / "bin")
  let exeName := binPath.fileName.getD "tool.exe"
  let exe := root / "bin" / exeName
  IO.FS.writeBinFile exe binBytes
  let mut stageFiles : Array String := #[]
  IO.FS.createDirAll (root / "stage")
  for (n, b) in staged do
    let sp := root / "stage" / n
    IO.FS.writeBinFile sp b
    stageFiles := stageFiles.push sp.toString
  match ← prepareWork repoReal work d req with
  | .error r => return .refused r
  | .ok workReal =>
  let mut treeFiles : List (String × String) := []
  let mut treeHashes : List (String × String) := []
  IO.FS.createDirAll (root / "tree")
  let mut ki := 0
  for (cs, h, b) in kids do
    let sp := root / "tree" / s!"{ki}.bin"
    IO.FS.writeBinFile sp b
    treeFiles := treeFiles ++ [(relOf cs, sp.toString)]
    treeHashes := treeHashes ++ [(relOf cs, h)]
    ki := ki + 1
  let mut grants : List Sandbox.Grant := [{ path := workReal.toString, write := true, data := true }]
  for r in d.readRoots do
    let rp : System.FilePath := r
    unless ← rp.pathExists do return .refused (.environment s!"read root '{r}' does not exist")
    grants := grants ++ [{ path := (← IO.FS.realPath rp).toString, data := true }]
  let cfg : Sandbox.SandboxConfig :=
    { memoryLimitBytes := d.limits.memoryMb * 1048576, cpuLimitMs := d.limits.cpuMs,
      wallTimeoutMs := d.limits.wallMs, grants, stage := stageFiles.toList,
      env := d.env,
      maxProcs := d.maxProcs, tree := treeFiles, temp := d.maxProcs > 1,
      exeRel := if kids.isEmpty then "" else relOf binComps }
  let r ← try Sandbox.launch exe.toString plan.argv "" cfg
    catch e => return .refused (.environment s!"sandbox: {e}")
  let (outs, missing) ← collectOutputs repoReal work d plan
  return .ran { tool, binaryPath := binPath.toString, binarySha256 := d.sha256, argv := plan.argv,
                workDir := workReal.toString, exitCode := r.exitCode.toNat, timedOut := r.timedOut,
                memoryLimitHit := r.memoryLimitHit, cpuLimitHit := r.cpuLimitHit,
                stdout := r.stdout, stderr := r.stderr, outputs := outs, missing, tree := treeHashes,
                maxProcs := d.maxProcs, tier := d.tier }

/-- `{work}` and `{tree}` in an environment value: the run's work directory and the staged toolchain tree. -/
def expandEnv (work tree : String) (v : String) : String :=
  (v.replace "{work}" work).replace "{tree}" tree

/-- The appContainer tier for a tool with a toolchain tree (WG-6575): the staged copy, verified against its
record, is the binary's whole installation.  The binary runs in place inside it (the AppContainer reads it
through the tree's capability and cannot write it); the only writable place is the run's work directory;
the environment values may name `{work}` and `{tree}`. -/
def runTree (repoReal root work : System.FilePath) (tool : String) (d : ToolDecl) (t : ToolTree) (plan : Plan)
    (req : Request) : IO Reply := do
  match ← Toolchain.ensure (← Toolchain.root) t with
  | .error r => return .refused r
  | .ok (dir, _) =>
  let exe := Toolchain.joinRel dir t.exe
  IO.FS.createDirAll root
  match ← prepareWork repoReal work d req with
  | .error r => return .refused r
  | .ok workReal =>
  -- the work directory: read/write, and either executable too (`execWork`: a toolchain that builds and runs code)
  -- or data only with the traverse right on its directories (a process can still use one as its current directory)
  let mut grants : List Sandbox.Grant :=
    [{ path := workReal.toString, write := true, data := !t.execWork, traverse := !t.execWork }]
  for r in d.readRoots do
    let rp : System.FilePath := r
    unless ← rp.pathExists do return .refused (.environment s!"read root '{r}' does not exist")
    grants := grants ++ [{ path := (← IO.FS.realPath rp).toString, data := true }]
  let env := d.env.map fun (k, v) => (k, expandEnv workReal.toString dir.toString v)
  let cfg : Sandbox.SandboxConfig :=
    { memoryLimitBytes := d.limits.memoryMb * 1048576, cpuLimitMs := d.limits.cpuMs,
      wallTimeoutMs := d.limits.wallMs, grants, env,
      maxProcs := d.maxProcs, temp := d.maxProcs > 1,
      stageCap := Toolchain.capName t, treeRoot := dir.toString }
  let r ← try Sandbox.launch exe.toString plan.argv "" cfg
    catch e => return .refused (.environment s!"sandbox: {e}")
  let (outs, missing) ← collectOutputs repoReal work d plan
  return .ran { tool, binaryPath := exe.toString, binarySha256 := d.sha256, argv := plan.argv,
                workDir := workReal.toString, exitCode := r.exitCode.toNat, timedOut := r.timedOut,
                memoryLimitHit := r.memoryLimitHit, cpuLimitHit := r.cpuLimitHit,
                stdout := r.stdout, stderr := r.stderr, outputs := outs, missing,
                maxProcs := d.maxProcs, tier := d.tier, toolchain := Toolchain.treeKey t }

/-- The container tier (WG-6277): step 4-5 for an image.  The image must be present under its
digest; the run is `podman run` (see `NoemaShell.Container`). -/
def runContained (repoReal root work : System.FilePath) (tool nonce : String) (d : ToolDecl) (plan : Plan)
    (req : Request) (img dg : String) : IO Reply := do
  let c : ContainerRun :=
    { image := img, digest := dg, work := "", binary := d.paths.headD "", binarySha256 := d.sha256,
      memoryMb := d.limits.memoryMb, cpuSec := (d.limits.cpuMs + 999) / 1000,
      wallSec := (d.limits.wallMs + 999) / 1000, pids := d.maxProcs, tmpMb := 256,
      name := s!"noema-{nonce}", env := d.env, argv := plan.argv }
  IO.FS.createDirAll root
  match ← prepareWork repoReal work d req with
  | .error r => return .refused r
  | .ok workReal =>
  let c := { c with work := workReal.toString }
  let res ← try NoemaShell.Container.run c
    catch e => pure (.error (.environment s!"container engine: {e}"))
  let r ← match res with
    | .error refusal => return .refused refusal
    | .ok r => pure r
  let (outs, missing) ← collectOutputs repoReal work d plan
  return .ran { tool, binaryPath := c.binary, binarySha256 := d.sha256, argv := plan.argv,
                workDir := workReal.toString, exitCode := r.exitCode.toNat, timedOut := r.timedOut,
                memoryLimitHit := r.memoryLimitHit, cpuLimitHit := r.cpuLimitHit,
                stdout := r.stdout, stderr := r.stderr, outputs := outs, missing,
                maxProcs := d.maxProcs, tier := d.tier }

/-- Steps 2-6.  `snap` supplies the tool object. -/
def runPlanned (repo : System.FilePath) (snap : Snapshot) (tool : String) (req : Request) : IO Reply := do
  let some (.tool d) := snap.get? tool | return .refused (.unknownTool tool)
  let repoReal ← IO.FS.realPath repo
  let nonce ← freshNonce
  let root := repoReal / "out" / "tools" / nonce
  let work := root / "work"
  -- the tool sees its work directory at /work when it runs in a container
  let argWork := match d.tier with
    | .appContainer => work.toString.replace "\\" "/"
    | .container .. => "/work"
  match instantiate d argWork req.values (req.inputs.map (·.1)) with
  | .error r => return .refused r
  | .ok plan =>
    match d.tier with
    | .appContainer =>
      match d.tree with
      | some t => runTree repoReal root work tool d t plan req
      | none => runHosted repoReal root work tool d plan req
    | .container img dg => runContained repoReal root work tool nonce d plan req img dg

/-- **The tool run**: authority, then everything above.  `values` and `inputs` are the JSON
texts of `host.ToolReq`. -/
def runRequest (repo : System.FilePath) (snap : Snapshot) (eff : EffectiveAuthority)
    (tool values inputs : String) : IO Reply := do
  match authorize eff "host.tool.run" (reqValue tool values inputs) with
  | .deny r => return .denied r
  | .allow =>
    match decRequest tool values inputs with
    | .error w => return .malformed w
    | .ok req => runPlanned repo snap tool req

/-! ## Programs: the broker

A sandboxed native executable cannot start processes (its Job Object allows one), so a program
that performs `host.tool.run` is driven here instead: the verified IR machine (`irDrive`,
simulated by the native backend) in this process, every request decided by `hostPlan`
(which calls `authorize`), a `toolRun` action answered by `runRequest`.  The other host effects
go to the pure model host (`RefHost`: console buffer, in-memory files). -/

def brokerRun (repo : System.FilePath) (snap : Snapshot) (prog : IRProgram) (eff : EffectiveAuthority)
    (fuel rounds : Nat) : IO (RunOutcome × RefHost × List J) := do
  let mut h : RefHost := {}
  let mut c : IRConfig := prog.start
  let mut log : List J := []
  for _ in [0:rounds] do
    match irDrive prog fuel c 0 with
    | (.value v, _) => return (.value v, h, log)
    | (.failed m, _) => return (.failed m, h, log)
    | (.stuck w, _) => return (.stuck w, h, log)
    | (.exhausted _, _) => return (.exhausted, h, log)
    | (.request op v k, _) =>
      match hostPlan eff op v with
      | .error o => return (o, h, log)
      | .ok (.toolRun t vs is) =>
        let reply ← runRequest repo snap eff t vs is
        let j := reply.toJ false
        log := log ++ [j]
        c := irResume k (.lit (.str j.render))
      | .ok a =>
        match h.exec a with
        | .error m => return (.hostError op m, h, log)
        | .ok (resp, h') => h := h'; c := irResume k resp
  return (.exhausted, h, log)

/-- Does the policy mention `host.tool.run`? -/
def mentionsTool (p : Policy) : Bool := p.any (·.kind == .toolRun)

end NoemaShell.ToolRun
