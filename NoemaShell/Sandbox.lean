/-!
# Native-executable sandbox (imperative shell)

`launch` runs a native executable inside the Windows isolation layer
implemented in `ffi/noema_sandbox.c` (AppContainer without capabilities, Job
Object, exact handle list, empty environment, per-launch staged executable,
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
  deriving Repr

structure SandboxConfig where
  memoryLimitBytes : Nat := 256 * 1024 * 1024
  cpuLimitMs : Nat := 5000
  wallTimeoutMs : Nat := 10000
  grants : List Grant := []
  /-- Files copied next to the staged executable (pinned runtime libraries); read-only. -/
  stage : List String := []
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
  deriving Repr

@[extern "noema_sandbox_launch"]
private opaque launchRaw (exe : @& String) (args : @& Array String) (stdin : @& String)
    (mem cpu wall : UInt64) (grantPaths : @& Array String) (grantModes : @& Array String) (stage : @& Array String) (env : @& Array String) :
    IO (Array String)

def launch (exe : String) (args : List String) (stdin : String) (cfg : SandboxConfig) :
    IO SandboxResult := do
  unless System.Platform.isWindows do
    throw (IO.userError "sandbox not implemented on this platform; refusing to run")
  match cfg.network with
  | .none => pure ()
  let paths := cfg.grants.toArray.map (·.path)
  let modes := cfg.grants.toArray.map (fun g => if g.write then "w" else "r")
  let r ← launchRaw exe args.toArray stdin cfg.memoryLimitBytes.toUInt64 cfg.cpuLimitMs.toUInt64
    cfg.wallTimeoutMs.toUInt64 paths modes cfg.stage.toArray
    (cfg.env.toArray.map fun (k, v) => k ++ "=" ++ v)
  if h : r.size = 6 then
    pure { exitCode := (r[0].foldl (fun n c => n * 10 + (c.toNat - 48)) 0).toUInt32, timedOut := r[1] == "1", memoryLimitHit := r[2] == "1"
           cpuLimitHit := r[3] == "1", stdout := r[4], stderr := r[5] }
  else throw (IO.userError "sandbox: malformed launcher result; refusing")

end NoemaShell.Sandbox
