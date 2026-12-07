import Noema.Graph.OMap
/-!
# Ordered maps with a reverse-dependency index

`DepMap α deps` is an `OMap α` (a persistent balanced tree keyed by string) that also keeps, for every key `d`,
the set of keys whose value mentions `d` (`deps v`): the *dependents* of `d`.  The index is a second
persistent tree, updated by `insert` and `erase` in time proportional to the number of dependencies of the
objects written, and shared between a map and the maps made from it.

As for `OMap`, the specification is the sorted listing `toList`, and two maps with the same listing are equal
(`ext`): the index is a function of the listing (`mem_dependents`), so it never distinguishes maps.  A
snapshot's objects are a `DepMap` (`Noema.Snapshot`), which makes "what depends on this object" a lookup
instead of a scan of the program.
-/
namespace Noema

/-! ## The index: a set of keys for each key -/

/-- For each key, the set of keys that depend on it (empty sets may remain after removals). -/
abbrev RTree := Std.TreeMap String (OTree Unit) compare

namespace RTree

/-- Whether `k` is in the set stored at `d`. -/
def memB (R : RTree) (d k : String) : Bool :=
  match R[d]? with
  | some s => (s[k]?).isSome
  | none => false

/-- The set at `d`. -/
def setAt (R : RTree) (d : String) : OTree Unit := (R[d]?).getD ∅

def add (R : RTree) (d k : String) : RTree := R.insert d ((R.setAt d).insert k ())

def remove (R : RTree) (d k : String) : RTree := R.insert d ((R.setAt d).erase k)

/-- Add `k` to the sets of every `d` in `ds`. -/
def addAll (R : RTree) (k : String) (ds : List String) : RTree := ds.foldl (fun R d => R.add d k) R

/-- Remove `k` from the sets of every `d` in `ds`. -/
def removeAll (R : RTree) (k : String) (ds : List String) : RTree := ds.foldl (fun R d => R.remove d k) R

theorem getElem?_setAt_isSome (R : RTree) (d k : String) :
    ((R.setAt d)[k]?).isSome = R.memB d k := by
  unfold setAt memB
  cases R[d]? <;> simp

theorem memB_add (R : RTree) (d k d' k' : String) :
    (R.add d k).memB d' k' = (decide (d' = d ∧ k' = k) || R.memB d' k') := by
  rw [← getElem?_setAt_isSome, ← getElem?_setAt_isSome]
  unfold add setAt
  rw [Std.TreeMap.getElem?_insert]
  by_cases hd : d' = d
  · subst hd
    simp only [Std.compare_eq_iff_eq.2 rfl, ↓reduceIte, Option.getD_some, Std.TreeMap.getElem?_insert]
    by_cases hk : k' = k
    · subst hk; simp
    · have : ¬ compare k k' = .eq := fun h => hk (Std.compare_eq_iff_eq.1 h).symm
      simp [this, hk]
  · have : ¬ compare d d' = .eq := fun h => hd (Std.compare_eq_iff_eq.1 h).symm
    simp [this, hd]

theorem memB_remove (R : RTree) (d k d' k' : String) :
    (R.remove d k).memB d' k' = (R.memB d' k' && !decide (d' = d ∧ k' = k)) := by
  rw [← getElem?_setAt_isSome, ← getElem?_setAt_isSome]
  unfold remove setAt
  rw [Std.TreeMap.getElem?_insert]
  by_cases hd : d' = d
  · subst hd
    simp only [Std.compare_eq_iff_eq.2 rfl, ↓reduceIte, Option.getD_some, Std.TreeMap.getElem?_erase]
    by_cases hk : k' = k
    · subst hk; simp
    · have : ¬ compare k k' = .eq := fun h => hk (Std.compare_eq_iff_eq.1 h).symm
      simp [this, hk]
  · have : ¬ compare d d' = .eq := fun h => hd (Std.compare_eq_iff_eq.1 h).symm
    simp [this, hd]

theorem memB_addAll (k : String) (ds : List String) : ∀ (R : RTree) (d' k' : String),
    (R.addAll k ds).memB d' k' = (decide (k' = k ∧ d' ∈ ds) || R.memB d' k') := by
  induction ds with
  | nil => intro R d' k'; simp [addAll]
  | cons d ds ih =>
    intro R d' k'
    simp only [addAll, List.foldl_cons] at ih ⊢
    rw [ih, memB_add]
    by_cases h1 : k' = k <;> by_cases h2 : d' = d <;> by_cases h3 : d' ∈ ds <;> simp [h1, h2, h3]

