import Noema.Compile.IR
import Noema.Authority.Policy
import Noema.Api.Codec
/-!
# Native backend: the pure half of the runtime

Everything the native runtime decides is decided here, purely; the shell runtime
(`NoemaShell.Rt`) only executes the resulting `HostAction` and moves bytes.

* `primApply` is the IR machine's primitive step (`irPrimFinish`) without the
  continuation, so the generated code computes primitives with exactly
  `Noema.Prim.eval` (`irPrimFinish_primApply`).
* `hostPlan eff op arg` turns an effect request into either a `HostAction` or a
  structured outcome.  It calls the pure `Noema.Authority.authorize` on the run's
  effective authority, and a plan exists only for an allowed request
  (`hostPlan_allowed`).  Network kinds are refused even when authorized: the OS
  sandbox gives the process no network.
* `RunOutcome` is the observable result of a whole run (value, failure, stuck,
  authority denial, host error, fuel exhaustion) with a deterministic JSON line
  and a distinct process exit code per kind.
* `refRun` is the reference: the verified IR machine (`irRun`) driven to the end,
  answering host requests through the same `hostPlan` and a pure model host
  (`RefHost`: console buffer and an in-memory file map).  The differential tester
  compares it with the native executable.
-/
namespace Noema.Backend

open Noema Noema.Compile Noema.Authority Noema.Json

/-! ## Values -/

mutual
/-- Kernel view of an IR value, for the authority decision (`authorize` takes kernel
values).  Literals and constructor records map one-to-one; an IR closure has no
kernel body, so it maps to a closure whose body is a structured failure.  No host
request argument shape (`rawSubject`) contains a closure, so this choice never
affects a decision. -/
def irToKernel : IRValue → Value
  | .lit l => .lit l
  | .clo _ env => .clo (irToKernelList env) (.fail .unit "IR closure")
  | .con t k fs => .con t k (irToKernelList fs)
  | .arr ⟨vs⟩ => .arr ⟨irToKernelList vs⟩
def irToKernelList : List IRValue → List Value
  | [] => []
  | v :: vs => irToKernel v :: irToKernelList vs
end

mutual
/-- JSON encoding of an IR value; literals use the wire format of `Noema.Api.encLit`. -/
def encIRValue : IRValue → J
  | .lit l => Noema.Api.encLit l
  | .clo f env => .obj [("clo", .num f), ("env", .arr (encIRValueList env))]
  | .con t k fs => .obj [("con", .str t), ("tag", .num k), ("fields", .arr (encIRValueList fs))]
  | .arr ⟨vs⟩ => .obj [("array", .arr (encIRValueList vs))]
def encIRValueList : List IRValue → List J
  | [] => []
  | v :: vs => encIRValue v :: encIRValueList vs
end

/-! ## Primitives -/

inductive PrimRes where
  | ok (v : IRValue)
  | failed (msg : String)
  | stuck (why : String)
  /-- Array `fold`/`map`: apply `f` to `x`, then resume `p.arrK` with `done` and the result. -/
  | call1 (f x : IRValue) (done : List IRValue)
  /-- Apply `f` to `a` and the result to `b`, then resume as for `call1`. -/
  | call2 (f a b : IRValue) (done : List IRValue)

/-- The IR machine's primitive step without its continuation. -/
def primApply (p : Prim) (vs : List IRValue) : PrimRes :=
  match p.arrOp? with
  | some op =>
    match arrStep IRValue.ops op vs with
    | .ret v => .ok v
    | .fail m => .failed m
    | .stuck w => .stuck w
    | .call1 f x d => .call1 f x d
    | .call2 f a b d => .call2 f a b d
  | none =>
    match vs.mapM IRValue.asLit with
    | none => .stuck "primitive applied to a non-literal"
    | some ls =>
      match p.eval ls with
      | .ok l => .ok (.lit l)
      | .error m => .failed m

