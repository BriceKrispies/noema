import Std.Data.HashMap
import Std.Data.HashSet

/-! # Scoped lookup and ordered dependency replay for translation passes

Slots are counted from the innermost binding. A dependency group contains
the consumers of one observation, including consumers of a negative lookup.
A sweep only grows its invalidation set: later changes cannot retroactively
affect earlier decisions in the same ordered sweep. -/
namespace Noema.Layer2

/-- A pure derived value owned by its exact immutable source and analysis.
The parameters are part of the type: neither a new source with matching
metadata nor another derivation can consume the old result. The source
contains every input, including any configuration or local edits. -/
structure Analysis {α β : Type} (input : α) (derive : α → β) where
  value : Thunk β
  valid : value.get = derive input

namespace Analysis
variable {α β : Type} {input : α} {derive : α → β}

/-- Allocate once at the owner, before passing the analysis to its readers. -/
@[noinline] def share (input : α) (derive : α → β) : Analysis input derive :=
  ⟨Thunk.mk fun _ => derive input, rfl⟩

/-- Reference evaluations bypass the thunk without filling it. -/
def read (a : Analysis input derive) (fresh : Bool := false) : β :=
  if fresh then derive input else a.value.get

theorem read_eq (a : Analysis input derive) (fresh : Bool) :
    a.read fresh = derive input := by
  cases fresh
  · exact a.valid
  · rfl

end Analysis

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

/-- Locate the first declaration of a key in one immutable pass. A duplicate
must never shadow an earlier entry, even when the first outcome is a refusal. -/
def firstIndex {κ α : Type} [BEq κ] [Hashable κ] (key : α → κ) (xs : List α) :
    Std.HashMap κ α :=
  xs.foldr (fun x m => m.insert (key x) x) {}

theorem firstIndex_eq {κ α : Type} [BEq κ] [Hashable κ] [LawfulBEq κ]
    (key : α → κ) (xs : List α) (k : κ) :
    (firstIndex key xs)[k]? = xs.find? (fun x => key x == k) := by
  induction xs with
  | nil => simp [firstIndex]
  | cons x xs ih =>
    simp only [firstIndex] at ih ⊢
    rw [List.foldr_cons, Std.HashMap.getElem?_insert, ih, List.find?_cons]
    cases (key x == k) <;> rfl

/-- Index one traversal's order and membership. Missing nodes retain the
end position of a linear search and remain distinct from present entries. -/
structure OrderIndex (α : Type) [BEq α] [Hashable α] where
  positions : Std.HashMap α (α × Nat)
  length : Nat
  deriving Inhabited

namespace OrderIndex
variable {α : Type} [BEq α] [Hashable α]

def ofList (xs : List α) : OrderIndex α := ⟨firstIndex Prod.fst xs.zipIdx, xs.length⟩

def rank (ix : OrderIndex α) (k : α) : Nat :=
  ((ix.positions.get? k).map Prod.snd).getD ix.length

def contains (ix : OrderIndex α) (k : α) : Bool := ix.positions.contains k

/-- Only compare positions coexisting in this traversal. Use the caller's
local order to break ties within the same node. -/
def before (ix : OrderIndex α) (a b : α) (tie : Bool) : Bool :=
  match ix.positions.get? a, ix.positions.get? b with
  | some (_, i), some (_, j) => i < j || (i == j && tie)
  | _, _ => false

end OrderIndex

/-- A program may have multiple entrypoints, each with its own evaluation
order. Reachability and order are different observations. Keep both, including
the original position of each entry in the caller's sequence. -/
structure EvaluationIndex (α : Type) [BEq α] [Hashable α] where
  orders : Array (OrderIndex α)
  reachable : Std.HashMap α (Std.HashSet α)

namespace EvaluationIndex
variable {α : Type} [BEq α] [Hashable α]

def ofLists (orders : List (List α)) (reach : Std.HashMap α (List α)) : EvaluationIndex α :=
  ⟨orders.toArray.map OrderIndex.ofList,
   reach.fold (fun m k xs => m.insert k (xs.foldl (fun s x => s.insert x) {})) {}⟩

def reaches (ix : EvaluationIndex α) (fromNode toNode : α) : Bool :=
  (ix.reachable.get? fromNode).any (·.contains toNode)

end EvaluationIndex
end Noema.Layer2
