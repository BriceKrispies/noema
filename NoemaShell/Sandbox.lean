import NoemaShell.Telemetry
import Noema.Persist.HexFast
/-!
# Native-executable sandbox (imperative shell)

`launch` runs a native executable inside the Windows isolation layer
implemented in `ffi/noema_sandbox.c` (AppContainer without capabilities, Job
Object (bounded process count), exact handle list, empty environment, per-launch staged executable,
explicit directory grants).  Fail closed: if any layer cannot be established the
program is not run and an error is returned.  See `docs/SECURITY.md`.
-/
namespace NoemaShell.Sandbox

/-- Network policy.  Only `none` exists; there is deliberately no other constructor. -/
inductive Network where
  | none
  deriving Repr, BEq

structure Grant where
  path : String
  write : Bool := false
  /-- *without* execute: nothing under the directory can be started or loaded as a library
  (read-only, or read/write/delete with `write`) -/
  data : Bool := false
  /-- with `write` and `data`: also the traverse right on the directories themselves, so the process can use one
  as its current directory (a directory's traverse right is its execute bit); no file in it can be started -/
  traverse : Bool := false
  /-- a tree grant (WG-6713), read-only access only (`write` must be false): the access goes to a capability of
  the directory, granted once and kept until `treeRevoke`, and the launch carries that capability instead of
  changing the directory's ACL (on a large tree the per-launch grant and revoke propagate to every file) -/
  tree : Bool := false
  deriving Repr

structure SandboxConfig where
  memoryLimitBytes : Nat := 256 * 1024 * 1024
  cpuLimitMs : Nat := 5000
  wallTimeoutMs : Nat := 10000
  grants : List Grant := []
  /-- Files copied next to the staged executable (pinned runtime libraries); read-only. -/
  stage : List String := []
  /-- The most processes alive at once (the executable plus its descendants); 1 = the executable
  alone.  Memory and CPU limits cover the whole process tree. -/
  maxProcs : Nat := 1
  /-- Two private, anonymous, binary CRT pipes for a tool and its own child.
  FDs 3/4 and 5/6 are read/write pairs. Neither pipe communicates with the host. -/
  childPipes : Bool := false
  /-- Pinned child files: (relative path, source file) copied into the staging directory at that
  relative path (`/`-separated, no `..`); read-only. -/
  tree : List (String × String) := []
  /-- Relative path of the staged executable inside the staging directory ("" = its file name). -/
  exeRel : String := ""
  /-- Give the process a private temp directory (an AppContainer's `GetTempPath` ignores `TMP`/`TEMP`:
  it is `LOCALAPPDATA\Packages\..\AC\Temp`, here inside the staging directory): read/write/delete,
  never execute, emptied and removed after the run.  Disk use in it is not limited. -/
  temp : Bool := false
  /-- The private capability of a persistent staged tree prepared with `prepareStage` ("" = none): the
  process's token carries it, so it can read that tree without any per-launch ACL change. -/
  stageCap : String := ""
  /-- The directory of a persistent staged tree ("" = none): the executable then runs *in place* from inside it
  (nothing is copied), so a toolchain that finds its own files relative to its executable works.  The tree is
  read through `stageCap`, which must be set; the launcher refuses an executable that is not inside the tree. -/
  treeRoot : String := ""
  /-- The AppContainer profile this launch runs under ("" = a fresh profile with a generated name, which is
  not known to the caller).  A caller's name must be `noema.run.<unique>` ([A-Za-z0-9._-], at most 47 characters
  after the prefix) and must not be in use; its SID is `profileSid name`, known before the child runs, so a
  supervisor can grant its pipe to exactly this launch.  The profile is still deleted after the run. -/
  profile : String := ""
  /-- Extra environment variables (`NAME`, `VALUE`); the environment is otherwise only
  `LOCALAPPDATA` (the staging directory) and `SystemRoot`. -/
  env : List (String × String) := []
  network : Network := .none
  deriving Repr

/-- Launcher's observation of the suspended child. Birth is a Windows FILETIME. -/
structure ProcessIdentity where
  pid : Nat
  birth : Nat
  deriving BEq, Repr

