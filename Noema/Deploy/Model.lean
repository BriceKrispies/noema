import Noema.Semantics.Machine
import Noema.Core.Check
import Noema.Core.Safety
/-!
# Deployments: live state machines over revisions (pure model)

A `Deployment` is a running instance of one machine of a snapshot (a revision).
Its state is a kernel `Value`.  Operations:

* `create` type checks the snapshot, evaluates the machine's `init`, and
  requires the invariants to hold on it;
* `activate` moves the deployment to another revision, either keeping the state
  (hot reload, the state type must be unchanged) or migrating it with a closed
  function `Old -[]-> New` that the verified checker has typed.  The new
  snapshot must type check and the migrated state must satisfy the new
  invariants; otherwise nothing changes (`activateOrKeep`);
* `rollback` restores the previous revision and its state exactly;
* `step` applies one transition request with `applyTransition` (no host effects).

Deployments hold snapshots, not store pointers: the API layer resolves
revisions out of a `Store` and the model stays independent of it.
-/
namespace Noema.Deploy

/-- One version of a deployment: the revision it runs, that revision's
snapshot, and the machine state under it. -/
structure Version where
  rev : Nat
  snap : Snapshot
  state : Value

structure Deployment where
  name : String
  machine : MachineId
  /-- Per-evaluation budget for guards, updates, invariants and migrations. -/
  fuel : Nat
  cur : Version
  /-- Previous versions, most recent first, each with the state it had when it
  was replaced. -/
  history : List Version

inductive DeployError where
  | illTyped (diags : List (ObjId × Check.Diag))
  | noMachine (id : MachineId)
  | badInit (why : String)
  | initFailed
  | stateTypeChanged (old new : Ty)
  | badMigration (why : String)
  | migrationFailed (why : String)
  | invariantViolated (index : Nat)
  | nothingToRollback

/-- Handler for deployed machines: no host authority. -/
def noHost : Handler Unit := ⟨fun s _ _ => (s, .abort "deployed machines are granted no effects")⟩

/-- Configuration applying the closed function `mig` to `st`. -/
def migConfig (mig : Expr) (st : Value) : Config := .eval mig [] [.appArg [st] (.var 0)]

/-! ## Initial and migrated states -/

/-- The initial state: `init` must have exactly the state type. -/
def initialState (P : Program) (M : MachineDecl) (fuel : Nat) : Except DeployError Value :=
  match Check.infer P [] [] M.init with
  | .error _ => .error (.badInit "init does not type check with no effects")
  | .ok τ =>
    if τ = M.state then
      match initState P M fuel with
      | some v => .ok v
      | none => .error .initFailed
    else .error (.badInit "init has the wrong type")

/-- Carry a state of machine `Mold` over to machine `Mnew`.  Without a
migration the state is kept and the state types must be equal. -/
def migrate (P : Program) (fuel : Nat) (Mold Mnew : MachineDecl) :
    Option Expr → Value → Except DeployError Value
  | none, st => if Mold.state = Mnew.state then .ok st else .error (.stateTypeChanged Mold.state Mnew.state)
  | some e, st =>
    match Check.infer P [] [] e with
    | .error _ => .error (.badMigration "migration does not type check with no effects")
    | .ok τ =>
      if τ = .arrow Mold.state [] Mnew.state then
        match (run P fuel (migConfig e st)).1 with
        | .value v => .ok v
        | .failed m => .error (.migrationFailed m)
        | .stuck w => .error (.migrationFailed w)
        | .request op _ _ => .error (.migrationFailed s!"migration performed effect {op}")
        | .exhausted _ => .error (.migrationFailed "out of fuel")
      else .error (.badMigration "migration does not have type Old -> New")

/-! ## Invariants of frames and deployments -/

/-- The frame's machine exists and its invariants hold on the frame's state. -/
def VersionInv (machine : MachineId) (fuel : Nat) (f : Version) : Prop :=
  ∃ M, f.snap.get? machine = some (.machine M) ∧ M.InvOk f.snap.toProgram fuel f.state

def Deployment.Inv (d : Deployment) : Prop := VersionInv d.machine d.fuel d.cur

/-- Current frame and every earlier frame satisfy their invariants. -/
def Deployment.Good (d : Deployment) : Prop :=
  d.Inv ∧ ∀ f ∈ d.history, VersionInv d.machine d.fuel f

/-! ## Operations -/

def create (name : String) (machine : MachineId) (rev : Nat) (snap : Snapshot) (fuel : Nat) :
    Except DeployError Deployment :=
  match Check.checkSnapshot snap with
  | .error ds => .error (.illTyped ds)
  | .ok () =>
    match snap.get? machine with
    | some (.machine M) =>
      match initialState snap.toProgram M fuel with
      | .error e => .error e
      | .ok s0 =>
        match firstViolation snap.toProgram fuel s0 0 M.invariants with
        | some i => .error (.invariantViolated i)
        | none => .ok { name, machine, fuel, cur := ⟨rev, snap, s0⟩, history := [] }
    | _ => .error (.noMachine machine)

