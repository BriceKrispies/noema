import Noema.Persist.Rows
/-!
# Revision entries as edits (WG-6436)

A revision's snapshot is stored as the edits that turn its first parent's snapshot into it, so a store of
`n` commits holds rows in the number of changes, not in `n` times the size of the snapshot.  Reading a
database expands the edits back into the full entry rows of the row model (`Rows.entries`), which
`decodeStore` then checks as before; `applyEdits_diffEdits` is the guarantee that what was written
expands to exactly the entries it was made from.
-/
namespace Noema.Persist

/-- One step of an edit script over the entries of the base snapshot. -/
inductive Edit (α : Type) where
  /-- Copy the next `n` base entries. -/
  | keep (n : Nat)
  /-- Skip the next `n` base entries. -/
  | drop (n : Nat)
  /-- Emit a new entry. -/
  | ins (a : α)
  deriving Repr, DecidableEq

variable {α : Type}

/-- Run a script over the base entries; the whole base must be consumed. -/
def applyEdits : List (Edit α) → List α → Option (List α)
  | [], b => if b.isEmpty then some [] else none
  | .keep n :: es, b => if n ≤ b.length then (applyEdits es (b.drop n)).map (b.take n ++ ·) else none
  | .drop n :: es, b => if n ≤ b.length then applyEdits es (b.drop n) else none
  | .ins a :: es, b => (applyEdits es b).map (a :: ·)

/-- Add a step in front of a script, merging it with a step of the same kind. -/
def kons : Edit α → List (Edit α) → List (Edit α)
  | .keep a, .keep b :: es => .keep (a + b) :: es
  | .drop a, .drop b :: es => .drop (a + b) :: es
  | e, es => e :: es

theorem applyEdits_kons (e : Edit α) (es : List (Edit α)) (b : List α) :
    applyEdits (kons e es) b = applyEdits (e :: es) b := by
  cases e with
  | ins a => simp [kons]
  | keep a =>
    cases es with
    | nil => simp [kons]
    | cons f fs =>
      cases f with
      | keep c =>
        simp only [kons, applyEdits]
        by_cases h1 : a + c ≤ b.length
        · have h2 : a ≤ b.length := by omega
          have h3 : c ≤ b.length - a := by omega
          simp [h1, h2, h3, List.take_add, List.drop_drop, Option.map_map, Function.comp_def, List.append_assoc]
        · by_cases h2 : a ≤ b.length
          · have h3 : ¬ c ≤ b.length - a := by omega
            simp [h1, h2, h3]
          · simp [h1, h2]
      | drop c => simp [kons]
      | ins x => simp [kons]
  | drop a =>
    cases es with
    | nil => simp [kons]
    | cons f fs =>
      cases f with
      | drop c =>
        simp only [kons, applyEdits]
        by_cases h1 : a + c ≤ b.length
        · have h2 : a ≤ b.length := by omega
          have h3 : c ≤ b.length - a := by omega
          simp [h1, h2, h3, List.drop_drop]
        · by_cases h2 : a ≤ b.length
          · have h3 : ¬ c ≤ b.length - a := by omega
            simp [h1, h2, h3]
          · simp [h1, h2]
      | keep c => simp [kons]
      | ins x => simp [kons]

/-- The script from `b` to `n`, a merge walk over both lists (entries are ordered by `lt`, their key order). -/
def diffEdits [DecidableEq α] (lt : α → α → Bool) : List α → List α → List (Edit α)
  | [], n => n.map .ins
  | x :: b, [] => [.drop (x :: b).length]
  | x :: b, y :: n =>
    if x = y then kons (.keep 1) (diffEdits lt b n)
    else if lt x y then kons (.drop 1) (diffEdits lt b (y :: n))
    else .ins y :: diffEdits lt (x :: b) n
termination_by b n => b.length + n.length

