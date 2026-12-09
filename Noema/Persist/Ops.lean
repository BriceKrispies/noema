import Noema.Persist.Sound
/-!
# Maintenance operations on the row model

* garbage collection of unreferenced objects (`gc`) and its safety;
* the persistence invariant is preserved by the store's write operations;
* backup/restore equivalence through the single-file form (`exportBytes`);
* schema migration (`migrate`): version 1 had no `deployments` table, version 2
  adds it; the migration changes only the version, and a migrated database
  decodes exactly like the version-2 image of the same store.
-/
set_option linter.unusedSimpArgs false

namespace Noema.Persist
open Noema.Canon Noema.Hash

/-! ## Incremental commit -/

/-- Writing only the delta of a commit and reading the database back yields the new store. -/
theorem decodeStore_merge_commit {s s' : Store} {new : List Revision} (h : s'.revs = s.revs ++ new)
    (hv : PersistValid s') :
    decodeStore ((encodeStore s).merge (rowsForCommit s s')) = .ok s' := by
  rw [merge_rowsForCommit h]
  exact decodeStore_encodeStore hv

/-! ## Garbage collection -/

/-- Content ids referenced by some revision's entries. -/
def reachableObjects (r : Rows) : List String := r.entries.map (·.contentId)

/-- Remove object rows no revision references. -/
def gc (r : Rows) : Rows :=
  { r with objects := r.objects.filter fun o => (reachableObjects r).contains o.contentId }

theorem mem_entryRowsFrom_contentId (rev : Nat) :
    ∀ (es : List (ObjId × SemObject)) (i : Nat) (e : ObjId × SemObject), e ∈ es →
      (contentIdOf e.2).hex ∈ (entryRowsFrom rev i es).map (·.contentId)
  | [], _, _, h => by simp at h
  | x :: xs, i, e, h => by
    simp only [entryRowsFrom, List.map_cons, List.mem_cons]
    rcases List.mem_cons.1 h with rfl | h
    · exact Or.inl rfl
    · exact Or.inr (mem_entryRowsFrom_contentId rev xs (i + 1) e h)

/-- Every object row of a store image is referenced: collecting changes nothing. -/
theorem gc_encodeStore (s : Store) : gc (encodeStore s) = encodeStore s := by
  unfold gc
  congr 1
  apply List.filter_eq_self.2
  intro row hrow
  obtain ⟨o, ho, rfl⟩ := mem_objectRows hrow
  simp only [allObjs, List.mem_flatMap, List.mem_map] at ho
  obtain ⟨rev, hr, e, he, rfl⟩ := ho
  simp only [reachableObjects, encodeStore, objRow, List.contains_iff_mem, decide_eq_true_eq]
  simp only [List.map_flatMap, List.mem_flatMap]
  refine ⟨rev, hr, ?_⟩
  rw [entryRows_eq]
  exact mem_entryRowsFrom_contentId rev.id rev.snapshot.entries 0 e he

/-- **GC safety**: collecting the garbage of a valid store's image loses nothing. -/
theorem decodeStore_gc_encodeStore {s : Store} (h : PersistValid s) :
    decodeStore (gc (encodeStore s)) = .ok s := by
  rw [gc_encodeStore]; exact decodeStore_encodeStore h

theorem gc_idempotent (r : Rows) : gc (gc r) = gc r := by
  unfold gc reachableObjects
  simp only
  congr 1
  rw [List.filter_filter]
  apply List.filter_congr
  intro x _
  simp

/-! ## The invariant is preserved by the store's operations -/

theorem initial_persistValid : PersistValid Store.initial where
  base := Store.initial_valid
  snapIds r hr := by
    simp only [Store.initial, List.mem_singleton] at hr
    subst hr; rfl
  branchesNodup := by simp [Store.initial]
  collisionFree o₁ h₁ := by
    simp [allObjs, Store.initial, Store.rev0, Revision.snapshot] at h₁

theorem nodup_setBranch {bs : List (String × RevId)} (h : (bs.map Prod.fst).Nodup) (b : String) (i : RevId) :
    ((Store.setBranch bs b i).map Prod.fst).Nodup := by
  unfold Store.setBranch
  rw [List.map_cons, List.nodup_cons]
  refine ⟨?_, ?_⟩
  · intro hm
    rw [List.mem_map] at hm
    obtain ⟨x, hx, hxe⟩ := hm
    have := (List.mem_filter.1 hx).2
    simp [hxe] at this
  · exact List.Nodup.sublist (List.Sublist.map _ (List.filter_sublist)) h

theorem createBranch_persistValid {s s' : Store} (hv : PersistValid s) {name : String} {src : RevId}
    (h : s.createBranch name src = .ok s') : PersistValid s' := by
  have hr := Store.createBranch_revs h
  have hb : s'.branches = Store.setBranch s.branches name src := by
    unfold Store.createBranch at h
    split at h
    · simp at h
    · split at h
      · simp only [Except.ok.injEq] at h; subst h; rfl
      · simp at h
  refine ⟨Store.createBranch_valid hv.base h, ?_, ?_, ?_⟩
  · intro r hrm; rw [hr] at hrm; exact hv.snapIds r hrm
  · rw [hb]; exact nodup_setBranch hv.branchesNodup _ _
  · have : allObjs s' = allObjs s := by simp [allObjs, hr]
    unfold CollisionFree; rw [this]; exact hv.collisionFree

/-- A commit keeps the invariant provided its new objects do not collide with existing ones. -/
theorem commitRev_persistValid {s : Store} (hv : PersistValid s) (b : String) (ps : List RevId)
    {snap : Snapshot} (hw : snap.WF) (au msg : String) (tm : Nat) (sm : List (PropId × VStatus))
    (hcol : ∀ o₁ ∈ allObjs s ++ snap.entries.map Prod.snd, ∀ o₂ ∈ allObjs s ++ snap.entries.map Prod.snd,
      (contentIdOf o₁).hex = (contentIdOf o₂).hex → o₁ = o₂) :
    PersistValid (s.commitRev b ps snap au msg tm sm).1 := by
  refine ⟨Store.commitRev_valid hv.base b ps hw au msg tm sm, ?_, ?_, ?_⟩
  · intro r hrm
    simp only [Store.commitRev, List.mem_append, List.mem_singleton] at hrm
    rcases hrm with hrm | rfl
    · exact hv.snapIds r hrm
    · exact Store.newRev_snapId ..
  · simp only [Store.commitRev]
    exact nodup_setBranch hv.branchesNodup _ _
  · have : allObjs (s.commitRev b ps snap au msg tm sm).1 = allObjs s ++ snap.entries.map Prod.snd := by
      simp [allObjs, Store.commitRev, Store.newRev, Revision.snapshot]
    unfold CollisionFree; rw [this]; exact hcol

/-! ## Backup and restore -/

/-- Backup then restore through the single-file form returns the same image, which decodes to the same store. -/
theorem backup_restore {s : Store} (h : PersistValid s) :
    ∃ r, importBytes (exportBytes (encodeStore s)) = some r ∧ decodeStore r = .ok s :=
  ⟨encodeStore s, importBytes_exportBytes _, decodeStore_encodeStore h⟩

/-! ## Schema migration -/

/-- The version-1 image of a store: identical, but without a `deployments` table. -/
def encodeStoreV1 (s : Store) : Rows := { encodeStore s with version := 1 }

/-- Version 1 to 2: add the (empty) `deployments` table and bump the version. -/
def migrateV1toV2 (r : Rows) : Except PersistError Rows :=
  if r.version ≠ 1 then .error (.migration "not a version 1 image")
  else if r.deployments ≠ [] then .error (.migration "version 1 image has deployment rows")
  else .ok { r with version := 2 }

/-- Bring any known image to the current version. -/
def migrate (r : Rows) : Except PersistError Rows :=
  if r.version = currentVersion then .ok r
  else if r.version = 1 then migrateV1toV2 r
  else .error (.schemaVersion r.version)

theorem migrate_current {r : Rows} (h : r.version = currentVersion) : migrate r = .ok r := by
  simp [migrate, h]

theorem migrateV1toV2_ok {r : Rows} (h1 : r.version = 1) (h2 : r.deployments = []) :
    migrateV1toV2 r = .ok { r with version := 2 } := by
  simp [migrateV1toV2, h1, h2]

theorem migrate_v1 {r : Rows} (h1 : r.version = 1) (h2 : r.deployments = []) :
    migrate r = .ok { r with version := 2 } := by
  have : r.version ≠ currentVersion := by simp [currentVersion, h1]
  have hne : (r.version = currentVersion) = False := eq_false this
  have hone : (r.version = 1) = True := eq_true h1
  simp only [migrate, hne, hone, ite_false, ite_true]
  exact migrateV1toV2_ok h1 h2

theorem migrate_encodeStoreV1 (s : Store) : migrate (encodeStoreV1 s) = .ok (encodeStore s) := by
  have := migrate_v1 (r := encodeStoreV1 s) rfl rfl
  rw [this]
  rfl

/-- Version-1 images are refused until migrated. -/
theorem decodeStore_v1_refused (s : Store) : decodeStore (encodeStoreV1 s) = .error (.schemaVersion 1) := by
  simp [decodeStore, encodeStoreV1, currentVersion, bind, Except.bind]

/-- **Migration correctness**: a version-1 image of a valid store, once migrated, decodes to that store;
that is, to what its version-2 encoding decodes to. -/
theorem decodeStore_migrate_v1 {s : Store} (h : PersistValid s) :
    (migrate (encodeStoreV1 s)).bind decodeStore = .ok s := by
  rw [migrate_encodeStoreV1]
  exact decodeStore_encodeStore h

/-- Migration never changes anything but the version: the migrated image decodes iff the same data with version 2 does. -/
theorem decodeStore_migrate {r r' : Rows} (h1 : r.version = 1) (h2 : r.deployments = [])
    (hm : migrate r = .ok r') : decodeStore r' = decodeStore { r with version := currentVersion } := by
  rw [migrate_v1 h1 h2] at hm
  simp only [Except.ok.injEq] at hm
  subst hm
  rfl

end Noema.Persist
