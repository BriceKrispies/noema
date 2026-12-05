import Noema.Core.Safety
/-!
# Observational equivalence and refinement

The semantic foundation for "these two programs mean the same thing" and
"this program implements that one".  Everything is defined from the reference
machine (`Noema.step`, `Noema.resume`); there is no second semantics.

## Effect environments

A program talks to the outside world only through effect requests.  An
*effect environment* `EffEnv` answers them: given the history of events so far
(request operation, observed argument, observed response) and the current
request, it returns a response value, or `none` to abort.  Environments may be
stateful (their state is a function of the history) and are deterministic.

## Observations (the observation model)

Values may contain closures.  Observations are *first order*: a value is
observed as its literal / constructor tree, and every closure is observed as
the same opaque marker `ObsVal.fn` (`Value.observe`).  Two values are
observationally equal (`ValObs`) when their observations are equal.  Effect
request arguments and responses enter the event trace observed in the same
way, and environments see only observed histories and observed arguments, so
an environment cannot inspect a closure's code either.

Why: closure bodies and captured environments are an implementation detail
(an optimiser or compiler changes them freely), and comparing them
syntactically would make almost no transformation an equivalence.  The price
is that this equivalence does not look *inside* functions: a value that is a
function is observed only as "a function".  Contextual equivalence for
higher-order results (observing a function by applying it in every context)
is future work; expressions of function type should be compared through
`SemEq`, which applies them to arguments.

## Behaviours

`behave P σ fuel hist c` runs configuration `c` for at most `fuel` steps
(machine steps and answered requests both count) under environment `σ`, and
returns the observed event trace and the terminal observation (value, failure
message, stuck, aborted by the environment, or still running).

* `Converges P σ c b`: some fuel produces the *terminating* behaviour `b`;
* `Reaches P σ c t`: some fuel produces the (possibly partial) trace `t`;
* `Diverges P σ c`: no fuel terminates.

Behaviours are deterministic: a terminating behaviour is unchanged by more
fuel (`behave_final`), so a configuration converges to at most one behaviour
(`converges_unique`).

## Equivalence and refinement

* `CObsEq P c₁ c₂`: for every environment, both have the same terminating
  behaviours and the same reachable traces.  Different step counts are
  allowed (fuel is existentially quantified on each side).  Divergence is
  matched with divergence (`CObsEq.diverges_iff`), and because reachable
  traces agree, two diverging programs also emit the same (possibly
  infinite) stream of effect events.
* `CRefines P impl spec`: for every environment, every terminating behaviour
  of `impl` is one of `spec`, every trace `impl` reaches is reached by `spec`,
  and `impl` diverges only if `spec` does.  This is the standard
  traces-plus-divergences inclusion; since the machine is deterministic,
  `spec` "may diverge" is "diverges".
* `ObsEq`, `Refines` lift these to closed expressions via `Config.start`.
* `SemEq P dom f g`: applying the closed expressions `f` and `g` to any value
  of type `dom` gives observationally equivalent configurations.

