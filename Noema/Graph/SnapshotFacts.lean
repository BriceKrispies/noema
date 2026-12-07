import Noema.Graph.Object
/-!
# Snapshot model: well-formedness and lookup laws

The abstract persistence model's basic laws: insertion and removal keep keys
sorted and unique, lookups see the latest write, and other keys are untouched
(frame).  Persistence adapters and transactions are proven against these.

The snapshot's objects are an ordered map (`Noema.OMap`, a persistent balanced tree).  Its specification is
the sorted listing `Snapshot.entries`; the list-level laws of `Noema.Graph.OMap` (`insertL`, `eraseL`) are
the ones stated here for the names the rest of the library uses.
-/
namespace Noema

open Snapshot

theorem pairwise_keys_cons {k : ObjId} {v : SemObject} {l : List (ObjId × SemObject)} :
    (((k, v) :: l).map Prod.fst).Pairwise (· < ·) ↔
      (∀ p ∈ l, k < p.1) ∧ (l.map Prod.fst).Pairwise (· < ·) :=
  OMap.pairwise_keys_cons

theorem lookup_none_of_lt {id : ObjId} : ∀ {l : List (ObjId × SemObject)},
    (∀ p ∈ l, id < p.1) → l.lookup id = none :=
  OMap.lookup_none_of_lt

theorem mem_insertSorted {id : ObjId} {o : SemObject} :
    ∀ {l : List (ObjId × SemObject)} {p}, p ∈ insertSorted id o l → p = (id, o) ∨ p ∈ l :=
  mem_insertL

theorem insertSorted_wf {id : ObjId} {o : SemObject} :
    ∀ {l : List (ObjId × SemObject)}, (l.map Prod.fst).Pairwise (· < ·) →
      ((insertSorted id o l).map Prod.fst).Pairwise (· < ·) :=
  fun h => insertL_sorted h

theorem Snapshot.insert_wf {s : Snapshot} (_h : s.WF) (id : ObjId) (o : SemObject) : (s.insert id o).WF :=
  (s.insert id o).wf

theorem lookup_insertSorted_self (id : ObjId) (o : SemObject) :
    ∀ l : List (ObjId × SemObject), (insertSorted id o l).lookup id = some o :=
  lookup_insertL_self id o

theorem lookup_insertSorted_ne {id id' : ObjId} (o : SemObject) (hne : id' ≠ id) :
    ∀ l : List (ObjId × SemObject), (insertSorted id o l).lookup id' = l.lookup id' :=
  lookup_insertL_ne o hne

/-- Read-your-write. -/
theorem Snapshot.get?_insert_self (s : Snapshot) (id : ObjId) (o : SemObject) :
    (s.insert id o).get? id = some o := by
  rw [Snapshot.get?_eq_lookup, Snapshot.entries_insert]
  exact lookup_insertSorted_self id o s.entries

/-- Frame: inserting one key leaves every other key unchanged. -/
theorem Snapshot.get?_insert_ne (s : Snapshot) {id id' : ObjId} (o : SemObject) (h : id' ≠ id) :
    (s.insert id o).get? id' = s.get? id' := by
  rw [Snapshot.get?_eq_lookup, Snapshot.entries_insert, Snapshot.get?_eq_lookup]
  exact lookup_insertSorted_ne o h s.entries

theorem mem_eraseKey {id : ObjId} : ∀ {l : List (ObjId × SemObject)} {p}, p ∈ eraseKey id l → p ∈ l :=
  mem_eraseL

theorem eraseKey_wf {id : ObjId} : ∀ {l : List (ObjId × SemObject)}, (l.map Prod.fst).Pairwise (· < ·) →
    ((eraseKey id l).map Prod.fst).Pairwise (· < ·) :=
  fun h => eraseL_sorted h

theorem Snapshot.erase_wf {s : Snapshot} (_h : s.WF) (id : ObjId) : (s.erase id).WF := (s.erase id).wf

theorem lookup_eraseKey_self (id : ObjId) : ∀ {l : List (ObjId × SemObject)},
    (l.map Prod.fst).Pairwise (· < ·) → (eraseKey id l).lookup id = none :=
  fun h => lookup_eraseL_self id h

theorem lookup_eraseKey_ne {id id' : ObjId} (hne : id' ≠ id) :
    ∀ l : List (ObjId × SemObject), (eraseKey id l).lookup id' = l.lookup id' :=
  lookup_eraseL_ne hne

theorem Snapshot.get?_erase_self {s : Snapshot} (_h : s.WF) (id : ObjId) : (s.erase id).get? id = none := by
  rw [Snapshot.get?_eq_lookup, Snapshot.entries_erase]
  exact lookup_eraseKey_self id s.wf

theorem Snapshot.get?_erase_ne (s : Snapshot) {id id' : ObjId} (h : id' ≠ id) :
    (s.erase id).get? id' = s.get? id' := by
  rw [Snapshot.get?_eq_lookup, Snapshot.entries_erase, Snapshot.get?_eq_lookup]
  exact lookup_eraseKey_ne h s.entries

theorem Snapshot.get?_empty (k : ObjId) : Snapshot.empty.get? k = none := by
  rw [Snapshot.get?_eq_lookup]; rfl

theorem Snapshot.empty_wf : Snapshot.empty.WF := Snapshot.empty.wf

end Noema
