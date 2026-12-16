import Noema.Ingest.ConstructorSemantics

/-!
# Reference evaluation of a translated polymorphic list map

The declaration lookup and instantiated body are premises so the rule applies to
the definitions in a program irrespective of the names assigned by ingestion.
-/
namespace Noema.Ingest
open Noema.Parallel

/-- In the cons arm, the tail and head occupy slots 0 and 1. The list argument,
its function's self binding and the callback follow at slots 2, 3 and 4. -/
def mapBody (t : TypeId) (id : DefId) (a b : Ty) : Expr :=
  .fn (.arrow a [] b) [] (.arrow (.adt t [a]) [] (.adt t [b]))
    (.fn (.adt t [a]) [] (.adt t [b])
      (.case (.var 0)
        [.con t [b] 0 [],
         .con t [b] 1 [.app (.var 4) (.var 1),
           .app (.app (.ref id [a, b]) (.var 4)) (.var 0)]]))

private theorem ev_ref_inst {P : Program} {id : DefId} {d : DefDecl} {env : List Value}
    {ts : List Ty} {body : Expr} {v : Value} (hd : P.def? id = some d)
    (hshape : d.body.substTy ts = body) (h : Ev P [] body v) :
    Ev P env (.ref id ts) v :=
  .next (c' := .eval body [] []) (by simp [step, hd, hshape]) h

/-- A callback agreeing on all encoded elements gives agreement with Lean's
`List.map` on every list, including calls from inside the translated cons arm. -/
theorem ev_list_map {α β : Type} {P : Program} {env : List Value} {t : TypeId}
    {id : DefId} {a b : Ty} {d : DefDecl} {enc : α → Value} {out : β → Value}
    {fn arg : Expr} {f : Value} {g : α → β} {xs : List α}
    (hd : P.def? id = some d) (hshape : d.body.substTy [a, b] = mapBody t id a b)
    (hf : Ev P env fn f) (harg : Ev P env arg (listValue t enc xs))
    (hcb : ∀ x, ApV P f (enc x) (out (g x))) :
    Ev P env (.app (.app (.ref id [a, b]) fn) arg) (listValue t out (xs.map g)) := by
  induction xs generalizing env fn arg <;>
    refine ev_app (ev_app (ev_ref_inst hd hshape ev_fn) hf (apv_clo ev_fn)) harg (apv_clo ?_)
  case nil =>
    exact ev_case (t := t) (i := 0) (vs := []) (ev_var rfl) rfl ev_con0
  case cons x xs ih =>
    refine ev_case (t := t) (i := 1) (vs := [enc x, listValue t enc xs]) (ev_var rfl) rfl ?_
    exact ev_con2 (ev_app (ev_var rfl) (ev_var rfl) (hcb x)) (ih (ev_var rfl) (ev_var rfl))

end Noema.Ingest