The lemma downstream proofs use is `cobsEq_of_step`: a configuration and the
configuration it steps to (`.next`) are observationally equivalent ("steps are
invisible"), and its iterate `cobsEq_of_run_exhausted`.
-/
namespace Noema

/-! ## Observations -/

/-- First-order observation of a value: literals and constructor trees are
visible, closures are an opaque marker. -/
inductive ObsVal where
  | lit (l : Lit)
  | fn
  | con (t : TypeId) (ctor : Nat) (args : List ObsVal)
  /-- An array: its elements, observed. -/
  | arr (elems : List ObsVal)
  deriving Inhabited

mutual
def ObsVal.fmt : ObsVal → String
  | .lit l => reprStr l
  | .fn => "<fn>"
  | .con t k args => s!"({t}#{k} [" ++ ObsVal.fmtList args ++ "])"
  | .arr args => "#[" ++ ObsVal.fmtList args ++ "]"
def ObsVal.fmtList : List ObsVal → String
  | [] => ""
  | v :: vs => ObsVal.fmt v ++ (if vs.isEmpty then "" else ", ") ++ ObsVal.fmtList vs
end

instance : Repr ObsVal := ⟨fun v _ => Std.Format.text v.fmt⟩

mutual
/-- Structural equality test on observations. -/
def ObsVal.beq : ObsVal → ObsVal → Bool
  | .lit l, .lit l' => l == l'
  | .fn, .fn => true
  | .con t k as, .con t' k' as' => t == t' && k == k' && ObsVal.beqList as as'
  | .arr as, .arr as' => ObsVal.beqList as as'
  | _, _ => false
def ObsVal.beqList : List ObsVal → List ObsVal → Bool
  | [], [] => true
  | a :: as, b :: bs => ObsVal.beq a b && ObsVal.beqList as bs
  | _, _ => false
end

mutual
theorem ObsVal.eq_of_beq : (a b : ObsVal) → ObsVal.beq a b = true → a = b
  | .lit _, b, h | .fn, b, h => by cases b <;> simp_all [ObsVal.beq]
  | .con t k as, b, h => by
      cases b <;> simp [ObsVal.beq] at h
      case con t' k' as' => rw [h.1.1, h.1.2, ObsVal.eq_of_beqList as as' h.2]
  | .arr as, b, h => by
      cases b <;> simp [ObsVal.beq] at h
      case arr as' => rw [ObsVal.eq_of_beqList as as' h]
theorem ObsVal.eq_of_beqList : (a b : List ObsVal) → ObsVal.beqList a b = true → a = b
  | [], b, h => by cases b <;> simp_all [ObsVal.beqList]
  | x :: xs, b, h => by
      cases b <;> simp [ObsVal.beqList] at h
      case cons y ys => rw [ObsVal.eq_of_beq x y h.1, ObsVal.eq_of_beqList xs ys h.2]
end

mutual
theorem ObsVal.beq_refl : (a : ObsVal) → ObsVal.beq a a = true
  | .lit _ | .fn => by simp [ObsVal.beq]
  | .con _ _ as => by simp [ObsVal.beq, ObsVal.beqList_refl as]
  | .arr as => by simp [ObsVal.beq, ObsVal.beqList_refl as]
theorem ObsVal.beqList_refl : (a : List ObsVal) → ObsVal.beqList a a = true
  | [] => rfl
  | x :: xs => by simp [ObsVal.beqList, ObsVal.beq_refl x, ObsVal.beqList_refl xs]
end

instance : DecidableEq ObsVal := fun a b =>
  if h : ObsVal.beq a b = true then isTrue (ObsVal.eq_of_beq a b h)
  else isFalse (fun e => h (e ▸ ObsVal.beq_refl a))

mutual
def Value.observe : Value → ObsVal
  | .lit l => .lit l
  | .clo _ _ => .fn
  | .con t k vs => .con t k (Value.observeList vs)
  | .arr ⟨vs⟩ => .arr (Value.observeList vs)
def Value.observeList : List Value → List ObsVal
  | [] => []
  | v :: vs => Value.observe v :: Value.observeList vs
end

mutual
/-- An observation that contains no closure marker. -/
def ObsVal.firstOrder : ObsVal → Bool
  | .lit _ => true
  | .fn => false
  | .con _ _ args => ObsVal.firstOrderList args
  | .arr args => ObsVal.firstOrderList args
def ObsVal.firstOrderList : List ObsVal → Bool
  | [] => true
  | o :: os => ObsVal.firstOrder o && ObsVal.firstOrderList os
end

/-- Observational equality of values. -/
def ValObs (v w : Value) : Prop := v.observe = w.observe

theorem ValObs.refl (v : Value) : ValObs v v := rfl
theorem ValObs.symm {v w : Value} : ValObs v w → ValObs w v := Eq.symm
theorem ValObs.trans {u v w : Value} : ValObs u v → ValObs v w → ValObs u w := Eq.trans

instance (v w : Value) : Decidable (ValObs v w) := inferInstanceAs (Decidable (_ = _))

