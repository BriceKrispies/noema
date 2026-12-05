import Noema
import NoemaShell.Sandbox
/-!
# Running external tools (imperative shell)

`runRequest` is the one path by which a tool runs, whether the request comes from the
`tool.run` API method or from a program's `host.tool.run` effect (`brokerRun`):

1. **authority** — the pure `Noema.Authority.authorize` on the run's effective authority, for
   the request value `Noema.Tool.reqValue`.  A denial ends here; nothing is read or started;
2. **the tool object** — `tool` object of the revision under the request's id, and the request
   decoded (`Noema.Tool.decRequest`);
3. **arguments** — `Noema.Tool.instantiate`, the single argument gate;
4. **the binary** — each declared candidate location is read; the bytes are hashed with the
   pure `Noema.Hash.sha256`; only a file whose hash is the object's `sha256` is used, and the
   very bytes that were hashed are what is copied into a private directory and run (no
   check-then-use gap).  Otherwise the structured refusal `binaryMismatch` (or
   `binaryMissing`).  Declared companion files are checked the same way;
5. **the sandbox** — the OS sandbox (`NoemaShell.Sandbox`: AppContainer without capabilities,
   Job Object, no network, exact handle list, minimal environment) with exactly these grants:
   the fresh work directory (read/write) and the tool's declared `readRoots` (read-only);
   limits and environment from the object.  Inputs are written into the work directory first;
6. **results** — the exit code, limit flags, stdout and stderr, and every output file named by
   an `outPath` hole: read back (size-capped, path confined to the work directory), hashed
   (SHA-256) and stored content-addressed under `out/tools/blobs/<sha256>`.

The Job Object allows one process, so a tool that spawns children (a compiler driver that
invokes a separate linker) fails under this sandbox; compile-to-object invocations work.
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
          ("argv", .arr (r.argv.map .str)), ("workDir", .str r.workDir),
          ("exitCode", .num r.exitCode),
          ("limits", .obj [("timedOut", .bool r.timedOut), ("memory", .bool r.memoryLimitHit), ("cpu", .bool r.cpuLimitHit)]),
          ("stdout", .str r.stdout), ("stderr", .str r.stderr),
          ("outputs", .arr (r.outputs.map fun o =>
            .obj ([("path", .str o.path), ("sha256", .str o.sha256), ("size", .num o.size), ("blob", .str o.blob)] ++
                  (if withBytes && o.size ≤ 65536 then [("hex", .str (hexOfBytes o.bytes))] else [])))),
          ("missingOutputs", .arr (r.missing.map .str))]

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

/-- Steps 2-6.  `snap` supplies the tool object. -/
def runPlanned (repo : System.FilePath) (snap : Snapshot) (tool : String) (req : Request) : IO Reply := do
  let some (.tool d) := snap.get? tool | return .refused (.unknownTool tool)
  let repoReal ← IO.FS.realPath repo
  let nonce ← freshNonce
  let root := repoReal / "out" / "tools" / nonce
  let work := root / "work"
  let workStr := work.toString.replace "\\" "/"
  match instantiate d workStr req.values (req.inputs.map (·.1)) with
  | .error r => return .refused r
  | .ok plan =>
  match ← locateBinary d with
  | .error r => return .refused r
  | .ok (binPath, binBytes) =>
  -- companion files: found beside the binary, hash-checked
  let binDir := binPath.parent.getD "."
  let mut staged : List (String × ByteArray) := []
  for (n, h) in d.staged do
    let sp := binDir / n
    unless ← sp.pathExists do return .refused (.stagedMismatch n h "(missing)")
    let b ← IO.FS.readBinFile sp
    let a := sha256Hex b
    if a != h then return .refused (.stagedMismatch n h a)
    staged := staged ++ [(n, b)]
  IO.FS.createDirAll (root / "bin")
  IO.FS.createDirAll work
  for sc in d.outputs do
    if let .ok cs := parsePath sc then IO.FS.createDirAll (joinPath work cs)
  let exeName := binPath.fileName.getD "tool.exe"
  let exe := root / "bin" / exeName
  IO.FS.writeBinFile exe binBytes
  let mut stageFiles : Array String := #[]
  IO.FS.createDirAll (root / "stage")
  for (n, b) in staged do
    let sp := root / "stage" / n
    IO.FS.writeBinFile sp b
    stageFiles := stageFiles.push sp.toString
  for (name, src) in req.inputs do
    let f := joinPath work ((parsePath name).toOption.getD [])
    if let some par := f.parent then IO.FS.createDirAll par
    match src with
    | .bytes bytes => IO.FS.writeBinFile f ⟨bytes.toArray⟩
    | .blob sha =>
      let bp := repoReal / "out" / "tools" / "blobs" / sha
      unless ← bp.pathExists do return .refused (.badInput name s!"no stored blob {sha}")
      let b ← IO.FS.readBinFile bp
      if sha256Hex b != sha then return .refused (.badInput name s!"stored blob {sha} does not hash to its name")
      IO.FS.writeBinFile f b
  let workReal ← IO.FS.realPath work
  if workReal.toString.replace "\\" "/" != workStr then
    return .refused (.environment "the work directory resolved to a different path (links under out/); refusing")
  let mut grants : List Sandbox.Grant := [{ path := workReal.toString, write := true }]
  for r in d.readRoots do
    let rp : System.FilePath := r
    unless ← rp.pathExists do return .refused (.environment s!"read root '{r}' does not exist")
    grants := grants ++ [{ path := (← IO.FS.realPath rp).toString }]
  let cfg : Sandbox.SandboxConfig :=
    { memoryLimitBytes := d.limits.memoryMb * 1048576, cpuLimitMs := d.limits.cpuMs,
      wallTimeoutMs := d.limits.wallMs, grants, stage := stageFiles.toList, env := d.env }
  let r ← try Sandbox.launch exe.toString plan.argv "" cfg
    catch e => return .refused (.environment s!"sandbox: {e}")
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
  return .ran { tool, binaryPath := binPath.toString, binarySha256 := d.sha256, argv := plan.argv,
                workDir := workReal.toString, exitCode := r.exitCode.toNat, timedOut := r.timedOut,
                memoryLimitHit := r.memoryLimitHit, cpuLimitHit := r.cpuLimitHit,
                stdout := r.stdout, stderr := r.stderr, outputs := outs, missing }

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
