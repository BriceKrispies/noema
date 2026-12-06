import Noema.Cost.Machine
/-!
# Running the cost machine (WG-6305)

`crun` is `Noema.run` with the cost graph.  `crun_agree` says that for every fuel it ends where the
reference machine ends, with the same outcome and the same number of steps, and that the number of
`step` leaves of the graph is that number of steps: **the work of a run is its step count**, and the
span is at most the work.  Effect requests end a segment; `CRun.cost` is the graph of the segment.
-/
namespace Noema.Cost
open Noema

/-- The result of a cost run: the reference outcome, the machine steps taken, and the cost graph of
everything done. -/
structure CRun where
  outcome : Outcome
  steps : Nat
  cost : CG

/-- Run at most `fuel` steps of the cost machine; `n` counts the steps taken so far. -/
def crunTR (P : Program) : Nat → CConfig → Nat → CRun
  | 0, c, n => ⟨.exhausted c.erase, n, c.cost⟩
  | fuel + 1, c, n =>
    match cstep P c with
    | .next c' => crunTR P fuel c' (n + 1)
    | .done v g => ⟨.value v, n + 1, g⟩
    | .request op v g k => ⟨.request op v (eraseK k), n + 1, unwind g k⟩
    | .failed m g => ⟨.failed m, n + 1, g⟩
    | .stuck w g => ⟨.stuck w, n + 1, g⟩

/-- Run a configuration from its start: no steps taken yet, no cost. -/
def crun (P : Program) (fuel : Nat) (c : CConfig) : CRun := crunTR P fuel c 0

/-- **The cost run agrees with the reference run**: same outcome, same step count, and the graph has
exactly one `step` leaf per step. -/
theorem crunTR_agree (P : Program) : ∀ (fuel : Nat) (c : CConfig) (n : Nat), c.cost.steps = n →
    (crunTR P fuel c n).outcome = (run P fuel c.erase).1 ∧
    (crunTR P fuel c n).steps = (run P fuel c.erase).2 + n ∧
    (crunTR P fuel c n).cost.steps = (crunTR P fuel c n).steps
  | 0, c, n, h => by simp [crunTR, run, h]
  | fuel + 1, c, n, h => by
    have he := cstep_erase P c
    have hs := cstep_steps P c
    simp only [crunTR, run]
    cases hc : cstep P c with
    | next c' =>
      rw [hc] at he hs
      have he' : step P c.erase = .next c'.erase := he.symm
      simp only [CStep.total] at hs
      simp only [he']
      have := crunTR_agree P fuel c' (n + 1) (by omega)
      rcases this with ⟨h1, h2, h3⟩
      refine ⟨h1, ?_, h3⟩
      rw [h2]; rcases run P fuel c'.erase with ⟨o, m⟩; simp; omega
    | done v g =>
      rw [hc] at he hs
      have he' : step P c.erase = .done v := he.symm
      simp only [CStep.total] at hs
      simp [he', hs, h]; omega
    | request op v g k =>
      rw [hc] at he hs
      have he' : step P c.erase = .request op v (eraseK k) := he.symm
      simp only [CStep.total] at hs
      simp [he', hs, h]; omega
    | failed m g =>
      rw [hc] at he hs
      have he' : step P c.erase = .failed m := he.symm
      simp only [CStep.total] at hs
      simp [he', hs, h]; omega
    | stuck w g =>
      rw [hc] at he hs
      have he' : step P c.erase = .stuck w := he.symm
      simp only [CStep.total] at hs
      simp [he', hs, h]; omega

/-- The cost run of a start configuration (empty graph, no steps taken). -/
theorem crun_agree (P : Program) (fuel : Nat) (c : CConfig) (h : c.cost.steps = 0) :
    (crun P fuel c).outcome = (run P fuel c.erase).1 ∧
    (crun P fuel c).steps = (run P fuel c.erase).2 ∧
    (crun P fuel c).cost.steps = (crun P fuel c).steps := by
  have := crunTR_agree P fuel c 0 h
  simpa [crun] using this

/-- A start configuration costs nothing so far. -/
theorem CConfig.start_cost_steps (e : Expr) : (CConfig.start e).cost.steps = 0 := rfl

/-- The graph of a run: its work is at least its step count, its span at most its work. -/
theorem CRun.span_le_work (r : CRun) : r.cost.span ≤ r.cost.work := r.cost.span_le_work

/-- **Work is the reference step count** (`Noema.run`), for a run of a closed expression. -/
theorem crun_start_steps (P : Program) (fuel : Nat) (e : Expr) :
    (crun P fuel (.start e)).cost.steps = (run P fuel (Config.start e)).2 ∧
    (crun P fuel (.start e)).outcome = (run P fuel (Config.start e)).1 := by
  have := crun_agree P fuel (.start e) rfl
  rw [CConfig.erase_start] at this
  exact ⟨this.2.2.trans this.2.1, this.1⟩

end Noema.Cost