/-- One observed effect interaction. -/
structure ObsEvent where
  op : EffId
  arg : ObsVal
  resp : ObsVal
  deriving Repr, Inhabited, DecidableEq

/-- An effect environment: history of observed events, current operation and
observed argument ↦ response (`none` aborts the run). -/
def EffEnv : Type := List ObsEvent → EffId → ObsVal → Option Value

/-- Terminal observation of a run. -/
inductive Obs where
  | value (v : ObsVal)
  | failed (msg : String)
  /-- The machine got stuck (unreachable for well-typed programs); the reason
  is an internal diagnostic and is not observable. -/
  | stuck
  /-- The environment refused to answer this request. -/
  | aborted (op : EffId) (arg : ObsVal)
  /-- Fuel ran out. -/
  | running
  deriving Repr, Inhabited, DecidableEq

abbrev Behaviour := List ObsEvent × Obs

/-- Fuel-bounded behaviour of a configuration under an environment; `hist`
is the event trace so far (chronological). -/
def behave (P : Program) (σ : EffEnv) : Nat → List ObsEvent → Config → Behaviour
  | 0, h, _ => (h, .running)
  | n + 1, h, c =>
    match step P c with
    | .next c' => behave P σ n h c'
    | .done v => (h, .value v.observe)
    | .request op v k =>
      match σ h op v.observe with
      | some r => behave P σ n (h ++ [⟨op, v.observe, r.observe⟩]) (resume k r)
      | none => (h, .aborted op v.observe)
    | .failed m => (h, .failed m)
    | .stuck _ => (h, .stuck)

def Converges (P : Program) (σ : EffEnv) (c : Config) (b : Behaviour) : Prop :=
  ∃ n, behave P σ n [] c = b ∧ b.2 ≠ .running

def Reaches (P : Program) (σ : EffEnv) (c : Config) (t : List ObsEvent) : Prop :=
  ∃ n, (behave P σ n [] c).1 = t

def Diverges (P : Program) (σ : EffEnv) (c : Config) : Prop :=
  ∀ n, (behave P σ n [] c).2 = .running

/-! ## Determinism of behaviours -/

/-- A terminating behaviour is unchanged by more fuel. -/
theorem behave_final (P : Program) (σ : EffEnv) :
    ∀ (n k : Nat) (h : List ObsEvent) (c : Config),
      (behave P σ n h c).2 ≠ .running → behave P σ (n + k) h c = behave P σ n h c
  | 0, _, _, _, hn => absurd rfl hn
  | n + 1, k, h, c, hn => by
    rw [Nat.add_right_comm]
    revert hn
    simp only [behave]
    cases step P c with
    | next c' => exact behave_final P σ n k h c'
    | request op v kk =>
      simp only
      cases σ h op v.observe with
      | some r => exact behave_final P σ n k _ _
      | none => intro _; rfl
    | _ => intro _; rfl

theorem converges_unique {P : Program} {σ : EffEnv} {c : Config} {b₁ b₂ : Behaviour} :
    Converges P σ c b₁ → Converges P σ c b₂ → b₁ = b₂ := by
  rintro ⟨n₁, rfl, h₁⟩ ⟨n₂, rfl, h₂⟩
  have e₁ := behave_final P σ n₁ n₂ [] c h₁
  have e₂ := behave_final P σ n₂ n₁ [] c h₂
  rw [Nat.add_comm] at e₂
  rw [← e₁, e₂]

theorem diverges_iff {P : Program} {σ : EffEnv} {c : Config} :
    Diverges P σ c ↔ ∀ b, ¬ Converges P σ c b := by
  constructor
  · rintro hd b ⟨n, rfl, hn⟩
    exact hn (hd n)
  · intro hb n
    by_cases h : (behave P σ n [] c).2 = .running
    · exact h
    · exact absurd ⟨n, rfl, h⟩ (hb _)

/-! ## Equivalence and refinement -/

/-- Observational equivalence of configurations. -/
def CObsEq (P : Program) (c₁ c₂ : Config) : Prop :=
  ∀ σ : EffEnv, (∀ b, Converges P σ c₁ b ↔ Converges P σ c₂ b) ∧
    (∀ t, Reaches P σ c₁ t ↔ Reaches P σ c₂ t)

