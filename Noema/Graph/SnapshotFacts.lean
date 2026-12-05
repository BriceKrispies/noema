import Noema.Graph.Object
/-!
# Snapshot model: well-formedness and lookup laws

The abstract persistence model's basic laws: insertion and removal keep keys
sorted and unique, lookups see the latest write, and other keys are untouched
(frame).  Persistence adapters and transactions are proven against these.
-/
namespace Noema

open Snapshot

theorem mem_insertSorted {id : ObjId} {o : SemObject} :
    ∀ {l : List (ObjId × SemObject)} {p}, p ∈ insertSorted id o l → p = (id, o) ∨ p ∈ l
  | [], p, h => by simp [insertSorted] at h; exact .inl h
  | (k, v) :: rest, p, h => by
    simp only [insertSorted] at h
    split at h
    · simp at h; rcases h with h | h | h <;> simp_all
    · split at h
      · simp at h; rcases h with h | h <;> simp_all
      · simp at h
        rcases h with h | h
        · exact .inr (by simp [h])
        · rcases mem_insertSorted h with h' | h'
          · exact .inl h'
          · exact .inr (by simp [h'])

theorem pairwise_keys_cons {k : ObjId} {v : SemObject} {l : List (ObjId × SemObject)} :
    (((k, v) :: l).map Prod.fst).Pairwise (· < ·) ↔
      (∀ p ∈ l, k < p.1) ∧ (l.map Prod.fst).Pairwise (· < ·) := by
  simp [List.pairwise_cons]

theorem insertSorted_wf {id : ObjId} {o : SemObject} :
    ∀ {l : List (ObjId × SemObject)}, (l.map Prod.fst).Pairwise (· < ·) →
      ((insertSorted id o l).map Prod.fst).Pairwise (· < ·)
  | [], _ => by simp [insertSorted]
  | (k, v) :: rest, h => by
    rw [pairwise_keys_cons] at h
    simp only [insertSorted]
    split
    · next hlt =>
      rw [pairwise_keys_cons, pairwise_keys_cons]
      refine ⟨?_, h.1, h.2⟩
      intro p hp
      simp at hp
      rcases hp with hp | hp
      · rw [hp]; exact hlt
      · exact Std.lt_trans hlt (h.1 p hp)
    · split
      · next heq => subst heq; rw [pairwise_keys_cons]; exact h
      · next hnlt hne =>
        have hgt : k < id := by
          rcases Std.lt_trichotomy id k with h1 | h1 | h1
          · exact absurd h1 hnlt
          · exact absurd h1 hne
          · exact h1
        rw [pairwise_keys_cons]
        refine ⟨?_, insertSorted_wf h.2⟩
        intro p hp
        rcases mem_insertSorted hp with hp | hp
        · rw [hp]; exact hgt
        · exact h.1 p hp

theorem Snapshot.insert_wf {s : Snapshot} (h : s.WF) (id : ObjId) (o : SemObject) : (s.insert id o).WF :=
  insertSorted_wf h

theorem lookup_insertSorted_self (id : ObjId) (o : SemObject) :
    ∀ l : List (ObjId × SemObject), (insertSorted id o l).lookup id = some o
  | [] => by simp [insertSorted]
  | (k, v) :: rest => by
    simp only [insertSorted]
    split
    · simp [List.lookup]
    · split
      · simp [List.lookup]
      · next _ hne =>
        have : (id == k) = false := by simp [hne]
        simp [List.lookup, this, lookup_insertSorted_self id o rest]

theorem lookup_insertSorted_ne {id id' : ObjId} (o : SemObject) (hne : id' ≠ id) :
    ∀ l : List (ObjId × SemObject), (insertSorted id o l).lookup id' = l.lookup id'
  | [] => by
    have : (id' == id) = false := by simp [hne]
    simp [insertSorted, List.lookup, this]
  | (k, v) :: rest => by
    have hb : (id' == id) = false := by simp [hne]
    simp only [insertSorted]
    split
    · simp [List.lookup, hb]
    · split
      · next heq => subst heq; simp [List.lookup, hb]
      · by_cases hk : id' = k
        · subst hk; simp [List.lookup]
        · have : (id' == k) = false := by simp [hk]
          simp [List.lookup, this, lookup_insertSorted_ne o hne rest]

/-- Read-your-write. -/
theorem Snapshot.get?_insert_self (s : Snapshot) (id : ObjId) (o : SemObject) :
    (s.insert id o).get? id = some o := lookup_insertSorted_self id o s.entries

/-- Frame: inserting one key leaves every other key unchanged. -/
theorem Snapshot.get?_insert_ne (s : Snapshot) {id id' : ObjId} (o : SemObject) (h : id' ≠ id) :
    (s.insert id o).get? id' = s.get? id' := lookup_insertSorted_ne o h s.entries

theorem mem_eraseKey {id : ObjId} : ∀ {l : List (ObjId × SemObject)} {p}, p ∈ eraseKey id l → p ∈ l
  | [], _, h => by simp [eraseKey] at h
  | (k, v) :: rest, p, h => by
    simp only [eraseKey] at h
    split at h
    · exact List.mem_cons_of_mem _ h
    · simp at h
      rcases h with h | h
      · simp [h]
      · exact List.mem_cons_of_mem _ (mem_eraseKey h)

theorem eraseKey_wf {id : ObjId} : ∀ {l : List (ObjId × SemObject)}, (l.map Prod.fst).Pairwise (· < ·) →
    ((eraseKey id l).map Prod.fst).Pairwise (· < ·)
  | [], _ => by simp [eraseKey]
  | (k, v) :: rest, h => by
    rw [pairwise_keys_cons] at h
    simp only [eraseKey]
    split
    · exact h.2
    · rw [pairwise_keys_cons]
      exact ⟨fun p hp => h.1 p (mem_eraseKey hp), eraseKey_wf h.2⟩

theorem Snapshot.erase_wf {s : Snapshot} (h : s.WF) (id : ObjId) : (s.erase id).WF := eraseKey_wf h

theorem lookup_none_of_lt {id : ObjId} : ∀ {l : List (ObjId × SemObject)},
    (∀ p ∈ l, id < p.1) → l.lookup id = none
  | [], _ => rfl
  | (k, v) :: rest, h => by
    have hlt : id < k := h (k, v) (by simp)
    have hne : (id == k) = false := by
      simp; intro heq; subst heq; exact Std.lt_irrefl hlt
    have hrest : ∀ p ∈ rest, id < p.1 := fun p hp => h p (List.mem_cons_of_mem _ hp)
    rw [List.lookup, hne]
    exact lookup_none_of_lt hrest

theorem lookup_eraseKey_self (id : ObjId) : ∀ {l : List (ObjId × SemObject)},
    (l.map Prod.fst).Pairwise (· < ·) → (eraseKey id l).lookup id = none
  | [], _ => rfl
  | (k, v) :: rest, h => by
    rw [pairwise_keys_cons] at h
    simp only [eraseKey]
    split
    · next heq => subst heq; exact lookup_none_of_lt h.1
    · next hne =>
      have : (id == k) = false := by simp [hne]
      simp [List.lookup, this, lookup_eraseKey_self id h.2]

theorem lookup_eraseKey_ne {id id' : ObjId} (hne : id' ≠ id) :
    ∀ l : List (ObjId × SemObject), (eraseKey id l).lookup id' = l.lookup id'
  | [] => rfl
  | (k, v) :: rest => by
    simp only [eraseKey]
    split
    · next heq =>
      subst heq
      have : (id' == id) = false := by simp [hne]
      simp [List.lookup, this]
    · by_cases hk : id' = k
      · subst hk; simp [List.lookup]
      · have : (id' == k) = false := by simp [hk]
        simp [List.lookup, this, lookup_eraseKey_ne hne rest]

theorem Snapshot.get?_erase_self {s : Snapshot} (h : s.WF) (id : ObjId) : (s.erase id).get? id = none :=
  lookup_eraseKey_self id h

theorem Snapshot.get?_erase_ne (s : Snapshot) {id id' : ObjId} (h : id' ≠ id) :
    (s.erase id).get? id' = s.get? id' := lookup_eraseKey_ne h s.entries

theorem Snapshot.empty_wf : Snapshot.empty.WF := by simp [Snapshot.WF, Snapshot.empty]

end Noema
