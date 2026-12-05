import Noema.Compile.IR
/-!
# Behaviour preservation of IR-to-IR optimisations: a generic simulation

An optimisation turns `prog` into `prog'`.  `PlusSim prog prog' R SR` says that from
`R`-related configurations the original machine takes some silent steps and then either
both machines finish with related terminal steps, or both take one more step to
`R`-related configurations.  (The original may take several steps for one step of the
optimised program, e.g. a folded constant, or skip a dropped binding.)

From that, `plusSim_forward` and `plusSim_backward` show the two programs have the same
observable outcomes: every non-exhausted outcome of one is matched by a related outcome
of the other with suitable fuel.  `OptOut SR` relates outcomes with *equal* values,
equal effect operations and arguments, equal failure messages, and `SR`-related
continuations.
-/
namespace Noema.Compile

open Noema

/-- `Steps prog n c c'`: `n` silent (`next`) steps lead from `c` to `c'`. -/
inductive Steps (prog : IRProgram) : Nat → IRConfig → IRConfig → Prop
  | refl : Steps prog 0 c c
  | step : irStep prog c = .next c1 → Steps prog n c1 c2 → Steps prog (n + 1) c c2

theorem Steps.trans : Steps prog n c c1 → Steps prog m c1 c2 → Steps prog (n + m) c c2
  | .refl, h => by simpa using h
  | .step h1 h2, h => by
    have := Steps.step h1 (h2.trans h)
    rw [Nat.add_right_comm]; exact this

theorem Steps.single (h : irStep prog c = .next c1) : Steps prog 1 c c1 := .step h .refl

theorem Steps.last : Steps prog (n + 1) c c2 → ∃ c1, Steps prog n c c1 ∧ irStep prog c1 = .next c2 := by
  intro h
  generalize hn : n + 1 = k at h
  induction h generalizing n with
  | refl => cases hn
  | @step c c1 n' c2 hs hrest ih =>
    cases n with
    | zero =>
      have : n' = 0 := by omega
      subst this
      cases hrest
      exact ⟨c, .refl, hs⟩
    | succ n =>
      obtain ⟨c3, h3, h4⟩ := ih (n := n) (by omega)
      have : n' = n + 1 := by omega
      subst this
      exact ⟨c3, .step hs h3, h4⟩

theorem Steps.run : Steps prog n c c1 → ∀ N, irRun prog (n + N) c = ((irRun prog N c1).1, (irRun prog N c1).2 + n)
  | .refl, N => by simp
  | .step (n := n) h1 h2, N => by
    rw [show n + 1 + N = (n + N) + 1 by omega]
    simp only [irRun, h1]
    rw [h2.run N]
    simp only [Prod.mk.injEq, true_and]
    omega

theorem Steps.run_le : Steps prog n c c1 → ∀ N, N ≤ n → ∃ c2, (irRun prog N c).1 = .exhausted c2
  | .refl, N, h => by
    have : N = 0 := by omega
    subst this; exact ⟨_, rfl⟩
  | .step h1 h2, N, h => by
    cases N with
    | zero => exact ⟨_, rfl⟩
    | succ N =>
      simp only [irRun, h1]
      exact h2.run_le N (by omega)

