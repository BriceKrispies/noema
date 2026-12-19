import CheckTermTraversal

/-! WG-7203. Distinct inputs to each traversal have distinct machine values.
In particular, the encoders preserve fields that the traversal itself ignores.
The entry point fixes the domain, since all empty lists share a representation. -/
open Noema Noema.Ingest

namespace Traversal

set_option maxHeartbeats 1200000 in
private theorem encoded_eq :
    (∀ x y, encode x = encode y ↔ x = y) ∧
    (∀ xs ys, encodeList xs = encodeList ys ↔ xs = ys) := by
  apply encode.mutual_induct
    (fun x => ∀ y, encode x = encode y ↔ x = y)
    (fun xs => ∀ ys, encodeList xs = encodeList ys ↔ xs = ys)
  all_goals
    intros
    rename_i y
    cases y <;> simp [encode, encodeList, stringVal, *]

theorem encode_injective : Function.Injective encode :=
  fun _ _ => (encoded_eq.1 _ _).mp

theorem encodeList_injective : Function.Injective encodeList :=
  fun _ _ => (encoded_eq.2 _ _).mp

#print axioms encode_injective
#print axioms encodeList_injective
end Traversal

namespace TermTraversal

set_option maxHeartbeats 1600000 in
private theorem encoded_eq :
    (∀ x y, encode x = encode y ↔ x = y) ∧
    (∀ xs ys, alts xs = alts ys ↔ xs = ys) ∧
    (∀ xs ys, terms xs = terms ys ↔ xs = ys) := by
  apply encode.mutual_induct
    (fun x => ∀ y, encode x = encode y ↔ x = y)
    (fun xs => ∀ ys, alts xs = alts ys ↔ xs = ys)
    (fun xs => ∀ ys, terms xs = terms ys ↔ xs = ys)
  all_goals
    intros
    rename_i y
    cases y
  -- The encoder matches the constructor of each alternative as well as the list.
  case' case19.cons head _ => cases head
  case' case20.cons head _ => cases head
  all_goals
    simp [encode, terms, alts, Traversal.stringVal, natValue, Int.natCast_inj,
      Traversal.encode_injective.eq_iff, Traversal.encodeList_injective.eq_iff,
      Traversal.uniqueOutput.eq_iff, *]

theorem encode_injective : Function.Injective encode :=
  fun _ _ => (encoded_eq.1 _ _).mp

theorem alts_injective : Function.Injective alts :=
  fun _ _ => (encoded_eq.2.1 _ _).mp

theorem terms_injective : Function.Injective terms :=
  fun _ _ => (encoded_eq.2.2 _ _).mp

#print axioms encode_injective
#print axioms alts_injective
#print axioms terms_injective
end TermTraversal
