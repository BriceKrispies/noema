import Noema.Sim.Drive
import Noema.Graph.Object
/-!
# State-machine semantics

Meaning of `MachineDecl` (docs/SPEC.md §5).  A transition request is applied
only when its guard evaluates to `true`; the post-state is accepted only when
every invariant evaluates to `true` (runtime enforcement).  Otherwise the
request is *rejected* and the machine state is unchanged.

* Guards and invariants are pure: they are run with `Noema.run` and no
  handler; an effect request there is a rejection.
* The update may perform effects, answered by a `Handler` through `drive`.
  Effects already performed before a late rejection (invariant violated,
  failure) are *not* rolled back: the returned handler state and trace record
  them.  Only the machine state is guaranteed unchanged.
* Every evaluation shares one fuel budget per evaluation.

The result always carries a state (`TransResult.state`): on rejection it is the
input state, so callers can fold without case analysis.
-/
namespace Noema

inductive RejectReason where
  | unknownTransition (name : String)
  | guardFalse
  | guardError (why : String)
  | guardFuel
  | invariantViolated (index : Nat)
  | updateFailed (msg : String)
  | updateAborted (why : String)
  | updateStuck (why : String)
  | updateFuel
  deriving Repr, Inhabited

/-- Rejections decided before the update ran: no effect was performed. -/
def RejectReason.beforeUpdate : RejectReason → Bool
  | .unknownTransition _ | .guardFalse | .guardError _ | .guardFuel => true
  | _ => false

inductive Verdict where
  | accepted
  | rejected (r : RejectReason)
  deriving Repr, Inhabited

structure TransResult (σ : Type) where
  /-- New machine state if accepted, the unchanged input state if rejected. -/
  state : Value
  hstate : σ
  trace : Trace
  verdict : Verdict

/-- Configuration applying the closed function expression `f` to the state
(index 0) and the parameter (index 1). -/
def applyConfig2 (f : Expr) (st param : Value) : Config :=
  .eval (.app (.app f (.var 0)) (.var 1)) [st, param] []

/-- Configuration applying `f` to the state. -/
def applyConfig1 (f : Expr) (st : Value) : Config :=
  .eval (.app f (.var 0)) [st] []

/-- Evaluate a guard purely. -/
def evalGuard (P : Program) (fuel : Nat) (g : Expr) (st param : Value) : Except RejectReason Bool :=
  match (run P fuel (applyConfig2 g st param)).1 with
  | .value (.lit (.bool b)) => .ok b
  | .value _ => .error (.guardError "guard did not return a boolean")
  | .request op _ _ => .error (.guardError ("guard performed effect " ++ op))
  | .failed m => .error (.guardError m)
  | .stuck w => .error (.guardError w)
  | .exhausted _ => .error .guardFuel

/-- The invariant `inv` evaluates to `true` on `st` within the budget. -/
def invHolds (P : Program) (fuel : Nat) (inv : Expr) (st : Value) : Bool :=
  match (run P fuel (applyConfig1 inv st)).1 with
  | .value (.lit (.bool true)) => true
  | _ => false

/-- Index (counting from `i`) of the first invariant not established. -/
def firstViolation (P : Program) (fuel : Nat) (st : Value) : Nat → List Expr → Option Nat
  | _, [] => none
  | i, inv :: rest => if invHolds P fuel inv st then firstViolation P fuel st (i + 1) rest else some i

/-- Every invariant of the machine holds on `st`. -/
def MachineDecl.InvOk (M : MachineDecl) (P : Program) (fuel : Nat) (st : Value) : Prop :=
  ∀ inv ∈ M.invariants, invHolds P fuel inv st = true

/-- Initial state: the (pure) `init` expression evaluated within the budget. -/
def initState (P : Program) (M : MachineDecl) (fuel : Nat) : Option Value :=
  match (run P fuel (.eval M.init [] [])).1 with
  | .value v => some v
  | _ => none

