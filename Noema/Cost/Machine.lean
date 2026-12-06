import Noema.Cost.Prim
/-!
# The cost semantics: the reference machine with a cost graph (WG-6305)

`cstep` is `Noema.step` with a cost graph carried along.  It never decides anything: erasing the
cost bookkeeping from a cost configuration gives the reference configuration, and `cstep` then
takes exactly the step `Noema.step` takes (`cstep_erase`).  So the cost semantics is defined *on*
the reference machine, covers every construct the machine has, and cannot disagree with it about
results, failures, effect requests or step counts.

**Work.**  Every reference step adds one `step` leaf to the graph (`cstep_steps`), so the number of
`step` leaves of a run is exactly the step count of `Noema.run` (`crun_steps`).  Primitives that
touch data in proportion to its size add `fan` leaves (`Prim.dataWork`).

**Span.**  The graph is series-parallel and says what depends on what:

* the arguments of a primitive or constructor, and the function and the argument of an
  application, are evaluated *independently* (`par`), and the step that consumes them follows;
* `let`, the scrutinee of `case`, the condition of `if`, and everything inside one function body
  are *sequential* (`seq`), as are the successive applications of `arrFold`;
* the element applications of `arrMap` are independent (`par`), see `Prim.costMode`.

A `let x = a in let y = b in ...` is therefore a chain, not a pair: independence is expressed by
arguments and by data-parallel primitives, not inferred.  `perform` is a step like any other; an
effect request ends the cost of the segment being run (the host's answer and its cost are not
part of the program's cost), and resuming continues the same graph (`CConfig.resume`).

**How the graph is carried.**  A configuration holds the cost `g` of the work done *in the current
sequential context* since the context began.  Pushing a continuation frame stores the outer
context's cost in the frame (`g0`) and starts the inner context at `nil`; popping the frame
combines them.  The reference machine is tail recursive (an application's body runs under the
caller's continuation), and so is this: running cost simply grows.  `unwind g k` closes every
open frame, giving the graph of everything done so far (`CConfig.cost`).
-/
namespace Noema.Cost
open Noema

/-- Continuation frames with their cost bookkeeping.  `g0` is the cost of the enclosing sequential
context when the frame was pushed; `pcs` the costs of the already evaluated arguments (latest
first); `gf` the cost of an evaluated function. -/
inductive CFrame where
  | appArg (env : List Value) (a : Expr) (g0 : CG)
  | appFun (f : Value) (gf g0 : CG)
  | letBody (env : List Value) (b : Expr) (g0 : CG)
  | conArgs (t : TypeId) (k : Nat) (done : List Value) (env : List Value) (rest : List Expr) (g0 : CG) (pcs : List CG)
  | caseAlts (env : List Value) (alts : List Expr) (g0 : CG)
  | primArgs (p : Prim) (done : List Value) (env : List Value) (rest : List Expr) (g0 : CG) (pcs : List CG)
  /-- A resumed higher-order primitive (`Prim.arrK`): `acc` are the costs of the element
  applications finished so far, latest first, combined as `p.costMode` says. -/
  | primK (p : Prim) (done : List Value) (g0 : CG) (acc : List CG)
  | iteBranch (env : List Value) (t e : Expr) (g0 : CG)
  | performArg (op : EffId) (g0 : CG)
  deriving Inhabited

/-- The reference frame under a cost frame. -/
def CFrame.erase : CFrame → Frame
  | .appArg env a _ => .appArg env a
  | .appFun f _ _ => .appFun f
  | .letBody env b _ => .letBody env b
  | .conArgs t k done env rest _ _ => .conArgs t k done env rest
  | .caseAlts env alts _ => .caseAlts env alts
  | .primArgs p done env rest _ _ => .primArgs p done env rest
  | .primK p done _ _ => .primArgs p done [] []
  | .iteBranch env t e _ => .iteBranch env t e
  | .performArg op _ => .performArg op

def eraseK (k : List CFrame) : List Frame := k.map CFrame.erase

inductive CConfig where
  | eval (e : Expr) (env : List Value) (g : CG) (k : List CFrame)
  | ret (v : Value) (g : CG) (k : List CFrame)
  deriving Inhabited

def CConfig.erase : CConfig → Config
  | .eval e env _ k => .eval e env (eraseK k)
  | .ret v _ k => .ret v (eraseK k)

/-- **Closing a frame**: the graph of the context the frame belongs to, given the graph `g` of what
ran inside it so far.  This is where sequential and parallel composition are decided. -/
def CFrame.close : CFrame → CG → CG
  | .appArg _ _ g0, g => .seq g0 g
  | .appFun _ gf g0, g => .seq g0 (.par gf g)
  | .letBody _ _ g0, g => .seq g0 g
  | .conArgs _ _ _ _ _ g0 pcs, g => .seq g0 (parAll (g :: pcs).reverse)
  | .caseAlts _ _ g0, g => .seq g0 g
  | .primArgs _ _ _ _ g0 pcs, g => .seq g0 (parAll (g :: pcs).reverse)
  | .primK p _ g0 acc, g => .seq g0 (p.costMode.comb (g :: acc).reverse)
  | .iteBranch _ _ _ g0, g => .seq g0 g
  | .performArg _ g0, g => .seq g0 g

/-- The graph of everything done so far, from the running cost `g` and the open frames. -/
def unwind (g : CG) : List CFrame → CG
  | [] => g
  | f :: k => unwind (f.close g) k

/-- The graph of everything a configuration has done so far. -/
def CConfig.cost : CConfig → CG
  | .eval _ _ g k => unwind g k
  | .ret _ g k => unwind g k

/-- One step more. -/
abbrev tick (g : CG) : CG := .seq g .step

/-- The graph of a primitive application that has just run: the enclosing context `g0`, the
arguments side by side, the step that applies the primitive, then its data work. -/
def primCostG (p : Prim) (vs : List Value) (g0 : CG) (acs : List CG) : CG :=
  .seq g0 (.seq (parAll acs.reverse) (.seq .step (CG.bulk (p.dataWork vs))))

/-- What one cost step does. -/
inductive CStep where
  | next (c : CConfig)
  /-- finished; the graph is the total cost of the run -/
  | done (v : Value) (g : CG)
  /-- an effect request: `g` is the running cost, to be resumed with (`CConfig.resume`);
  the cost of the segment is `unwind g k` -/
  | request (op : EffId) (arg : Value) (g : CG) (k : List CFrame)
  | failed (msg : String) (g : CG)
  | stuck (why : String) (g : CG)

def CStep.erase : CStep → Step
  | .next c => .next c.erase
  | .done v _ => .done v
  | .request op v _ k => .request op v (eraseK k)
  | .failed m _ => .failed m
  | .stuck w _ => .stuck w

/-- The graph of everything done up to and including this step. -/
def CStep.total : CStep → CG
  | .next c => c.cost
  | .done _ g => g
  | .request _ _ g k => unwind g k
  | .failed _ g => g
  | .stuck _ g => g

/-- Finish a primitive application (the cost version of `Noema.primFinish`). -/
def cprimFinish (p : Prim) (vs : List Value) (g0 : CG) (acs : List CG) (k : List CFrame) : CStep :=
  let gc := primCostG p vs g0 acs
  match p.arrOp? with
  | some op =>
    match arrStep Value.ops op vs with
    | .ret v => .next (.ret v gc k)
    | .fail m => .failed m (unwind gc k)
    | .stuck w => .stuck w (unwind gc k)
    | .call1 f x done =>
        .next (.ret x .nil (.appFun f .nil .nil :: .primK p.arrK done gc [] :: k))
    | .call2 f a b done =>
        .next (.ret a .nil (.appFun f .nil .nil :: .appArg [b] (.var 0) .nil :: .primK p.arrK done gc [] :: k))
  | none =>
    match vs.mapM Value.asLit with
    | none => .stuck "primitive applied to a non-literal" (unwind gc k)
    | some ls =>
      match p.eval ls with
      | .ok l => .next (.ret (.lit l) gc k)
      | .error m => .failed m (unwind gc k)

/-- An element application of a resumed primitive has returned: the cost of every application so
far is `acc` (latest first, the one that just finished included). -/
def cprimFinishK (p : Prim) (vs : List Value) (g0 : CG) (acc : List CG) (k : List CFrame) : CStep :=
  let gc := CG.seq g0 (p.costMode.comb acc.reverse)
  match p.arrOp? with
  | some op =>
    match arrStep Value.ops op vs with
    | .ret v => .next (.ret v gc k)
    | .fail m => .failed m (unwind gc k)
    | .stuck w => .stuck w (unwind gc k)
    | .call1 f x done =>
        .next (.ret x .nil (.appFun f .nil .nil :: .primK p.arrK done g0 acc :: k))
    | .call2 f a b done =>
        .next (.ret a .nil (.appFun f .nil .nil :: .appArg [b] (.var 0) .nil :: .primK p.arrK done g0 acc :: k))
  | none =>
    match vs.mapM Value.asLit with
    | none => .stuck "primitive applied to a non-literal" (unwind gc k)
    | some ls =>
      match p.eval ls with
      | .ok l => .next (.ret (.lit l) gc k)
      | .error m => .failed m (unwind gc k)

/-- **One step of the cost machine.**  Each case is the case of `Noema.step` with its cost. -/
def cstep (P : Program) : CConfig → CStep
  | .eval (.var i) env g k =>
      match env[i]? with
      | some v => .next (.ret v (tick g) k)
      | none => .stuck "unbound variable" (unwind (tick g) k)
  | .eval (.lit l) _ g k => .next (.ret (.lit l) (tick g) k)
  | .eval (.fn _ _ _ b) env g k => .next (.ret (.clo env b) (tick g) k)
  | .eval (.app f a) env g k => .next (.eval f env .nil (.appArg env a (tick g) :: k))
  | .eval (.letE v b) env g k => .next (.eval v env .nil (.letBody env b (tick g) :: k))
  | .eval (.ref d targs) _ g k =>
      match P.def? d with
      | some dd => .next (.eval (dd.body.substTy targs) [] (tick g) k)
      | none => .stuck "unknown definition" (unwind (tick g) k)
  | .eval (.con t _ c args) env g k =>
      match args with
      | [] => .next (.ret (.con t c []) (tick g) k)
      | a :: rest => .next (.eval a env .nil (.conArgs t c [] env rest (tick g) [] :: k))
  | .eval (.case s alts) env g k => .next (.eval s env .nil (.caseAlts env alts (tick g) :: k))
  | .eval (.prim p args) env g k =>
      match args with
      | [] => cprimFinish p [] g [] k
      | a :: rest => .next (.eval a env .nil (.primArgs p [] env rest (tick g) [] :: k))
  | .eval (.ite c t e) env g k => .next (.eval c env .nil (.iteBranch env t e (tick g) :: k))
  | .eval (.perform op a) env g k => .next (.eval a env .nil (.performArg op (tick g) :: k))
  | .eval (.fail _ msg) _ g k => .failed msg (unwind (tick g) k)
  | .ret v g [] => .done v (tick g)
  | .ret v g (.appArg env a g0 :: k) => .next (.eval a env .nil (.appFun v (tick g) g0 :: k))
  | .ret v g (.appFun f gf g0 :: k) =>
      match f with
      | .clo cenv b => .next (.eval b (v :: f :: cenv) (.seq g0 (tick (.par gf g))) k)
      | _ => .stuck "application of a non-function" (unwind (.seq g0 (tick (.par gf g))) k)
  | .ret v g (.letBody env b g0 :: k) => .next (.eval b (v :: env) (.seq g0 (tick g)) k)
  | .ret v g (.conArgs t c done env rest g0 pcs :: k) =>
      match rest with
      | [] => .next (.ret (.con t c (v :: done).reverse) (.seq g0 (tick (parAll (g :: pcs).reverse))) k)
      | a :: rest' => .next (.eval a env .nil (.conArgs t c (v :: done) env rest' g0 (tick g :: pcs) :: k))
  | .ret v g (.caseAlts env alts g0 :: k) =>
      match v with
      | .con _ c vs =>
        match alts[c]? with
        | some alt => .next (.eval alt (vs.reverse ++ env) (.seq g0 (tick g)) k)
        | none => .stuck "missing case alternative" (unwind (.seq g0 (tick g)) k)
      | _ => .stuck "case on a non-constructor" (unwind (.seq g0 (tick g)) k)
  | .ret v g (.primArgs p done env rest g0 pcs :: k) =>
      match rest with
      | [] => cprimFinish p (v :: done).reverse g0 (g :: pcs) k
      | a :: rest' => .next (.eval a env .nil (.primArgs p (v :: done) env rest' g0 (tick g :: pcs) :: k))
  | .ret v g (.primK p done g0 acc :: k) => cprimFinishK p (v :: done).reverse g0 (tick g :: acc) k
  | .ret v g (.iteBranch env t e g0 :: k) =>
      match v with
      | .lit (.bool b) => .next (.eval (if b then t else e) env (.seq g0 (tick g)) k)
      | _ => .stuck "condition is not a boolean" (unwind (.seq g0 (tick g)) k)
  | .ret v g (.performArg op g0 :: k) => .request op v (.seq g0 (tick g)) k

