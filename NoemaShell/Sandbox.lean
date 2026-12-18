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
  deriving Repr

@[extern "noema_sandbox_launch"]
private opaque launchRaw (exe : @& String) (args : @& Array String) (stdin : @& String)
    (mem cpu wall : UInt64) (grantPaths : @& Array String) (grantModes : @& Array String) (stage : @& Array String) (env : @& Array String)
    (maxProcs : UInt64) (treeRel : @& Array String) (treeSrc : @& Array String) (exeRel : @& String) (stageCap : @& String)
    (profile : @& String) (temp : Bool) (treeRoot : @& String) (image : @& ByteArray) : IO (Array String)
-- the result array: [exitCode, timedOut, memoryHit, cpuHit, stdout, stderr, userMs, kernelMs, peakMemBytes, wallMs,
-- output]; the four figures are "?" when the job could not be queried, and `output` is "" when stdout and stderr are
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
    (cfg.tree.toArray.map (·.1)) (cfg.tree.toArray.map (·.2)) cfg.exeRel cfg.stageCap cfg.profile cfg.temp cfg.treeRoot image)
  if h : r.size = 11 then
    let problem := r[10]'(by omega)
    unless problem.isEmpty do
      throw (IO.userError s!"{outputLimitName}: the program's output was not kept whole ({problem}); refused, exit {r[0]'(by omega)}, wallMs {r[9]'(by omega)}")
    pure { exitCode := (r[0].foldl (fun n c => n * 10 + (c.toNat - 48)) 0).toUInt32, timedOut := r[1] == "1", memoryLimitHit := r[2] == "1"
           cpuLimitHit := r[3] == "1", stdout := r[4], stderr := r[5],
           userMs := (r[6]'(by omega)).toNat?, kernelMs := (r[7]'(by omega)).toNat?,
           peakMemBytes := (r[8]'(by omega)).toNat?, wallMs := (r[9]'(by omega)).toNat? }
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

/-- A frozen observer identity for an ordinary, unlinked runtime file. The
observer resolves the final path and reports an alias separately. -/
structure Read where
  path : String
  sha256 : String
  deriving BEq, Repr

structure Tool where
  sha256 : String
  reads : List Read

/-- Pins come from the supervisor, independently of the images and their
output. The reader and writers must be linked into the renderer. -/
structure Policy where
  renderer : Tool
  builder : Tool
  product : Tool
  comparator : Tool
  generation : String
  verification : String
  reference : String

inductive Access where
  | start (image : String)
  | read (file : Read)
  | stdin (digest : String)
  | stdout (digest : String)
  | exit (code : UInt32)
  | refused (reason : String)
  | child (image : String)
  | network (address : String)
  | alias (path : String)
  | write (path : String)
  deriving BEq, Repr

structure History where
  sid : String
  events : List Access
  complete : Bool := false

/-- Trusted host observer. Arm before creating the child, then drain and
archive its history (including denials) after teardown. The child has no
channel for supplying a history. AppContainer alone is insufficient. -/
abbrev Observer := String → IO (IO History)

private def validDigest (s : String) : Bool :=
  s.utf8ByteSize == 64 && (unhexCandidate s).isSome

private def validTool (t : Tool) : Bool :=
  validDigest t.sha256 && t.reads.all fun r =>
    !r.path.isEmpty && !r.path.contains '\x00' && validDigest r.sha256

/-- Require a complete history tied to the fresh SID. Each pipe is reported
as a whole-stream digest. Reads are compared in order, preserving repetitions. -/
def check (tool : Tool) (sid input : String) (r : SandboxResult) (h : History) : Except String Unit := do
  unless validTool tool do throw "sandbox.replay.invalid-tool"
  unless h.complete && !sid.isEmpty && h.sid == sid do throw "sandbox.replay.incomplete-history"
  for a in h.events do
    match a with
    | .refused _ | .child _ | .network _ | .alias _ | .write _ =>
      throw s!"sandbox.replay.forbidden-access {reprStr a}"
    | _ => pure ()
  let reads := h.events.filterMap fun | .read f => some f | _ => none
  unless reads == tool.reads do throw "sandbox.replay.read-history"
  let events := h.events.filter fun | .read _ => false | _ => true
  unless h.events.head? == some (.start tool.sha256) && h.events.getLast? == some (.exit r.exitCode) &&
      events == [.start tool.sha256, .stdin (sha256HexBA input.toUTF8),
        .stdout (sha256HexBA r.stdout.toUTF8), .exit r.exitCode] do throw "sandbox.replay.process-history"
  unless r.exitCode == 0 && !r.timedOut && !r.memoryLimitHit && !r.cpuLimitHit && r.stderr.isEmpty do
    throw "sandbox.replay.abnormal-exit"

private def pinned (name pin : String) (data : ByteArray) : IO Unit := do
  unless data.size > 0 && sha256HexBA data == pin do throw (IO.userError s!"sandbox.replay.pin {name}")

private def step (arm : Observer) (tool : Tool) (image : ByteArray) (inputs : List ByteArray) :
    IO (ByteArray × History) := do
  let profile := "noema.run." ++ hexStrBA (← IO.getRandomBytes 16)
  let sid ← profileSid profile
  let input := String.join (inputs.map fun b => hexStrBA b ++ "\n")
  let finish ← arm sid
  let result ← try
      launchImpl "replay.exe" [] input { profile } image
    catch e =>
      let _ ← finish
      throw e
  let history ← finish
  IO.ofExcept (check tool sid input result history)
  let some bytes := unhexCandidate result.stdout
    | throw (IO.userError "sandbox.replay.invalid-output")
  return (bytes, history)

/-- A narrow four-process protocol for self-contained tools, with no host
paths, arguments, inherited environment, temp, persistent capabilities or
children. Stdin has one lower-case hex line per input. Stdout is a single
hex value without a newline. Only the comparator receives the reference.
The executable is always the current builder's output. -/
def run (observer : Option Observer) (p : Policy)
    (renderer builder comparator generation verification reference : ByteArray) :
    IO (List History) := do
  let some arm := observer | throw (IO.userError "sandbox.replay.observer-required")
  let tools := [p.renderer, p.builder, p.product, p.comparator]
  unless tools.all validTool do throw (IO.userError "sandbox.replay.invalid-tool")
  let keys := tools.map (·.sha256)
  unless keys.eraseDups == keys do throw (IO.userError "sandbox.replay.shared-image")
  pinned "renderer" p.renderer.sha256 renderer
  pinned "builder" p.builder.sha256 builder
  pinned "comparator" p.comparator.sha256 comparator
  pinned "generation" p.generation generation
  pinned "verification" p.verification verification
  pinned "reference" p.reference reference
  let (source, renderHistory) ← step arm p.renderer renderer [generation]
  let (product, buildHistory) ← step arm p.builder builder [source]
  pinned "product" p.product.sha256 product
  let (observed, runHistory) ← step arm p.product product [verification]
  let (answer, compareHistory) ← step arm p.comparator comparator [source, product, observed, reference]
  unless answer == "equal".toUTF8 do throw (IO.userError "sandbox.replay.comparison")
  return [renderHistory, buildHistory, runHistory, compareHistory]

end Stages

end NoemaShell.Sandbox