theorem memB_removeAll (k : String) (ds : List String) : ∀ (R : RTree) (d' k' : String),
    (R.removeAll k ds).memB d' k' = (R.memB d' k' && !decide (k' = k ∧ d' ∈ ds)) := by
  induction ds with
  | nil => intro R d' k'; simp [removeAll]
  | cons d ds ih =>
    intro R d' k'
    simp only [removeAll, List.foldl_cons] at ih ⊢
    rw [ih, memB_remove]
    by_cases h1 : k' = k <;> by_cases h2 : d' = d <;> by_cases h3 : d' ∈ ds <;> simp [h1, h2, h3]

theorem memB_empty (d k : String) : (∅ : RTree).memB d k = false := by
  simp [memB]

end RTree

/-! ## Representation -/

/-- A tree of values with the index of its dependents; the index agrees with the values. -/
structure DRep (α : Type) (deps : α → List String) where
  objs : OTree α
  rdeps : RTree
  inv : ∀ d k, rdeps.memB d k = true ↔ ∃ o, objs[k]? = some o ∧ d ∈ deps o

namespace DRep
variable {α : Type} {deps : α → List String}

def empty : DRep α deps where
  objs := ∅
  rdeps := ∅
  inv d k := by simp [RTree.memB_empty]

/-- The dependencies of the value at `k` (none when absent). -/
def oldDeps (r : DRep α deps) (k : String) : List String := ((r.objs[k]?).map deps).getD []

theorem memB_iff_oldDeps (r : DRep α deps) (d k : String) : r.rdeps.memB d k = true ↔ d ∈ r.oldDeps k := by
  rw [r.inv d k]
  unfold oldDeps
  cases r.objs[k]? <;> simp

