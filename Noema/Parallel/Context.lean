import Noema.Core.Machine
/-!
# Evaluation in a context: what an independent sub-computation can and cannot see (WG-6306)

The reference machine (`Noema.step`) is a CEK machine whose configuration carries the whole
continuation.  Whatever a sub-expression does, it does the same under any continuation: the steps it
takes never look below the frames it pushes (`step_pushK`).  This *frame independence* is what lets
independent sub-computations run on their own, side by side, and be joined afterwards.

* `Halts P c r`: the machine started at `c` stops with the final result `r` (a value, a failure, or a
  stuck state).  An effect request is not a final result, and neither is running out of fuel;
  `halts_iff_run` ties it to `Noema.run`.
* `Halts` is deterministic (`Halts.unique`).
* `halts_pushK`: **a computation under a continuation is its own computation followed by the
  continuation**, or its own failure.
-/
namespace Noema.Parallel
open Noema

/-! ## Appending frames below a configuration -/

/-- The same configuration with extra frames below its continuation. -/
def _root_.Noema.Config.pushK : Config → List Frame → Config
  | .eval e env k, k' => .eval e env (k ++ k')
  | .ret v k, k' => .ret v (k ++ k')

/-- The step result seen under extra frames below. -/
def _root_.Noema.Step.pushK : Step → List Frame → Step
  | .next c, k' => .next (c.pushK k')
  | .done v, _ => .done v
  | .request op v k, k' => .request op v (k ++ k')
  | .failed m, _ => .failed m
  | .stuck w, _ => .stuck w