/-- Resume a suspended cost machine with the response to its effect request. -/
def CConfig.resume (k : List CFrame) (g : CG) (response : Value) : CConfig := .ret response g k

theorem CConfig.erase_resume (k : List CFrame) (g : CG) (r : Value) :
    (CConfig.resume k g r).erase = Noema.resume (eraseK k) r := rfl

/-- Start evaluating a closed expression. -/
def CConfig.start (e : Expr) : CConfig := .eval e [] .nil []

theorem CConfig.erase_start (e : Expr) : (CConfig.start e).erase = Config.start e := rfl

/-! ## The cost machine is the reference machine -/

theorem erase_cprimFinish (p : Prim) (vs : List Value) (g0 : CG) (acs : List CG) (k : List CFrame) :
    (cprimFinish p vs g0 acs k).erase = primFinish p vs (eraseK k) := by
  unfold cprimFinish primFinish
  cases hop : p.arrOp? with
  | none =>
    simp only []
    cases hm : vs.mapM Value.asLit with
    | none => rfl
    | some ls => dsimp only; cases p.eval ls <;> rfl
  | some op =>
    simp only []
    cases arrStep Value.ops op vs <;> rfl

theorem erase_cprimFinishK (p : Prim) (vs : List Value) (g0 : CG) (acc : List CG) (k : List CFrame) :
    (cprimFinishK p vs g0 acc k).erase = primFinish p vs (eraseK k) := by
  unfold cprimFinishK primFinish
  cases hop : p.arrOp? with
  | none =>
    simp only []
    cases hm : vs.mapM Value.asLit with
    | none => rfl
    | some ls => dsimp only; cases p.eval ls <;> rfl
  | some op =>
    simp only []
    cases arrStep Value.ops op vs <;> rfl