/-- Write `v` at `k`: the old value's dependencies are withdrawn, the new one's recorded. -/
def insert (r : DRep α deps) (k : String) (v : α) : DRep α deps where
  objs := r.objs.insert k v
  rdeps := (r.rdeps.removeAll k (r.oldDeps k)).addAll k (deps v)
  inv d k' := by
    rw [RTree.memB_addAll, RTree.memB_removeAll, Std.TreeMap.getElem?_insert]
    have hinv := r.inv d k'
    by_cases hk : k' = k
    · subst hk
      have hc : compare k' k' = .eq := Std.compare_eq_iff_eq.2 rfl
      have hb : (r.rdeps.memB d k' && !decide (k' = k' ∧ d ∈ r.oldDeps k')) = false := by
        cases hm : r.rdeps.memB d k'
        · rfl
        · have := (memB_iff_oldDeps r d k').1 hm; simp [this]
      rw [hb]
      simp only [hc, ↓reduceIte, Option.some.injEq, exists_eq_left', true_and, Bool.or_false,
        decide_eq_true_eq]
    · have hc : ¬ compare k k' = .eq := fun h => hk (Std.compare_eq_iff_eq.1 h).symm
      simp only [hc, ↓reduceIte]
      have h1 : (decide (k' = k ∧ d ∈ deps v)) = false := by simp [hk]
      have h2 : (r.rdeps.memB d k' && !decide (k' = k ∧ d ∈ r.oldDeps k)) = r.rdeps.memB d k' := by simp [hk]
      rw [h1, h2]
      simpa using hinv

/-- Remove `k`. -/
def erase (r : DRep α deps) (k : String) : DRep α deps where
  objs := r.objs.erase k
  rdeps := r.rdeps.removeAll k (r.oldDeps k)
  inv d k' := by
    rw [RTree.memB_removeAll, Std.TreeMap.getElem?_erase]
    have hinv := r.inv d k'
    by_cases hk : k' = k
    · subst hk
      have hc : compare k' k' = .eq := Std.compare_eq_iff_eq.2 rfl
      have hb : (r.rdeps.memB d k' && !decide (k' = k' ∧ d ∈ r.oldDeps k')) = false := by
        cases hm : r.rdeps.memB d k'
        · rfl
        · have := (memB_iff_oldDeps r d k').1 hm; simp [this]
      rw [hb]
      simp
    · have hc : ¬ compare k k' = .eq := fun h => hk (Std.compare_eq_iff_eq.1 h).symm
      simp only [hc, ↓reduceIte]
      have h2 : (r.rdeps.memB d k' && !decide (k' = k ∧ d ∈ r.oldDeps k)) = r.rdeps.memB d k' := by simp [hk]
      rw [h2]
      exact hinv

end DRep

/-- Representations are equivalent when their trees list the same entries. -/
instance DRep.setoid (α : Type) (deps : α → List String) : Setoid (DRep α deps) where
  r a b := a.objs.toList = b.objs.toList
  iseqv := ⟨fun _ => rfl, fun h => h.symm, fun h1 h2 => h1.trans h2⟩

/-! ## The map -/

/-- An ordered map from strings to `α` with the index of dependents given by `deps`. -/
def DepMap (α : Type) (deps : α → List String) : Type := Quotient (DRep.setoid α deps)

namespace DepMap
variable {α : Type} {deps : α → List String}

def ofRep (r : DRep α deps) : DepMap α deps := Quotient.mk _ r

def empty : DepMap α deps := ofRep DRep.empty

instance : Inhabited (DepMap α deps) := ⟨empty⟩

/-- The sorted listing: the specification of the map. -/
def toList (m : DepMap α deps) : List (String × α) := Quotient.lift (fun r => r.objs.toList) (fun _ _ h => h) m

def get? (m : DepMap α deps) (k : String) : Option α :=
  Quotient.lift (fun r => r.objs[k]?) (fun a b (h : a.objs.toList = b.objs.toList) => by
    rw [← OTree.lookup_toList, ← OTree.lookup_toList, h]) m

def insert (m : DepMap α deps) (k : String) (v : α) : DepMap α deps :=
  Quotient.lift (fun r => ofRep (r.insert k v)) (fun a b (h : a.objs.toList = b.objs.toList) => by
    apply Quotient.sound
    show (a.insert k v).objs.toList = (b.insert k v).objs.toList
    simp only [DRep.insert]
    rw [OTree.toList_insert, OTree.toList_insert, h]) m

def erase (m : DepMap α deps) (k : String) : DepMap α deps :=
  Quotient.lift (fun r => ofRep (r.erase k)) (fun a b (h : a.objs.toList = b.objs.toList) => by
    apply Quotient.sound
    show (a.erase k).objs.toList = (b.erase k).objs.toList
    simp only [DRep.erase]
    rw [OTree.toList_erase, OTree.toList_erase, h]) m

/-- The number of entries (O(1)). -/
def size (m : DepMap α deps) : Nat := Quotient.lift (fun r => r.objs.size) (fun a b (h : a.objs.toList = b.objs.toList) => by
    have h1 := Std.TreeMap.length_toList (t := a.objs)
    have h2 := Std.TreeMap.length_toList (t := b.objs)
    rw [← h1, ← h2, h]) m

theorem size_eq (m : DepMap α deps) : m.size = m.toList.length := by
  induction m using Quotient.inductionOn with
  | _ r => exact (Std.TreeMap.length_toList (t := r.objs)).symm

@[simp] theorem toList_ofRep (r : DRep α deps) : (ofRep r).toList = r.objs.toList := rfl

theorem sorted (m : DepMap α deps) : SortedL m.toList := by
  induction m using Quotient.inductionOn with
  | _ r => exact OTree.sorted r.objs

theorem get?_eq_lookup (m : DepMap α deps) (k : String) : m.get? k = m.toList.lookup k := by
  induction m using Quotient.inductionOn with
  | _ r => exact (OTree.lookup_toList r.objs k).symm

@[simp] theorem toList_insert (m : DepMap α deps) (k : String) (v : α) :
    (m.insert k v).toList = OMap.insertL k v m.toList := by
  induction m using Quotient.inductionOn with
  | _ r => exact OTree.toList_insert r.objs k v

@[simp] theorem toList_erase (m : DepMap α deps) (k : String) :
    (m.erase k).toList = OMap.eraseL k m.toList := by
  induction m using Quotient.inductionOn with
  | _ r => exact OTree.toList_erase r.objs k

@[simp] theorem toList_empty : (empty : DepMap α deps).toList = [] := rfl

/-- **Extensionality**: maps with the same listing are equal. -/
theorem ext {a b : DepMap α deps} (h : a.toList = b.toList) : a = b := by
  induction a using Quotient.inductionOn with
  | _ ra =>
    induction b using Quotient.inductionOn with
    | _ rb => exact Quotient.sound h

instance [DecidableEq α] : DecidableEq (DepMap α deps) := fun a b =>
  decidable_of_iff (a.toList = b.toList) ⟨ext, fun h => h ▸ rfl⟩

instance [Repr α] : Repr (DepMap α deps) := ⟨fun m n => reprPrec m.toList n⟩

/-- The keys whose value mentions `d`, in key order. -/
def dependents (m : DepMap α deps) (d : String) : List String :=
  Quotient.lift (fun r => (r.rdeps.setAt d).toList.map Prod.fst) (fun a b (h : a.objs.toList = b.objs.toList) => by
    have hmem : ∀ k : String, ((a.rdeps.setAt d)[k]?).isSome = ((b.rdeps.setAt d)[k]?).isSome := by
      intro k
      rw [RTree.getElem?_setAt_isSome, RTree.getElem?_setAt_isSome]
      have h1 := a.inv d k
      have h2 := b.inv d k
      have hl : a.objs[k]? = b.objs[k]? := by rw [← OTree.lookup_toList, ← OTree.lookup_toList, h]
      rw [Bool.eq_iff_iff, h1, h2, hl]
    have : (a.rdeps.setAt d).toList = (b.rdeps.setAt d).toList := by
      apply OMap.entries_ext (OTree.sorted _) (OTree.sorted _)
      intro k
      rw [OTree.lookup_toList, OTree.lookup_toList]
      have := hmem k
      cases ha : (a.rdeps.setAt d)[k]? <;> cases hb : (b.rdeps.setAt d)[k]? <;> simp_all
    show (a.rdeps.setAt d).toList.map Prod.fst = (b.rdeps.setAt d).toList.map Prod.fst
    rw [this]) m

/-- **The index agrees with the values**: `k` depends on `d` exactly when its value mentions `d`. -/
theorem mem_dependents (m : DepMap α deps) (d k : String) :
    k ∈ m.dependents d ↔ ∃ o, m.get? k = some o ∧ d ∈ deps o := by
  induction m using Quotient.inductionOn with
  | _ r =>
    show k ∈ (r.rdeps.setAt d).toList.map Prod.fst ↔ ∃ o, r.objs[k]? = some o ∧ d ∈ deps o
    rw [← r.inv d k, ← RTree.getElem?_setAt_isSome r.rdeps d k]
    constructor
    · intro h
      obtain ⟨⟨k', u⟩, hm, rfl⟩ := List.mem_map.1 h
      have := Std.TreeMap.mem_toList_iff_getElem?_eq_some.1 hm
      simp [this]
    · intro h
      cases hg : (r.rdeps.setAt d)[k]? with
      | none => simp [hg] at h
      | some u =>
        cases u
        exact List.mem_map.2 ⟨(k, ()), Std.TreeMap.mem_toList_iff_getElem?_eq_some.2 hg, rfl⟩

theorem dependents_sorted (m : DepMap α deps) (d : String) : (m.dependents d).Pairwise (· < ·) := by
  induction m using Quotient.inductionOn with
  | _ r => exact OTree.sorted (r.rdeps.setAt d)

theorem ext_get {a b : DepMap α deps} (h : ∀ k, a.get? k = b.get? k) : a = b := by
  apply ext
  apply OMap.entries_ext a.sorted b.sorted
  intro k
  rw [← get?_eq_lookup, ← get?_eq_lookup, h]

/-- The map of a list: later pairs replace earlier ones with the same key. -/
def ofList (l : List (String × α)) : DepMap α deps := l.foldl (fun m p => m.insert p.1 p.2) empty

theorem foldl_insert_sorted : ∀ (l : List (String × α)) (m : DepMap α deps), SortedL (m.toList ++ l) →
    (l.foldl (fun m p => m.insert p.1 p.2) m).toList = m.toList ++ l
  | [], m, _ => by simp
  | p :: rest, m, h => by
    have hs : SortedL ((m.toList ++ [p]) ++ rest) := by simpa using h
    have hlt : ∀ q ∈ m.toList, q.1 < p.1 := by
      unfold SortedL at h
      rw [List.map_append, List.pairwise_append] at h
      intro q hq
      exact h.2.2 q.1 (List.mem_map_of_mem hq) p.1 (by simp)
    have hins : (m.insert p.1 p.2).toList = m.toList ++ [p] := by
      rw [toList_insert, OMap.insertL_append_of_lt hlt]
    rw [List.foldl_cons, foldl_insert_sorted rest (m.insert p.1 p.2) (by rw [hins]; exact hs), hins]
    simp

theorem toList_ofList (deps : α → List String) {l : List (String × α)} (h : SortedL l) :
    (ofList (deps := deps) l).toList = l := by
  have := foldl_insert_sorted l (empty : DepMap α deps) (by simpa using h)
  simpa [ofList] using this

end DepMap

end Noema