/-- Refinement of configurations: traces-plus-divergences inclusion. -/
def CRefines (P : Program) (impl spec : Config) : Prop :=
  ∀ σ : EffEnv, (∀ b, Converges P σ impl b → Converges P σ spec b) ∧
    (∀ t, Reaches P σ impl t → Reaches P σ spec t) ∧
    (Diverges P σ impl → Diverges P σ spec)

/-- Observational equivalence of closed expressions. -/
def ObsEq (P : Program) (e₁ e₂ : Expr) : Prop := CObsEq P (.start e₁) (.start e₂)

/-- Refinement of closed expressions. -/
def Refines (P : Program) (impl spec : Expr) : Prop := CRefines P (.start impl) (.start spec)

theorem CObsEq.refl (P : Program) (c : Config) : CObsEq P c c :=
  fun _ => ⟨fun _ => Iff.rfl, fun _ => Iff.rfl⟩

theorem CObsEq.symm {P : Program} {c₁ c₂ : Config} (h : CObsEq P c₁ c₂) : CObsEq P c₂ c₁ :=
  fun σ => ⟨fun b => ((h σ).1 b).symm, fun t => ((h σ).2 t).symm⟩

theorem CObsEq.trans {P : Program} {c₁ c₂ c₃ : Config} (h₁ : CObsEq P c₁ c₂) (h₂ : CObsEq P c₂ c₃) :
    CObsEq P c₁ c₃ :=
  fun σ => ⟨fun b => ((h₁ σ).1 b).trans ((h₂ σ).1 b), fun t => ((h₁ σ).2 t).trans ((h₂ σ).2 t)⟩

/-- Equivalent configurations diverge together. -/
theorem CObsEq.diverges_iff {P : Program} {c₁ c₂ : Config} (h : CObsEq P c₁ c₂) (σ : EffEnv) :
    Diverges P σ c₁ ↔ Diverges P σ c₂ := by
  rw [Noema.diverges_iff, Noema.diverges_iff]
  exact forall_congr' fun b => not_congr ((h σ).1 b)

theorem CRefines.refl (P : Program) (c : Config) : CRefines P c c :=
  fun _ => ⟨fun _ h => h, fun _ h => h, fun h => h⟩

theorem CRefines.trans {P : Program} {c₁ c₂ c₃ : Config} (h₁ : CRefines P c₁ c₂) (h₂ : CRefines P c₂ c₃) :
    CRefines P c₁ c₃ := fun σ =>
  ⟨fun b h => (h₂ σ).1 b ((h₁ σ).1 b h), fun t h => (h₂ σ).2.1 t ((h₁ σ).2.1 t h),
   fun h => (h₂ σ).2.2 ((h₁ σ).2.2 h)⟩

theorem cobsEq_iff_refines_both {P : Program} {c₁ c₂ : Config} :
    CObsEq P c₁ c₂ ↔ CRefines P c₁ c₂ ∧ CRefines P c₂ c₁ := by
  constructor
  · intro h
    exact ⟨fun σ => ⟨fun b => ((h σ).1 b).1, fun t => ((h σ).2 t).1, ((h.diverges_iff σ)).1⟩,
      fun σ => ⟨fun b => ((h σ).1 b).2, fun t => ((h σ).2 t).2, ((h.diverges_iff σ)).2⟩⟩
  · rintro ⟨h₁, h₂⟩ σ
    exact ⟨fun b => ⟨(h₁ σ).1 b, (h₂ σ).1 b⟩, fun t => ⟨(h₁ σ).2.1 t, (h₂ σ).2.1 t⟩⟩

theorem ObsEq.refl (P : Program) (e : Expr) : ObsEq P e e := CObsEq.refl P _
theorem ObsEq.symm {P : Program} {e₁ e₂ : Expr} : ObsEq P e₁ e₂ → ObsEq P e₂ e₁ := CObsEq.symm
theorem ObsEq.trans {P : Program} {e₁ e₂ e₃ : Expr} : ObsEq P e₁ e₂ → ObsEq P e₂ e₃ → ObsEq P e₁ e₃ :=
  CObsEq.trans