/-- **The cost machine takes exactly the reference machine's step.** -/
theorem cstep_erase (P : Program) (c : CConfig) : (cstep P c).erase = step P c.erase := by
  cases c with
  | eval e env g k =>
    cases e with
    | var i => simp only [cstep, CConfig.erase, step]; cases env[i]? <;> rfl
    | lit l => rfl
    | fn d e c b => rfl
    | app f a => rfl
    | letE v b => rfl
    | ref d targs => simp only [cstep, CConfig.erase, step]; cases P.def? d <;> rfl
    | con t ts c args => simp only [cstep, CConfig.erase, step]; cases args <;> rfl
    | case s alts => rfl
    | prim p args =>
      simp only [cstep, CConfig.erase, step]
      cases args with
      | nil => exact erase_cprimFinish p [] g [] k
      | cons a rest => rfl
    | ite c t e => rfl
    | perform op a => rfl
    | fail ty msg => rfl
  | ret v g k =>
    cases k with
    | nil => rfl
    | cons f k =>
      cases f with
      | appArg env a g0 => rfl
      | appFun f gf g0 => simp only [cstep, CConfig.erase, step, eraseK, List.map, CFrame.erase]; cases f <;> rfl
      | letBody env b g0 => rfl
      | conArgs t c done env rest g0 pcs => simp only [cstep, CConfig.erase, step, eraseK, List.map, CFrame.erase]; cases rest <;> rfl
      | caseAlts env alts g0 =>
        simp only [cstep, CConfig.erase, step, eraseK, List.map, CFrame.erase]
        cases v with
        | con t c vs => simp only []; cases alts[c]? <;> rfl
        | _ => rfl
      | primArgs p done env rest g0 pcs =>
        simp only [cstep, CConfig.erase, step, eraseK, List.map, CFrame.erase]
        cases rest with
        | nil => exact erase_cprimFinish p _ g0 _ k
        | cons a rest' => rfl
      | primK p done g0 acc =>
        simp only [cstep, CConfig.erase, step, eraseK, List.map, CFrame.erase]
        exact erase_cprimFinishK p _ g0 _ k
      | iteBranch env t e g0 =>
        simp only [cstep, CConfig.erase, step, eraseK, List.map, CFrame.erase]
        cases v with
        | lit l => cases l <;> rfl
        | _ => rfl
      | performArg op g0 => rfl

