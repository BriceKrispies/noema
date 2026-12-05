import Noema.Backend.Host
import Noema.Graph.DataEval
import Noema.Persist.Hex
import Std.Time
/-!
# Native runtime (imperative shell)

The runtime linked into every native executable produced by `Noema.Backend.genLean`.
It contains no semantic decisions:

* primitives are `Noema.Backend.primApply` (= `Noema.Prim.eval`, as in the IR machine);
* an effect request is decided by the pure `Noema.Backend.hostPlan` (which calls
  `Noema.Authority.authorize` on the effective authority embedded in the program);
  a denial ends the run with the structured outcome `denied`; only an allowed request
  becomes a `HostAction`, which this module executes (console, clock, random,
  filesystem under the run's root).  Network kinds never reach this module: the plan
  refuses them because the OS sandbox gives the process no network.
* the last line of stdout is the JSON outcome (`RunOutcome.json`), preceded by a
  newline, and the exit code is `RunOutcome.exitCode`.

Run-time input (`runMainInput`, WG-6261): a program whose entry takes an argument reads it at start
from the first line of standard input, as the hex text of a data value's compact canonical encoding
(`Noema.DataVal.encode`); the shell writes it there (`exec.native` with `input`).  Reading it is
not an effect of the program and needs no grant: the caller chose the data, as it chooses the
program.  Later lines of standard input remain the console (`host.console.read`).

Arguments: `--fs-root DIR` (filesystem root for `host.fs.*`; without it every
filesystem action is a host error), `--manifest` (print the authority manifest and exit).
-/
namespace NoemaShell.Rt

open Noema Noema.Compile Noema.Backend

abbrev NV := IRValue

structure RtCtx where
  authority : Noema.Authority.EffectiveAuthority
  fsRoot : Option System.FilePath

abbrev RtM := ReaderT RtCtx (ExceptT RunOutcome IO)

instance : Inhabited (RtM NV) := ⟨fun _ => throw (.stuck "uninhabited")⟩

@[inline] def nlit (l : Lit) : NV := .lit l
@[inline] def nclo (f : Nat) (env : List NV) : NV := .clo f env
@[inline] def ncon (t : TypeId) (k : Nat) (fs : List NV) : NV := .con t k fs

@[inline] def bindV (m : RtM NV) (k : NV → RtM NV) : RtM NV := m >>= k
@[inline] def pureV (v : NV) : RtM NV := pure v
def stuckV (w : String) : RtM NV := throw (.stuck w)
def failV (m : String) : RtM NV := throw (.failed m)

def envGet (env : List NV) (i : Nat) : RtM NV :=
  match env[i]? with
  | some v => pure v
  | none => stuckV "unbound variable"

def primV (p : Prim) (vs : List NV) : RtM NV :=
  match primApply p vs with
  | .ok v => pure v
  | .failed m => failV m
  | .stuck w => stuckV w

@[inline] def iteV (c : NV) (t e : Unit → RtM NV) : RtM NV :=
  match c with
  | .lit (.bool b) => if b then t () else e ()
  | _ => stuckV "condition is not a boolean"

/-- `case`: the alternative runs in `fields.reverse ++ env`, the IR machine's environment. -/
@[inline] def caseV (s : NV) (env : List NV) (alt : Nat → List NV → RtM NV) : RtM NV :=
  match s with
  | .con _ c vs => alt c (vs.reverse ++ env)
  | _ => stuckV "case on a non-constructor"

def resolve (ctx : RtCtx) (p : List String) : IO System.FilePath :=
  match ctx.fsRoot with
  | some root => pure (p.foldl (fun (acc : System.FilePath) (c : String) => acc / c) root)
  | none => throw (IO.userError "no filesystem root supplied")

/-- Execute an allowed host action. -/
def execHost (ctx : RtCtx) : HostAction → IO NV
  | .consoleWrite s => do
    let out ← IO.getStdout
    out.putStr s
    out.flush
    pure (.lit .unit)
  | .consoleRead => do
    let line ← (← IO.getStdin).getLine
    pure (.lit (.str (String.ofList (line.toList.reverse.dropWhile (fun c => c == '\n' || c == '\r')).reverse)))
  | .clock => do
    let t ← Std.Time.Timestamp.now
    pure (.lit (.int t.toMillisecondsSinceUnixEpoch.val))
  | .random => do
    let b ← IO.getRandomBytes 8
    pure (.lit (.u64 (b.foldl (fun acc x => acc * 256 + x.toUInt64) 0)))
  | .fsRead p => do
    let f ← resolve ctx p
    pure (.lit (.str (← IO.FS.readFile f)))
  | .fsWrite p d => do
    IO.FS.writeFile (← resolve ctx p) d
    pure (.lit .unit)
  | .fsCreate p => do
    let h ← IO.FS.Handle.mk (← resolve ctx p) .writeNew
    h.flush
    pure (.lit .unit)
  | .fsDelete p => do
    IO.FS.removeFile (← resolve ctx p)
    pure (.lit .unit)
  | .fsList p => do
    let es ← (← resolve ctx p).readDir
    let names := es.toList.map (·.fileName)
    pure (.lit (.str ("\n".intercalate (names.mergeSort (fun a b => decide (a ≤ b))))))
  | .fsMeta p => do
    let md ← (← resolve ctx p).metadata
    pure (.lit (.int md.byteSize.toNat))
  | .toolRun _ _ _ =>
    throw (IO.userError "host.tool.run is brokered by the shell (the sandboxed executable cannot start processes)")

/-- `perform op v`: pure decision, then (only if allowed) the host action. -/
def performV (op : EffId) (v : NV) : RtM NV := fun ctx =>
  match hostPlan ctx.authority op v with
  | .error o => throw o
  | .ok a => do
    match ← (execHost ctx a).toBaseIO with
    | .ok r => pure r
    | .error e => throw (.hostError op (toString e))

def parseArgs (ctx : RtCtx) : List String → Except String (RtCtx × Bool)
  | [] => .ok (ctx, false)
  | "--fs-root" :: d :: rest => parseArgs { ctx with fsRoot := some d } rest
  | "--manifest" :: _ => .ok (ctx, true)
  | x :: _ => .error s!"unexpected argument {x}"

/-- Entry point of a generated program. -/
def runMain (auth : Noema.Authority.EffectiveAuthority) (manifestJson : String) (args : List String)
    (entry : Unit → RtM NV) : IO UInt32 := do
  let out ← IO.getStdout
  match parseArgs ⟨auth, none⟩ args with
  | .error e =>
    IO.eprintln e
    return usageExitCode.toUInt32
  | .ok (_, true) =>
    out.putStrLn manifestJson
    return 0
  | .ok (ctx, false) =>
    let r ← (entry () ctx).run
    let o : RunOutcome := match r with
      | .ok v => .value v
      | .error o => o
    out.putStr ("\n" ++ o.json ++ "\n")
    out.flush
    return o.exitCode.toUInt32

/-- The run-time input: the first line of standard input, the hex text of a data value's compact
encoding, decoded and converted to a runtime value.  Malformed input fails the run. -/
def readInputV : RtM NV := fun _ => do
  let line ← (← IO.getStdin).getLine
  let h := String.ofList (line.toList.filter fun c => c.toNat != 10 && c.toNat != 13)
  match Noema.Persist.unhex h with
  | none => throw (.failed "input: malformed hex")
  | some bs =>
    match Noema.DataVal.decode bs with
    | none => throw (.failed "input: malformed compact data encoding")
    | some d => pure d.toIR

/-- Entry point of a generated program whose entry is a function of a run-time input
(`Noema.Backend.genLean` with `input := true`): read the input, evaluate the entry, apply it. -/
def runMainInput (auth : Noema.Authority.EffectiveAuthority) (manifestJson : String) (args : List String)
    (entry : Unit → RtM NV) (apply : NV → NV → RtM NV) : IO UInt32 :=
  runMain auth manifestJson args fun _ =>
    bindV readInputV fun x => bindV (entry ()) fun f => apply f x

end NoemaShell.Rt