/-- Apply the transition named `tname` with parameter `param` to state `st`. -/
def applyTransition (P : Program) (M : MachineDecl) (fuel : Nat) (h : Handler σ) (hs : σ)
    (st : Value) (tname : String) (param : Value) : TransResult σ :=
  match M.transitions.find? (fun t => t.name == tname) with
  | none => ⟨st, hs, [], .rejected (.unknownTransition tname)⟩
  | some t =>
    match evalGuard P fuel t.guard st param with
    | .error r => ⟨st, hs, [], .rejected r⟩
    | .ok false => ⟨st, hs, [], .rejected .guardFalse⟩
    | .ok true =>
      let d := drive P h hs fuel (applyConfig2 t.update st param)
      match d.outcome with
      | .value st' =>
        match firstViolation P fuel st' 0 M.invariants with
        | some i => ⟨st, d.hstate, d.trace, .rejected (.invariantViolated i)⟩
        | none => ⟨st', d.hstate, d.trace, .accepted⟩
      | .failed m => ⟨st, d.hstate, d.trace, .rejected (.updateFailed m)⟩
      | .stuck w => ⟨st, d.hstate, d.trace, .rejected (.updateStuck w)⟩
      | .aborted w => ⟨st, d.hstate, d.trace, .rejected (.updateAborted w)⟩
      | .exhausted _ => ⟨st, d.hstate, d.trace, .rejected .updateFuel⟩
      | .needResponse .. => ⟨st, d.hstate, d.trace, .rejected (.updateStuck "no response")⟩

section
variable (P : Program) (M : MachineDecl) (fuel : Nat) (h : Handler σ) (hs : σ)
  (st : Value) (tname : String) (param : Value)

theorem firstViolation_none (i : Nat) (invs : List Expr) (s : Value)
    (h : firstViolation P fuel s i invs = none) : ∀ inv ∈ invs, invHolds P fuel inv s = true := by
  induction invs generalizing i with
  | nil => intro inv hin; simp at hin
  | cons x rest ih =>
    intro inv hin
    unfold firstViolation at h
    split at h
    · next hx =>
      rcases List.mem_cons.mp hin with rfl | hin'
      · exact hx
      · exact ih (i + 1) h inv hin'
    · simp at h

/-- Complete description of a result: accepted with invariants established, or
rejected with the state unchanged (and, before the update, no effects). -/
theorem applyTransition_spec :
    ((applyTransition P M fuel h hs st tname param).verdict = .accepted ∧
      M.InvOk P fuel (applyTransition P M fuel h hs st tname param).state) ∨
    (∃ r, (applyTransition P M fuel h hs st tname param).verdict = .rejected r ∧
      (applyTransition P M fuel h hs st tname param).state = st ∧
      (r.beforeUpdate = true →
        (applyTransition P M fuel h hs st tname param).hstate = hs ∧
        (applyTransition P M fuel h hs st tname param).trace = [])) := by
  unfold applyTransition
  split
  · exact .inr ⟨_, rfl, rfl, fun _ => ⟨rfl, rfl⟩⟩
  · split
    · next r _ =>
      refine .inr ⟨r, rfl, rfl, fun _ => ⟨rfl, rfl⟩⟩
    · exact .inr ⟨_, rfl, rfl, fun _ => ⟨rfl, rfl⟩⟩
    · dsimp only
      split
      · split
        · exact .inr ⟨_, rfl, rfl, fun hb => by simp [RejectReason.beforeUpdate] at hb⟩
        · next hnone => exact .inl ⟨rfl, firstViolation_none P fuel 0 _ _ hnone⟩
      all_goals exact .inr ⟨_, rfl, rfl, fun hb => by simp [RejectReason.beforeUpdate] at hb⟩

/-- A rejected request returns the input state unchanged. -/
theorem reject_unchanged (r : RejectReason)
    (hr : (applyTransition P M fuel h hs st tname param).verdict = .rejected r) :
    (applyTransition P M fuel h hs st tname param).state = st := by
  rcases applyTransition_spec P M fuel h hs st tname param with ⟨ha, _⟩ | ⟨r', _, hst, _⟩
  · rw [ha] at hr; cases hr
  · exact hst

/-- An accepted request makes every invariant hold (within the budget) on the
new state. -/
theorem accepted_invariants
    (ha : (applyTransition P M fuel h hs st tname param).verdict = .accepted) :
    M.InvOk P fuel (applyTransition P M fuel h hs st tname param).state := by
  rcases applyTransition_spec P M fuel h hs st tname param with ⟨_, hi⟩ | ⟨r', hv, _⟩
  · exact hi
  · rw [ha] at hv; cases hv

/-- Frame condition: every rejection leaves the machine state untouched; a
rejection decided before the update leaves the handler state and trace
untouched too (no effect happened). -/
theorem reject_frame (r : RejectReason)
    (hr : (applyTransition P M fuel h hs st tname param).verdict = .rejected r) :
    (applyTransition P M fuel h hs st tname param).state = st ∧
    (r.beforeUpdate = true →
      (applyTransition P M fuel h hs st tname param).hstate = hs ∧
      (applyTransition P M fuel h hs st tname param).trace = []) := by
  rcases applyTransition_spec P M fuel h hs st tname param with ⟨ha, _⟩ | ⟨r', hv, hst, hf⟩
  · rw [ha] at hr; cases hr
  · rw [hv] at hr
    cases hr
    exact ⟨hst, hf⟩

