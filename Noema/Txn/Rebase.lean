import Noema.Txn.Pipeline
/-!
# Rebasing transactions

A transaction prepared on an old base can be re-targeted to the current branch
head when none of the identities it writes changed between its base and the
head.  The rebased transaction has the same operations; it is still validated,
analysed and verified afresh by `commit` against the new base.
-/
namespace Noema
namespace Txn

open Store

/-- Identities written by `t` that changed between snapshots `b` and `h`. -/
def rebaseClash (b h : Snapshot) (t : Txn) : List ObjId :=
  t.touched.filter fun id => (changedIds b h).contains id

def rebase (s : Store) (t : Txn) : Except Rejection Txn :=
  match s.head t.branch with
  | none => .error (.noBranch t.branch)
  | some h =>
    if t.base = h then .ok t
    else
      match s.getRev t.base, s.getRev h with
      | some b, some hr =>
        if (rebaseClash b.snapshot hr.snapshot t).isEmpty then .ok { t with base := h }
        else .error (.rebaseConflict (rebaseClash b.snapshot hr.snapshot t))
      | none, _ => .error (.noRevision t.base)
      | _, none => .error (.noRevision h)

variable {s : Store} {t t' : Txn}

/-- A rebased transaction differs from the original only in its base: same
operations, branch, evidence and declarations. -/
theorem rebase_ops (h : rebase s t = .ok t') : t' = { t with base := t'.base } ∧ t'.ops = t.ops := by
  unfold rebase at h
  split at h
  · simp at h
  · split at h
    · simp only [Except.ok.injEq] at h; subst h; exact ⟨rfl, rfl⟩
    · split at h
      · split at h
        · simp only [Except.ok.injEq] at h; subst h; exact ⟨rfl, rfl⟩
        · simp at h
      · simp at h
      · simp at h

/-- The rebased base is the current branch head. -/
theorem rebase_head (h : rebase s t = .ok t') : s.head t.branch = some t'.base := by
  unfold rebase at h
  split at h
  · simp at h
  · next hd hh =>
    split at h
    · next hb => simp only [Except.ok.injEq] at h; subst h; rw [hb]; exact hh
    · split at h
      · split at h
        · simp only [Except.ok.injEq] at h; subst h; exact hh
        · simp at h
      · simp at h
      · simp at h

/-- **Disjointness**: no identity the transaction writes changed between its
original base and the new base. -/
theorem rebase_disjoint (h : rebase s t = .ok t') {b hr : Revision} (hb : s.getRev t.base = some b)
    (hh : s.getRev t'.base = some hr) : ∀ id ∈ t.touched, id ∉ changedIds b.snapshot hr.snapshot := by
  intro id hid hmem
  unfold rebase at h
  split at h
  · simp at h
  · split at h
    · simp only [Except.ok.injEq] at h; subst h
      rw [hb] at hh; cases hh
      exact (mem_changedIds.1 hmem) rfl
    · split at h
      · next b' hr' hb' hh' =>
        split at h
        · next hcl =>
          simp only [Except.ok.injEq] at h; subst h
          rw [hb] at hb'; cases hb'
          simp only at hh
          rw [hh] at hh'; cases hh'
          have : id ∈ rebaseClash b.snapshot hr.snapshot t :=
            List.mem_filter.2 ⟨hid, by simpa using hmem⟩
          rw [List.isEmpty_iff] at hcl
          rw [hcl] at this; simp at this
        · simp at h
      · simp at h
      · simp at h

end Txn
end Noema