/-! ## Every reference step adds exactly one `step` leaf -/

/-- The `step` leaves a frame holds. -/
def CFrame.heldSteps : CFrame → Nat
  | .appArg _ _ g0 => g0.steps
  | .appFun _ gf g0 => gf.steps + g0.steps
  | .letBody _ _ g0 => g0.steps
  | .conArgs _ _ _ _ _ g0 pcs => g0.steps + (pcs.map CG.steps).sum
  | .caseAlts _ _ g0 => g0.steps
  | .primArgs _ _ _ _ g0 pcs => g0.steps + (pcs.map CG.steps).sum
  | .primK _ _ g0 acc => g0.steps + (acc.map CG.steps).sum
  | .iteBranch _ _ _ g0 => g0.steps
  | .performArg _ g0 => g0.steps

def stackSteps : List CFrame → Nat
  | [] => 0
  | f :: k => f.heldSteps + stackSteps k

theorem steps_rev_comb (m : CostMode) (g : CG) (gs : List CG) :
    (m.comb (g :: gs).reverse).steps = g.steps + (gs.map CG.steps).sum := by
  rw [CostMode.steps_comb]; simp [List.map_reverse, List.sum_reverse]; omega

theorem steps_rev_parAll (g : CG) (gs : List CG) :
    (parAll (g :: gs).reverse).steps = g.steps + (gs.map CG.steps).sum := by
  rw [steps_parAll]; simp [List.map_reverse, List.sum_reverse]; omega

