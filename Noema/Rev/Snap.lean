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
    (s.get? k).isSome = true ↔ k ∈ s.keys := lookup_isSome_iff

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
    (∀ k, l1.lookup k = l2.lookup k) → l1 = l2
  | [], [], _, _, _ => rfl
  | [], (k, v) :: _, _, _, h => by have := h k; simp [List.lookup] at this
  | (k, v) :: _, [], _, _, h => by have := h k; simp [List.lookup] at this
  | (k1, v1) :: r1, (k2, v2) :: r2, h1, h2, h => by
    rw [pairwise_keys_cons] at h1 h2
    have hk : k1 = k2 := by
      rcases Std.lt_trichotomy k1 k2 with hl | he | hg
      · have e := h k1
        have hn : ((k2, v2) :: r2).lookup k1 = none := by
          apply lookup_none_of_lt
          intro p hp
          rcases List.mem_cons.1 hp with hp | hp
          · subst hp; exact hl
          · exact Std.lt_trans hl (h2.1 p hp)
        rw [hn] at e
        simp [List.lookup] at e
      · exact he
      · have e := h k2
        have hn : ((k1, v1) :: r1).lookup k2 = none := by
          apply lookup_none_of_lt
          intro p hp
          rcases List.mem_cons.1 hp with hp | hp
          · subst hp; exact hg
          · exact Std.lt_trans hg (h1.1 p hp)
        rw [hn] at e
        simp [List.lookup] at e
    subst hk
    have hv : v1 = v2 := by have e := h k1; simpa [List.lookup] using e
    subst hv
    have hr : r1 = r2 := by
      apply entries_ext h1.2 h2.2
      intro k
      by_cases hk : k = k1
      · subst hk; rw [lookup_none_of_lt h1.1, lookup_none_of_lt h2.1]
      · have hb : (k == k1) = false := by simp [hk]
        have e := h k
        simpa [List.lookup, hb] using e
    rw [hr]

/-- **Extensionality**: well-formed snapshots with the same lookups are equal. -/
theorem Snapshot.ext_get {a b : Snapshot} (ha : a.WF) (hb : b.WF) (h : ∀ k, a.get? k = b.get? k) :
    a = b := by
  cases a; cases b
  simp only [Snapshot.mk.injEq]
  exact entries_ext ha hb h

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
    · simp [Snapshot.get?, Snapshot.empty]
    · simp [hk]
  · simp [hk, Snapshot.get?, Snapshot.empty]

end Noema
