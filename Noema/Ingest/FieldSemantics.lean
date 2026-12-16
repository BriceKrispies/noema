import Noema.Core.Safety
import Noema.Ingest.CallComposition

/-!
# Reading a field of a stored record

The source index counts from the first constructor argument. A case arm sees
the last field first, followed by the rest of the fields and the caller's
environment. This reversal applies to both values and their typing context.
-/
namespace Noema.Ingest
open Noema.Parallel

private theorem field_binding {α : Type} {xs : List α} {i : Nat} {x : α}
    (h : xs[i]? = some x) (tail : List α) :
    (xs.reverse ++ tail)[xs.length - 1 - i]? = some x := by
  obtain ⟨hi, _⟩ := List.getElem?_eq_some_iff.mp h
  rw [List.getElem?_append_left (by rw [List.length_reverse]; omega),
    List.getElem?_reverse' (j := i) (by omega)]
  exact h

variable {P : Program} {t : TypeId} {i : Nat} {vs : List Value} {v : Value}

/-- Read a field in any environment, including from a computed scrutinee. -/
theorem ev_field {env : List Value} {s : Expr} {n : Nat}
    (hs : Ev P env s (.con t 0 vs)) (hlen : vs.length = n) (hv : vs[i]? = some v) :
    Ev P env (.case s [.var (n - 1 - i)]) v := by
  subst n
  exact ev_case (alt := .var (vs.length - 1 - i)) hs rfl (ev_var (field_binding hv env))

variable {ctor : String} {types : List Ty} {result : Ty}

/-- A fieldwise typed encoding gives both a typed record and a typed result. -/
theorem field_typed (ht : P.type? t = some ⟨0, [⟨ctor, types⟩]⟩)
    (hty : types[i]? = some result) (hc : Ty.closedList types = true)
    (hvs : Forall2 (ValTy P) vs types) (hv : vs[i]? = some v) :
    ValTy P (.con t 0 vs) (.adt t []) ∧ ValTy P v result := by
  refine ⟨.con (c := ⟨ctor, types⟩) ht rfl ?_, ?_⟩
  · change Forall2 (ValTy P) vs (Ty.substList [] types)
    rw [Ty.substList_closed [] types hc]
    exact hvs
  · obtain ⟨w, hw, h⟩ := forall2_getElem? hvs hty
    rw [hv] at hw
    cases hw
    exact h

variable {id : DefId} {α β : Type} (fields : α → List Value) (out : β → Value) (f : α → β)
    (ht : P.type? t = some ⟨0, [⟨ctor, types⟩]⟩)
    (hd : P.def? id = some ⟨0, .arrow (.adt t []) [] result,
      .fn (.adt t []) [] result (.case (.var 0) [.var (types.length - 1 - i)])⟩)
    (hty : types[i]? = some result)
    (hlen : ∀ x, (fields x).length = types.length)
    (hfield : ∀ x, (fields x)[i]? = some (out (f x)))

include ht hd hty hlen hfield

/-- The stored accessor body after instantiation has its declared type, and
the same object implements the source accessor on every encoded input. -/
theorem field_checked :
    HasType P [] [] (.fn (.adt t []) [] (result.subst [])
      (.case (.var 0) [.var (types.length - 1 - i)]))
      (.arrow (.adt t []) [] (result.subst [])) ∧
    UnaryCall P id (fun x => .con t 0 (fields x)) out f := by
  constructor
  · refine .fn (.case (t := t) (targs := []) (.var rfl) ht (.cons (.var ?_) .nil))
    have hinst : (Ty.substList [] types)[i]? = some (result.subst []) := by
      simp only [Ty.substList_eq_map, List.getElem?_map, hty, Option.map_some]
    have hbind := field_binding hinst [.adt t [], .arrow (.adt t []) [] (result.subst [])]
    rw [Ty.substList_length] at hbind
    exact hbind
  · refine UnaryCall.of_body (a := .adt t []) (b := result.subst [])
      (body := .case (.var 0) [.var (types.length - 1 - i)]) hd rfl ?_
    intro x
    exact ev_field (t := t) (ev_var rfl) (hlen x) (hfield x)

/-- Use `UnaryCall.run` for a closed call and `UnaryCall.app` to compose the
accessor with any expression computing the encoded input. -/
theorem field_call : UnaryCall P id (fun x => .con t 0 (fields x)) out f :=
  (field_checked fields out f ht hd hty hlen hfield).2

end Noema.Ingest
