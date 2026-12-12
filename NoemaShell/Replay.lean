import NoemaShell.Sandbox
import NoemaShell.Harness
/-!
# Input-side trace replay (WG-6271)

The general half of replaying a recorded host trace through a pinned executable.  The executable is treated as a
function from host responses to commands: the harness feeds it the recorded responses one step at a time, and
checks the commands it emits against the recorded command stream.  Nothing here knows what the commands mean;
a plugin supplies the trace (converted to this format) and the executable.

## Trace file (`trace.jsonl`, UTF-8)

One JSON object per line, one line per step, in order:

    {"in": "<the step's host responses, one line>", "out": ["<command>", ...]}

`in` must not contain a line break.  Each `out` entry is one command: one line, not empty, not `END`.

## Protocol to the executable

* stdin: one line per step, the step's `in` followed by a line break, all steps in order, then end of input.
* stdout: for each step, its commands one per line, then one line `END`.  Nothing else.  A trailing `\r` on a
  line is dropped (text-mode stdio on Windows).
* exit code 0 and no sandbox limit hit; otherwise the run is refused.

## Verdict

* `refused`: the trace file lies inside one of the run's read grants (checked before launch, nothing runs), or
  the sandbox ended abnormally.  Nothing is compared.
* `divergent`: the first command (or step) whose emitted line differs from the recorded one, with its step and
  command index, the expected and the actual line.  A different number of steps is divergent too, and so is
  output after the last `END`.
* `replayed`: every step's commands equal the recorded ones.  The result reports the command count and a stream
  hash, the SHA-256 of every emitted command line followed by a line break, each step followed by `END` and a line
  break.  The harness computes both from the bytes the executable wrote and computes the same hash from the trace.

## Trust

The executable is never granted the trace file and it is not copied into the run directory.  Its input is the
stdin text, so it cannot reach the trace by a path.  The command stream it emits is compared, not trusted; a
program that echoes its input back produces `in` lines where the recorded commands are, and is divergent.
What is not covered: the executable's own correctness beyond the recorded trace, and the streams of traces
larger than the sandbox's 256 MiB stdout cap (such a run is refused, `sandbox.output-limit`: the launcher never hands
back output cut short, WG-6742); a plugin that needs larger traces must chunk its steps.
-/
namespace NoemaShell.Replay
open Noema Noema.Json NoemaShell.Sandbox NoemaShell.Harness

/-- One step of a trace: the host responses it receives and the commands the executable must emit. -/
structure TraceStep where
  input : String
  commands : List String
  deriving Repr, BEq

def endMarker : String := "END"

/-- One trace line, parsed. -/
def parseStep (lineNo : Nat) (line : String) : Except String TraceStep := do
  let j ← match parse line with
    | .ok j => pure j
    | .error e => throw s!"line {lineNo}: not JSON ({e})"
  let input ← match j.get? "in" with
    | some (.str s) => pure s
    | _ => throw s!"line {lineNo}: 'in' must be a string"
  if input.contains '\n' || input.contains '\r' then throw s!"line {lineNo}: 'in' must be one line"
  let cmds ← match j.get? "out" with
    | some (.arr xs) => xs.mapM fun x =>
        match x with
        | .str c =>
          if c.isEmpty || c == endMarker || c.contains '\n' || c.contains '\r' then
            throw s!"line {lineNo}: bad command {c.quote}"
          else pure c
        | _ => throw s!"line {lineNo}: commands must be strings"
    | _ => throw s!"line {lineNo}: 'out' must be an array"
  pure { input, commands := cmds }

/-- The steps of a trace file's text, in order.  Blank lines are skipped. -/
def parseTrace (txt : String) : Except String (List TraceStep) := do
  let lines := (txt.splitOn "\n").filter fun l => !l.trimAscii.toString.isEmpty
  let mut out : Array TraceStep := #[]
  let mut n := 0
  for l in lines do
    n := n + 1
    out := out.push (← parseStep n l.trimAscii.toString)
  pure out.toList

/-- The command lines of each step of an executable's stdout, split at `END`. -/
def splitSteps (out : String) : Except String (List (List String)) := do
  let ls := (out.splitOn "\n").map fun l => if l.endsWith "\r" then String.ofList l.toList.dropLast else l
  let ls := match ls.getLast? with
    | some "" => ls.dropLast
    | _ => ls
  let mut groups : Array (List String) := #[]
  let mut cur : Array String := #[]
  for l in ls do
    if l == endMarker then
      groups := groups.push cur.toList
      cur := #[]
    else cur := cur.push l
  unless cur.isEmpty do throw s!"output after the last {endMarker}"
  pure groups.toList

/-- The stream the protocol defines: every command with a line break, each step closed by `END` and a line break. -/
def streamText (steps : List (List String)) : String :=
  String.join (steps.map fun cs => String.join (cs.map (· ++ "\n")) ++ endMarker ++ "\n")

