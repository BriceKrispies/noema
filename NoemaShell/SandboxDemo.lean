import NoemaShell.Telemetry
import NoemaShell.Sandbox
open NoemaShell.Sandbox

/-- `noema-sandbox-demo EXE [--stdin FILE | --grant-r DIR | --grant-w DIR | --grant-v DIR (read/write, no execute) | --grant-u DIR (as -v, plus traverse on directories) | --grant-tree-r DIR | --grant-tree-d DIR (a tree grant, kept and reused, WG-6713) | --mem B | --cpu MS | --wall MS | --child-pipes | --procs N | --stage-cap CAP | --tree-root DIR | --temp | --tree REL=SRC | --profile NAME]... -- ARGS`
Runs `EXE` through the sandbox, prints its stdout/stderr, then
`EXIT <code> timedOut=.. mem=.. cpu=.. userMs=.. kernelMs=.. peakMemBytes=.. wallMs=..`: the job object's total user and
kernel CPU time (ms), its peak memory (bytes) and the wall time (ms); `?` for any figure the job could not report.
`noema-sandbox-demo --profile-sid NAME` prints `SID <sid>`, the AppContainer SID a launch with `--profile NAME`
runs under (no profile is created).  `--tree-list` prints the recorded tree grants; `--tree-revoke DIR` removes the
tree grants of DIR. -/
def parse (cfg : SandboxConfig) : List String → Except String (SandboxConfig × List String)
  | "--grant-r" :: d :: rest => parse { cfg with grants := cfg.grants ++ [{ path := d }] } rest
  | "--grant-w" :: d :: rest => parse { cfg with grants := cfg.grants ++ [{ path := d, write := true }] } rest
  | "--grant-v" :: d :: rest => parse { cfg with grants := cfg.grants ++ [{ path := d, write := true, data := true }] } rest
  | "--grant-tree-r" :: d :: rest => parse { cfg with grants := cfg.grants ++ [{ path := d, tree := true }] } rest
  | "--grant-tree-d" :: d :: rest => parse { cfg with grants := cfg.grants ++ [{ path := d, tree := true, data := true }] } rest
  | "--grant-u" :: d :: rest => parse { cfg with grants := cfg.grants ++ [{ path := d, write := true, data := true, traverse := true }] } rest
  | "--stage-cap" :: n :: rest => parse { cfg with stageCap := n } rest
  | "--tree-root" :: d :: rest => parse { cfg with treeRoot := d } rest
  | "--temp" :: rest => parse { cfg with temp := true } rest
  | "--profile" :: n :: rest => parse { cfg with profile := n } rest
  | "--env" :: kv :: rest => (match kv.splitOn "=" with | k :: v => parse { cfg with env := cfg.env ++ [(k, "=".intercalate v)] } rest | _ => .error "bad --env") 
  | "--stage" :: f :: rest => parse { cfg with stage := cfg.stage ++ [f] } rest
  | "--mem" :: n :: rest => parse { cfg with memoryLimitBytes := (n.foldl (fun a c => a * 10 + (c.toNat - 48)) 0) } rest
  | "--cpu" :: n :: rest => parse { cfg with cpuLimitMs := (n.foldl (fun a c => a * 10 + (c.toNat - 48)) 0) } rest
  | "--tree" :: rs :: rest =>
    -- REL=SRC: a pinned file placed in the staging tree at REL (executable there; the only place a child can start from)
    (match rs.splitOn "=" with
     | rel :: src => parse { cfg with tree := cfg.tree ++ [(rel, "=".intercalate src)] } rest
     | _ => .error "bad --tree")
  | "--child-pipes" :: rest => parse { cfg with childPipes := true } rest
  | "--procs" :: n :: rest => parse { cfg with maxProcs := (n.foldl (fun a c => a * 10 + (c.toNat - 48)) 0) } rest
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
  | ["--prepare-stage", dir, cap] =>
    -- give the capability CAP a permanent read+execute ACE on DIR (a persistent staged tree), as `Sandbox.prepareStage`
    try prepareStage dir cap; IO.println "PREPARED"; return 0
    catch e => IO.eprintln s!"PREPARE-ERROR {e}"; return 3
  | ["--tree-revoke", dir] =>
    -- remove the tree grants of DIR (WG-6713)
    try IO.println s!"REVOKED {← treeRevoke dir}"; return 0
    catch e => IO.eprintln s!"REVOKE-ERROR {e}"; return 3
  | ["--tree-list"] =>
    try (← treeList).forM (IO.println ·); return 0
    catch e => IO.eprintln s!"LIST-ERROR {e}"; return 3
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
        -- the job's figures as attributes of the launcher's own span (WG-6711): a stage killed at its wall or memory
        -- limit still has its CPU, peak memory and wall time in the launcher's trace
        let r ← NoemaShell.Telemetry.span "sandbox.run" do
          let r ← launch exe a stdin cfg
          NoemaShell.Telemetry.attr "exe" (fun _ => exe)
          NoemaShell.Telemetry.attrNat "exit" (fun _ => r.exitCode.toNat)
          NoemaShell.Telemetry.attrNat "timed_out" (fun _ => if r.timedOut then 1 else 0)
          NoemaShell.Telemetry.attrNat "mem_limit_hit" (fun _ => if r.memoryLimitHit then 1 else 0)
          NoemaShell.Telemetry.attrNat "cpu_limit_hit" (fun _ => if r.cpuLimitHit then 1 else 0)
          if let some v := r.userMs then NoemaShell.Telemetry.attrNat "user_ms" (fun _ => v)
          if let some v := r.kernelMs then NoemaShell.Telemetry.attrNat "kernel_ms" (fun _ => v)
          if let some v := r.peakMemBytes then NoemaShell.Telemetry.attrNat "peak_mem_bytes" (fun _ => v)
          if let some v := r.wallMs then NoemaShell.Telemetry.attrNat "wall_ms" (fun _ => v)
          pure r
        IO.print r.stdout
        IO.eprint r.stderr
        let figure := fun (n : Option Nat) => match n with | some v => toString v | none => "?"
        IO.println s!"EXIT {r.exitCode} timedOut={r.timedOut} mem={r.memoryLimitHit} cpu={r.cpuLimitHit} userMs={figure r.userMs} kernelMs={figure r.kernelMs} peakMemBytes={figure r.peakMemBytes} wallMs={figure r.wallMs}"
        return 0
      catch e => IO.eprintln s!"LAUNCH-ERROR {e}"; return 3
