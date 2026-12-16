import Noema.Core.Num
import Noema.Cost.Graph
import Samples.IngestSample

/-! Independent source specifications used in the blind review (WG-7119).
These quantify over all source inputs. The correspondence with a particular
translated program is a separate obligation. -/
namespace BlindSourceLaws

private theorem leRead_append_byte (xs : List UInt8) (b : UInt8) :
    Noema.leRead (xs ++ [b]) =
      Noema.leRead xs + b.toNat * 256 ^ xs.length := by
  induction xs with
  | nil => simp [Noema.leRead]
  | cons x xs ih =>
    simp only [List.cons_append, Noema.leRead, ih, List.length_cons,
      Nat.pow_succ, Nat.mul_add]
    rw [← Nat.add_assoc, Nat.mul_comm 256 (b.toNat * 256 ^ xs.length),
      Nat.mul_assoc b.toNat]

#print axioms leRead_append_byte

private theorem listMax_le_iff (xs : List Nat) (n : Nat) :
    Noema.Cost.listMax xs ≤ n ↔ ∀ x ∈ xs, x ≤ n := by
  induction xs with
  | nil => simp [Noema.Cost.listMax]
  | cons x xs ih =>
    simp [Noema.Cost.listMax, Nat.max_le, ih]

#print axioms listMax_le_iff

private theorem sumList_eq_sum (xs : List Nat) :
    Samples.sumList xs = xs.sum := by
  induction xs with
  | nil => rfl
  | cons x xs ih => simp [Samples.sumList, ih]

#print axioms sumList_eq_sum

private theorem doubleAll_eq_map_add (xs : List Nat) :
    Samples.doubleAll xs = xs.map (fun n => n + n) := by
  simp only [Samples.doubleAll, Nat.mul_two]

#print axioms doubleAll_eq_map_add

end BlindSourceLaws
