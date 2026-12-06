import Noema.Cost.Greedy
import Noema.Cost.Run
/-!
# The cost semantics and its scheduling bound, together (WG-6305)

* `Noema.Cost.crun` runs the reference machine with a cost graph (`Noema.Cost.Machine`);
* its step count, outcome and requests are the reference machine's (`crun_agree`);
* the graph's work is at least that step count and its span at most its work;
* any greedy schedule of the graph on `P` processors takes at most `W / P + S` rounds
  (`Sched.brent_div`), and at most twice the best schedule (`Sched.two_competitive`).

`run_brent` states the whole chain for one run.
-/
namespace Noema.Cost
open Noema

/-- **Work and span of a run, and the scheduling bound.**  For a run of the reference machine from a
start configuration: the cost run ends exactly as the reference run does, with the same number of
steps; the work counts at least those steps, the span is at most the work; and every greedy schedule
of the run's cost graph on `procs ≥ 1` processors takes at most `W / procs + S` rounds. -/
theorem run_brent (P : Program) (fuel : Nat) (c : CConfig) (h : c.cost.steps = 0) (procs t : Nat)
    (hp : 0 < procs) (hs : Sched procs (crun P fuel c).cost t) :
    (crun P fuel c).outcome = (run P fuel c.erase).1 ∧
    (crun P fuel c).steps = (run P fuel c.erase).2 ∧
    (crun P fuel c).steps ≤ (crun P fuel c).cost.work ∧
    (crun P fuel c).cost.span ≤ (crun P fuel c).cost.work ∧
    t ≤ (crun P fuel c).cost.work / procs + (crun P fuel c).cost.span := by
  have ha := crun_agree P fuel c h
  refine ⟨ha.1, ha.2.1, ?_, (crun P fuel c).cost.span_le_work, hs.brent_div hp⟩
  rw [← ha.2.2]; exact (crun P fuel c).cost.steps_le_work

/-- A greedy schedule exists for the cost graph of every run (the model is not vacuous). -/
theorem run_sched_exists (P : Program) (fuel : Nat) (c : CConfig) (procs : Nat) (hp : 0 < procs) :
    ∃ t, Sched procs (crun P fuel c).cost t :=
  Sched.exists hp _ _ (Nat.le_refl _)

end Noema.Cost