def diffJ (step cmd : Nat) (want got : Option String) : J :=
  .obj [("step", .num step), ("command", .num cmd),
        ("expected", match want with | some s => .str s | none => .null),
        ("actual", match got with | some s => .str s | none => .null)]

/-- The first difference between the commands of one step. -/
def divergeCommands (step : Nat) : Nat → List String → List String → Option J
  | _, [], [] => none
  | j, c :: cr, d :: dr => if c == d then divergeCommands step (j + 1) cr dr else some (diffJ step j (some c) (some d))
  | j, c :: _, [] => some (diffJ step j (some c) none)
  | j, [], d :: _ => some (diffJ step j none (some d))

/-- The first difference between the recorded steps and the emitted ones. -/
def divergeSteps : Nat → List (List String) → List (List String) → Option J
  | _, [], [] => none
  | i, w :: wr, g :: gr =>
    match divergeCommands i 0 w g with
    | some d => some d
    | none => divergeSteps (i + 1) wr gr
  | i, _ :: _, [] => some (.obj [("step", .num i), ("problem", .str "the executable answered fewer steps than the trace")])
  | i, [], _ :: _ => some (.obj [("step", .num i), ("problem", .str "the executable answered more steps than the trace")])

/-- The outcome of a replay. -/
structure Outcome where
  verdict : String
  reason : String := ""
  steps : Nat := 0
  commands : Nat := 0
  streamSha256 : String := ""
  expectedSha256 : String := ""
  divergence : J := .null
  sandbox : J := .null

def Outcome.toJ (o : Outcome) : J :=
  .obj [("verdict", .str o.verdict), ("reason", .str o.reason), ("steps", .num o.steps), ("commands", .num o.commands),
        ("streamSha256", .str o.streamSha256), ("expectedSha256", .str o.expectedSha256),
        ("divergence", o.divergence), ("sandbox", o.sandbox)]

/-- The count and stream hash of a recorded trace. -/
def expectedOf (steps : List TraceStep) : Nat × String :=
  let gs := steps.map (·.commands)
  (gs.foldl (fun n cs => n + cs.length) 0, sha256Text (streamText gs))

/-- Case-insensitive, slash-normalised containment of the path `f` in the directory `d`. -/
def isInside (f d : String) : Bool :=
  let f' := (slashes f).toLower
  let d0 := (slashes d).toLower
  let d' := if d0.endsWith "/" then String.ofList d0.toList.dropLast else d0
  f' == d' || f'.startsWith (d' ++ "/")

/-- Replay `steps` through `exe args` under `cfg`.  The trace file `traceFile` must exist and lie outside every
read grant of `cfg`; the trace text itself is never given to the executable. -/
def replay (exe : String) (args : List String) (cfg : SandboxConfig) (traceFile : System.FilePath)
    (steps : List TraceStep) : IO Outcome := do
  let tf ← IO.FS.realPath traceFile
  for g in cfg.grants do
    let gp ← try IO.FS.realPath g.path catch _ => pure (System.FilePath.mk g.path)
    if isInside tf.toString gp.toString then
      let (n, sha) := expectedOf steps
      return { verdict := "refused", reason := s!"the trace file lies inside the read grant {g.path}",
               steps := steps.length, commands := n, expectedSha256 := sha }
  let (wantN, wantSha) := expectedOf steps
  let stdin := String.join (steps.map fun s => s.input ++ "\n")
  let r ← try launch exe args stdin cfg
    catch e => return { verdict := "refused", reason := toString e, steps := steps.length, commands := wantN,
                        expectedSha256 := wantSha }
  let sb : J := .obj [("exitCode", .num r.exitCode.toNat), ("timedOut", .bool r.timedOut),
                      ("memoryLimitHit", .bool r.memoryLimitHit), ("cpuLimitHit", .bool r.cpuLimitHit)]
  if r.exitCode != 0 || r.timedOut || r.memoryLimitHit || r.cpuLimitHit then
    return { verdict := "refused", reason := s!"the run ended abnormally (exit {r.exitCode})",
             steps := steps.length, commands := wantN, expectedSha256 := wantSha, sandbox := sb }
  match splitSteps r.stdout with
  | .error e =>
    return { verdict := "divergent", reason := e, steps := steps.length, commands := wantN,
             expectedSha256 := wantSha, sandbox := sb }
  | .ok got =>
    let gotN := got.foldl (fun n cs => n + cs.length) 0
    let gotSha := sha256Text (streamText got)
    match divergeSteps 0 (steps.map (·.commands)) got with
    | some d =>
      return { verdict := "divergent", reason := "an emitted line differs from the recorded stream",
               steps := got.length, commands := gotN, streamSha256 := gotSha, expectedSha256 := wantSha,
               divergence := d, sandbox := sb }
    | none =>
      return { verdict := "replayed", steps := got.length, commands := gotN, streamSha256 := gotSha,
               expectedSha256 := wantSha, sandbox := sb }

end NoemaShell.Replay