theorem toStep_pushK (p : Prim) (k k' : List Frame) (a : ArrAct Value) :
    a.toStep p (k ++ k') = (a.toStep p k).pushK k' := by
  cases a <;> simp [ArrAct.toStep, Step.pushK, Config.pushK]

theorem primFinish_pushK (p : Prim) (vs : List Value) (k k' : List Frame) :
    primFinish p vs (k ++ k') = (primFinish p vs k).pushK k' := by
  unfold primFinish
  cases hop : p.arrOp? with
  | none =>
    simp only []
    cases hm : vs.mapM Value.asLit with
    | none => rfl
    | some ls => dsimp only; cases p.eval ls <;> rfl
  | some op => simp only []; exact toStep_pushK p k k' _

/-- A configuration that is not a finished computation (a value under no frame). -/
def _root_.Noema.Config.Live : Config → Prop
  | .eval .. => True
  | .ret _ k => k ≠ []

theorem _root_.Noema.Config.live_of_next {P : Program} {c c' : Config} (h : step P c = .next c') : c.Live := by
  cases c with
  | eval => trivial
  | ret v k => cases k with
    | nil => simp [step] at h
    | cons f k => simp [Config.Live]

theorem _root_.Noema.Config.live_of_failed {P : Program} {c : Config} {m : String} (h : step P c = .failed m) : c.Live := by
  cases c with
  | eval => trivial
  | ret v k => cases k with
    | nil => simp [step] at h
    | cons f k => simp [Config.Live]

theorem _root_.Noema.Config.live_of_stuck {P : Program} {c : Config} {m : String} (h : step P c = .stuck m) : c.Live := by
  cases c with
  | eval => trivial
  | ret v k => cases k with
    | nil => simp [step] at h
    | cons f k => simp [Config.Live]

theorem primFinish_ne_done (p : Prim) (vs : List Value) (k : List Frame) (v : Value) :
    primFinish p vs k ≠ .done v := by
  unfold primFinish
  cases hop : p.arrOp? with
  | none =>
    simp only []
    cases hm : vs.mapM Value.asLit with
    | none => simp
    | some ls => dsimp only; cases p.eval ls <;> simp
  | some op => simp only []; cases arrStep Value.ops op vs <;> simp [ArrAct.toStep]

/-- Only a value under no frame finishes the machine. -/
theorem eq_fin_of_done {P : Program} {c : Config} {v : Value} (h : step P c = .done v) : c = .ret v [] := by
  unfold step at h
  split at h <;> (try split at h) <;> (try split at h) <;> first
    | (exact absurd h (primFinish_ne_done _ _ _ _))
    | (simp at h; done)
    | (simp_all; done)

theorem Config.not_live {c : Config} (h : ¬ c.Live) : ∃ w, c = .ret w [] := by
  cases c with
  | eval => exact absurd trivial h
  | ret v k => cases k with
    | nil => exact ⟨v, rfl⟩
    | cons f k => exact absurd (by simp [Config.Live]) h

/-- **Frame independence**: a live configuration steps the same way under extra frames below it. -/
theorem step_pushK (P : Program) (c : Config) (hl : c.Live) (k' : List Frame) :
    step P (c.pushK k') = (step P c).pushK k' := by
  cases c with
  | eval e env k =>
    cases e with
    | var i => simp only [Config.pushK, step]; cases env[i]? <;> rfl
    | lit l => rfl
    | fn d e c b => rfl
    | app f a => rfl
    | letE v b => rfl
    | ref d targs => simp only [Config.pushK, step]; cases P.def? d <;> rfl
    | con t ts c args => simp only [Config.pushK, step]; cases args <;> rfl
    | case s alts => rfl
    | prim p args =>
      simp only [Config.pushK, step]
      cases args with
      | nil => exact primFinish_pushK p [] k k'
      | cons a rest => rfl
    | ite c t e => rfl
    | perform op a => rfl
    | fail ty msg => rfl
  | ret v k =>
    cases k with
    | nil => exact absurd rfl hl
    | cons f k =>
      cases f with
      | appArg env a => rfl
      | appFun f => simp only [Config.pushK, step, List.cons_append]; cases f <;> rfl
      | letBody env b => rfl
      | conArgs t c done env rest => simp only [Config.pushK, step, List.cons_append]; cases rest <;> rfl
      | caseAlts env alts =>
        simp only [Config.pushK, step, List.cons_append]
        cases v with
        | con t c vs => simp only []; cases alts[c]? <;> rfl
        | _ => rfl
      | primArgs p done env rest =>
        simp only [Config.pushK, step, List.cons_append]
        cases rest with
        | nil => exact primFinish_pushK p _ k k'
        | cons a rest' => rfl
      | iteBranch env t e =>
        simp only [Config.pushK, step, List.cons_append]
        cases v with
        | lit l => cases l <;> rfl
        | _ => rfl
      | performArg op => rfl

/-! ## Final results -/

/-- The final results of a computation: a value, a failure, a stuck state. -/
inductive Res where
  | value (v : Value)
  | failed (m : String)
  | stuck (w : String)

/-- **The machine started at `c` stops with `r`.**  Effect requests and exhausted fuel are not final
results, so they are not `Halts`. -/
inductive Halts (P : Program) : Config → Res → Prop
  | done {c v} : step P c = .done v → Halts P c (.value v)
  | failed {c m} : step P c = .failed m → Halts P c (.failed m)
  | stuck {c w} : step P c = .stuck w → Halts P c (.stuck w)
  | next {c c' r} : step P c = .next c' → Halts P c' r → Halts P c r

/-- `Halts` of one step's result. -/
def HaltsS (P : Program) : Step → Res → Prop
  | .next c, r => Halts P c r
  | .done v, r => r = .value v
  | .failed m, r => r = .failed m
  | .stuck w, r => r = .stuck w
  | .request _ _ _, _ => False

theorem halts_iff_step (P : Program) (c : Config) (r : Res) : Halts P c r ↔ HaltsS P (step P c) r := by
  constructor
  · intro h
    cases h with
    | done hs => simp [hs, HaltsS]
    | failed hs => simp [hs, HaltsS]
    | stuck hs => simp [hs, HaltsS]
    | next hs h' => simp [hs, HaltsS]; exact h'
  · intro h
    cases hs : step P c with
    | next c' => rw [hs] at h; exact .next hs h
    | done v => rw [hs] at h; simp [HaltsS] at h; subst h; exact .done hs
    | failed m => rw [hs] at h; simp [HaltsS] at h; subst h; exact .failed hs
    | stuck w => rw [hs] at h; simp [HaltsS] at h; subst h; exact .stuck hs
    | request _ _ _ => rw [hs] at h; simp [HaltsS] at h

/-- The result is determined. -/
theorem Halts.unique {P : Program} {c : Config} {r r' : Res} (h : Halts P c r) (h' : Halts P c r') :
    r = r' := by
  induction h with
  | done hs => cases h' <;> simp_all
  | failed hs => cases h' <;> simp_all
  | stuck hs => cases h' <;> simp_all
  | next hs h ih =>
    cases h' with
    | done hs' => simp_all
    | failed hs' => simp_all
    | stuck hs' => simp_all
    | next hs' h'' =>
      rw [hs] at hs'; cases hs'; exact ih h''

/-- `Noema.run` reaches a final result `r` within `fuel` steps. -/
def Res.toOutcome : Res → Outcome
  | .value v => .value v
  | .failed m => .failed m
  | .stuck w => .stuck w

theorem halts_of_run (P : Program) : ∀ (fuel : Nat) (c : Config) (r : Res),
    (run P fuel c).1 = r.toOutcome → Halts P c r
  | 0, c, r, h => by
    simp [run] at h; cases r <;> simp [Res.toOutcome] at h
  | fuel + 1, c, r, h => by
    simp only [run] at h
    cases hs : step P c with
    | next c' =>
      rw [hs] at h; simp only [] at h
      exact .next hs (halts_of_run P fuel c' r h)
    | done v =>
      rw [hs] at h; simp only [] at h
      cases r <;> simp_all [Res.toOutcome]
      exact .done hs
    | failed m =>
      rw [hs] at h; simp only [] at h
      cases r <;> simp_all [Res.toOutcome]
      exact .failed hs
    | stuck w =>
      rw [hs] at h; simp only [] at h
      cases r <;> simp_all [Res.toOutcome]
      exact .stuck hs
    | request op v k =>
      rw [hs] at h; simp only [] at h
      cases r <;> simp [Res.toOutcome] at h

theorem run_of_halts (P : Program) {c : Config} {r : Res} (h : Halts P c r) :
    ∃ fuel, (run P fuel c).1 = r.toOutcome := by
  induction h with
  | done hs => exact ⟨1, by simp [run, hs, Res.toOutcome]⟩
  | failed hs => exact ⟨1, by simp [run, hs, Res.toOutcome]⟩
  | stuck hs => exact ⟨1, by simp [run, hs, Res.toOutcome]⟩
  | next hs _ ih =>
    obtain ⟨fuel, hf⟩ := ih
    refine ⟨fuel + 1, ?_⟩
    simp only [run, hs]
    rw [← hf]

/-- **`Halts` is `Noema.run`**: the machine halts with `r` exactly when some fuel makes
`Noema.run` return `r`. -/
theorem halts_iff_run (P : Program) (c : Config) (r : Res) :
    Halts P c r ↔ ∃ fuel, (run P fuel c).1 = r.toOutcome :=
  ⟨run_of_halts P, fun ⟨_, h⟩ => halts_of_run P _ c r h⟩

/-! ## Reaching a value -/

/-- The machine reaches `c'` from `c` in some number of steps (all of them ordinary steps). -/
inductive Reach (P : Program) : Config → Config → Prop
  | refl (c) : Reach P c c
  | step {c c' c''} : step P c = .next c' → Reach P c' c'' → Reach P c c''

theorem Reach.trans {P : Program} {a b c : Config} (h : Reach P a b) (h' : Reach P b c) : Reach P a c := by
  induction h with
  | refl => exact h'
  | step hs _ ih => exact .step hs (ih h')

theorem Reach.pushK {P : Program} {c c' : Config} (h : Reach P c c') (k' : List Frame) :
    Reach P (c.pushK k') (c'.pushK k') := by
  induction h with
  | refl => exact .refl _
  | step hs _ ih =>
    refine .step ?_ ih
    rw [step_pushK P _ (Config.live_of_next hs), hs]; rfl

/-- A finished computation: the value `v` under no frame. -/
abbrev _root_.Noema.Config.fin (v : Value) : Config := .ret v []

theorem halts_fin_iff {P : Program} {c : Config} {v : Value} :
    Halts P c (.value v) ↔ Reach P c (.fin v) := by
  constructor
  · intro h
    generalize hr : Res.value v = r at h
    induction h with
    | done hs =>
      cases hr
      rw [eq_fin_of_done hs]; exact .refl _
    | failed => cases hr
    | stuck => cases hr
    | next hs _ ih => exact .step hs (ih hr)
  · intro h
    generalize hf : Config.fin v = f at h
    induction h with
    | refl => subst hf; exact .done rfl
    | step hs _ ih => exact .next hs (ih hf)

theorem halts_of_reach {P : Program} {a b : Config} {r : Res} (h : Reach P a b) (hh : Halts P b r) :
    Halts P a r := by
  induction h with
  | refl => exact hh
  | step hs _ ih => exact .next hs (ih hh)

/-- A failure (or stuck state) of a computation is the failure of the computation under frames. -/
theorem halts_pushK_fail {P : Program} {c : Config} {r : Res} (h : Halts P c r)
    (hr : ∀ v, r ≠ .value v) (k' : List Frame) : Halts P (c.pushK k') r := by
  induction h with
  | done hs => exact absurd rfl (hr _)
  | failed hs =>
    rw [halts_iff_step, step_pushK P _ (Config.live_of_failed hs), hs]; rfl
  | stuck hs =>
    rw [halts_iff_step, step_pushK P _ (Config.live_of_stuck hs), hs]; rfl
  | next hs _ ih =>
    refine .next ?_ (ih hr)
    rw [step_pushK P _ (Config.live_of_next hs), hs]; rfl

theorem Step.pushK_next {s : Step} {k' : List Frame} {d : Config} (h : s.pushK k' = .next d) :
    ∃ c1, s = .next c1 ∧ c1.pushK k' = d := by
  cases s <;> simp [Step.pushK] at h
  rename_i c1; exact ⟨c1, rfl, h⟩

theorem Step.pushK_done {s : Step} {k' : List Frame} {v : Value} (h : s.pushK k' = .done v) :
    s = .done v := by
  cases s <;> simp [Step.pushK] at h <;> simp [h]

theorem Step.pushK_failed {s : Step} {k' : List Frame} {m : String} (h : s.pushK k' = .failed m) :
    s = .failed m := by
  cases s <;> simp [Step.pushK] at h <;> simp [h]

theorem Step.pushK_stuck {s : Step} {k' : List Frame} {m : String} (h : s.pushK k' = .stuck m) :
    s = .stuck m := by
  cases s <;> simp [Step.pushK] at h <;> simp [h]

theorem nonlive_pushK {P : Program} {c : Config} (hl : ¬ c.Live) {k' : List Frame} {r : Res}
    (h : Halts P (c.pushK k') r) : ∃ v, Reach P c (.fin v) ∧ Halts P (.ret v k') r := by
  obtain ⟨w, rfl⟩ := Config.not_live hl
  exact ⟨w, .refl _, by simpa [Config.pushK] using h⟩

/-- A halting computation under extra frames is the computation itself followed by the frames, or the
computation's own failure. -/
theorem halts_pushK_iff {P : Program} (c : Config) (k' : List Frame) (r : Res) :
    Halts P (c.pushK k') r ↔
      (∃ v, Reach P c (.fin v) ∧ Halts P (.ret v k') r) ∨
      (∃ m, Halts P c (.failed m) ∧ r = .failed m) ∨
      (∃ w, Halts P c (.stuck w) ∧ r = .stuck w) := by
  constructor
  · intro h
    generalize hc : c.pushK k' = d at h
    induction h generalizing c with
    | done hs =>
      by_cases hl : c.Live
      · rw [← hc, step_pushK P c hl] at hs
        exact absurd (eq_fin_of_done (Step.pushK_done hs)) (by
          intro e; subst e; exact hl rfl)
      · exact .inl (nonlive_pushK hl (by rw [hc]; exact .done hs))
    | failed hs =>
      by_cases hl : c.Live
      · rw [← hc, step_pushK P c hl] at hs
        exact .inr (.inl ⟨_, .failed (Step.pushK_failed hs), rfl⟩)
      · exact .inl (nonlive_pushK hl (by rw [hc]; exact .failed hs))
    | stuck hs =>
      by_cases hl : c.Live
      · rw [← hc, step_pushK P c hl] at hs
        exact .inr (.inr ⟨_, .stuck (Step.pushK_stuck hs), rfl⟩)
      · exact .inl (nonlive_pushK hl (by rw [hc]; exact .stuck hs))
    | next hs hh ih =>
      by_cases hl : c.Live
      · rw [← hc, step_pushK P c hl] at hs
        obtain ⟨c1, hc1, e⟩ := Step.pushK_next hs
        rcases ih c1 e with ⟨v, hv, h2⟩ | ⟨m, hm, e'⟩ | ⟨w, hw, e'⟩
        · exact .inl ⟨v, .step hc1 hv, h2⟩
        · exact .inr (.inl ⟨m, .next hc1 hm, e'⟩)
        · exact .inr (.inr ⟨w, .next hc1 hw, e'⟩)
      · exact .inl (nonlive_pushK hl (by rw [hc]; exact .next hs hh))
  · rintro (⟨v, hv, hh⟩ | ⟨m, hm, rfl⟩ | ⟨w, hw, rfl⟩)
    · have := hv.pushK k'
      simp only [Config.pushK, List.nil_append] at this
      exact halts_of_reach this hh
    · exact halts_pushK_fail hm (by intro v h; cases h) k'
    · exact halts_pushK_fail hw (by intro v h; cases h) k'

end Noema.Parallel
