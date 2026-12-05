import Noema.Backend.Host
import NoemaShell.Sandbox
/-!
# Native runner (imperative shell)

`runNative exe eff fsRoot` launches a native executable built by
`NoemaShell.NativeBuild` through `NoemaShell.Sandbox.launch` (AppContainer without
capabilities, job object, no network, explicit directory grants), so the OS enforces the
filesystem part of the program's effective authority and nothing more:

* directory grants are derived from the effective policy
  (`Noema.Authority.effective requested permitted granted`): every filesystem capability
  scoped to `.path root` grants the directory `fsRoot/root`; a `.any` scope grants
  `fsRoot` itself.  Read kinds (`fsRead`, `fsList`, `fsMeta`) give read access; write
  kinds (`fsWrite`, `fsCreate`, `fsDelete`) give read+write.  Granted directories must
  exist (the sandbox refuses to run otherwise).
* no other capability has an OS counterpart: console output is the stdout pipe (the
  runtime writes it only after an allowed `host.console.write`), and the network does
  not exist inside the sandbox.

The result separates the console output, the final JSON outcome line, the exit code
and the limit flags.
-/
namespace NoemaShell.NativeRun

open Noema.Authority NoemaShell.Sandbox

structure NativeResult where
  exitCode : UInt32
  /-- the JSON outcome line (empty if the program printed none, e.g. it was killed) -/
  outcome : String
  /-- console output: stdout without the runtime's final newline + outcome line -/
  console : String
  stderr : String
  timedOut : Bool
  memoryLimitHit : Bool
  cpuLimitHit : Bool

def Kind.isFsRead : Kind → Bool
  | .fsRead | .fsList | .fsMeta => true
  | _ => false

def Kind.isFsWrite : Kind → Bool
  | .fsWrite | .fsCreate | .fsDelete => true
  | _ => false

/-- Directory grants (relative component lists, write flag) of an effective policy. -/
def fsGrants (eff : Policy) : List (List String × Bool) :=
  let raw := eff.filterMap fun c =>
    if Kind.isFsRead c.kind || Kind.isFsWrite c.kind then
      match c.scope with
      | .path root => some (root, Kind.isFsWrite c.kind)
      | .any => some ([], Kind.isFsWrite c.kind)
      | _ => none
    else none
  let dirs := raw.map (·.1) |>.eraseDups
  dirs.map fun d => (d, raw.any fun (d', w) => d' == d && w)

def splitOutcome (stdout : String) : String × String :=
  let lines := stdout.splitOn "\n"
  -- runtime output ends with "\n" ++ outcome ++ "\n": the last element is "" and the
  -- one before is the outcome
  match lines.reverse with
  | "" :: o :: rest =>
    if o.startsWith "{\"outcome\"" then ("\n".intercalate rest.reverse, o) else (stdout, "")
  | _ => (stdout, "")

structure RunLimits where
  memoryLimitBytes : Nat := 256 * 1024 * 1024
  cpuLimitMs : Nat := 10000
  wallTimeoutMs : Nat := 20000

def runNative (exe : System.FilePath) (eff : EffectiveAuthority) (fsRoot : System.FilePath)
    (limits : RunLimits := {}) (stdin : String := "") : IO NativeResult := do
  let fsRoot ← IO.FS.realPath fsRoot
  let pol := effective eff.requested eff.permitted eff.granted
  let grants := (fsGrants pol).map fun (d, w) =>
    ({ path := (d.foldl (fun (acc : System.FilePath) (c : String) => acc / c) fsRoot).toString, write := w } : Grant)
  let cfg : SandboxConfig :=
    { memoryLimitBytes := limits.memoryLimitBytes, cpuLimitMs := limits.cpuLimitMs,
      wallTimeoutMs := limits.wallTimeoutMs, grants }
  let exe ← IO.FS.realPath exe
  let r ← launch exe.toString ["--fs-root", fsRoot.toString] stdin cfg
  let (console, outcome) := splitOutcome r.stdout
  pure { exitCode := r.exitCode, outcome, console, stderr := r.stderr, timedOut := r.timedOut,
         memoryLimitHit := r.memoryLimitHit, cpuLimitHit := r.cpuLimitHit }

end NoemaShell.NativeRun
