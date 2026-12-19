/-!
# Equality tests in literal patterns (WG-7203)

Lean can elaborate the matching branch with a transport along the equality
proof. For a constant result type and proof-independent branches, the test
has the same result as an ordinary conditional.
-/
namespace Noema.Ingest.LiteralCases

theorem dite_ndrec_symm {α : Sort u} {β : Sort v} {x y : α}
    [inst : Decidable (x = y)] (yes no : β) :
    (dite (x = y) (fun h => Eq.ndrec_symm (motive := fun _ => β) yes h)
      (fun _ => no)) = if x = y then yes else no := by
  cases inst with
  | isTrue h => cases h; rfl
  | isFalse _ => rfl

end Noema.Ingest.LiteralCases
