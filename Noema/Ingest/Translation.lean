import Noema.Ingest.CallSemantics
import Noema.Ingest.ConstructorSemantics

/-!
# Proving a translated definition correct for all inputs

The only program premise is lookup of the actual definition. Proofs of the
base and step cases use the machine's evaluation relation. The recursive
hypothesis is scoped to the tail and to the same program and definition.
No fuel bound or termination oracle is assumed.
-/
namespace Noema.Ingest
open Noema.Parallel

/-- Transfer any body proof through the actual reference lookup and unary call. -/
theorem unary_run {P : Program} {id : DefId} {d : DefDecl} {a b : Ty} {body : Expr}
    {x y : Value} (hd : P.def? id = some d)
    (shape : d.body.substTy [] = .fn a [] b body)
    (h : Ev P [x, .clo [] body] body y) :
    ∃ fuel, (run P fuel (callConfig id [x])).1 = .value y := by
  apply call_one (f := .clo [] body)
  · apply ev_ref hd
    rw [shape]
    exact ev_fn
  exact apv_clo h

/-- Curried calls capture the outer argument and its closure. -/
theorem binary_run {P : Program} {id : DefId} {d : DefDecl} {a b c : Ty} {body : Expr}
    {x y z : Value} (hd : P.def? id = some d)
    (shape : d.body.substTy [] = .fn a [] (.arrow b [] c) (.fn b [] c body))
    (h : Ev P [y, .clo [x, .clo [] (.fn b [] c body)] body,
      x, .clo [] (.fn b [] c body)] body z) :
    ∃ fuel, (run P fuel (callConfig id [x,y])).1 = .value z := by
  apply call_two (f := .clo [] (.fn b [] c body))
    (g := .clo [x, .clo [] (.fn b [] c body)] body)
  · apply ev_ref hd
    rw [shape]
    exact ev_fn
  · exact apv_clo ev_fn
  exact apv_clo h

/-- A structural list recursion principle for stored programs. The branch
may ignore, reuse, or combine the tail result with arbitrary computations.
No correctness premise about a recursive call is needed from the caller. -/
theorem list_run {α β : Type} {P : Program} {id : DefId} {d : DefDecl} {t : TypeId}
    {a b : Ty} {base branch : Expr} (enc : α → Value) (out : β → Value)
    (f : List α → β) (hd : P.def? id = some d)
    (shape : d.body.substTy [] =
      .fn (.adt t [a]) [] b (.case (.var 0) [base, branch]))
    (hn : ∀ env, Ev P env base (out (f [])))
    (hc : ∀ x xs env,
      Ev P (listValue t enc xs :: enc x :: env) (.app (.ref id []) (.var 0)) (out (f xs)) →
      Ev P (listValue t enc xs :: enc x :: env) branch (out (f (x :: xs))))
    (xs : List α) :
    ∃ fuel, (run P fuel (callConfig id [listValue t enc xs])).1 = .value (out (f xs)) := by
  let body := Expr.case (.var 0) [base, branch]
  have hf (env) : Ev P env (.ref id []) (.clo [] body) := by
    apply ev_ref hd
    rw [shape]
    exact ev_fn
  apply call_one (hf [])
  induction xs with
  | nil =>
    apply apv_clo
    exact ev_case (t := t) (i := 0) (vs := []) (alt := base) (ev_var rfl) rfl (hn _)
  | cons x xs ih =>
    apply apv_clo
    refine ev_case (t := t) (i := 1) (vs := [enc x, listValue t enc xs])
      (alt := branch) (ev_var rfl) rfl ?_
    exact hc x xs _ (ev_app (hf _) (ev_var rfl) ih)

end Noema.Ingest
