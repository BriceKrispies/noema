import Noema.Backend.Host
import Noema.Graph.DataEval
import Noema.Persist.Hex
import Noema.Backend.Scalar
import Noema.Backend.ConstCode
import Std.Time
import Std.Data.HashMap
/-!
# Native runtime (imperative shell)

The runtime linked into every native executable produced by `Noema.Backend.genLean`.
It contains no semantic decisions:

* primitives on statically typed values are the native implementations `Noema.Backend.Sc.*`
  (`Noema.Backend.Native.sound`: they compute `Noema.Prim.eval`); the others are
  `NoemaShell.Rt.primApplyN` (= `Noema.Backend.primApply` on native values, = `Noema.Prim.eval`);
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

/-- The native runtime's value (WG-6262).  Literals, closure records and arrays are as in
`IRValue`; a constructor record has its *numeric* constructor tag and its *numeric* type id (an
index into the program's type table `tyTab`, fixed when the program is generated) and holds up to
four fields inline (`c0` .. `c4`), more in an array (`cn`).  No constructor record carries a string
or a field list, so building and taking one apart is one allocation and no list traversal.  The
reference machine's `IRValue` is unchanged: values cross to it only at the boundary (`NV.toIR`:
the outcome and the arguments of a host request; `NV.ofIR`: embedded constants and the run-time
input), which restore the type id string from the table. -/
inductive NV where
  | lit (l : Lit)
  | clo (f : Nat) (env : List NV)
  | arr (elems : Array NV)
  | c0 (tag ty : Nat)
  | c1 (tag ty : Nat) (a : NV)
  | c2 (tag ty : Nat) (a b : NV)
  | c3 (tag ty : Nat) (a b c : NV)
  | c4 (tag ty : Nat) (a b c d : NV)
  | cn (tag ty : Nat) (fs : Array NV)
  deriving Inhabited

/-- Constructor tag, type id and fields (first field first) of a constructor record. -/
def NV.con? : NV → Option (Nat × Nat × List NV)
  | .c0 k t => some (k, t, [])
  | .c1 k t a => some (k, t, [a])
  | .c2 k t a b => some (k, t, [a, b])
  | .c3 k t a b c => some (k, t, [a, b, c])
  | .c4 k t a b c d => some (k, t, [a, b, c, d])
  | .cn k t fs => some (k, t, fs.toList)
  | _ => none

/-- A constructor record from a field list (the representation is fixed by the length). -/
def NV.mkCon (k t : Nat) : List NV → NV
  | [] => .c0 k t
  | [a] => .c1 k t a
  | [a, b] => .c2 k t a b
  | [a, b, c] => .c3 k t a b c
  | [a, b, c, d] => .c4 k t a b c d
  | fs => .cn k t fs.toArray

def NV.asLit : NV → Option Lit
  | .lit l => some l
  | _ => none

def NV.asArr : NV → Option (Array NV)
  | .arr xs => some xs
  | _ => none

/-- Native values for the generic array primitives (`Noema.arrStep`). -/
def NV.ops : ValOps NV := ⟨NV.lit, NV.asLit, NV.arr, NV.asArr⟩

/-- Recursive conversion for compound values, including their nested literals. -/
private partial def NV.toIRRec (tys : Array TypeId) : NV → IRValue
  | .lit l => .lit l
  | .clo f env => .clo f (env.map (NV.toIRRec tys))
  | .arr es => .arr (es.map (NV.toIRRec tys))
  | v => match v.con? with
    | some (k, t, fs) => .con (tys.getD t "?") k (fs.map (NV.toIRRec tys))
    | none => .lit .unit

/-- Back to the reference machine's value using the program's type table.
Top-level literals need neither recursion nor a table lookup. -/
def NV.toIR (tys : Array TypeId) : NV → IRValue
  | .lit l => .lit l
  | v => v.toIRRec tys

/-- Type id string to table index. -/
def tyIndex (tys : Array TypeId) : Std.HashMap TypeId Nat :=
  (tys.zipIdx.foldl (fun (m : Std.HashMap TypeId Nat) (t, i) => m.insert t i) {})

