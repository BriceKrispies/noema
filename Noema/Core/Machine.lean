import Noema.Core.Arr
/-!
# Reference execution semantics: the Noema abstract machine

A CEK-style machine over kernel expressions.  It is the authoritative
computational meaning of Noema programs:

* every step is a total function (`step`), so execution is deterministic under
  fixed inputs and fixed effect responses;
* effects suspend the machine (`Step.request`) with a first-order continuation;
  whoever interprets the request (host shell, simulator, test) resumes it with
  `resume`;
* potentially unbounded computation is run with explicit fuel (`run`), and fuel
  exhaustion is a defined outcome that keeps the resumable configuration;
* machine configurations are plain data, so they can be snapshotted, persisted,
  replayed and migrated.
-/
namespace Noema

/-- Runtime values.  A closure `clo env body` is the value of
`fn dom eff cod body`; applying it binds the argument at index 0 and the
closure itself at index 1. -/
inductive Value where
  | lit (l : Lit)
  | clo (env : List Value) (body : Expr)
  | con (t : TypeId) (ctor : Nat) (args : List Value)
  /-- An array value (`Ty.array`, WG-6253). -/
  | arr (elems : Array Value)
  deriving Inhabited

mutual
def Value.fmt : Value → String
  | .lit l => reprStr l
  | .clo env b => "(closure [" ++ Value.fmtList env ++ "] " ++ b.fmt ++ ")"
  | .con t k args => s!"({t}#{k} [" ++ Value.fmtList args ++ "])"
  | .arr ⟨vs⟩ => "#[" ++ Value.fmtList vs ++ "]"
def Value.fmtList : List Value → String
  | [] => ""
  | [v] => Value.fmt v
  | v :: vs => Value.fmt v ++ ", " ++ Value.fmtList vs
end

instance : Repr Value := ⟨fun v _ => Std.Format.text v.fmt⟩

/-- Continuation frames.  Lists of already evaluated values (`done`) are kept
in reverse order. -/
inductive Frame where
  | appArg (env : List Value) (a : Expr)
  | appFun (f : Value)
  | letBody (env : List Value) (b : Expr)
  | conArgs (t : TypeId) (k : Nat) (done : List Value) (env : List Value) (rest : List Expr)
  | caseAlts (env : List Value) (alts : List Expr)
  | primArgs (p : Prim) (done : List Value) (env : List Value) (rest : List Expr)
  | iteBranch (env : List Value) (t e : Expr)
  | performArg (op : EffId)
  deriving Repr, Inhabited

inductive Config where
  | eval (e : Expr) (env : List Value) (k : List Frame)
  | ret (v : Value) (k : List Frame)
  deriving Repr, Inhabited

/-- Result of one machine step. `stuck` is unreachable from well-typed
configurations (`Noema.Core.Safety.step_safe`). -/
inductive Step where
  | next (c : Config)
  | done (v : Value)
  | request (op : EffId) (arg : Value) (k : List Frame)
  | failed (msg : String)
  | stuck (why : String)
  deriving Repr, Inhabited

def Value.asLit : Value → Option Lit
  | .lit l => some l
  | _ => none

def Value.asArr : Value → Option (Array Value)
  | .arr xs => some xs
  | _ => none

/-- The kernel's values, for the generic array primitives (`Noema.arrStep`). -/
def Value.ops : ValOps Value := ⟨Value.lit, Value.asLit, Value.arr, Value.asArr⟩

/-- Carry out what an array primitive `p` asked for: return, fail, or apply a
function and resume `p.arrK` (with ordinary frames: `appFun`, `appArg`, `primArgs`). -/
def ArrAct.toStep (p : Prim) (k : List Frame) : ArrAct Value → Step
  | .ret v => .next (.ret v k)
  | .fail m => .failed m
  | .stuck w => .stuck w
  | .call1 f x done => .next (.ret x (.appFun f :: .primArgs p.arrK done [] [] :: k))
  | .call2 f a b done => .next (.ret a (.appFun f :: .appArg [b] (.var 0) :: .primArgs p.arrK done [] [] :: k))

/-- Apply a primitive to fully evaluated arguments (in order). -/
def primFinish (p : Prim) (vs : List Value) (k : List Frame) : Step :=
  match p.arrOp? with
  | some op => (arrStep Value.ops op vs).toStep p k
  | none =>
    match vs.mapM Value.asLit with
    | none => .stuck "primitive applied to a non-literal"
    | some ls =>
      match p.eval ls with
      | .ok l => .next (.ret (.lit l) k)
      | .error m => .failed m

