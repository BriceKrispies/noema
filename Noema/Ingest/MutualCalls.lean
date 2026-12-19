import Noema.Ingest.RecursiveCalls

/-!
# Unary mutual recursion on tagged inputs (WG-7203)

An index packages a member and its source argument, for example a sum of
different inductive types. Each member has its own input type and encoding.
The whole group shares the result type and encoding.
-/
namespace Noema.Ingest.MutualCalls
open Noema.Parallel

/-- Prove a linked group by giving a case for each tagged input. The case
evaluates the open body with its argument and self closure. A smaller call
can be used under any bindings, once its argument expression has evaluated.
The live lookup fixes the entire monomorphic declaration. The machine
instantiates its body with the empty substitution when following a reference.
Every call terminates and every successful fuel gives the specified value. -/
theorem unary_run {P : Program} {ι β : Type} {before : ι → ι → Prop}
    (wf : WellFounded before) (target : ι → DefId) (dom : ι → Ty) (cod : Ty)
    (body : ι → Expr) (arg : ι → Value) (out : β → Value) (source : ι → β)
    (live : ∀ i, P.def? (target i) =
      some ⟨0, .arrow (dom i) [] cod, .fn (dom i) [] cod (body i)⟩)
    (step : ∀ i, (∀ j, before j i → ∀ {env e}, Ev P env e (arg j) →
        Ev P env (.app (.ref (target j) []) e) (out (source j))) →
      Ev P [arg i, .clo [] ((body i).substTy [])] ((body i).substTy []) (out (source i)))
    (i : ι) :
    (∃ fuel, (run P fuel (callConfig (target i) [arg i])).1 = .value (out (source i))) ∧
    ∀ fuel w, (run P fuel (callConfig (target i) [arg i])).1 = .value w → w = out (source i) := by
  obtain ⟨v, rfl, runs⟩ := RecursiveCalls.group_run (P := P) wf target (fun k => [arg k])
    (fun k v => v = out (source k)) (by
      intro k ih
      refine ⟨_, .clo [] ((body k).substTy []), out (source k), live k, ev_fn,
        ⟨_, apv_clo (step k ?_), rfl⟩, rfl⟩
      intro j hj env e he
      obtain ⟨u, hu, rfl⟩ := ih j hj env [e] (.cons he .nil)
      exact hu) i
  exact runs

end Noema.Ingest.MutualCalls