/-- From the reference machine's value; `none` when it mentions a type the table does not hold. -/
partial def NV.ofIR (idx : Std.HashMap TypeId Nat) : IRValue → Option NV
  | .lit l => some (.lit l)
  | .clo f env => (env.mapM (NV.ofIR idx)).map (.clo f)
  | .arr es => (es.mapM (NV.ofIR idx)).map .arr
  | .con t k fs => do
    let ti ← idx[t]?
    let fs' ← fs.mapM (NV.ofIR idx)
    some (NV.mkCon k ti fs')

structure RtCtx where
  authority : Noema.Authority.EffectiveAuthority
  fsRoot : Option System.FilePath
  /-- the program's type table (constructor type ids are indices into it) -/
  tys : Array TypeId := #[]

abbrev RtM := ReaderT RtCtx (ExceptT RunOutcome IO)

instance : Inhabited (RtM NV) := ⟨fun _ => throw (.stuck "uninhabited")⟩

@[inline] def nlit (l : Lit) : NV := .lit l
@[inline] def nclo (f : Nat) (env : List NV) : NV := .clo f env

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
@[inline] def constV {m : Type → Type} [RtMonad m] (idx : Std.HashMap TypeId Nat) (s : String) : m NV :=
  match (decConst s).bind (NV.ofIR idx) with
  | some v => pure v
  | none => stuckV "constant decoding"

@[inline] def envGet {m : Type → Type} [RtMonad m] (env : List NV) (i : Nat) : m NV :=
  match env[i]? with
  | some v => pure v
  | none => stuckV "unbound variable"

/-- The primitive step on native values: `Noema.Backend.primApply` (the IR machine's step,
`irPrimFinish_primApply`) with `NV` in place of `IRValue`: arrays through the generic
`Noema.arrStep`, every other primitive through `Prim.eval` on literals. -/
def primApplyN (p : Prim) (vs : List NV) : ArrAct NV :=
  match p.arrOp? with
  | some op => arrStep NV.ops op vs
  | none =>
    match vs.mapM NV.asLit with
    | none => .stuck "primitive applied to a non-literal"
    | some ls =>
      match p.eval ls with
      | .ok l => .ret (.lit l)
      | .error m => .fail m

/-- Primitives without a native implementation (and the fallback of native ones on
arguments of an unexpected shape): exactly `primApplyN`, i.e. `Prim.eval`. -/
def primV {m : Type → Type} [RtMonad m] (p : Prim) (vs : List NV) : m NV :=
  match primApplyN p vs with
  | .ret v => pure v
  | .fail msg => failV msg
  | .stuck w => stuckV w
  | .call1 _ _ _ | .call2 _ _ _ _ => stuckV "array primitive without a function dispatcher"

/-- Array primitives: `primApplyN`, calling the function of a `fold`/`map` with the
generated dispatcher and resuming `p.arrK` exactly as the IR machine does
(`Noema.Backend.irPrimFinish_primApply`).  Arrays are Lean `Array`s, updated in
place when unshared. -/
partial def primLoop (call : NV → NV → RtM NV) (p : Prim) (vs : List NV) : RtM NV :=
  match primApplyN p vs with
  | .ret v => pure v
  | .fail m => failV m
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

/-- `case` on a value whose alternative has no static field arity (and the alternatives that
did not match): the alternative receives the tag and the fields (first field first); the
generated code builds the IR machine's environment `fields.reverse ++ env` and reads it with
`envGet`. -/
@[inline] def caseOn {m : Type → Type} [RtMonad m] {α : Type} (s : NV) (alt : Nat → List NV → m α) : m α :=
  match s.con? with
  | some (c, _, vs) => alt c vs
  | none => stuckV "case on a non-constructor"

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
  | _ =>
    throw (IO.userError "window, input, file, stream and GPU requests are performed by the C executors (codegen/runtime/noema_win.c, noema_fx_file.c, the GPU executor), not by this runtime")

/-- `perform op v`: pure decision, then (only if allowed) the host action. -/
def performV (op : EffId) (v : NV) : RtM NV := fun ctx =>
  match hostPlan ctx.authority op (v.toIR ctx.tys) with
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
def runMain (auth : Noema.Authority.EffectiveAuthority) (tys : Array TypeId) (manifestJson : String)
    (args0 : List String) (entry : Unit → RtM NV) : IO UInt32 := do
  let out ← IO.getStdout
  -- `--time`: the wall time of the program's own evaluation, in microseconds, on standard error
  -- (the probe reads it; it is not part of the outcome)
  let timed := args0.contains "--time"
  let args := args0.filter (· != "--time")
  match parseArgs ⟨auth, none, tys⟩ args with
  | .error e =>
    IO.eprintln e
    return usageExitCode.toUInt32
  | .ok (_, true) =>
    out.putStrLn manifestJson
    return 0
  | .ok (ctx, false) =>
    let t0 ← IO.monoNanosNow
    let r ← (entry () ctx).run
    let t1 ← IO.monoNanosNow
    if timed then
      -- the first evaluation is the cold one; six more give the warm times (the program runs seven
      -- times in all, so only a program without effects may be timed)
      let mut times : List Nat := [(t1 - t0) / 1000]
      for _ in [0:6] do
        let a ← IO.monoNanosNow
        let _ ← (entry () ctx).run
        let b ← IO.monoNanosNow
        times := times ++ [(b - a) / 1000]
      IO.eprintln s!"eval-us: {" ".intercalate (times.map toString)}"
    let t1 ← IO.monoNanosNow
    let o : RunOutcome := match r with
      | .ok v => .value (v.toIR tys)
      | .error o => o
    out.putStr ("\n" ++ o.json ++ "\n")
    out.flush
    let t2 ← IO.monoNanosNow
    if timed then IO.eprintln s!"outcome-us: {(t2 - t1) / 1000}"
    return o.exitCode.toUInt32

/-- The run-time input: the first line of standard input, the hex text of a data value's compact
encoding, decoded and converted to a runtime value.  Malformed input fails the run. -/
def readInputV (idx : Std.HashMap TypeId Nat) : RtM NV := fun _ => do
  let line ← (← IO.getStdin).getLine
  let h := String.ofList (line.toList.filter fun c => c.toNat != 10 && c.toNat != 13)
  match Noema.Persist.unhex h with
  | none => throw (.failed "input: malformed hex")
  | some bs =>
    match Noema.DataVal.decode bs with
    | none => throw (.failed "input: malformed compact data encoding")
    | some d =>
      match NV.ofIR idx d.toIR with
      | some v => pure v
      | none => throw (.failed "input: a constructor of a type the program does not know")

/-- Entry point of a generated program whose entry is a function of a run-time input
(`Noema.Backend.genLean` with `input := true`): read the input, evaluate the entry, apply it. -/
def runMainInput (auth : Noema.Authority.EffectiveAuthority) (tys : Array TypeId) (idx : Std.HashMap TypeId Nat)
    (manifestJson : String) (args : List String)
    (entry : Unit → RtM NV) (apply : NV → NV → RtM NV) : IO UInt32 :=
  runMain auth tys manifestJson args fun _ =>
    bindV (readInputV idx) fun x => bindV (entry ()) fun f => apply f x

end NoemaShell.Rt
