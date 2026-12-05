import Noema.Core.Safety
/-!
# Effect driving

`Noema.run` suspends at every effect request.  `drive` is the loop that answers
those requests with a pure `Handler` and records a `Trace`.  Fuel counts
*machine steps over the whole drive* (a request step counts one), so a drive is
a total function of (program, handler, handler state, fuel, configuration).

* `driveWith` / `driveReplay` answer requests from a recorded list instead of a
  handler (replay mode) and stop with `needResponse` when it runs out.
* `replay_faithful`: replaying the responses recorded in a drive's trace
  reproduces the outcome, trace and step count.
* `drive_safe`: with a well-typed handler a well-typed configuration is never
  stuck, finishes with a value of its type, and the handler is only asked
  for permitted effects with well-typed arguments.
-/
namespace Noema

/-- A handler's answer to one effect request. -/
inductive HandlerResult where
  | respond (v : Value)
  | abort (reason : String)
  deriving Repr, Inhabited

/-- A pure effect handler with private state `σ`. -/
structure Handler (σ : Type) where
  handle : σ → EffId → Value → σ × HandlerResult

/-- One entry of a drive trace. -/
inductive Event where
  | request (op : EffId) (arg : Value)
  | response (v : Value)
  | abort (reason : String)
  | failure (msg : String)
  | final (v : Value)
  | stuck (why : String)
  | outOfFuel
  | needResponse (op : EffId)
  deriving Repr, Inhabited

abbrev Trace := List Event

inductive DriveOutcome where
  | value (v : Value)
  | failed (msg : String)
  | stuck (why : String)
  /-- The handler refused the request: the run stops. -/
  | aborted (reason : String)
  /-- Fuel ran out; the configuration is kept so the drive can continue. -/
  | exhausted (c : Config)
  /-- Replay only: the recorded responses ran out at this request. -/
  | needResponse (op : EffId) (arg : Value) (k : List Frame)
  deriving Repr, Inhabited

structure DriveResult (σ : Type) where
  outcome : DriveOutcome
  trace : Trace
  /-- Machine steps taken. -/
  steps : Nat
  /-- Final handler state. -/
  hstate : σ