structure SandboxResult where
  exitCode : UInt32
  timedOut : Bool
  memoryLimitHit : Bool
  cpuLimitHit : Bool
  stdout : String
  stderr : String
  /-- The job object's accounting after the run (none if the job could not be queried): total user and kernel
  CPU time in milliseconds, peak job memory in bytes, and wall time in milliseconds from before the launch to
  the end of the wait.  A run ended by a cap reports them too. -/
  userMs : Option Nat := none
  kernelMs : Option Nat := none
  peakMemBytes : Option Nat := none
  wallMs : Option Nat := none
  replayProcess : Option ProcessIdentity := none
  deriving Repr

@[extern "noema_sandbox_launch"]
private opaque launchRaw (exe : @& String) (args : @& Array String) (stdin : @& String)
    (mem cpu wall : UInt64) (grantPaths : @& Array String) (grantModes : @& Array String) (stage : @& Array String) (env : @& Array String)
    (maxProcs : UInt64) (treeRel : @& Array String) (treeSrc : @& Array String) (exeRel : @& String) (stageCap : @& String)
    (profile : @& String) (temp : Bool) (treeRoot : @& String) (image : @& ByteArray) (childPipes : Bool) : IO (Array String)
-- the result array: [exitCode, timedOut, memoryHit, cpuHit, stdout, stderr, userMs, kernelMs, peakMemBytes, wallMs,
-- output, replayPid, replayBirth]; the four figures are "?" when the job could not be queried, and `output` is "" when stdout and stderr are
-- whole, else what went wrong (then both are empty)

/-- The name of the refusal of a run whose output could not be kept whole (WG-6742). -/
def outputLimitName : String := "sandbox.output-limit"

