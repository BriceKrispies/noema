import Noema.Ingest.RecursiveCalls

/-!
# Polymorphic list append on the reference machine (WG-7203)

The lookup checks the entire generic declaration before instantiation. The
machine only moves elements, so their encoding can include arbitrary closures.
-/
namespace Noema.Ingest.RecursiveCalls
open Noema.Parallel LogicalRelation

/-- The first argument is in slot 2 under the two curried binders. In the
cons arm, the tail and head occupy slots 0 and 1, and the second argument
has moved to slot 2. -/
private def appendCase (t : TypeId) (entry : DefId) (a : Ty) : Expr :=
  .case (.var 2) [.var 0, .con t [a] 1 [.var 1, .app (.app (.ref entry [a]) (.var 0)) (.var 2)]]

def appendDefinition (t : TypeId) (entry : DefId) : DefDecl :=
  let l := Ty.adt t [.tvar 0]
  ⟨1, .arrow l [] (.arrow l [] l),
    .fn l [] (.arrow l [] l) (.fn l [] l (appendCase t entry (.tvar 0)))⟩

variable {α : Type} {P : Program} {t : TypeId} {entry : DefId}

/-- The same reference works in every caller environment. Its first
application captures the left list for every choice of right list. -/
theorem append_apply (enc : α → Value) (a : Ty)
    (hd : P.def? entry = some (appendDefinition t entry)) :
    ∃ f, (∀ env, Ev P env (.ref entry [a]) f) ∧
      ∀ xs, ∃ h, ApV P f (listValue t enc xs) h ∧
        ∀ ys, ApV P h (listValue t enc ys) (listValue t enc (xs ++ ys)) := by
  let l := Ty.adt t [a]
  let body := appendCase t entry a
  let inner := Expr.fn l [] l body
  let f := Value.clo [] inner
  have hf (env) : Ev P env (.ref entry [a]) f :=
    .next (c' := .eval ((appendDefinition t entry).body.substTy [a]) [] [])
      (by simp [step, hd]) ev_fn
  refine ⟨f, hf, fun xs => ⟨.clo [listValue t enc xs, f] body, apv_clo ev_fn, ?_⟩⟩
  intro ys
  induction xs with
  | nil =>
    exact apv_clo (ev_case (t := t) (i := 0) (vs := []) (ev_var rfl) rfl (ev_var rfl))
  | cons x xs ih =>
    refine apv_clo (ev_case (t := t) (i := 1) (vs := [enc x, listValue t enc xs])
      (ev_var rfl) rfl ?_)
    exact ev_con2 (ev_var rfl)
      (ev_app (ev_app (hf _) (ev_var rfl) (apv_clo ev_fn)) (ev_var rfl) ih)

/-- Both operands evaluate in the original caller environment. In particular
either can itself be a recursive call in the same live program. -/
theorem ev_list_append {a : Ty} {enc : α → Value} {env : List Value}
    {left right : Expr} {xs ys : List α}
    (hd : P.def? entry = some (appendDefinition t entry))
    (hx : Ev P env left (listValue t enc xs)) (hy : Ev P env right (listValue t enc ys)) :
    Ev P env (.app (.app (.ref entry [a]) left) right) (listValue t enc (xs ++ ys)) := by
  obtain ⟨_, hf, applyLeft⟩ := append_apply enc a hd
  obtain ⟨_, hl, hr⟩ := applyLeft xs
  exact ev_app (ev_app (hf _) hx hl) hy (hr ys)

/-- The instantiated call terminates and every successful fuel returns the
encoding of Lean append. -/
theorem append_run (enc : α → Value) (a : Ty)
    (hd : P.def? entry = some (appendDefinition t entry)) (xs ys : List α) :
    let c := config entry [a] [listValue t enc xs, listValue t enc ys]
    (∃ fuel, (run P fuel c).1 = .value (listValue t enc (xs ++ ys))) ∧
      ∀ fuel v, (run P fuel c).1 = .value v → v = listValue t enc (xs ++ ys) := by
  obtain ⟨_, hf, applyLeft⟩ := append_apply enc a hd
  obtain ⟨_, hl, hr⟩ := applyLeft xs
  have h := run_inst (args := [listValue t enc xs, listValue t enc ys]) (hf [])
    ⟨_, hl, _, hr ys, rfl⟩
  exact ⟨h, fun _ _ => unique_inst h⟩

end Noema.Ingest.RecursiveCalls