theorem Refines.refl (P : Program) (e : Expr) : Refines P e e := CRefines.refl P _
theorem Refines.trans {P : Program} {e₁ e₂ e₃ : Expr} :
    Refines P e₁ e₂ → Refines P e₂ e₃ → Refines P e₁ e₃ := CRefines.trans

theorem obsEq_iff_refines_both {P : Program} {e₁ e₂ : Expr} :
    ObsEq P e₁ e₂ ↔ Refines P e₁ e₂ ∧ Refines P e₂ e₁ := cobsEq_iff_refines_both

/-! ## Semantic equivalence of functions -/

/-- `f` and `g` (closed expressions of type `dom → _`) give observationally
equivalent results on every argument of type `dom`. -/
def SemEq (P : Program) (dom : Ty) (f g : Expr) : Prop :=
  ∀ v, ValTy P v dom →
    CObsEq P (.eval (.app f (.var 0)) [v] []) (.eval (.app g (.var 0)) [v] [])

theorem SemEq.refl (P : Program) (dom : Ty) (f : Expr) : SemEq P dom f f :=
  fun _ _ => CObsEq.refl P _
theorem SemEq.symm {P : Program} {dom : Ty} {f g : Expr} (h : SemEq P dom f g) : SemEq P dom g f :=
  fun v hv => (h v hv).symm
theorem SemEq.trans {P : Program} {dom : Ty} {f g k : Expr} (h₁ : SemEq P dom f g)
    (h₂ : SemEq P dom g k) : SemEq P dom f k :=
  fun v hv => (h₁ v hv).trans (h₂ v hv)

/-! ## Steps are invisible -/

theorem behave_next {P : Program} {σ : EffEnv} {c c' : Config} (hs : step P c = .next c')
    (n : Nat) (h : List ObsEvent) : behave P σ (n + 1) h c = behave P σ n h c' := by
  simp [behave, hs]

/-- A configuration and its successor have the same behaviours. -/
theorem cobsEq_of_step {P : Program} {c c' : Config} (hs : step P c = .next c') : CObsEq P c c' := by
  intro σ
  refine ⟨fun b => ⟨?_, ?_⟩, fun t => ⟨?_, ?_⟩⟩
  · rintro ⟨n, rfl, hn⟩
    cases n with
    | zero => exact absurd rfl hn
    | succ n => rw [behave_next hs] at hn ⊢; exact ⟨n, rfl, hn⟩
  · rintro ⟨n, rfl, hn⟩
    exact ⟨n + 1, behave_next hs n [], hn⟩
  · rintro ⟨n, rfl⟩
    cases n with
    | zero => exact ⟨0, rfl⟩
    | succ n => rw [behave_next hs]; exact ⟨n, rfl⟩
  · rintro ⟨n, rfl⟩
    exact ⟨n + 1, by rw [behave_next hs]⟩

/-- Running a configuration until fuel runs out yields an equivalent one. -/
theorem cobsEq_of_run_exhausted {P : Program} :
    ∀ (n : Nat) (c c' : Config), (run P n c).1 = .exhausted c' → CObsEq P c c'
  | 0, c, c', h => by
    simp [run] at h; rw [h]; exact CObsEq.refl P _
  | n + 1, c, c', h => by
    simp only [run] at h
    revert h
    cases hs : step P c with
    | next c'' =>
      intro h
      have h' : (run P n c'').1 = .exhausted c' := by simpa using h
      exact (cobsEq_of_step hs).trans (cobsEq_of_run_exhausted n c'' c' h')
    | _ => intro h; simp at h

/-! ## Pure runs to a value -/

/-- If the machine reaches a value without any request, every behaviour is
either still running or that value, with an empty trace. -/
theorem behave_of_run_value {P : Program} {σ : EffEnv} {v : Value} :
    ∀ (n : Nat) (c : Config), (run P n c).1 = .value v → ∀ (k : Nat) (h : List ObsEvent),
      (behave P σ k h c).1 = h ∧
        ((behave P σ k h c).2 = .running ∨ (behave P σ k h c).2 = .value v.observe)
  | 0, c, hr, _, _ => by simp [run] at hr
  | n + 1, c, hr, k, h => by
    cases k with
    | zero => simp [behave]
    | succ k =>
      simp only [run] at hr
      revert hr
      simp only [behave]
      cases step P c with
      | next c' =>
        intro hr
        have hr' : (run P n c').1 = .value v := by simpa using hr
        exact behave_of_run_value n c' hr' k h
      | done w => intro hr; simp at hr; subst hr; simp
      | _ => intro hr; simp at hr