private def launchImpl (exe : String) (args : List String) (stdin : String) (cfg : SandboxConfig) (image : ByteArray) :
    IO SandboxResult := do
  unless System.Platform.isWindows do
    throw (IO.userError "sandbox not implemented on this platform; refusing to run")
  match cfg.network with
  | .none => pure ()
  let paths := cfg.grants.toArray.map (·.path)
  if cfg.grants.any (fun g => g.tree && g.write) then
    throw (IO.userError "sandbox: a tree grant is read-only; refusing to run")
  let modes := cfg.grants.toArray.map (fun g => if g.tree then (if g.data then "D" else "R") else if g.write then (if g.data then (if g.traverse then "u" else "v") else "w") else if g.data then "d" else "r")
  let r ← Telemetry.span "sandbox.launch" (launchRaw exe args.toArray stdin cfg.memoryLimitBytes.toUInt64 cfg.cpuLimitMs.toUInt64
    cfg.wallTimeoutMs.toUInt64 paths modes cfg.stage.toArray
    ((if cfg.env.any (·.1 == "NOEMA_JOURNAL") then cfg.env else ("NOEMA_JOURNAL", "off") :: cfg.env).toArray.map fun (k, v) => k ++ "=" ++ v) cfg.maxProcs.toUInt64
    (cfg.tree.toArray.map (·.1)) (cfg.tree.toArray.map (·.2)) cfg.exeRel cfg.stageCap cfg.profile cfg.temp cfg.treeRoot image cfg.childPipes)
  if h : r.size = 13 then
    let problem := r[10]'(by omega)
    unless problem.isEmpty do
      throw (IO.userError s!"{outputLimitName}: the program's output was not kept whole ({problem}); refused, exit {r[0]'(by omega)}, wallMs {r[9]'(by omega)}")
    let replayProcess ← if image.isEmpty then pure none else do
      let some pid := (r[11]'(by omega)).toNat? | throw (IO.userError "sandbox.replay.missing-pid")
      let some birth := (r[12]'(by omega)).toNat? | throw (IO.userError "sandbox.replay.missing-birth")
      pure (some ({ pid, birth } : ProcessIdentity))
    pure { exitCode := (r[0].foldl (fun n c => n * 10 + (c.toNat - 48)) 0).toUInt32, timedOut := r[1] == "1", memoryLimitHit := r[2] == "1"
           cpuLimitHit := r[3] == "1", stdout := r[4], stderr := r[5],
           userMs := (r[6]'(by omega)).toNat?, kernelMs := (r[7]'(by omega)).toNat?,
           peakMemBytes := (r[8]'(by omega)).toNat?, wallMs := (r[9]'(by omega)).toNat?, replayProcess }
  else throw (IO.userError "sandbox: malformed launcher result; refusing")

/-- Run `exe` in the sandbox.  A run whose stdout or stderr cannot be kept whole (more than 256 MiB, or not drained
after the job ended) is refused by name (`sandbox.output-limit`, an error): its output is never returned cut short
(WG-6742). -/
def launch (exe : String) (args : List String) (stdin : String) (cfg : SandboxConfig) :
    IO SandboxResult := launchImpl exe args stdin cfg ByteArray.empty

/-- Give the capability `capName` a permanent read+execute ACE on the persistent staged tree `dir`
(inherited by everything below).  Used once, when the tree is created. -/
@[extern "noema_sandbox_prepare_stage"]
opaque prepareStage (dir : @& String) (capName : @& String) : IO Unit

/-- The AppContainer SID (string form) of the profile named `name`, derived from the name alone: the SID a
launch with `SandboxConfig.profile := name` runs under.  Creates nothing; `name` must be `noema.run.<unique>`. -/
@[extern "noema_sandbox_profile_sid"]
opaque profileSid (name : @& String) : IO String

/-- Finish the cleanup of sandboxed launches that died (revoke their ACEs, delete their staging
directories and AppContainer profiles), retrying the journals whose earlier revoke failed.  Returns how many
journals it finished, and one line per revoke that still fails ("journal: path: reason").  Every launch does
the finishing first, but never retries a failed revoke; only this retries (see docs/SECURITY.md). -/
@[extern "noema_sandbox_cleanup"]
opaque cleanup : IO (Nat × Array String)

/-- Revoke the tree grants of `dir` (both modes, WG-6713): the capability ACEs leave the directory and everything
below, and the records go.  Returns how many grants were revoked. -/
@[extern "noema_sandbox_tree_revoke"]
opaque treeRevoke (dir : @& String) : IO Nat

/-- The recorded tree grants, one `MODE STATE DIR` line each (`R` read+execute or `D` read-only; `granted`, or
`interrupted` when a grant stopped while propagating: the next launch that asks for it redoes it). -/
@[extern "noema_sandbox_tree_list"]
opaque treeList : IO (Array String)

namespace Stages

open Noema.Hash (sha256HexBA)
open Noema.Persist (hexStrBA unhexCandidate)

/-- The final path and the volume/file ID of the opened handle. The host
must reject links, alternate names, reparse points and multiple hard links. -/
structure Read where
  path : String
  volume : UInt64
  fileId : String
  sha256 : String
  deriving BEq, Repr

structure Tool where
  sha256 : String
  reads : List Read
  deriving BEq, Repr

inductive Role where
  | renderer | builder | product | comparator
  deriving BEq, Repr

/-- Supervisor-authenticated pins. The runtime inventory is independent of
the per-image read sequences. The renderer includes the reader and writers. -/
structure Policy where
  authority : String
  runtime : List Read
  renderer : Tool
  builder : Tool
  product : Tool
  comparator : Tool
  generation : String
  verification : String
  reference : String
  deriving BEq, Repr

def Policy.tool (p : Policy) : Role → Tool
  | .renderer => p.renderer
  | .builder => p.builder
  | .product => p.product
  | .comparator => p.comparator

/-- Sent to the collector before launch. The authenticated history must
repeat this whole challenge, including every role's pins. -/
structure Challenge where
  policy : Policy
  runId : String
  role : Role
  sid : String
  inputDigest : String
  deriving BEq, Repr

inductive Access where
  /-- The SID read from the child token, independently of the arm request. -/
  | start (image tokenSid : String)
  | read (file : Read)
  | stdin (digest : String)
  | stdout (digest : String)
  | stderr (digest : String)
  | exit (code : UInt32)
  | refused (reason : String)
  | child (image : String)
  | network (address : String)
  | alias (path : String)
  | write (path : String)
  | undeclared (resource : String)
  deriving BEq, Repr

/-- Each event belongs to this one process lifetime. The collector must
report any other process or unsupported access as a forbidden event. -/
structure History where
  challenge : Challenge
  process : ProcessIdentity
  events : List Access
  complete : Bool := false
  lost : Nat := 0

structure Receipt where
  history : History
  authenticator : ByteArray

/-- The supervisor provides its own trust anchor and verifiers separately
from the collector. The history seal must cover all fields of the history. -/
structure Supervisor where
  authority : String
  verifyPolicy : Policy → IO Bool
  verifyReceipt : Receipt → IO Bool

/-- The observer arms before creation, then drains and archives the entire
history (including denials) after teardown. It cannot authorize its own data. -/
abbrev Observer := Challenge → IO (IO Receipt)

private def validHex (n : Nat) (s : String) : Bool :=
  s.utf8ByteSize == n && (unhexCandidate s).isSome

private def validDigest := validHex 64

/-- A deliberately narrow canonical spelling of a local drive path. The
collector must establish the final identity by handle independently. -/
private def localFile (s : String) : Bool :=
  match s.toList with
  | drive :: ':' :: '\\' :: rest =>
    'A' ≤ drive && drive ≤ 'Z' && ((String.ofList rest).splitOn "\\").all fun part =>
      !part.isEmpty && !part.endsWith "." && !part.endsWith " " &&
      part.toList.all fun c => c.toNat ≥ 32 && !"<>:\"/|?*".toList.contains c
  | _ => false

private def validSid (s : String) : Bool :=
  match s.splitOn "-" with
  | "S" :: "1" :: "15" :: "2" :: tail =>
    tail.length == 7 && tail.all fun part =>
      match part.toNat? with
      | some n => n ≤ 4294967295 && toString n == part
      | none => false
  | _ => false

/-- A read pin cannot individually authorize a file. The frozen inventory
must name the same physical file, canonical path and bytes exactly once. -/
def validatePolicy (authority : String) (p : Policy) : Except String Unit := do
  unless validDigest authority && p.authority == authority do throw "sandbox.replay.authority"
  let tools := [p.renderer, p.builder, p.product, p.comparator]
  let pins := tools.map (·.sha256) ++ [p.generation, p.verification, p.reference]
  unless pins.all validDigest && pins.eraseDups == pins do throw "sandbox.replay.role-pins"
  let ids := p.runtime.map fun f => (f.volume, f.fileId)
  let paths := p.runtime.map fun f => f.path.toLower
  unless ids.eraseDups == ids && paths.eraseDups == paths do throw "sandbox.replay.runtime-alias"
  for file in p.runtime do
    unless localFile file.path && validHex 32 file.fileId &&
        validDigest file.sha256 && !pins.contains file.sha256 do throw "sandbox.replay.runtime-identity"
  for tool in tools do
    unless tool.reads.all (p.runtime.contains ·) do throw "sandbox.replay.unauthorized-read"

/-- Distinct AppContainer profiles for all roles within one run. -/
def validateLaunch (c : Challenge) (prior : List History) : Except String Unit := do
  unless validHex 32 c.runId && validSid c.sid do throw "sandbox.replay.invalid-launch"
  let order : List Role := [.renderer, .builder, .product, .comparator]
  unless order[prior.length]? == some c.role &&
      prior.map (·.challenge.role) == order.take prior.length do throw "sandbox.replay.stage-order"
  let sids := c.sid :: prior.map (·.challenge.sid)
  unless sids.eraseDups == sids do throw "sandbox.replay.shared-sid"
  unless prior.all (fun h => h.challenge.policy == c.policy && h.challenge.runId == c.runId) do
    throw "sandbox.replay.mixed-run"

/-- Structural validation only. A successful comparison is usable after the
independent supervisor has authenticated the complete receipt. -/
def check (authority : String) (c : Challenge) (prior : List History) (input : String)
    (r : SandboxResult) (h : History) : Except String Unit := do
  validatePolicy authority c.policy
  validateLaunch c prior
  unless c.inputDigest == sha256HexBA input.toUTF8 do throw "sandbox.replay.input-mismatch"
  unless h.challenge == c do throw "sandbox.replay.challenge-mismatch"
  unless h.complete && h.lost == 0 do throw "sandbox.replay.incomplete-history"
  unless r.replayProcess == some h.process && h.process.pid > 0 && h.process.birth > 0 &&
      !prior.any (fun old => old.process == h.process) do throw "sandbox.replay.process-identity"
  let tool := c.policy.tool c.role
  for a in h.events do
    match a with
    | .refused _ | .child _ | .network _ | .alias _ | .write _ | .undeclared _ =>
      throw s!"sandbox.replay.forbidden-access {reprStr a}"
    | _ => pure ()
  let reads := h.events.filterMap fun | .read f => some f | _ => none
  unless reads == tool.reads do throw "sandbox.replay.read-history"
  let events := h.events.filter fun | .read _ => false | _ => true
  unless h.events.head? == some (.start tool.sha256 c.sid) && h.events.getLast? == some (.exit r.exitCode) &&
      events == [.start tool.sha256 c.sid, .stdin c.inputDigest,
        .stdout (sha256HexBA r.stdout.toUTF8), .stderr (sha256HexBA r.stderr.toUTF8),
        .exit r.exitCode] do throw "sandbox.replay.process-history"
  unless r.exitCode == 0 && !r.timedOut && !r.memoryLimitHit && !r.cpuLimitHit && r.stderr.isEmpty do
    throw "sandbox.replay.abnormal-exit"

private def pinned (name pin : String) (data : ByteArray) : IO Unit := do
  unless data.size > 0 && sha256HexBA data == pin do throw (IO.userError s!"sandbox.replay.pin {name}")

private def step (supervisor : Supervisor) (arm : Observer) (policy : Policy) (runId : String)
    (prior : List Receipt) (role : Role) (image : ByteArray) (inputs : List ByteArray) :
    IO (ByteArray × Receipt) := do
  let profile := "noema.run." ++ hexStrBA (← IO.getRandomBytes 16)
  let sid ← profileSid profile
  let input := String.join (inputs.map fun b => hexStrBA b ++ "\n")
  let challenge : Challenge := { policy, runId, role, sid, inputDigest := sha256HexBA input.toUTF8 }
  let previous := prior.map (·.history)
  IO.ofExcept (validateLaunch challenge previous)
  pinned "stage-image" (policy.tool role).sha256 image
  let finish ← arm challenge
  let result ← try
      launchImpl "replay.exe" [] input { profile } image
    catch e =>
      let _ ← finish
      throw e
  let receipt ← finish
  unless !receipt.authenticator.isEmpty && (← supervisor.verifyReceipt receipt) do
    throw (IO.userError "sandbox.replay.unauthenticated-receipt")
  IO.ofExcept (check supervisor.authority challenge previous input result receipt.history)
  let some bytes := unhexCandidate result.stdout
    | throw (IO.userError "sandbox.replay.invalid-output")
  return (bytes, receipt)

/-- Four self-contained images, ordered hex lines on stdin and one hex value
on stdout. Only the comparator receives the reference. The product is the
current builder's output. Both verifiers belong to the trusted supervisor. -/
def run (observer : Option Observer) (supervisor : Supervisor) (p : Policy)
    (renderer builder comparator generation verification reference : ByteArray) :
    IO (List Receipt) := do
  let some arm := observer | throw (IO.userError "sandbox.replay.observer-required")
  IO.ofExcept (validatePolicy supervisor.authority p)
  unless ← supervisor.verifyPolicy p do throw (IO.userError "sandbox.replay.unauthenticated-policy")
  pinned "renderer" p.renderer.sha256 renderer
  pinned "builder" p.builder.sha256 builder
  pinned "comparator" p.comparator.sha256 comparator
  pinned "generation" p.generation generation
  pinned "verification" p.verification verification
  pinned "reference" p.reference reference
  let runId := hexStrBA (← IO.getRandomBytes 16)
  let launchStage := step supervisor arm p runId
  let (source, rendered) ← launchStage [] .renderer renderer [generation]
  let (product, built) ← launchStage [rendered] .builder builder [source]
  let (observed, ran) ← launchStage [rendered, built] .product product [verification]
  let (answer, compared) ← launchStage [rendered, built, ran] .comparator comparator
    [source, product, observed, reference]
  unless answer == "equal".toUTF8 do throw (IO.userError "sandbox.replay.comparison")
  return [rendered, built, ran, compared]

end Stages

end NoemaShell.Sandbox