theorem steps_parAll_snoc (g : CG) (gs : List CG) :
    (parAll (gs.reverse ++ [g])).steps = g.steps + (gs.map CG.steps).sum := by
  have := steps_rev_parAll g gs
  rwa [List.reverse_cons] at this

theorem CFrame.close_steps (f : CFrame) (g : CG) : (f.close g).steps = g.steps + f.heldSteps := by
  cases f <;> simp only [CFrame.close, CFrame.heldSteps, CG.steps, steps_rev_parAll, steps_rev_comb] <;> omega

theorem unwind_steps (g : CG) (k : List CFrame) : (unwind g k).steps = g.steps + stackSteps k := by
  induction k generalizing g with
  | nil => simp [unwind, stackSteps]
  | cons f k ih => simp only [unwind, ih, CFrame.close_steps, stackSteps]; omega

set_option linter.unusedSimpArgs false in
theorem steps_cprimFinish (p : Prim) (vs : List Value) (g0 : CG) (acs : List CG) (k : List CFrame) :
    (cprimFinish p vs g0 acs k).total.steps = g0.steps + (acs.map CG.steps).sum + 1 + stackSteps k := by
  have hg : (primCostG p vs g0 acs).steps = g0.steps + (acs.map CG.steps).sum + 1 := by
    simp only [primCostG, CG.steps, CG.steps_bulk, steps_parAll, List.map_reverse, List.sum_reverse, Nat.add_zero] <;> omega
  unfold cprimFinish
  simp only []
  split
  · split
    all_goals simp [CStep.total, CConfig.cost, unwind_steps, stackSteps, CFrame.heldSteps, CG.steps, hg, CostMode.steps_comb, steps_parAll, List.map_reverse, List.sum_reverse]
    all_goals omega
  · split
    · simp [CStep.total, unwind_steps, hg, CostMode.steps_comb, steps_parAll, List.map_reverse, List.sum_reverse] <;> omega
    · split
      · simp [CStep.total, CConfig.cost, unwind_steps, hg, CostMode.steps_comb, steps_parAll, List.map_reverse, List.sum_reverse] <;> omega
      · simp [CStep.total, unwind_steps, hg, CostMode.steps_comb, steps_parAll, List.map_reverse, List.sum_reverse] <;> omega