theorem behave_eq_of_run_value {P : Program} {σ : EffEnv} {v : Value} :
    ∀ (n : Nat) (c : Config), (run P n c).1 = .value v → ∀ (h : List ObsEvent),
      behave P σ n h c = (h, .value v.observe)
  | 0, c, hr, _ => by simp [run] at hr
  | n + 1, c, hr, h => by
    simp only [run] at hr
    revert hr
    simp only [behave]
    cases step P c with
    | next c' =>
      intro hr
      have hr' : (run P n c').1 = .value v := by simpa using hr
      exact behave_eq_of_run_value n c' hr' h
    | done w => intro hr; simp at hr; subst hr; rfl
    | _ => intro hr; simp at hr

theorem converges_iff_of_run_value {P : Program} {σ : EffEnv} {n : Nat} {c : Config} {v : Value}
    (hr : (run P n c).1 = .value v) (b : Behaviour) :
    Converges P σ c b ↔ b = ([], .value v.observe) := by
  constructor
  · rintro ⟨k, rfl, hk⟩
    obtain ⟨h1, h2⟩ := behave_of_run_value (σ := σ) n c hr k []
    rcases h2 with h2 | h2
    · exact absurd h2 hk
    · exact Prod.ext h1 h2
  · rintro rfl
    exact ⟨n, behave_eq_of_run_value n c hr [], by simp⟩

theorem reaches_iff_of_run_value {P : Program} {σ : EffEnv} {n : Nat} {c : Config} {v : Value}
    (hr : (run P n c).1 = .value v) (t : List ObsEvent) : Reaches P σ c t ↔ t = [] := by
  constructor
  · rintro ⟨k, rfl⟩
    exact (behave_of_run_value (σ := σ) n c hr k []).1
  · rintro rfl; exact ⟨0, rfl⟩

/-- Two configurations that purely reach observationally equal values are
equivalent. -/
theorem cobsEq_of_run_values {P : Program} {n₁ n₂ : Nat} {c₁ c₂ : Config} {v₁ v₂ : Value}
    (h₁ : (run P n₁ c₁).1 = .value v₁) (h₂ : (run P n₂ c₂).1 = .value v₂) (hv : ValObs v₁ v₂) :
    CObsEq P c₁ c₂ := by
  intro σ
  refine ⟨fun b => ?_, fun t => ?_⟩
  · rw [converges_iff_of_run_value h₁, converges_iff_of_run_value h₂, hv]
  · rw [reaches_iff_of_run_value h₁, reaches_iff_of_run_value h₂]

/-- Two configurations that purely reach observationally different values are
not equivalent. -/
theorem not_cobsEq_of_run_values {P : Program} {n₁ n₂ : Nat} {c₁ c₂ : Config} {v₁ v₂ : Value}
    (h₁ : (run P n₁ c₁).1 = .value v₁) (h₂ : (run P n₂ c₂).1 = .value v₂) (hv : ¬ ValObs v₁ v₂) :
    ¬ CObsEq P c₁ c₂ := by
  intro h
  let σ : EffEnv := fun _ _ _ => none
  have hc : Converges P σ c₁ ([], .value v₁.observe) := (converges_iff_of_run_value h₁ _).2 rfl
  have hc2 := ((h σ).1 _).1 hc
  rw [converges_iff_of_run_value h₂] at hc2
  simp at hc2
  exact hv hc2

end Noema