/-- **Shared primitive semantics.**  The IR machine's primitive step is `primApply`
followed by returning to the continuation (or, for an array `fold`/`map`, by
applying the function and resuming `p.arrK`); the native runtime calls `primApply`
and does the same (`NoemaShell.Rt.primLoop`). -/
theorem irPrimFinish_primApply (p : Prim) (vs : List IRValue) (k : List IRFrame) :
    irPrimFinish p vs k =
      match primApply p vs with
      | .ok v => .next (.ret v k)
      | .failed m => .failed m
      | .stuck w => .stuck w
      | .call1 f x d => .next (.ret x (.appFun f :: .primArgs p.arrK d [] [] :: k))
      | .call2 f a b d => .next (.ret a (.appFun f :: .appArg [b] (.var 0) :: .primArgs p.arrK d [] [] :: k)) := by
  unfold irPrimFinish primApply
  cases p.arrOp? with
  | some op =>
    simp only
    cases arrStep IRValue.ops op vs <;> rfl
  | none =>
    simp only
    rcases vs.mapM IRValue.asLit with _ | ls
    · rfl
    · simp only
      rcases p.eval ls with m | l <;> rfl

/-! ## Outcomes -/

/-- Observable result of a run. -/
inductive RunOutcome where
  | value (v : IRValue)
  | failed (msg : String)
  | stuck (why : String)
  /-- the authority decision denied a host request -/
  | denied (op : EffId) (reason : String)
  /-- an allowed host action could not be performed -/
  | hostError (op : EffId) (msg : String)
  | exhausted

instance : Inhabited RunOutcome := ⟨.stuck "uninitialised"⟩

def RunOutcome.toJ : RunOutcome → J
  | .value v => .obj [("outcome", .str "value"), ("value", encIRValue v)]
  | .failed m => .obj [("outcome", .str "failed"), ("message", .str m)]
  | .stuck w => .obj [("outcome", .str "stuck"), ("reason", .str w)]
  | .denied op r => .obj [("outcome", .str "denied"), ("op", .str op), ("message", .str ("authority denied: " ++ r))]
  | .hostError op m => .obj [("outcome", .str "host-error"), ("op", .str op), ("message", .str m)]
  | .exhausted => .obj [("outcome", .str "exhausted")]

/-- The outcome line printed last on the native program's stdout. -/
def RunOutcome.json (o : RunOutcome) : String := o.toJ.render