/-- Related terminal steps. -/
inductive TermRel (SR : List IRFrame → List IRFrame → Prop) : IRStep → IRStep → Prop
  | done : TermRel SR (.done v) (.done v)
  | request : SR k k' → TermRel SR (.request op v k) (.request op v k')
  | failed : TermRel SR (.failed m) (.failed m)
  | stuck : TermRel SR (.stuck w) (.stuck w')

/-- Related outcomes of an original and an optimised program. -/
inductive OptOut (SR : List IRFrame → List IRFrame → Prop) : IROutcome → IROutcome → Prop
  | value : OptOut SR (.value v) (.value v)
  | request : SR k k' → OptOut SR (.request op v k) (.request op v k')
  | failed : OptOut SR (.failed m) (.failed m)
  | stuck : OptOut SR (.stuck w) (.stuck w')

def PlusSim (prog prog' : IRProgram) (R : IRConfig → IRConfig → Prop)
    (SR : List IRFrame → List IRFrame → Prop) : Prop :=
  ∀ c c', R c c' → ∃ n c1, Steps prog n c c1 ∧
    (TermRel SR (irStep prog c1) (irStep prog' c') ∨
      ∃ c2 c2', irStep prog c1 = .next c2 ∧ irStep prog' c' = .next c2' ∧ R c2 c2')

theorem termRel_run {SR : List IRFrame → List IRFrame → Prop} {s s' : IRStep} (h : TermRel SR s s') :
    OptOut SR (match s with
      | .next c' => ((irRun prog N c').1, (irRun prog N c').2 + 1)
      | .done v => (.value v, 1)
      | .request op v k => (.request op v k, 1)
      | .failed m => (.failed m, 1)
      | .stuck w => (.stuck w, 1)).1
    (match s' with
      | .next c' => ((irRun prog' M c').1, (irRun prog' M c').2 + 1)
      | .done v => (.value v, 1)
      | .request op v k => (.request op v k, 1)
      | .failed m => (.failed m, 1)
      | .stuck w => (.stuck w, 1)).1 := by
  cases h with
  | done => exact .value
  | request h => exact .request h
  | failed => exact .failed
  | stuck => exact .stuck

/-- **Forward preservation.**  Every non-exhausted outcome of the original program within
`n` steps is matched by a related outcome of the optimised program within `m ≤ n` steps. -/
theorem plusSim_forward {prog prog' : IRProgram} {R : IRConfig → IRConfig → Prop}
    {SR : List IRFrame → List IRFrame → Prop} (hS : PlusSim prog prog' R SR) :
    ∀ (n : Nat) (c c' : IRConfig), R c c' → (∀ c0, (irRun prog n c).1 ≠ .exhausted c0) →
      ∃ m, m ≤ n ∧ OptOut SR (irRun prog n c).1 (irRun prog' m c').1 := by
  intro n
  induction n using Nat.strongRecOn with
  | _ n ih =>
    intro c c' hR hne
    obtain ⟨n0, c1, hst, hcase⟩ := hS c c' hR
    by_cases hle : n ≤ n0
    · obtain ⟨c2, h2⟩ := hst.run_le n hle
      exact absurd h2 (hne c2)
    · obtain ⟨N, rfl⟩ : ∃ N, n = n0 + (N + 1) := ⟨n - n0 - 1, by omega⟩
      rw [hst.run] at hne ⊢
      simp only at hne ⊢
      rcases hcase with ht | ⟨c2, c2', h1, h2, hR2⟩
      · refine ⟨1, by omega, ?_⟩
        simp only [irRun]
        exact termRel_run (prog := prog) (prog' := prog') (N := N) (M := 0) ht
      · simp only [irRun, h1] at hne ⊢
        obtain ⟨m', hm', hrel⟩ := ih N (by omega) c2 c2' hR2 hne
        refine ⟨m' + 1, by omega, ?_⟩
        simp only [irRun, h2]
        exact hrel

/-- **Backward preservation.**  Every non-exhausted outcome of the optimised program is
matched by a related outcome of the original program with some fuel: the optimisation
introduces no new observation. -/
theorem plusSim_backward {prog prog' : IRProgram} {R : IRConfig → IRConfig → Prop}
    {SR : List IRFrame → List IRFrame → Prop} (hS : PlusSim prog prog' R SR) :
    ∀ (m : Nat) (c c' : IRConfig), R c c' → (∀ c0, (irRun prog' m c').1 ≠ .exhausted c0) →
      ∃ n, OptOut SR (irRun prog n c).1 (irRun prog' m c').1 := by
  intro m
  induction m with
  | zero => intro c c' _ hne; exact absurd rfl (hne c')
  | succ m ih =>
    intro c c' hR hne
    obtain ⟨n0, c1, hst, hcase⟩ := hS c c' hR
    rcases hcase with ht | ⟨c2, c2', h1, h2, hR2⟩
    · refine ⟨n0 + 1, ?_⟩
      rw [hst.run]
      simp only [irRun]
      exact termRel_run (prog := prog) (prog' := prog') (N := 0) (M := m) ht
    · simp only [irRun, h2] at hne ⊢
      obtain ⟨n', hrel⟩ := ih c2 c2' hR2 hne
      refine ⟨n0 + (n' + 1), ?_⟩
      rw [hst.run]
      simp only [irRun, h1]
      exact hrel

end Noema.Compile
