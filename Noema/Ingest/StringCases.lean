import Noema.Ingest.ConstructorSemantics

/-!
# String patterns with list-valued branches (WG-7203)

The first matching literal wins, including when keys repeat. The fallback
is a list literal too. Evaluation uses the caller's original environment at
each comparison.
-/
namespace Noema.Ingest.StringCases
open Noema.Parallel

def literal (t : TypeId) : List String → Expr
  | [] => .con t [.str] 0 []
  | x :: xs => .con t [.str] 1 [.lit (.str x), literal t xs]

def body (t : TypeId) (e : Expr) (fallback : List String) : List (String × List String) → Expr
  | [] => literal t fallback
  | (key, xs) :: rest =>
    .ite (.prim .strEq [e, .lit (.str key)]) (literal t xs) (body t e fallback rest)

variable {p : Program} {env : List Value} {t : TypeId}

private theorem ev_literal (xs : List String) :
    Ev p env (literal t xs) (listValue t (fun x => .lit (.str x)) xs) := by
  induction xs with
  | nil => exact ev_con0
  | cons _ _ ih => exact ev_con2 ev_lit ih

/-- A chain of kernel equality guards returns the list at the first matching
key, or the supplied fallback when the input is absent. -/
theorem ev_body {e : Expr} {s : String} (hs : Ev p env e (.lit (.str s)))
    (rows : List (String × List String)) (fallback : List String) :
    Ev p env (body t e fallback rows)
      (listValue t (fun x => .lit (.str x)) ((rows.lookup s).getD fallback)) := by
  induction rows with
  | nil => exact ev_literal fallback
  | cons row rest ih =>
    obtain ⟨key, xs⟩ := row
    rw [body, List.lookup_cons]
    refine ev_ite (b := decide (s = key)) (ev_prim2 hs ev_lit rfl) ?_
    by_cases h : s = key
    · subst key
      simpa using (ev_literal (p := p) (env := env) (t := t) xs)
    · simpa [h, beq_false_of_ne h] using ih

end Noema.Ingest.StringCases