/-- Process exit code per outcome kind (distinct from the Lean runtime's own codes). -/
def RunOutcome.exitCode : RunOutcome → Nat
  | .value _ => 0
  | .failed _ => 10
  | .stuck _ => 11
  | .denied _ _ => 12
  | .hostError _ _ => 13
  | .exhausted => 14

/-- Exit code of the native runtime when it is launched with bad arguments. -/
def usageExitCode : Nat := 15

/-! ## Host actions -/

/-- What the host is asked to do for an allowed request.  Paths are parsed component
lists (relative to the run's filesystem root; `Noema.Authority.parsePath` rejected
everything that could leave it). -/
inductive HostAction where
  | consoleWrite (s : String)
  | consoleRead
  | clock
  | random
  | fsRead (p : List String)
  | fsWrite (p : List String) (data : String)
  | fsCreate (p : List String)
  | fsDelete (p : List String)
  | fsList (p : List String)
  | fsMeta (p : List String)
  /-- run the external tool `tool` (a `tool` object's identity) with JSON `values` and
  JSON `inputs` (`Noema.Tool.decRequest`).  Performed only by the shell's tool broker. -/
  | toolRun (tool values inputs : String)
  /-- window and input actions: performed only by the shell's window executor (the model host
  has no windows).  Handles are the executor's; `title` is UTF-8. -/
  | windowOpen (title : String) (width height : Int)
  | windowClose (h : Int)
  | windowTitle (h : Int) (title : String)
  | windowPlace (h x y width height style : Int)
  | windowInfo (h : Int)
  | inputCapture (h mode : Int)
  | inputShow (visible : Bool)
  | inputPoll
  /-- seeds the restored windowed rectangle of a window -/
  | windowRestore (h l t r b : Int)
  /-- a BGRA frame of `width` by `height` pixels for the window's client area -/
  | windowPresent (h width height : Int) (pixels : ByteArray)
  /-- file and stream actions (WG-6308): performed only by the file executor
  (`codegen/runtime/noema_fx_file.c`); the model host has no native files.  The arguments are those
  of the request records (`Noema.Authority.FileReadTy` and the others). -/
  | fileRead (path : String) (ranged : Int) (offset length limit : Nat)
  | fileWrite (path : String) (data : ByteArray) (start len mode : Int) (offset : Nat) (parents : Int)
  | fileMove (src dst : String)
  | fileRemove (path : String)
  | fileReadBegin (id : Nat) (path : String) (offset length limit : Nat)
  | fileReadPoll
  | streamWrite (stream : Int) (data : ByteArray) (start len : Int)
  | memRead (address length : Nat)
  | memBlock (data : ByteArray)
  /-- metadata and listing of a native path (WG-6519): performed only by the file executor -/
  | fileMeta (path : String) (follow : Int)
  | fileList (path : String)
  /-- GPU actions (WG-6309): performed only by a GPU executor linked into the native runtime; the
  model host has no GPU.  The arguments are those of the request records
  (`Noema.Authority.GpuCreateTy` and the others). -/
  | gpuOpen (flags : Int)
  | gpuClose (device : Int)
  | gpuCreate (device what : Int) (spec : ByteArray)
  | gpuDestroy (device resource : Int)
  | gpuWrite (device resource offset : Int) (data : ByteArray)
  | gpuSubmit (device : Int) (commands : ByteArray)
  | gpuPresent (device window image : Int)
  | gpuRead (device resource offset length : Int)

def networkRefused : String :=
  "network unavailable: the sandbox gives native programs no network"

def pathArg (p : String) : Option (List String) :=
  match parsePath p with
  | .ok cs => some cs
  | .error _ => none

/-- Decode the action of an (already authorized) request.  `none`: malformed argument,
or a network kind (refused). -/
def _root_.Noema.Authority.Kind.action (k : Kind) (arg : IRValue) : Option HostAction :=
  match k, arg with
  | .consoleWrite, .lit (.str s) => some (.consoleWrite s)
  | .consoleRead, .lit .unit => some .consoleRead
  | .clock, .lit .unit => some .clock
  | .random, .lit .unit => some .random
  | .fsRead, .lit (.str p) => (pathArg p).map .fsRead
  | .fsCreate, .lit (.str p) => (pathArg p).map .fsCreate
  | .fsDelete, .lit (.str p) => (pathArg p).map .fsDelete
  | .fsList, .lit (.str p) => (pathArg p).map .fsList
  | .fsMeta, .lit (.str p) => (pathArg p).map .fsMeta
  | .fsWrite, .con _ 0 [.lit (.str p), .lit (.str d)] => (pathArg p).map (.fsWrite · d)
  | .toolRun, .con _ 0 [.lit (.str t), .lit (.str v), .lit (.str i)] => some (.toolRun t v i)
  | .windowOpen, .con _ 0 [.lit (.str t), .lit (.int w), .lit (.int h)] => some (.windowOpen t w h)
  | .windowClose, .lit (.int h) => some (.windowClose h)
  | .windowTitle, .con _ 0 [.lit (.int h), .lit (.str t)] => some (.windowTitle h t)
  | .windowPlace, .con _ 0 [.lit (.int h), .lit (.int x), .lit (.int y), .lit (.int w), .lit (.int v), .lit (.int s)] =>
      some (.windowPlace h x y w v s)
  | .windowInfo, .lit (.int h) => some (.windowInfo h)
  | .inputCapture, .con _ 0 [.lit (.int h), .lit (.int m)] => some (.inputCapture h m)
  | .inputShow, .lit (.bool b) => some (.inputShow b)
  | .inputPoll, .lit .unit => some .inputPoll
  | .windowRestore, .con _ 0 [.lit (.int h), .lit (.int l), .lit (.int t), .lit (.int r), .lit (.int b)] =>
      some (.windowRestore h l t r b)
  | .windowPresent, .con _ 0 [.lit (.int h), .lit (.int w), .lit (.int v), .lit (.bytes p)] =>
      some (.windowPresent h w v p)
  | .fileRead, .con _ 0 [.lit (.str p), .lit (.int r), .lit (.u64 o), .lit (.u64 l), .lit (.u64 m)] =>
      some (.fileRead p r o.toNat l.toNat m.toNat)
  | .fileWrite, .con _ 0 [.lit (.str p), .lit (.bytes d), .lit (.int f), .lit (.int n), .lit (.int m),
      .lit (.u64 o), .lit (.int pa)] =>
      some (.fileWrite p d f n m o.toNat pa)
  | .fileMove, .con _ 0 [.lit (.str a), .lit (.str b)] => some (.fileMove a b)
  | .fileRemove, .lit (.str p) => some (.fileRemove p)
  | .fileReadBegin, .con _ 0 [.lit (.u64 i), .lit (.str p), .lit (.u64 o), .lit (.u64 l), .lit (.u64 m)] =>
      some (.fileReadBegin i.toNat p o.toNat l.toNat m.toNat)
  | .fileReadPoll, .lit .unit => some .fileReadPoll
  | .streamWrite, .con _ 0 [.lit (.int s), .lit (.bytes d), .lit (.int f), .lit (.int n)] =>
      some (.streamWrite s d f n)
  | .memRead, .con _ 0 [.lit (.u64 a), .lit (.u64 l)] => some (.memRead a.toNat l.toNat)
  | .memBlock, .lit (.bytes d) => some (.memBlock d)
  | .fileMeta, .con _ 0 [.lit (.str p), .lit (.int f)] => some (.fileMeta p f)
  | .fileList, .lit (.str p) => some (.fileList p)
  | .gpuOpen, .lit (.int f) => some (.gpuOpen f)
  | .gpuClose, .lit (.int d) => some (.gpuClose d)
  | .gpuCreate, .con _ 0 [.lit (.int d), .lit (.int w), .lit (.bytes s)] => some (.gpuCreate d w s)
  | .gpuDestroy, .con _ 0 [.lit (.int d), .lit (.int r)] => some (.gpuDestroy d r)
  | .gpuWrite, .con _ 0 [.lit (.int d), .lit (.int r), .lit (.int o), .lit (.bytes x)] =>
      some (.gpuWrite d r o x)
  | .gpuSubmit, .con _ 0 [.lit (.int d), .lit (.bytes c)] => some (.gpuSubmit d c)
  | .gpuPresent, .con _ 0 [.lit (.int d), .lit (.int w), .lit (.int i)] => some (.gpuPresent d w i)
  | .gpuRead, .con _ 0 [.lit (.int d), .lit (.int r), .lit (.int o), .lit (.int l)] =>
      some (.gpuRead d r o l)
  | _, _ => none

def _root_.Noema.Authority.Kind.isNet : Kind → Bool
  | .netConnect | .netListen | .netResolve => true
  | _ => false

/-- **The runtime's effect decision** (pure): authority first, then decoding. -/
def hostPlan (eff : EffectiveAuthority) (op : EffId) (arg : IRValue) : Except RunOutcome HostAction :=
  match authorize eff op (irToKernel arg) with
  | .deny r => .error (.denied op r)
  | .allow =>
    match Kind.ofOp op with
    | none => .error (.stuck "unknown host operation")
    | some k =>
      if k.isNet then .error (.hostError op networkRefused)
      else match k.action arg with
        | some a => .ok a
        | none => .error (.stuck "malformed host request argument")

/-- **No action without authority.**  The runtime performs a host action only for a
request the pure `authorize` allows on the run's effective authority (so, by
`authorize_sound`, one covered by the requested, permitted and granted policies). -/
theorem hostPlan_allowed {eff : EffectiveAuthority} {op : EffId} {arg : IRValue} {a : HostAction}
    (h : hostPlan eff op arg = .ok a) : (authorize eff op (irToKernel arg)).isAllow = true := by
  unfold hostPlan at h
  cases hd : authorize eff op (irToKernel arg) with
  | allow => rfl
  | deny r => rw [hd] at h; cases h