set_option linter.unusedSimpArgs false in
theorem steps_cprimFinishK (p : Prim) (vs : List Value) (g0 : CG) (acc : List CG) (k : List CFrame) :
    (cprimFinishK p vs g0 acc k).total.steps = g0.steps + (acc.map CG.steps).sum + stackSteps k := by
  have hg : (CG.seq g0 (p.costMode.comb acc.reverse)).steps = g0.steps + (acc.map CG.steps).sum := by
    simp only [CG.steps, CostMode.steps_comb, List.map_reverse, List.sum_reverse]
  unfold cprimFinishK
  simp only []
  split
  · split
    all_goals simp [CStep.total, CConfig.cost, unwind_steps, stackSteps, CFrame.heldSteps, CG.steps, hg, CostMode.steps_comb, steps_parAll, List.map_reverse, List.sum_reverse]
    all_goals omega
  · split
    · simp [CStep.total, unwind_steps, hg, CostMode.steps_comb, steps_parAll, List.map_reverse, List.sum_reverse] <;> omega
    · split
      · simp [CStep.total, CConfig.cost, unwind_steps, hg, CostMode.steps_comb, steps_parAll, List.map_reverse, List.sum_reverse] <;> omega
      · simp [CStep.total, unwind_steps, hg, CostMode.steps_comb, steps_parAll, List.map_reverse, List.sum_reverse] <;> omega

