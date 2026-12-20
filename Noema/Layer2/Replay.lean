import Std.Data.HashMap
import Std.Data.HashSet

/-! # Scoped lookup and ordered dependency replay for translation passes

Slots are counted from the innermost binding. A dependency group contains
the consumers of one observation, including consumers of a negative lookup.
A sweep only grows its invalidation set: later changes cannot retroactively
affect earlier decisions in the same ordered sweep. -/
namespace Noema.Layer2

/-- Find the first matching binding and its index without constructing an
indexed copy of a scope. The predicate decides whether a slot is named. -/
@[specialize] def bindingFrom {α : Type} (p : α → Bool) :
    Nat → List α → Option (α × Nat)
  | _, [] => none
  | i, x :: xs => if p x then some (x, i) else bindingFrom p (i + 1) xs

theorem bindingFrom_eq {α : Type} (p : α → Bool) (i : Nat) (xs : List α) :
    bindingFrom p i xs = (xs.zipIdx i).find? (fun x => p x.1) := by
  induction xs generalizing i with
  | nil => rfl
  | cons x xs ih => cases h : p x <;> simp [bindingFrom, List.zipIdx_cons, ih, h]

abbrev Consumers (κ : Type) [BEq κ] [Hashable κ] := Std.HashMap κ (List Nat)

namespace Consumers
variable {κ : Type} [BEq κ] [Hashable κ]

def watch (index : Consumers κ) (key : κ) (consumer : Nat) : Consumers κ :=
  index.insert key (consumer :: index.getD key [])

def invalidate (index : Consumers κ) (key : κ) (dirty : Std.HashSet Nat) : Std.HashSet Nat :=
  (index.getD key []).foldl (fun s i => s.insert i) dirty

end Consumers
end Noema.Layer2