/-- With the default (empty) authority, no request ever reaches the host. -/
theorem hostPlan_none (op : EffId) (arg : IRValue) (a : HostAction) :
    hostPlan EffectiveAuthority.none op arg ≠ .ok a := by
  intro h
  have := hostPlan_allowed h
  rw [default_deny_none] at this
  cases this

/-! ## Reference run with a model host -/

/-- Pure model of the host: console output and a flat file map. -/
structure RefHost where
  console : String := ""
  files : List (List String × String) := []

def RefHost.lookup (h : RefHost) (p : List String) : Option String :=
  (h.files.find? (·.1 == p)).map (·.2)

def RefHost.put (h : RefHost) (p : List String) (d : String) : RefHost :=
  { h with files := (p, d) :: h.files.filter (·.1 != p) }

/-- Execute an action on the model host.  `clock` and `random` answer 0 (the model is
deterministic; native answers differ, so tests do not compare them). -/
def RefHost.exec (h : RefHost) : HostAction → Except String (IRValue × RefHost)
  | .consoleWrite s => .ok (.lit .unit, { h with console := h.console ++ s })
  | .consoleRead => .ok (.lit (.str ""), h)
  | .clock => .ok (.lit (.int 0), h)
  | .random => .ok (.lit (.u64 0), h)
  | .fsRead p => match h.lookup p with
    | some d => .ok (.lit (.str d), h)
    | none => .error "no such file"
  | .fsWrite p d => .ok (.lit .unit, h.put p d)
  | .fsCreate p => match h.lookup p with
    | some _ => .error "file exists"
    | none => .ok (.lit .unit, h.put p "")
  | .fsDelete p => match h.lookup p with
    | some _ => .ok (.lit .unit, { h with files := h.files.filter (·.1 != p) })
    | none => .error "no such file"
  | .fsList p =>
    let names := h.files.filterMap fun (q, _) =>
      match q.drop p.length with
      | [n] => if q.take p.length == p then some n else none
      | _ => none
    .ok (.lit (.str ("\n".intercalate (names.mergeSort (fun a b => decide (a ≤ b))))), h)
  | .fsMeta p => match h.lookup p with
    | some d => .ok (.lit (.int d.utf8ByteSize), h)
    | none => .error "no such file"
  | .toolRun _ _ _ => .error "tool runs are performed by the shell's tool broker, not the model host"
  | _ => .error "window, input, file and stream requests are performed by the shell's executors, not the model host"

