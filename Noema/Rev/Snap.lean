import Noema.Graph.SnapshotFacts
import Noema.Core.Check
import Noema.Incr.Index
/-!
# Snapshot comparison: keys, extensionality, object-level diffs

The evolution layer (`Noema.Rev`, `Noema.Txn`, `Noema.Merge`) compares
snapshots object by object.  This module provides the facts it needs about the
snapshot model of `Noema.Graph.Object`:

* `Snapshot.keys` and the agreement of lookup with key membership;
* **extensionality**: two well-formed snapshots with the same lookups are equal
  (`Snapshot.ext_get`), so a snapshot is determined by its object map;
* `changedIds` (identities whose object differs) and the reporting `diff`;
* `buildSnap`, the snapshot of a finite object map, with its lookup law.
-/
namespace Noema

open Snapshot

def Snapshot.keys (s : Snapshot) : List ObjId := s.entries.map Prod.fst

theorem lookup_isSome_iff {k : ObjId} : ∀ {l : List (ObjId × SemObject)},
    (l.lookup k).isSome = true ↔ k ∈ l.map Prod.fst
  | [] => by simp [List.lookup]
  | (k', v) :: rest => by
    by_cases hk : k = k'
    · subst hk; simp [List.lookup]
    · have hb : (k == k') = false := by simp [hk]
      simp only [List.lookup, hb, List.map_cons, List.mem_cons, hk, false_or]
      exact lookup_isSome_iff

theorem Snapshot.get?_isSome_iff (s : Snapshot) (k : ObjId) :
    (s.get? k).isSome = true ↔ k ∈ s.keys := by
  rw [Snapshot.get?_eq_lookup]; exact lookup_isSome_iff

theorem Snapshot.get?_eq_none_of_not_mem {s : Snapshot} {k : ObjId} (h : k ∉ s.keys) :
    s.get? k = none := by
  cases hg : s.get? k with
  | none => rfl
  | some o =>
    exact absurd ((s.get?_isSome_iff k).1 (by simp [hg])) h

theorem Snapshot.mem_keys_of_get? {s : Snapshot} {k : ObjId} {o : SemObject} (h : s.get? k = some o) :
    k ∈ s.keys := (s.get?_isSome_iff k).1 (by simp [h])

theorem entries_ext : ∀ {l1 l2 : List (ObjId × SemObject)},
    (l1.map Prod.fst).Pairwise (· < ·) → (l2.map Prod.fst).Pairwise (· < ·) →
    (∀ k, l1.lookup k = l2.lookup k) → l1 = l2 :=
  fun h1 h2 h => OMap.entries_ext h1 h2 h

/-- **Extensionality**: well-formed snapshots with the same lookups are equal. -/
theorem Snapshot.ext_get {a b : Snapshot} (ha : a.WF) (hb : b.WF) (h : ∀ k, a.get? k = b.get? k) :
    a = b := by
  apply Snapshot.ext_entries
  exact entries_ext ha hb (fun k => by rw [← Snapshot.get?_eq_lookup, ← Snapshot.get?_eq_lookup, h k])

/-! ## Changed identities and diffs -/

/-- Identities whose object differs between `a` and `b` (added, removed or replaced). -/
def changedIds (a b : Snapshot) : List ObjId :=
  (a.keys ++ b.keys).eraseDups.filter fun k => decide (a.get? k ≠ b.get? k)

theorem mem_changedIds {a b : Snapshot} {k : ObjId} : k ∈ changedIds a b ↔ a.get? k ≠ b.get? k := by
  unfold changedIds
  rw [List.mem_filter, List.mem_eraseDups, List.mem_append]
  constructor
  · intro h; simpa using h.2
  · intro h
    refine ⟨?_, by simpa using h⟩
    cases ha : a.get? k with
    | some o => exact .inl (Snapshot.mem_keys_of_get? ha)
    | none =>
      cases hb : b.get? k with
      | some o => exact .inr (Snapshot.mem_keys_of_get? hb)
      | none => rw [ha, hb] at h; exact absurd rfl h

/-- Object-level difference report between two snapshots. -/
structure Diff where
  added : List ObjId
  removed : List ObjId
  changed : List ObjId
  deriving Repr, DecidableEq

def diff (a b : Snapshot) : Diff where
  added := b.keys.filter fun k => (a.get? k).isNone
  removed := a.keys.filter fun k => (b.get? k).isNone
  changed := a.keys.filter fun k =>
    match a.get? k, b.get? k with
    | some x, some y => decide (x ≠ y)
    | _, _ => false

/-- `x ≠ y`, decided by pointer equality first: the objects of two revisions are mostly the very same
objects in memory, and comparing two equal trees node by node is the cost of the whole snapshot. -/
def objNe (x y : SemObject) : Bool := !(withPtrEq x y (fun _ => decide (x = y)) (fun h => by simp [h]))

theorem objNe_eq (x y : SemObject) : objNe x y = decide (x ≠ y) := by
  unfold objNe withPtrEq
  by_cases h : x = y <;> simp [h]

/-- `diff`, with the lookups answered by hash indexes of the two snapshots (`Incr.SnapIndex.get?_of`: the
same answers as `Snapshot.get?`, without scanning the list for each key). -/
def diffIdx (a b : Snapshot) : Diff :=
  let ia := Incr.SnapIndex.of a
  let ib := Incr.SnapIndex.of b
  { added := b.keys.filter fun k => (ia[k]?).isNone
    removed := a.keys.filter fun k => (ib[k]?).isNone
    changed := a.keys.filter fun k =>
      match ia[k]?, ib[k]? with
      | some x, some y => objNe x y
      | _, _ => false }

theorem diff_eq_diffIdx (a b : Snapshot) : diff a b = diffIdx a b := by
  simp only [diff, diffIdx, Incr.SnapIndex.get?_of, objNe_eq]

@[csimp] theorem diff_eq_diffIdx' : @diff = @diffIdx := by
  funext a b; exact diff_eq_diffIdx a b

/-- Every changed identity appears in exactly the expected part of the diff. -/
theorem diff_complete {a b : Snapshot} {k : ObjId} (h : k ∈ changedIds a b) :
    k ∈ (diff a b).added ∨ k ∈ (diff a b).removed ∨ k ∈ (diff a b).changed := by
  rw [mem_changedIds] at h
  simp only [diff, List.mem_filter]
  cases ha : a.get? k with
  | none =>
    cases hb : b.get? k with
    | none => rw [ha, hb] at h; exact absurd rfl h
    | some y => exact .inl ⟨Snapshot.mem_keys_of_get? hb, by simp⟩
  | some x =>
    cases hb : b.get? k with
    | none => exact .inr (.inl ⟨Snapshot.mem_keys_of_get? ha, by simp⟩)
    | some y =>
      refine .inr (.inr ⟨Snapshot.mem_keys_of_get? ha, ?_⟩)
      rw [ha, hb] at h
      simp only [decide_eq_true_eq]
      intro hxy; subst hxy; exact h rfl

/-! ### The diff from the touched identities (WG-6473)

When the identities where two snapshots differ are known to lie in a list (the identities a transaction
writes), the diff is found by looking at those identities alone: the cost is the size of the list, not of the
snapshots.  The list is put in identity order first, as the snapshots' own keys are. -/

theorem lookup_isSome_iff' {β : Type} {k : String} : ∀ {l : List (String × β)},
    (l.lookup k).isSome = true ↔ k ∈ l.map Prod.fst
  | [] => by simp [List.lookup]
  | (k', v) :: rest => by
    by_cases hk : k = k'
    · subst hk; simp [List.lookup]
    · have hb : (k == k') = false := by simp [hk]
      simp only [List.lookup, hb, List.map_cons, List.mem_cons, hk, false_or]
      exact lookup_isSome_iff'

/-- The identities of `ids` in identity order, each once. -/
def sortedIds (ids : List ObjId) : List ObjId :=
  (ids.foldl (fun (m : OMap Unit) k => m.insert k ()) OMap.empty).toList.map Prod.fst

theorem foldl_insert_keys : ∀ (ids : List ObjId) (m : OMap Unit) (k : ObjId),
    k ∈ (ids.foldl (fun (m : OMap Unit) k => m.insert k ()) m).toList.map Prod.fst ↔
      k ∈ ids ∨ k ∈ m.toList.map Prod.fst
  | [], m, k => by simp
  | a :: ids, m, k => by
    simp only [List.foldl_cons, List.mem_cons]
    rw [foldl_insert_keys ids (m.insert a ()) k]
    have : k ∈ (m.insert a ()).toList.map Prod.fst ↔ k = a ∨ k ∈ m.toList.map Prod.fst := by
      rw [← lookup_isSome_iff', ← lookup_isSome_iff']
      by_cases hk : k = a
      · subst hk
        have : (m.insert k ()).toList.lookup k = some () := by
          rw [OMap.toList_insert]; exact lookup_insertL_self k () _
        rw [this]; simp
      · have : (m.insert a ()).toList.lookup k = m.toList.lookup k := by
          rw [OMap.toList_insert]; exact lookup_insertL_ne () hk _
        rw [this]; simp [hk]
    rw [this]
    constructor
    · rintro (h | h | h)
      · exact Or.inl (Or.inr h)
      · exact Or.inl (Or.inl h)
      · exact Or.inr h
    · rintro ((h | h) | h)
      · exact Or.inr (Or.inl h)
      · exact Or.inl h
      · exact Or.inr (Or.inr h)

theorem mem_sortedIds {ids : List ObjId} {k : ObjId} : k ∈ sortedIds ids ↔ k ∈ ids := by
  unfold sortedIds
  rw [foldl_insert_keys]
  simp

theorem sortedIds_pairwise (ids : List ObjId) : (sortedIds ids).Pairwise (· < ·) :=
  OMap.sorted _

/-- Two strictly increasing lists with the same members are equal. -/
theorem eq_of_sorted_mem {l1 l2 : List ObjId} (h1 : l1.Pairwise (· < ·)) (h2 : l2.Pairwise (· < ·))
    (h : ∀ x, x ∈ l1 ↔ x ∈ l2) : l1 = l2 := by
  have n1 : l1.Nodup := h1.imp fun hab e => by subst e; exact Std.lt_irrefl hab
  have n2 : l2.Nodup := h2.imp fun hab e => by subst e; exact Std.lt_irrefl hab
  exact List.Perm.eq_of_pairwise (fun a b _ _ hab hba => (Std.lt_irrefl (Std.lt_trans hab hba)).elim)
    h1 h2 ((List.perm_ext_iff_of_nodup n1 n2).2 h)

/-- The diff, from the identities (`ids`) where the snapshots may differ. -/
def diffTouched (a b : Snapshot) (ids : List ObjId) : Diff :=
  let ts := sortedIds ids
  { added := ts.filter fun k => (a.get? k).isNone && (b.get? k).isSome
    removed := ts.filter fun k => (b.get? k).isNone && (a.get? k).isSome
    changed := ts.filter fun k =>
      match a.get? k, b.get? k with
      | some x, some y => decide (x ≠ y)
      | _, _ => false }

theorem keys_pairwise (s : Snapshot) : s.keys.Pairwise (· < ·) := s.wf

/-- **The diff from the touched identities is the diff**, when every difference lies among them. -/
theorem diffTouched_eq {a b : Snapshot} {ids : List ObjId}
    (hcov : ∀ k, a.get? k ≠ b.get? k → k ∈ ids) : diffTouched a b ids = diff a b := by
  have hS := sortedIds_pairwise ids
  unfold diffTouched diff
  simp only [Diff.mk.injEq]
  refine ⟨?_, ?_, ?_⟩
  · apply eq_of_sorted_mem (hS.sublist (List.filter_sublist ..)) ((keys_pairwise b).sublist (List.filter_sublist ..))
    intro k
    simp only [List.mem_filter, mem_sortedIds, Bool.and_eq_true, Option.isNone_iff_eq_none, Option.isSome_iff_ne_none, ne_eq]
    constructor
    · rintro ⟨_, ha, hb⟩
      refine ⟨(b.get?_isSome_iff k).1 ?_, by simpa using ha⟩
      cases hg : b.get? k with
      | none => exact absurd hg hb
      | some o => rfl
    · rintro ⟨hk, ha⟩
      have hb : b.get? k ≠ none := by
        intro hn; have := (b.get?_isSome_iff k).2 hk; simp [hn] at this
      refine ⟨hcov k (by intro h; rw [ha] at h; exact hb h.symm), by simpa using ha, hb⟩
  · apply eq_of_sorted_mem (hS.sublist (List.filter_sublist ..)) ((keys_pairwise a).sublist (List.filter_sublist ..))
    intro k
    simp only [List.mem_filter, mem_sortedIds, Bool.and_eq_true, Option.isNone_iff_eq_none, Option.isSome_iff_ne_none, ne_eq]
    constructor
    · rintro ⟨_, hb, ha⟩
      refine ⟨(a.get?_isSome_iff k).1 ?_, by simpa using hb⟩
      cases hg : a.get? k with
      | none => exact absurd hg ha
      | some o => rfl
    · rintro ⟨hk, hb⟩
      have ha : a.get? k ≠ none := by
        intro hn; have := (a.get?_isSome_iff k).2 hk; simp [hn] at this
      refine ⟨hcov k (by intro h; rw [hb] at h; exact ha h), by simpa using hb, ha⟩
  · apply eq_of_sorted_mem (hS.sublist (List.filter_sublist ..)) ((keys_pairwise a).sublist (List.filter_sublist ..))
    intro k
    simp only [List.mem_filter, mem_sortedIds]
    constructor
    · rintro ⟨_, hp⟩
      refine ⟨?_, hp⟩
      cases hg : a.get? k with
      | none => simp [hg] at hp
      | some o => exact Snapshot.mem_keys_of_get? hg
    · rintro ⟨_, hp⟩
      refine ⟨hcov k ?_, hp⟩
      cases ha : a.get? k <;> cases hb : b.get? k <;> simp_all

/-! ## Snapshots of finite object maps -/

/-- One step of `buildSnap`. -/
def buildStep (f : ObjId → Option SemObject) (acc : Snapshot) (k : ObjId) : Snapshot :=
  match f k with
  | some v => acc.insert k v
  | none => acc

/-- The snapshot holding `f k` for every `k ∈ ks` with `f k ≠ none`. -/
def buildSnap (f : ObjId → Option SemObject) (ks : List ObjId) : Snapshot :=
  ks.foldl (buildStep f) Snapshot.empty

theorem foldl_buildStep_wf (f : ObjId → Option SemObject) :
    ∀ (ks : List ObjId) (acc : Snapshot), acc.WF → (ks.foldl (buildStep f) acc).WF
  | [], _, h => h
  | k :: ks, acc, h => by
    simp only [List.foldl_cons]
    apply foldl_buildStep_wf f ks
    unfold buildStep
    split
    · exact Snapshot.insert_wf h _ _
    · exact h

theorem buildSnap_wf (f : ObjId → Option SemObject) (ks : List ObjId) : (buildSnap f ks).WF :=
  foldl_buildStep_wf f ks _ Snapshot.empty_wf

theorem foldl_buildStep_get (f : ObjId → Option SemObject) (k : ObjId) :
    ∀ (ks : List ObjId) (acc : Snapshot),
      (ks.foldl (buildStep f) acc).get? k = if k ∈ ks ∧ (f k).isSome = true then f k else acc.get? k
  | [], acc => by simp
  | j :: ks, acc => by
    simp only [List.foldl_cons]
    rw [foldl_buildStep_get f k ks]
    by_cases hk : k = j
    · subst hk
      cases hf : f k with
      | none => simp [buildStep, hf]
      | some v => simp [buildStep, hf, Snapshot.get?_insert_self]
    · have hstep : (buildStep f acc j).get? k = acc.get? k := by
        unfold buildStep
        split
        · exact Snapshot.get?_insert_ne _ _ hk
        · rfl
      rw [hstep]
      simp [hk]

theorem buildSnap_get (f : ObjId → Option SemObject) (ks : List ObjId) (k : ObjId) :
    (buildSnap f ks).get? k = if k ∈ ks then f k else none := by
  unfold buildSnap
  rw [foldl_buildStep_get]
  by_cases hk : k ∈ ks
  · cases hf : f k
    · simp [Snapshot.get?_empty]
    · simp [hk]
  · simp [hk, Snapshot.get?_empty]

end Noema
