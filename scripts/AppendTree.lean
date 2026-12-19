import Noema.Ingest.AppendSemantics

/-! WG-7179. Check a stored tree of polymorphic list appends against a Lean
list expression, independently of either side's parenthesization. -/
namespace AppendTree
open Noema Noema.Ingest Noema.Parallel Noema.Ingest.RecursiveCalls

-- Keep the result as a metavariable until the stored calls have fixed its
-- append structure. Normalizing the equality then determines the leaf lists.
private theorem align {α : Type} {P : Program} {t : TypeId} (enc : α → Value)
    {env : List Value} {e : Expr} {xs ys : List α}
    (he : Ev P env e (listValue t enc xs)) (eq : xs = ys) :
    Ev P env e (listValue t enc ys) := eq ▸ he

/-- Given the live append lookup, element type, and encoder, split a stored
append tree into one evaluation goal per operand, in order. Expose the
source list appends first if they are hidden behind a definition. -/
macro "append_tree " hd:term:arg a:term:arg enc:term:arg : tactic =>
  `(tactic| focus
      apply align $enc
      case' he =>
        apply ev_list_append (a := $a) (enc := $enc) $hd <;>
          repeat' apply ev_list_append (a := $a) (enc := $enc) $hd
      case eq => first | rfl | simp only [List.append_assoc] <;> rfl)

-- Abstract operands, with an arbitrary declaration, caller and encoding.
-- The balanced tree and both skew trees require different proof terms.
variable {α : Type} {P : Program} {t : TypeId} {entry : DefId} {enc : α → Value}
  {env : List Value} {x y z w : Expr} {xs ys zs ws : List α} {a : Ty}

private def cat (ap : DefId) (ty : Ty) (u v : Expr) : Expr :=
  .app (.app (.ref ap [ty]) u) v

example (_other : DefId) (hd : P.def? entry = some (appendDefinition t entry))
    (hx : Ev P env x (listValue t enc xs)) (hy : Ev P env y (listValue t enc ys))
    (hz : Ev P env z (listValue t enc zs)) (hw : Ev P env w (listValue t enc ws)) :
    Ev P env (cat entry a (cat entry a x y) (cat entry a z w))
      (listValue t enc ((xs ++ (ys ++ zs)) ++ ws)) ∧
    Ev P env (cat entry a x (cat entry a y (cat entry a z w)))
      (listValue t enc (((xs ++ ys) ++ zs) ++ ws)) ∧
    Ev P env (cat entry a (cat entry a (cat entry a x y) z) w)
      (listValue t enc (xs ++ (ys ++ (zs ++ ws)))) := by
  -- A swap retains all application heads. A substitution retains the tree.
  fail_if_success
    have : Ev P env (cat entry a (cat entry a x z) (cat entry a y w))
        (listValue t enc ((xs ++ (ys ++ zs)) ++ ws)) := by
      append_tree hd a enc <;> assumption
  fail_if_success
    have : Ev P env (cat entry a (cat _other a x y) (cat entry a z w))
        (listValue t enc ((xs ++ (ys ++ zs)) ++ ws)) := by
      append_tree hd a enc <;> assumption
  refine ⟨?_, ?_, ?_⟩ <;> append_tree hd a enc <;> assumption

end AppendTree