/-- One step of the reference machine. -/
def step (P : Program) : Config → Step
  | .eval (.var i) env k =>
      match env[i]? with
      | some v => .next (.ret v k)
      | none => .stuck "unbound variable"
  | .eval (.lit l) _ k => .next (.ret (.lit l) k)
  | .eval (.fn _ _ _ b) env k => .next (.ret (.clo env b) k)
  | .eval (.app f a) env k => .next (.eval f env (.appArg env a :: k))
  | .eval (.letE v b) env k => .next (.eval v env (.letBody env b :: k))
  | .eval (.ref d targs) _ k =>
      match P.def? d with
      | some dd => .next (.eval (dd.body.substTy targs) [] k)
      | none => .stuck "unknown definition"
  | .eval (.con t _ c args) env k =>
      match args with
      | [] => .next (.ret (.con t c []) k)
      | a :: rest => .next (.eval a env (.conArgs t c [] env rest :: k))
  | .eval (.case s alts) env k => .next (.eval s env (.caseAlts env alts :: k))
  | .eval (.prim p args) env k =>
      match args with
      | [] => primFinish p [] k
      | a :: rest => .next (.eval a env (.primArgs p [] env rest :: k))
  | .eval (.ite c t e) env k => .next (.eval c env (.iteBranch env t e :: k))
  | .eval (.perform op a) env k => .next (.eval a env (.performArg op :: k))
  | .eval (.fail _ msg) _ _ => .failed msg
  | .ret v [] => .done v
  | .ret v (.appArg env a :: k) => .next (.eval a env (.appFun v :: k))
  | .ret v (.appFun f :: k) =>
      match f with
      | .clo cenv b => .next (.eval b (v :: f :: cenv) k)
      | _ => .stuck "application of a non-function"
  | .ret v (.letBody env b :: k) => .next (.eval b (v :: env) k)
  | .ret v (.conArgs t c done env rest :: k) =>
      match rest with
      | [] => .next (.ret (.con t c (v :: done).reverse) k)
      | a :: rest' => .next (.eval a env (.conArgs t c (v :: done) env rest' :: k))
  | .ret v (.caseAlts env alts :: k) =>
      match v with
      | .con _ c vs =>
        match alts[c]? with
        | some alt => .next (.eval alt (vs.reverse ++ env) k)
        | none => .stuck "missing case alternative"
      | _ => .stuck "case on a non-constructor"
  | .ret v (.primArgs p done env rest :: k) =>
      match rest with
      | [] => primFinish p (v :: done).reverse k
      | a :: rest' => .next (.eval a env (.primArgs p (v :: done) env rest' :: k))
  | .ret v (.iteBranch env t e :: k) =>
      match v with
      | .lit (.bool b) => .next (.eval (if b then t else e) env k)
      | _ => .stuck "condition is not a boolean"
  | .ret v (.performArg op :: k) => .request op v k

/-- Resume a suspended machine with the response to its effect request. -/
def resume (k : List Frame) (response : Value) : Config := .ret response k

/-- Outcome of fuel-bounded execution. -/
inductive Outcome where
  | value (v : Value)
  | request (op : EffId) (arg : Value) (k : List Frame)
  | failed (msg : String)
  | stuck (why : String)
  /-- Fuel ran out; the configuration is kept so execution can continue. -/
  | exhausted (c : Config)
  deriving Repr, Inhabited

/-- Run at most `fuel` steps.  Returns the outcome and the number of steps
taken (the abstract execution-step measure used by resource accounting). -/
def run (P : Program) : Nat → Config → Outcome × Nat
  | 0, c => (.exhausted c, 0)
  | fuel + 1, c =>
    match step P c with
    | .next c' => let (o, n) := run P fuel c'; (o, n + 1)
    | .done v => (.value v, 1)
    | .request op v k => (.request op v k, 1)
    | .failed m => (.failed m, 1)
    | .stuck w => (.stuck w, 1)

/-- Tail-recursive execution loop (constant stack); `run_eq_runFast` proves it
equal to `run`, and `@[csimp]` makes compiled code use it. -/
def runTR (P : Program) : Nat → Config → Nat → Outcome × Nat
  | 0, c, acc => (.exhausted c, acc)
  | fuel + 1, c, acc =>
    match step P c with
    | .next c' => runTR P fuel c' (acc + 1)
    | .done v => (.value v, acc + 1)
    | .request op v k => (.request op v k, acc + 1)
    | .failed m => (.failed m, acc + 1)
    | .stuck w => (.stuck w, acc + 1)

def runFast (P : Program) (fuel : Nat) (c : Config) : Outcome × Nat := runTR P fuel c 0

theorem runTR_eq (P : Program) : ∀ (fuel : Nat) (c : Config) (acc : Nat),
    runTR P fuel c acc = ((run P fuel c).1, (run P fuel c).2 + acc)
  | 0, c, acc => by simp [runTR, run]
  | fuel + 1, c, acc => by
    simp only [runTR, run]
    cases step P c with
    | next c' => simp only; rw [runTR_eq P fuel c' (acc + 1)]; simp; omega
    | done v => simp; omega
    | request op v k => simp; omega
    | failed m => simp; omega
    | stuck w => simp; omega

@[csimp] theorem run_eq_runFast : @run = @runFast := by
  funext P fuel c
  simp only [runFast, runTR_eq, Nat.add_zero]

/-- Initial configuration evaluating a closed expression. -/
def Config.start (e : Expr) : Config := .eval e [] []

/-! ## Basic facts -/

/-- Execution never takes more steps than its fuel. -/
theorem run_steps_le (P : Program) : (fuel : Nat) → (c : Config) → (run P fuel c).2 ≤ fuel
  | 0, _ => Nat.le_refl 0
  | fuel + 1, c => by
    unfold run
    split
    · next c' _ => have := run_steps_le P fuel c'; simp only; omega
    all_goals simp

/-- Running with fuel `a + b` is running `a` steps and then continuing from the
exhausted configuration with `b` more (fuel is compositional). -/
theorem run_add (P : Program) : (a b : Nat) → (c : Config) →
    run P (a + b) c =
      match run P a c with
      | (.exhausted c', n) => let (o, m) := run P b c'; (o, n + m)
      | r => r
  | 0, b, c => by simp [run]
  | a + 1, b, c => by
    rw [Nat.add_right_comm]
    simp only [run]
    cases step P c with
    | next c' =>
      simp only
      rw [run_add P a b c']
      rcases run P a c' with ⟨o, n⟩
      cases o <;> simp <;> omega
    | _ => rfl

end Noema