/-- `irRun` with an accumulator: tail recursive, so a long run needs no stack. -/
def irDrive (prog : IRProgram) : Nat → IRConfig → Nat → IROutcome × Nat
  | 0, c, acc => (.exhausted c, acc)
  | fuel + 1, c, acc =>
    match irStep prog c with
    | .next c' => irDrive prog fuel c' (acc + 1)
    | .done v => (.value v, acc + 1)
    | .request op v k => (.request op v k, acc + 1)
    | .failed m => (.failed m, acc + 1)
    | .stuck w => (.stuck w, acc + 1)

/-- `irDrive` is `irRun`: same outcome, step count shifted by the accumulator. -/
theorem irDrive_eq (prog : IRProgram) : (fuel : Nat) → (c : IRConfig) → (acc : Nat) →
    irDrive prog fuel c acc = ((irRun prog fuel c).1, (irRun prog fuel c).2 + acc)
  | 0, c, acc => by simp [irDrive, irRun]
  | fuel + 1, c, acc => by
    simp only [irDrive, irRun]
    cases irStep prog c with
    | next c' => simp only; rw [irDrive_eq prog fuel c' (acc + 1)]; simp; omega
    | _ => simp; omega

/-- Drive the IR machine (`irRun`, via `irDrive_eq`) to an outcome: at most `rounds`
effect requests, each segment with `fuel` steps; requests go through `hostPlan` and the
model host. -/
def refRun (prog : IRProgram) (eff : EffectiveAuthority) (fuel : Nat) :
    Nat → RefHost → IRConfig → RunOutcome × RefHost
  | 0, h, _ => (.exhausted, h)
  | r + 1, h, c =>
    match irDrive prog fuel c 0 with
    | (.value v, _) => (.value v, h)
    | (.failed m, _) => (.failed m, h)
    | (.stuck w, _) => (.stuck w, h)
    | (.exhausted _, _) => (.exhausted, h)
    | (.request op v k, _) =>
      match hostPlan eff op v with
      | .error o => (o, h)
      | .ok a =>
        match h.exec a with
        | .error m => (.hostError op m, h)
        | .ok (resp, h') => refRun prog eff fuel r h' (irResume k resp)

end Noema.Backend