def activate (d : Deployment) (rev : Nat) (snap : Snapshot) (mig : Option Expr) :
    Except DeployError Deployment :=
  match Check.checkSnapshot snap with
  | .error ds => .error (.illTyped ds)
  | .ok () =>
    match d.cur.snap.get? d.machine, snap.get? d.machine with
    | some (.machine Mold), some (.machine Mnew) =>
      match migrate snap.toProgram d.fuel Mold Mnew mig d.cur.state with
      | .error e => .error e
      | .ok s' =>
        match firstViolation snap.toProgram d.fuel s' 0 Mnew.invariants with
        | some i => .error (.invariantViolated i)
        | none => .ok { d with cur := ⟨rev, snap, s'⟩, history := d.cur :: d.history }
    | _, _ => .error (.noMachine d.machine)

/-- Failed activation leaves the deployment exactly as it was. -/
def activateOrKeep (d : Deployment) (rev : Nat) (snap : Snapshot) (mig : Option Expr) : Deployment :=
  match activate d rev snap mig with
  | .ok d' => d'
  | .error _ => d

def rollback (d : Deployment) : Except DeployError Deployment :=
  match d.history with
  | [] => .error .nothingToRollback
  | f :: rest => .ok { d with cur := f, history := rest }

/-- Apply one transition request.  Rejections leave the deployment unchanged. -/
def step (d : Deployment) (tname : String) (param : Value) : Deployment × Verdict :=
  match d.cur.snap.get? d.machine with
  | some (.machine M) =>
    let r := applyTransition d.cur.snap.toProgram M d.fuel noHost () d.cur.state tname param
    ({ d with cur := { d.cur with state := r.state } }, r.verdict)
  | _ => (d, .rejected (.unknownTransition tname))

/-! ## Theorems -/

theorem initialState_typed {P : Program} (hP : P.WellTyped) {M : MachineDecl} {fuel : Nat} {v : Value}
    (h : initialState P M fuel = .ok v) : ValTy P v M.state := by
  unfold initialState at h
  split at h
  · cases h
  · next τ hinf =>
    split at h
    · next hτ =>
      subst hτ
      unfold initState at h
      split at h
      · next v' hv =>
        cases h
        have := run_safe hP (E := []) fuel (c := Config.start M.init) (start_safe (Check.infer_sound hinf))
        have hs : (run P fuel (.eval M.init [] [])).1 = .value v := by
          revert hv; cases (run P fuel (.eval M.init [] [])).1 <;> simp
        have e1 : Config.start M.init = .eval M.init [] [] := rfl
        rw [e1, hs] at this
        exact this
      · cases h
    · cases h

theorem migrate_typed {P : Program} (hP : P.WellTyped) {fuel : Nat} {Mold Mnew : MachineDecl}
    {mig : Option Expr} {st v : Value} (h : migrate P fuel Mold Mnew mig st = .ok v)
    (hst : ValTy P st Mold.state) : ValTy P v Mnew.state := by
  cases mig with
  | none =>
    simp only [migrate] at h
    split at h
    · next heq => cases h; rw [← heq]; exact hst
    · cases h
  | some e =>
    simp only [migrate] at h
    split at h
    · cases h
    · next τ hinf =>
      split at h
      · next hτ =>
        subst hτ
        have hty := Check.infer_sound hinf
        have hc : ConfigTy P [] (migConfig e st) Mnew.state :=
          .eval .nil hty (.cons (.appArg (.cons hst .nil) (.var (by rfl)) (List.Subset.refl _)) .nil)
        have := run_safe hP fuel hc
        split at h
        · next v' hv =>
          cases h
          rw [hv] at this
          exact this
        all_goals cases h
      · cases h

theorem create_ok_inv {name machine rev snap fuel} {d : Deployment}
    (h : create name machine rev snap fuel = .ok d) :
    ∃ M s0, Check.checkSnapshot snap = .ok () ∧ snap.get? machine = some (.machine M) ∧
      initialState snap.toProgram M fuel = .ok s0 ∧
      firstViolation snap.toProgram fuel s0 0 M.invariants = none ∧
      d = { name, machine, fuel, cur := ⟨rev, snap, s0⟩, history := [] } := by
  unfold create at h
  split at h
  · cases h
  · next hck =>
    split at h
    · next M hM =>
      split at h
      · cases h
      · next s0 hs0 =>
        split at h
        · cases h
        · next hv =>
          cases h
          exact ⟨M, s0, hck, hM, hs0, hv, rfl⟩
    · cases h

theorem activate_ok_inv {d : Deployment} {rev snap mig} {d' : Deployment}
    (h : activate d rev snap mig = .ok d') :
    ∃ Mold Mnew s', Check.checkSnapshot snap = .ok () ∧
      d.cur.snap.get? d.machine = some (.machine Mold) ∧ snap.get? d.machine = some (.machine Mnew) ∧
      migrate snap.toProgram d.fuel Mold Mnew mig d.cur.state = .ok s' ∧
      firstViolation snap.toProgram d.fuel s' 0 Mnew.invariants = none ∧
      d' = { d with cur := ⟨rev, snap, s'⟩, history := d.cur :: d.history } := by
  unfold activate at h
  split at h
  · cases h
  · next hck =>
    split at h
    · next Mold Mnew h1 h2 =>
      split at h
      · cases h
      · next s' hs' =>
        split at h
        · cases h
        · next hv =>
          cases h
          exact ⟨Mold, Mnew, s', hck, h1, h2, hs', hv, rfl⟩
    · cases h

/-- A created deployment satisfies the machine's invariants. -/
theorem create_invariants {name machine rev snap fuel} {d : Deployment}
    (h : create name machine rev snap fuel = .ok d) : d.Good := by
  obtain ⟨M, s0, _, hM, _, hv, rfl⟩ := create_ok_inv h
  exact ⟨⟨M, hM, firstViolation_none _ _ 0 _ _ hv⟩, by simp⟩

/-- A created deployment is typed: the snapshot is well typed and the initial
state has the machine's state type. -/
theorem create_typed {name machine rev snap fuel} {d : Deployment}
    (h : create name machine rev snap fuel = .ok d) :
    d.cur.snap.toProgram.WellTyped ∧ ∃ M, d.cur.snap.get? d.machine = some (.machine M) ∧
      ValTy d.cur.snap.toProgram d.cur.state M.state := by
  obtain ⟨M, s0, hck, hM, hs0, _, rfl⟩ := create_ok_inv h
  have hP := Check.checkSnapshot_ok hck
  exact ⟨hP, M, hM, initialState_typed hP hs0⟩

/-- Activation establishes the new revision's invariants on the migrated state. -/
theorem activate_invariants {d d' : Deployment} {rev snap mig}
    (h : activate d rev snap mig = .ok d') (hg : d.Good) : d'.Good := by
  obtain ⟨Mold, Mnew, s', _, _, hn, _, hv, rfl⟩ := activate_ok_inv h
  refine ⟨⟨Mnew, hn, firstViolation_none _ _ 0 _ _ hv⟩, ?_⟩
  intro f hf
  simp only [List.mem_cons] at hf
  rcases hf with rfl | hf
  · exact hg.1
  · exact hg.2 f hf

/-- Direct form: the new state satisfies every invariant of the new machine. -/
theorem activate_invariants_new {d d' : Deployment} {rev snap mig}
    (h : activate d rev snap mig = .ok d') :
    ∃ M, d'.cur.snap.get? d'.machine = some (.machine M) ∧
      M.InvOk d'.cur.snap.toProgram d'.fuel d'.cur.state := by
  obtain ⟨Mold, Mnew, s', _, _, hn, _, hv, rfl⟩ := activate_ok_inv h
  exact ⟨Mnew, hn, firstViolation_none _ _ 0 _ _ hv⟩

/-- Activation yields a well-typed program, and the migrated state has the new
machine's state type, provided the old state is well typed in the new program
(the old state type may mention types whose declarations changed; that is the
caller's obligation, stated here as a hypothesis). -/
theorem activate_typed {d d' : Deployment} {rev snap mig}
    (h : activate d rev snap mig = .ok d')
    (hold : ∀ Mold, d.cur.snap.get? d.machine = some (.machine Mold) →
      ValTy snap.toProgram d.cur.state Mold.state) :
    d'.cur.snap.toProgram.WellTyped ∧ ∃ M, d'.cur.snap.get? d'.machine = some (.machine M) ∧
      ValTy d'.cur.snap.toProgram d'.cur.state M.state := by
  obtain ⟨Mold, Mnew, s', hck, h1, hn, hs', _, rfl⟩ := activate_ok_inv h
  have hP := Check.checkSnapshot_ok hck
  exact ⟨hP, Mnew, hn, migrate_typed hP hs' (hold Mold h1)⟩

/-- Activation never leaves a half-applied deployment: it is either exactly the
old deployment, or the new frame is pushed on top of the old one. -/
theorem activate_atomic (d : Deployment) (rev snap mig) :
    activateOrKeep d rev snap mig = d ∨
    ((d.Good → (activateOrKeep d rev snap mig).Good) ∧
      (activateOrKeep d rev snap mig).cur.rev = rev ∧
      (activateOrKeep d rev snap mig).history = d.cur :: d.history ∧
      (activateOrKeep d rev snap mig).cur.snap = snap) := by
  unfold activateOrKeep
  cases hr : activate d rev snap mig with
  | error e => exact .inl rfl
  | ok d' =>
    obtain ⟨_, _, s', _, _, _, _, _, rfl⟩ := activate_ok_inv hr
    exact .inr ⟨fun hg => activate_invariants hr hg, rfl, rfl, rfl⟩

/-- A failed activation changes nothing. -/
theorem activateOrKeep_error {d : Deployment} {rev snap mig} {e : DeployError}
    (h : activate d rev snap mig = .error e) : activateOrKeep d rev snap mig = d := by
  unfold activateOrKeep; rw [h]

/-- Hot reload: without a migration the machine state is kept as is (and its
type is unchanged). -/
theorem activate_hot_reload {d d' : Deployment} {rev snap}
    (h : activate d rev snap none = .ok d') :
    d'.cur.state = d.cur.state ∧
    ∃ Mold Mnew, d.cur.snap.get? d.machine = some (.machine Mold) ∧
      snap.get? d.machine = some (.machine Mnew) ∧ Mold.state = Mnew.state := by
  obtain ⟨Mold, Mnew, s', _, h1, h2, hs', _, rfl⟩ := activate_ok_inv h
  simp only [migrate] at hs'
  split at hs'
  · next heq => cases hs'; exact ⟨rfl, Mold, Mnew, h1, h2, heq⟩
  · cases hs'

/-- Rollback restores the exact deployment from before an activation. -/
theorem rollback_restores {d d' : Deployment} {rev snap mig}
    (h : activate d rev snap mig = .ok d') : rollback d' = .ok d := by
  obtain ⟨_, _, _, _, _, _, _, _, rfl⟩ := activate_ok_inv h
  rfl

theorem rollback_good {d d' : Deployment} (h : rollback d = .ok d') (hg : d.Good) : d'.Good := by
  unfold rollback at h
  split at h
  · cases h
  · next f rest hh =>
    cases h
    refine ⟨hg.2 f (by rw [hh]; simp), ?_⟩
    intro g hg'
    exact hg.2 g (by rw [hh]; exact List.mem_cons_of_mem _ hg')

theorem step_frame (d : Deployment) (t p) :
    (step d t p).1.history = d.history ∧ (step d t p).1.machine = d.machine ∧
    (step d t p).1.fuel = d.fuel ∧ (step d t p).1.cur.rev = d.cur.rev ∧
    (step d t p).1.cur.snap = d.cur.snap := by
  unfold step
  split <;> simp

/-- One step preserves the invariants (and the saved history). -/
theorem step_good (d : Deployment) (t p) (hg : d.Good) : (step d t p).1.Good := by
  unfold step
  split
  · next M hM =>
    obtain ⟨M', hM', hi⟩ := hg.1
    rw [hM] at hM'; cases hM'
    have hacc := applyTransition_spec d.cur.snap.toProgram M d.fuel noHost () d.cur.state t p
    refine ⟨⟨M, hM, ?_⟩, hg.2⟩
    rcases hacc with ⟨_, hinv⟩ | ⟨r, _, hst, _⟩
    · exact hinv
    · show M.InvOk _ _ (applyTransition ..).state
      rw [hst]; exact hi
  · exact hg

/-- A rejected request leaves the whole deployment unchanged. -/
theorem step_rejected_unchanged (d : Deployment) (t p) (r : RejectReason)
    (h : (step d t p).2 = .rejected r) : (step d t p).1 = d := by
  unfold step at h ⊢
  generalize hg : d.cur.snap.get? d.machine = g at h ⊢
  cases g with
  | none => rfl
  | some o =>
    cases o
    case machine M =>
      have := reject_unchanged d.cur.snap.toProgram M d.fuel noHost () d.cur.state t p r h
      simp only [this]
    all_goals rfl

/-- An accepted request satisfies the invariants of the deployed machine. -/
theorem step_accepted_invariants (d : Deployment) (t p) (h : (step d t p).2 = .accepted) :
    (step d t p).1.Inv := by
  unfold step at h ⊢
  generalize hg : d.cur.snap.get? d.machine = g at h ⊢
  cases g with
  | none => cases h
  | some o =>
    cases o
    case machine M =>
      exact ⟨M, hg, accepted_invariants d.cur.snap.toProgram M d.fuel noHost () d.cur.state t p h⟩
    all_goals cases h

end Noema.Deploy
