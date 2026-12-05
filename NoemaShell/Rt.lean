import Noema.Backend.Host
import Noema.Graph.DataEval
import Noema.Persist.Hex
import Noema.Backend.Scalar
import Noema.Backend.ConstCode
import Std.Time
/-!
# Native runtime (imperative shell)

The runtime linked into every native executable produced by `Noema.Backend.genLean`.
It contains no semantic decisions:

* primitives on statically typed values are the native implementations `Noema.Backend.Sc.*`
  (`Noema.Backend.Native.sound`: they compute `Noema.Prim.eval`); the others are
  `Noema.Backend.primApply` (= `Noema.Prim.eval`, as in the IR machine);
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

/-- The monad of direct functions that reach no effect: failure only, no authority, no host. -/
abbrev PM := Except RunOutcome

/-- What generated code needs from its monad: failing with a structured outcome. -/
class RtMonad (m : Type → Type) extends Monad m where
  throwO {α : Type} : RunOutcome → m α

instance : RtMonad RtM where
  throwO o := throw o

instance : RtMonad PM where
  throwO o := .error o

/-- A pure direct function called from effectful code. -/
@[inline] def liftP {α : Type} (x : PM α) : RtM α :=
  match x with
  | .ok a => pure a
  | .error o => throw o

@[inline] def bindV {m : Type → Type} [Monad m] {α β : Type} (x : m α) (k : α → m β) : m β := x >>= k
@[inline] def pureV (v : NV) : RtM NV := pure v
def stuckV {m : Type → Type} [RtMonad m] {α : Type} (w : String) : m α := RtMonad.throwO (.stuck w)
def failV {m : Type → Type} [RtMonad m] {α : Type} (msg : String) : m α := RtMonad.throwO (.failed msg)

/-- A closed constant embedded as its encoding (`Noema.Backend.encConst`); inlined, so the
decoding is a closed term the compiler evaluates once. -/
@[inline] def constV {m : Type → Type} [RtMonad m] (s : String) : m NV :=
  match decConst s with
  | some v => pure v
  | none => stuckV "constant decoding"

@[inline] def envGet {m : Type → Type} [RtMonad m] (env : List NV) (i : Nat) : m NV :=
  match env[i]? with
  | some v => pure v
  | none => stuckV "unbound variable"

/-- Primitives without a native implementation (and the fallback of native ones on
arguments of an unexpected shape): exactly `primApply`, i.e. `Prim.eval`. -/
def primV {m : Type → Type} [RtMonad m] (p : Prim) (vs : List NV) : m NV :=
  match primApply p vs with
  | .ok v => pure v
  | .failed msg => failV msg
  | .stuck w => stuckV w
  | .call1 _ _ _ | .call2 _ _ _ _ => stuckV "array primitive without a function dispatcher"

/-- Array primitives: `primApply`, calling the function of a `fold`/`map` with the
generated dispatcher and resuming `p.arrK` exactly as the IR machine does
(`Noema.Backend.irPrimFinish_primApply`).  Arrays are Lean `Array`s, updated in
place when unshared. -/
partial def primLoop (call : NV → NV → RtM NV) (p : Prim) (vs : List NV) : RtM NV :=
  match primApply p vs with
  | .ok v => pure v
  | .failed m => failV m
  | .stuck w => stuckV w
  | .call1 f x d => do
    let y ← call f x
    primLoop call p.arrK (d.reverse ++ [y])
  | .call2 f a b d => do
    let g ← call f a
    let y ← call g b
    primLoop call p.arrK (d.reverse ++ [y])

@[inline] def primArrV (call : NV → NV → RtM NV) (p : Prim) (vs : List NV) : RtM NV :=
  primLoop call p vs

@[inline] def iteV {m : Type → Type} [RtMonad m] {α : Type} (c : NV) (t e : Unit → m α) : m α :=
  match c with
  | .lit (.bool b) => if b then t () else e ()
  | _ => stuckV "condition is not a boolean"

/-- `case`: the alternative receives the tag and the fields (first field first); the
generated code binds them as locals (or builds the IR machine's environment
`fields.reverse ++ env` where the arity is not known statically). -/
@[inline] def caseOn {m : Type → Type} [RtMonad m] {α : Type} (s : NV) (alt : Nat → List NV → m α) : m α :=
  match s with
  | .con _ c vs => alt c vs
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
