import NoemaShell.Telemetry
import NoemaShell.Sandbox
open NoemaShell.Sandbox

/-- `noema-sandbox-demo EXE [--stdin FILE | --grant-r DIR | --grant-w DIR | --mem B | --cpu MS | --wall MS | --profile NAME]... -- ARGS`
Runs `EXE` through the sandbox, prints its stdout/stderr, then `EXIT <code> timedOut=.. mem=.. cpu=..`.
`noema-sandbox-demo --profile-sid NAME` prints `SID <sid>`, the AppContainer SID a launch with `--profile NAME`
runs under (no profile is created). -/
def parse (cfg : SandboxConfig) : List String → Except String (SandboxConfig × List String)
  | "--grant-r" :: d :: rest => parse { cfg with grants := cfg.grants ++ [{ path := d }] } rest
  | "--grant-w" :: d :: rest => parse { cfg with grants := cfg.grants ++ [{ path := d, write := true }] } rest
  | "--stage-cap" :: n :: rest => parse { cfg with stageCap := n } rest
  | "--profile" :: n :: rest => parse { cfg with profile := n } rest
  | "--env" :: kv :: rest => (match kv.splitOn "=" with | k :: v => parse { cfg with env := cfg.env ++ [(k, "=".intercalate v)] } rest | _ => .error "bad --env") 
  | "--stage" :: f :: rest => parse { cfg with stage := cfg.stage ++ [f] } rest
  | "--mem" :: n :: rest => parse { cfg with memoryLimitBytes := (n.foldl (fun a c => a * 10 + (c.toNat - 48)) 0) } rest
  | "--cpu" :: n :: rest => parse { cfg with cpuLimitMs := (n.foldl (fun a c => a * 10 + (c.toNat - 48)) 0) } rest
  | "--wall" :: n :: rest => parse { cfg with wallTimeoutMs := (n.foldl (fun a c => a * 10 + (c.toNat - 48)) 0) } rest
  | "--" :: rest => .ok (cfg, rest)
  | [] => .ok (cfg, [])
  | x :: _ => .error s!"unexpected {x}"

/-- `--stdin FILE` before `--`: the file is the executable's standard input (default: empty). -/
def takeStdin : List String → Option String × List String
  | "--stdin" :: f :: rest => (some f, rest)
  | "--" :: rest => (none, "--" :: rest)
  | x :: rest => let (s, r) := takeStdin rest; (s, x :: r)
  | [] => (none, [])

def main (args : List String) : IO UInt32 := NoemaShell.Telemetry.withSwitch args fun args => do
  match args with
  | [] => IO.eprintln "usage: noema-sandbox-demo EXE [options] -- ARGS"; return 2
  | ["--profile-sid", name] =>
    -- the SID a launch with `--profile name` will run under; creates nothing (a supervisor grants its pipe to it)
    try IO.println s!"SID {← profileSid name}"; return 0
    catch e => IO.eprintln s!"PROFILE-ERROR {e}"; return 3
  | exe :: rest =>
    let (stdinFile, rest) := takeStdin rest
    match parse {} rest with
    | .error e => IO.eprintln e; return 2
    | .ok (cfg, a) =>
      try
        let stdin ← match stdinFile with
          | some f => IO.FS.readFile f
          | none => pure ""
        let r ← launch exe a stdin cfg
        IO.print r.stdout
        IO.eprint r.stderr
        IO.println s!"EXIT {r.exitCode} timedOut={r.timedOut} mem={r.memoryLimitHit} cpu={r.cpuLimitHit}"
        return 0
      catch e => IO.eprintln s!"LAUNCH-ERROR {e}"; return 3
