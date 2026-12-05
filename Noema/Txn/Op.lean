import Noema.Rev.Snap
/-!
# Transaction operations

A transaction edits a snapshot by a list of operations, applied in order:
`put id obj` inserts or replaces the object at logical identity `id`,
`remove id` deletes it.  `diffOps cur tgt` is the operation list that turns
`cur` into `tgt` (`applyOps_diffOps`); rollbacks and merge commits are built
from it.
-/
namespace Noema

inductive Op where
  | put (id : ObjId) (o : SemObject)
  | remove (id : ObjId)
  deriving Repr, DecidableEq, Inhabited

def Op.target : Op → ObjId
  | .put id _ => id
  | .remove id => id

def Op.apply (s : Snapshot) : Op → Snapshot
  | .put id o => s.insert id o
  | .remove id => s.erase id

/-- Apply operations in order. -/
def applyOps (s : Snapshot) (ops : List Op) : Snapshot := ops.foldl Op.apply s

theorem applyOps_nil (s : Snapshot) : applyOps s [] = s := rfl

theorem applyOps_cons (s : Snapshot) (op : Op) (ops : List Op) :
    applyOps s (op :: ops) = applyOps (op.apply s) ops := rfl

theorem applyOps_append (s : Snapshot) (a b : List Op) :
    applyOps s (a ++ b) = applyOps (applyOps s a) b := List.foldl_append

theorem Op.apply_wf {s : Snapshot} (h : s.WF) : ∀ op : Op, (op.apply s).WF
  | .put id o => Snapshot.insert_wf h id o
  | .remove id => Snapshot.erase_wf h id

theorem applyOps_wf : ∀ {s : Snapshot} (ops : List Op), s.WF → (applyOps s ops).WF
  | _, [], h => h
  | _, op :: ops, h => applyOps_wf ops (Op.apply_wf h op)

theorem Op.apply_get_ne (s : Snapshot) {k : ObjId} : ∀ op : Op, op.target ≠ k → (op.apply s).get? k = s.get? k
  | .put _ _, h => Snapshot.get?_insert_ne _ _ (Ne.symm h)
  | .remove _, h => Snapshot.get?_erase_ne _ (Ne.symm h)

/-- Frame: identities no operation targets keep their object. -/
theorem applyOps_get_untouched {k : ObjId} : ∀ (s : Snapshot) (ops : List Op),
    (∀ op ∈ ops, op.target ≠ k) → (applyOps s ops).get? k = s.get? k
  | _, [], _ => rfl
  | s, op :: ops, h => by
    rw [applyOps_cons, applyOps_get_untouched _ ops (fun o ho => h o (List.mem_cons_of_mem _ ho))]
    exact Op.apply_get_ne s op (h op (by simp))

/-! ## Operations from a target snapshot -/

/-- The operation making `cur` agree with `tgt` at `k`, if they differ. -/
def opFor (cur tgt : Snapshot) (k : ObjId) : Option Op :=
  if cur.get? k = tgt.get? k then none
  else some (match tgt.get? k with
    | some v => .put k v
    | none => .remove k)

/-- Operations turning `cur` into `tgt`. -/
def diffOps (cur tgt : Snapshot) : List Op :=
  (cur.keys ++ tgt.keys).eraseDups.filterMap (opFor cur tgt)

theorem opFor_target {cur tgt : Snapshot} {k : ObjId} {op : Op} (h : opFor cur tgt k = some op) :
    op.target = k := by
  unfold opFor at h
  split at h
  · simp at h
  · simp only [Option.some.injEq] at h
    subst h
    split <;> rfl

theorem applyOps_filterMap_opFor (cur tgt : Snapshot) (k : ObjId) :
    ∀ (ks : List ObjId) (acc : Snapshot), acc.WF →
      (applyOps acc (ks.filterMap (opFor cur tgt))).get? k =
        if k ∈ ks ∧ cur.get? k ≠ tgt.get? k then tgt.get? k else acc.get? k
  | [], acc, _ => by simp [applyOps]
  | j :: ks, acc, hacc => by
    rw [List.filterMap_cons]
    cases hop : opFor cur tgt j with
    | none =>
      have hj : cur.get? j = tgt.get? j := by
        unfold opFor at hop; split at hop
        · assumption
        · simp at hop
      simp only
      rw [applyOps_filterMap_opFor cur tgt k ks acc hacc]
      by_cases hk : k = j
      · subst hk; simp [hj]
      · simp [hk]
    | some op =>
      simp only
      rw [applyOps_cons, applyOps_filterMap_opFor cur tgt k ks _ (Op.apply_wf hacc op)]
      have hj : cur.get? j ≠ tgt.get? j := by
        unfold opFor at hop; split at hop
        · simp at hop
        · assumption
      by_cases hk : k = j
      · subst hk
        have happ : (op.apply acc).get? k = tgt.get? k := by
          unfold opFor at hop
          simp only [hj, ↓reduceIte] at hop
          simp only [Option.some.injEq] at hop
          subst hop
          cases ht : tgt.get? k with
          | some v => simp [Op.apply, Snapshot.get?_insert_self]
          | none => simp [Op.apply, Snapshot.get?_erase_self hacc]
        rw [happ]
        simp [hj]
      · rw [Op.apply_get_ne acc op (by rw [opFor_target hop]; exact Ne.symm hk)]
        simp [hk]

/-- `diffOps cur tgt` turns `cur` into exactly `tgt`. -/
theorem applyOps_diffOps {cur tgt : Snapshot} (hc : cur.WF) (ht : tgt.WF) :
    applyOps cur (diffOps cur tgt) = tgt := by
  apply Snapshot.ext_get (applyOps_wf _ hc) ht
  intro k
  unfold diffOps
  rw [applyOps_filterMap_opFor cur tgt k _ cur hc]
  split
  · rfl
  · next h =>
    by_cases hd : cur.get? k = tgt.get? k
    · exact hd
    · exfalso; apply h
      refine ⟨?_, hd⟩
      have := (mem_changedIds (a := cur) (b := tgt) (k := k)).2 hd
      unfold changedIds at this
      exact (List.mem_filter.1 this).1

/-- Every operation of `diffOps cur tgt` targets an identity where they differ. -/
theorem diffOps_target {cur tgt : Snapshot} {op : Op} (h : op ∈ diffOps cur tgt) :
    cur.get? op.target ≠ tgt.get? op.target := by
  unfold diffOps at h
  rw [List.mem_filterMap] at h
  obtain ⟨k, _, hk⟩ := h
  rw [opFor_target hk]
  unfold opFor at hk
  split at hk
  · simp at hk
  · assumption

end Noema