/-- The drive loop, parametrised by how requests are answered (`none` = no
answer available). -/
def driveCore (P : Program) (resp : σ → EffId → Value → Option (σ × HandlerResult)) :
    Nat → σ → Config → DriveResult σ
  | 0, s, c => ⟨.exhausted c, [.outOfFuel], 0, s⟩
  | fuel + 1, s, c =>
    match step P c with
    | .next c' =>
      let d := driveCore P resp fuel s c'
      { d with steps := d.steps + 1 }
    | .done v => ⟨.value v, [.final v], 1, s⟩
    | .failed m => ⟨.failed m, [.failure m], 1, s⟩
    | .stuck w => ⟨.stuck w, [.stuck w], 1, s⟩
    | .request op v k =>
      match resp s op v with
      | none => ⟨.needResponse op v k, [.request op v, .needResponse op], 1, s⟩
      | some (s', .abort why) => ⟨.aborted why, [.request op v, .abort why], 1, s'⟩
      | some (s', .respond r) =>
        let d := driveCore P resp fuel s' (resume k r)
        { d with trace := .request op v :: .response r :: d.trace, steps := d.steps + 1 }

/-- Tail-recursive drive loop (constant stack).  `pre` holds the events recorded so
far, newest first; `acc` the steps taken so far.  `driveCore_eq_driveFast` proves
it equal to `driveCore`, and `@[csimp]` makes compiled code use it. -/
def driveTR (P : Program) (resp : σ → EffId → Value → Option (σ × HandlerResult)) :
    Nat → σ → Config → List Event → Nat → DriveResult σ
  | 0, s, c, pre, acc => ⟨.exhausted c, pre.reverse ++ [.outOfFuel], acc, s⟩
  | fuel + 1, s, c, pre, acc =>
    match step P c with
    | .next c' => driveTR P resp fuel s c' pre (acc + 1)
    | .done v => ⟨.value v, pre.reverse ++ [.final v], acc + 1, s⟩
    | .failed m => ⟨.failed m, pre.reverse ++ [.failure m], acc + 1, s⟩
    | .stuck w => ⟨.stuck w, pre.reverse ++ [.stuck w], acc + 1, s⟩
    | .request op v k =>
      match resp s op v with
      | none => ⟨.needResponse op v k, pre.reverse ++ [.request op v, .needResponse op], acc + 1, s⟩
      | some (s', .abort why) =>
        ⟨.aborted why, pre.reverse ++ [.request op v, .abort why], acc + 1, s'⟩
      | some (s', .respond r) =>
        driveTR P resp fuel s' (resume k r) (.response r :: .request op v :: pre) (acc + 1)

def driveFast (P : Program) (resp : σ → EffId → Value → Option (σ × HandlerResult))
    (fuel : Nat) (s : σ) (c : Config) : DriveResult σ := driveTR P resp fuel s c [] 0

theorem driveTR_eq (P : Program) (resp : σ → EffId → Value → Option (σ × HandlerResult)) :
    ∀ (fuel : Nat) (s : σ) (c : Config) (pre : List Event) (acc : Nat),
    driveTR P resp fuel s c pre acc =
      { driveCore P resp fuel s c with
        trace := pre.reverse ++ (driveCore P resp fuel s c).trace,
        steps := (driveCore P resp fuel s c).steps + acc }
  | 0, s, c, pre, acc => by simp [driveTR, driveCore]
  | fuel + 1, s, c, pre, acc => by
    unfold driveTR driveCore
    cases hstep : step P c with
    | next c' =>
      simp only []
      rw [driveTR_eq P resp fuel s c' pre (acc + 1)]
      simp [Nat.add_comm, Nat.add_left_comm]
    | done v => simp [Nat.add_comm]
    | failed m => simp [Nat.add_comm]
    | stuck w => simp [Nat.add_comm]
    | request op v k =>
      simp only []
      cases hr : resp s op v with
      | none => simp [Nat.add_comm]
      | some p =>
        obtain ⟨s', res⟩ := p
        cases res with
        | abort why => simp [Nat.add_comm]
        | respond r =>
          simp only []
          rw [driveTR_eq P resp fuel s' (resume k r) _ (acc + 1)]
          simp [Nat.add_comm, Nat.add_left_comm]

@[csimp] theorem driveCore_eq_driveFast : @driveCore = @driveFast := by
  funext σ P resp fuel s c
  simp only [driveFast, driveTR_eq]
  simp

/-- Drive a configuration with a handler. -/
def drive (P : Program) (h : Handler σ) (s : σ) (fuel : Nat) (c : Config) : DriveResult σ :=
  driveCore P (fun s op v => some (h.handle s op v)) fuel s c

/-- Answers recorded in a trace, in order. -/
def responsesOf (t : Trace) : List HandlerResult :=
  t.filterMap fun
    | .response v => some (.respond v)
    | .abort r => some (.abort r)
    | _ => none

/-- Plain response values recorded in a trace (aborts are not included). -/
def valuesOf (t : Trace) : List Value :=
  t.filterMap fun
    | .response v => some v
    | _ => none

/-- Replay recorded answers; the "handler state" is the unused remainder. -/
def driveReplay (P : Program) (rs : List HandlerResult) (fuel : Nat) (c : Config) :
    DriveResult (List HandlerResult) :=
  driveCore P (fun rs _ _ => match rs with | [] => none | r :: rest => some (rest, r)) fuel rs c

/-- Replay a list of response values; stops with `needResponse` when exhausted. -/
def driveWith (P : Program) (responses : List Value) (fuel : Nat) (c : Config) :
    DriveResult (List HandlerResult) :=
  driveReplay P (responses.map .respond) fuel c

theorem drive_deterministic (P : Program) (h : Handler σ) (s : σ) (fuel : Nat) (c : Config)
    (h' : Handler σ) (s' : σ) (hh : h = h') (hs : s = s') :
    drive P h s fuel c = drive P h' s' fuel c := by subst hh; subst hs; rfl

/-- A drive never takes more steps than its fuel. -/
theorem driveCore_steps_le (P : Program) (resp : σ → EffId → Value → Option (σ × HandlerResult)) :
    ∀ (fuel : Nat) (s : σ) (c : Config), (driveCore P resp fuel s c).steps ≤ fuel
  | 0, s, c => by simp [driveCore]
  | fuel + 1, s, c => by
    unfold driveCore
    have ih := driveCore_steps_le P resp fuel
    split
    · next c' _ => have := ih s c'; simp only; omega
    · simp
    · simp
    · simp
    · next op v k _ =>
      split
      · simp
      · simp
      · next s' r _ => have := ih s' (resume k r); simp only; omega

/-- Replay faithfulness.  Replaying the answers recorded in a drive's trace
(followed by any extra answers) reproduces the drive exactly: same outcome,
trace and step count; the extra answers are left unused. -/
theorem replay_faithful (P : Program) (h : Handler σ) :
    ∀ (fuel : Nat) (s : σ) (c : Config) (extra : List HandlerResult),
      (driveReplay P (responsesOf (drive P h s fuel c).trace ++ extra) fuel c).outcome
          = (drive P h s fuel c).outcome ∧
      (driveReplay P (responsesOf (drive P h s fuel c).trace ++ extra) fuel c).trace
          = (drive P h s fuel c).trace ∧
      (driveReplay P (responsesOf (drive P h s fuel c).trace ++ extra) fuel c).steps
          = (drive P h s fuel c).steps ∧
      (driveReplay P (responsesOf (drive P h s fuel c).trace ++ extra) fuel c).hstate = extra
  | 0, s, c, extra => by simp [drive, driveReplay, driveCore, responsesOf]
  | fuel + 1, s, c, extra => by
    cases hstep : step P c with
    | next c' =>
      have ih := replay_faithful P h fuel s c' extra
      simp only [drive, driveReplay, driveCore, hstep] at ih ⊢
      simpa using ih
    | done v => simp [drive, driveReplay, driveCore, hstep, responsesOf]
    | failed m => simp [drive, driveReplay, driveCore, hstep, responsesOf]
    | stuck w => simp [drive, driveReplay, driveCore, hstep, responsesOf]
    | request op v k =>
      rcases hres : h.handle s op v with ⟨s', res⟩
      cases res with
      | abort why => simp [drive, driveReplay, driveCore, hstep, hres, responsesOf]
      | respond r =>
        have ih := replay_faithful P h fuel s' (resume k r) extra
        simp only [drive, driveReplay, responsesOf] at ih
        simp [drive, driveReplay, driveCore, hstep, hres, responsesOf, ih]

/-- Replay with plain values: if the original drive recorded no abort, the
recorded response values reproduce it. -/
theorem driveWith_faithful (P : Program) (h : Handler σ) (s : σ) (fuel : Nat) (c : Config)
    (hno : ∀ r, Event.abort r ∉ (drive P h s fuel c).trace) :
    (driveWith P (valuesOf (drive P h s fuel c).trace) fuel c).outcome = (drive P h s fuel c).outcome ∧
    (driveWith P (valuesOf (drive P h s fuel c).trace) fuel c).trace = (drive P h s fuel c).trace ∧
    (driveWith P (valuesOf (drive P h s fuel c).trace) fuel c).steps = (drive P h s fuel c).steps := by
  have key : ∀ t : Trace, (∀ r, Event.abort r ∉ t) → responsesOf t = (valuesOf t).map .respond := by
    intro t
    induction t with
    | nil => intro _; rfl
    | cons e t ih =>
      intro hn
      have hn' : ∀ r, Event.abort r ∉ t := fun r hr => hn r (List.mem_cons_of_mem _ hr)
      have := ih hn'
      cases e with
      | abort r => exact absurd (List.mem_cons_self ..) (hn r)
      | response v => simp [responsesOf, valuesOf] at this ⊢; exact this
      | _ => simpa [responsesOf, valuesOf] using this
  have := replay_faithful P h fuel s c []
  rw [List.append_nil, key _ hno] at this
  exact ⟨this.1, this.2.1, this.2.2.1⟩

/-! ## Type safety of driving -/

/-- A handler is well typed for effects `E` w.r.t. a state invariant `Inv`: for a
permitted request with a well-typed argument it preserves `Inv` and its
response, if any, has the declared result type. -/
structure HandlerWT (P : Program) (E : List EffId) (h : Handler σ) (Inv : σ → Prop) : Prop where
  ok : ∀ s op v sig, Inv s → op ∈ E → P.eff? op = some sig → ValTy P v sig.arg →
    Inv (h.handle s op v).1 ∧ ∀ r, (h.handle s op v).2 = .respond r → ValTy P r sig.res

/-- What a drive of a configuration of result type `R` may end in. -/
def DriveOk (P : Program) (E : List EffId) (R : Ty) : DriveOutcome → Prop
  | .value v => ValTy P v R
  | .failed _ => True
  | .stuck _ => False
  | .aborted _ => True
  | .exhausted c => ConfigTy P E c R
  | .needResponse .. => False

/-- Driving a well-typed configuration with a well-typed handler never gets
stuck, never asks the handler for anything outside `E` or ill-typed, finishes
only with a value of the declared type, and keeps the handler invariant. -/
theorem drive_safe (hP : P.WellTyped) (h : Handler σ) (Inv : σ → Prop)
    (hh : HandlerWT P E h Inv) :
    ∀ (fuel : Nat) (s : σ) {c : Config}, ConfigTy P E c R → Inv s →
      DriveOk P E R (drive P h s fuel c).outcome ∧ Inv (drive P h s fuel c).hstate
  | 0, s, c, hc, hs => by simp only [drive, driveCore, DriveOk]; exact ⟨hc, hs⟩
  | fuel + 1, s, c, hc, hs => by
    have hst := step_safe hP hc
    simp only [drive]
    unfold driveCore
    revert hst
    cases hstep : step P c with
    | next c' =>
      intro hst
      have ih := drive_safe hP h Inv hh fuel s hst hs
      simpa [drive] using ih
    | done v => intro hst; simp only [DriveOk]; exact ⟨hst, hs⟩
    | failed m => intro _; simp only [DriveOk]; exact ⟨trivial, hs⟩
    | stuck w => intro hst; exact hst.elim
    | request op v k =>
      intro hst
      obtain ⟨hop, sig, hsig, hv, hk⟩ := hst
      obtain ⟨hInv, hres⟩ := hh.ok s op v sig hs hop hsig hv
      rcases hr : h.handle s op v with ⟨s', res⟩
      rw [hr] at hInv hres
      simp only [hr]
      cases res with
      | abort why => simp only [DriveOk]; exact ⟨trivial, hInv⟩
      | respond r =>
        have ih := drive_safe hP h Inv hh fuel s' (resume_safe hk (hres r rfl)) hInv
        simpa [drive] using ih

theorem drive_not_stuck (hP : P.WellTyped) (h : Handler σ) (Inv : σ → Prop)
    (hh : HandlerWT P E h Inv) (fuel : Nat) (s : σ) {c : Config}
    (hc : ConfigTy P E c R) (hs : Inv s) :
    ∀ w, (drive P h s fuel c).outcome ≠ .stuck w := by
  intro w heq
  have := (drive_safe hP h Inv hh fuel s hc hs).1
  rw [heq] at this
  exact this

end Noema