/-- **A script made by `diffEdits` rebuilds the entries it was made from**, for any two lists. -/
theorem applyEdits_diffEdits [DecidableEq α] (lt : α → α → Bool) :
    ∀ (b n : List α), applyEdits (diffEdits lt b n) b = some n
  | [], n => by
    induction n with
    | nil => simp [diffEdits, applyEdits]
    | cons y ys ih => simp [diffEdits, applyEdits] at ih ⊢; exact ih
  | x :: b, [] => by simp [diffEdits, applyEdits]
  | x :: b, y :: n => by
    unfold diffEdits
    by_cases hxy : x = y
    · subst hxy
      simp only [ite_true]
      rw [applyEdits_kons]
      simp [applyEdits, applyEdits_diffEdits lt b n]
    · simp only [hxy, ite_false]
      by_cases hl : lt x y = true
      · simp only [hl, ite_true]
        rw [applyEdits_kons]
        simp [applyEdits, applyEdits_diffEdits lt b (y :: n)]
      · simp only [hl, Bool.false_eq_true, ite_false]
        simp [applyEdits, applyEdits_diffEdits lt (x :: b) n]
termination_by b n => b.length + n.length

end Noema.Persist

/-! ## Running a script over arrays (WG-6473)

A store's revisions are read by running each one's script over its first parent's entries.  On lists a
`keep n` walks `n` cells, so building the entries of a revision costs its size in allocations; over arrays a
`keep n` is one block copy.  `applyEditsArr` is `applyEdits` over arrays (`applyEditsArr_toList`). -/

namespace Noema.Persist
variable {α : Type}

/-- Run a script over the entries of `b` from position `i`, appending to `acc`. -/
def applyEditsArrGo (b : Array α) : List (Edit α) → Nat → Array α → Option (Array α)
  | [], i, acc => if i = b.size then some acc else none
  | .keep n :: es, i, acc => if i + n ≤ b.size then applyEditsArrGo b es (i + n) (acc ++ b.extract i (i + n)) else none
  | .drop n :: es, i, acc => if i + n ≤ b.size then applyEditsArrGo b es (i + n) acc else none
  | .ins a :: es, i, acc => applyEditsArrGo b es i (acc.push a)

/-- `applyEdits` over arrays. -/
def applyEditsArr (es : List (Edit α)) (b : Array α) : Option (Array α) := applyEditsArrGo b es 0 #[]

theorem applyEditsArrGo_toList (b : Array α) : ∀ (es : List (Edit α)) (i : Nat) (acc : Array α), i ≤ b.size →
    (applyEditsArrGo b es i acc).map Array.toList = (applyEdits es (b.toList.drop i)).map (acc.toList ++ ·)
  | [], i, acc, hi => by
    simp only [applyEditsArrGo, applyEdits, List.isEmpty_iff, List.drop_eq_nil_iff, Array.length_toList]
    by_cases h : i = b.size
    · have : b.size ≤ i := by omega
      simp [h]
    · have : ¬ b.size ≤ i := by omega
      simp [h, this]
  | .keep n :: es, i, acc, hi => by
    simp only [applyEditsArrGo, applyEdits, List.length_drop, Array.length_toList]
    by_cases h : i + n ≤ b.size
    · have h' : n ≤ b.size - i := by omega
      simp only [h, ↓reduceIte, h']
      rw [applyEditsArrGo_toList b es (i + n) _ h, List.drop_drop, Option.map_map]
      congr 1
      funext l
      simp [Array.toList_extract, List.extract, List.append_assoc, Nat.add_comm]
    · have h' : ¬ n ≤ b.size - i := by omega
      simp [h, h']
  | .drop n :: es, i, acc, hi => by
    simp only [applyEditsArrGo, applyEdits, List.length_drop, Array.length_toList]
    by_cases h : i + n ≤ b.size
    · have h' : n ≤ b.size - i := by omega
      simp only [h, ↓reduceIte, h']
      rw [applyEditsArrGo_toList b es (i + n) _ h, List.drop_drop, Nat.add_comm]
    · have h' : ¬ n ≤ b.size - i := by omega
      simp [h, h']
  | .ins a :: es, i, acc, hi => by
    simp only [applyEditsArrGo, applyEdits]
    rw [applyEditsArrGo_toList b es i _ hi, Option.map_map]
    congr 1
    funext l
    simp

/-- **`applyEditsArr` is `applyEdits`** on the arrays' lists. -/
theorem applyEditsArr_toList (es : List (Edit α)) (b : Array α) :
    (applyEditsArr es b).map Array.toList = applyEdits es b.toList := by
  have := applyEditsArrGo_toList b es 0 #[] (Nat.zero_le _)
  simpa [applyEditsArr] using this

end Noema.Persist