end

/-! ## Sequences of requests -/

/-- A transition request. -/
abbrev TransReq := String × Value

/-- Apply one request to the pair (handler state, machine state). -/
def applyStep (P : Program) (M : MachineDecl) (fuel : Nat) (h : Handler σ)
    (acc : σ × Value) (r : TransReq) : σ × Value :=
  let t := applyTransition P M fuel h acc.1 acc.2 r.1 r.2
  (t.hstate, t.state)

/-- Apply a list of requests in order. -/
def applyList (P : Program) (M : MachineDecl) (fuel : Nat) (h : Handler σ)
    (acc : σ × Value) (rs : List TransReq) : σ × Value :=
  rs.foldl (applyStep P M fuel h) acc

/-- All machine states visited, the starting state first. -/
def statesFrom (P : Program) (M : MachineDecl) (fuel : Nat) (h : Handler σ) :
    σ × Value → List TransReq → List Value
  | acc, [] => [acc.2]
  | acc, r :: rest => acc.2 :: statesFrom P M fuel h (applyStep P M fuel h acc r) rest

/-- Sequential composition: applying a concatenation is applying the parts in
turn. -/
theorem applyList_append (P : Program) (M : MachineDecl) (fuel : Nat) (h : Handler σ)
    (acc : σ × Value) (a b : List TransReq) :
    applyList P M fuel h acc (a ++ b) = applyList P M fuel h (applyList P M fuel h acc a) b := by
  simp [applyList, List.foldl_append]

theorem applyList_cons (P : Program) (M : MachineDecl) (fuel : Nat) (h : Handler σ)
    (acc : σ × Value) (r : TransReq) (rs : List TransReq) :
    applyList P M fuel h acc (r :: rs) = applyList P M fuel h (applyStep P M fuel h acc r) rs := rfl

/-- One step preserves the invariants: either the request is accepted (then
`accepted_invariants`) or the state is unchanged. -/
theorem applyStep_invariants (P : Program) (M : MachineDecl) (fuel : Nat) (h : Handler σ)
    (acc : σ × Value) (r : TransReq) (hinv : M.InvOk P fuel acc.2) :
    M.InvOk P fuel (applyStep P M fuel h acc r).2 := by
  unfold applyStep
  simp only
  cases hv : (applyTransition P M fuel h acc.1 acc.2 r.1 r.2).verdict with
  | accepted => exact accepted_invariants P M fuel h acc.1 acc.2 r.1 r.2 hv
  | rejected rr =>
    rw [reject_unchanged P M fuel h acc.1 acc.2 r.1 r.2 rr hv]
    exact hinv

/-- Safety of the machine under runtime enforcement: if the starting state
satisfies all invariants, every state reached by any list of requests does. -/
theorem run_transitions_invariant (P : Program) (M : MachineDecl) (fuel : Nat) (h : Handler σ) :
    ∀ (rs : List TransReq) (acc : σ × Value), M.InvOk P fuel acc.2 →
      ∀ s ∈ statesFrom P M fuel h acc rs, M.InvOk P fuel s
  | [], acc, hinv, s, hs => by
    simp [statesFrom] at hs; subst hs; exact hinv
  | r :: rest, acc, hinv, s, hs => by
    simp only [statesFrom, List.mem_cons] at hs
    rcases hs with rfl | hs
    · exact hinv
    · exact run_transitions_invariant P M fuel h rest _ (applyStep_invariants P M fuel h acc r hinv) s hs

/-- The final state of a list of requests satisfies the invariants too. -/
theorem applyList_invariant (P : Program) (M : MachineDecl) (fuel : Nat) (h : Handler σ) :
    ∀ (rs : List TransReq) (acc : σ × Value), M.InvOk P fuel acc.2 →
      M.InvOk P fuel (applyList P M fuel h acc rs).2
  | [], _, hinv => hinv
  | r :: rest, acc, hinv =>
    applyList_invariant P M fuel h rest _ (applyStep_invariants P M fuel h acc r hinv)

/-- Starting from the initial state, if it satisfies the invariants, every
reachable state does. -/
theorem reachable_from_init (P : Program) (M : MachineDecl) (fuel : Nat) (h : Handler σ)
    (hs : σ) (st0 : Value) (_hinit : initState P M fuel = some st0) (hinv : M.InvOk P fuel st0)
    (rs : List TransReq) : ∀ s ∈ statesFrom P M fuel h (hs, st0) rs, M.InvOk P fuel s :=
  run_transitions_invariant P M fuel h rs (hs, st0) hinv

end Noema