set_option linter.unusedSimpArgs false in
/-- **Work is the step count.**  One cost step adds exactly one `step` leaf to the total graph. -/
theorem cstep_steps (P : Program) (c : CConfig) : (cstep P c).total.steps = c.cost.steps + 1 := by
  have key : ∀ (g : CG) (k : List CFrame), (unwind g k).steps = g.steps + stackSteps k := unwind_steps
  cases c with
  | eval e env g k =>
    cases e with
    | var i =>
      simp only [cstep, CConfig.cost]
      split <;> simp [CStep.total, CConfig.cost, key, CG.steps] <;> omega
    | lit l => simp [cstep, CStep.total, CConfig.cost, key, CG.steps] <;> omega
    | fn d e c b => simp [cstep, CStep.total, CConfig.cost, key, CG.steps] <;> omega
    | app f a => simp [cstep, CStep.total, CConfig.cost, key, CG.steps, stackSteps, CFrame.heldSteps] <;> omega
    | letE v b => simp [cstep, CStep.total, CConfig.cost, key, CG.steps, stackSteps, CFrame.heldSteps] <;> omega
    | ref d targs =>
      simp only [cstep, CConfig.cost]
      split <;> simp [CStep.total, CConfig.cost, key, CG.steps] <;> omega
    | con t ts c args =>
      simp only [cstep, CConfig.cost]
      split <;> simp [CStep.total, CConfig.cost, key, CG.steps, stackSteps, CFrame.heldSteps] <;> omega
    | case s alts => simp [cstep, CStep.total, CConfig.cost, key, CG.steps, stackSteps, CFrame.heldSteps] <;> omega
    | prim p args =>
      simp only [cstep, CConfig.cost]
      split
      · rw [steps_cprimFinish]; simp [key, CG.steps]; omega
      · simp [CStep.total, CConfig.cost, key, CG.steps, stackSteps, CFrame.heldSteps] <;> omega
    | ite c t e => simp [cstep, CStep.total, CConfig.cost, key, CG.steps, stackSteps, CFrame.heldSteps] <;> omega
    | perform op a => simp [cstep, CStep.total, CConfig.cost, key, CG.steps, stackSteps, CFrame.heldSteps] <;> omega
    | fail ty msg => simp [cstep, CStep.total, CConfig.cost, key, CG.steps] <;> omega
  | ret v g k =>
    cases k with
    | nil => simp [cstep, CStep.total, CConfig.cost, unwind, CG.steps]
    | cons f k =>
      cases f with
      | appArg env a g0 => simp [cstep, CStep.total, CConfig.cost, key, CG.steps, stackSteps, CFrame.heldSteps] <;> omega
      | appFun f gf g0 =>
        simp only [cstep]
        split <;> simp [CStep.total, CConfig.cost, key, CG.steps, stackSteps, CFrame.heldSteps] <;> omega
      | letBody env b g0 => simp [cstep, CStep.total, CConfig.cost, key, CG.steps, stackSteps, CFrame.heldSteps] <;> omega
      | conArgs t c done env rest g0 pcs =>
        simp only [cstep]
        split <;> simp [CStep.total, CConfig.cost, key, CG.steps, stackSteps, CFrame.heldSteps, steps_parAll_snoc] <;> omega
      | caseAlts env alts g0 =>
        simp only [cstep]
        split
        · split <;> simp [CStep.total, CConfig.cost, key, CG.steps, stackSteps, CFrame.heldSteps] <;> omega
        · simp [CStep.total, CConfig.cost, key, CG.steps, stackSteps, CFrame.heldSteps] <;> omega
      | primArgs p done env rest g0 pcs =>
        simp only [cstep]
        split
        · rw [steps_cprimFinish]; simp [key, CG.steps, stackSteps, CFrame.heldSteps, CConfig.cost]; omega
        · simp [CStep.total, CConfig.cost, key, CG.steps, stackSteps, CFrame.heldSteps] <;> omega
      | primK p done g0 acc =>
        simp only [cstep]
        rw [steps_cprimFinishK]
        simp [key, CG.steps, stackSteps, CFrame.heldSteps, CConfig.cost, steps_rev_comb] <;> omega
      | iteBranch env t e g0 =>
        simp only [cstep]
        split
        · simp [CStep.total, CConfig.cost, key, CG.steps, stackSteps, CFrame.heldSteps] <;> omega
        · simp [CStep.total, CConfig.cost, key, CG.steps, stackSteps, CFrame.heldSteps] <;> omega
      | performArg op g0 => simp [cstep, CStep.total, CConfig.cost, key, CG.steps, stackSteps, CFrame.heldSteps] <;> omega

end Noema.Cost
