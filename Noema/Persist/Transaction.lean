import Noema.Persist.Ops
import Noema.Txn.Pipeline

/-!
# Accepted transactions at the persistence boundary

The row image is the logical image after entry edits have been expanded.
An application-level rollback is a fresh revision. A failed SQL transaction
instead discards staged writes, subject to the storage engine's guarantees.
-/
namespace Noema.Persist

open Noema.Txn

variable {V : Verifier} {P : CommitPolicy} {approvals : List String}
  {s s' : Store} {t : Txn} {id : RevId}

/-- A successful transaction adds exactly one revision and preserves the
full prefix used by the shell's append check. -/
theorem txn_append (hc : commitWith V P approvals s t = .ok (s', id)) :
    ∃ r, s'.revs = s.revs ++ [r] ∧ id = s.revs.length ∧ s'.getRev id = some r := by
  obtain ⟨_, _, _, _, _, eq⟩ := commitWith_ok hc
  have hs := congrArg Prod.fst eq
  have hi := congrArg Prod.snd eq
  change s' = _ at hs
  change id = _ at hi
  rw [hs, hi]
  refine ⟨_, rfl, rfl, ?_⟩
  simp [Store.getRev, Store.commitRev]

/-- The collision check only concerns the actual accepted store. A complete
decode of the logical delta applied to the base yields that exact store. -/
theorem txn_image (hv : PersistValid s) (hc : commitWith V P approvals s t = .ok (s', id))
    (free : CollisionFree s') :
    PersistValid s' ∧ decodeStore ((encodeStore s).merge (rowsForCommit s s')) = .ok s' := by
  have valid : PersistValid s' := by
    obtain ⟨br, _, _, _, _, eq⟩ := commitWith_ok hc
    have hs := congrArg Prod.fst eq
    change s' = _ at hs
    rw [hs] at free ⊢
    apply commitRev_persistValid hv _ _ (Snapshot.wf _) _ _ _ _
    simpa only [CollisionFree, allObjs, Store.commitRev, List.flatMap_append, List.flatMap_cons,
      List.flatMap_nil, List.append_nil, Store.newRev, Revision.snapshot, Thunk.get, Thunk.pure] using free
  obtain ⟨r, h, _⟩ := txn_append hc
  exact ⟨valid, decodeStore_merge_commit h valid⟩

/-- Restoring an existing snapshot cannot introduce a new content collision.
Reading the merged row image recovers a new head with the target's snapshot,
while the previous revisions remain available. -/
theorem rollback_image {b : String} {target : RevId} {author role : String} {time : Nat}
    (hv : PersistValid s) (ht : rollbackTxn s b target author role time = .ok t)
    (hc : commit V P s t = .ok (s', id)) :
    PersistValid s' ∧ decodeStore ((encodeStore s).merge (rowsForCommit s s')) = .ok s' ∧
    ∃ r tr, s'.revs = s.revs ++ [r] ∧ s.getRev target = some tr ∧ r.snapshot = tr.snapshot ∧
      id = s.revs.length ∧ s'.head b = some id := by
  obtain ⟨r, tr, hr, htr, heq, hi⟩ := rollback_snapshot hv.base ht hc
  obtain ⟨r', hrev, _, hr'⟩ := txn_append hc
  rw [hr] at hr'
  cases hr'
  have subset : ∀ o ∈ allObjs s', o ∈ allObjs s := by
    intro o ho
    simp only [allObjs, hrev, List.flatMap_append, List.mem_append,
      List.flatMap_cons, List.flatMap_nil, List.append_nil, heq] at ho
    rcases ho with ho | ho
    · exact ho
    · exact List.mem_flatMap.mpr ⟨tr, List.mem_of_getElem? htr, ho⟩
  have free : CollisionFree s' := fun a ha b hb =>
    hv.collisionFree a (subset a ha) b (subset b hb)
  obtain ⟨valid, image⟩ := txn_image hv hc free
  have branch : t.branch = b := by
    unfold rollbackTxn at ht
    split at ht
    · contradiction
    split at ht <;> cases ht
    rfl
  obtain ⟨_, _, _, _, _, head⟩ := commit_atomic hc
  exact ⟨valid, image, r, tr, hrev, htr, heq, hi, branch ▸ head⟩

/-- The accepted rollback premises have a witness. On the initial store,
restoring the initial snapshot is still an append at a fresh revision. -/
theorem initial_rollback (verifier : Verifier) :
    ∃ t s' id, rollbackTxn Store.initial Store.mainBranch 0 "operator" "reader" 0 = .ok t ∧
      commit verifier { roles := [] } Store.initial t = .ok (s', id) := by
  let t : Txn :=
    { branch := Store.mainBranch, base := 0, ops := [], author := "operator",
      role := "reader", message := "rollback to revision 0" }
  have ht : rollbackTxn Store.initial Store.mainBranch 0 "operator" "reader" 0 = .ok t := by
    rfl
  have ok : (commit verifier { roles := [] } Store.initial t).toOption.isSome = true := by
    rfl
  cases hc : commit verifier { roles := [] } Store.initial t with
  | ok x => exact ⟨t, x.1, x.2, ht, hc⟩
  | error e => rw [hc] at ok; contradiction

end Noema.Persist
