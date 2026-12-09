import Noema.Persist.Roundtrip
/-!
# Soundness of `decodeStore`

Everything `decodeStore` accepts satisfies the store invariant (`Store.Valid`)
and the persistence invariant (`PersistValid`): the database is never trusted,
so a loaded store is as good as one built by the verified operations.
-/
set_option linter.unusedSimpArgs false

namespace Noema.Persist
open Noema.Canon Noema.Hash

/-- Properties of decoded revisions. -/
def RevOk (objs : List (String × SemObject)) (r : Revision) : Prop :=
  (∀ p ∈ r.parents, p < r.id) ∧ r.snapshot.WF ∧ r.snapId = snapshotId r.snapshot ∧
    ∀ e ∈ r.snapshot.entries, ∃ c, objs.lookup c = some e.2

theorem decodeEntries_spec (objs : List (String × SemObject)) (idx : ObjIdx objs) (rev : Nat) :
    ∀ (es : List EntryRow) (i : Nat) {out : List (ObjId × SemObject)},
      decodeEntries objs idx rev i es = .ok out → ∀ e ∈ out, ∃ c, objs.lookup c = some e.2
  | [], i, out, h => by
    simp [decodeEntries] at h; subst h; simp
  | x :: xs, i, out, h => by
    unfold decodeEntries at h
    split at h
    · contradiction
    · split at h
      · contradiction
      · next o ho =>
        cases hr : decodeEntries objs idx rev (i + 1) xs with
        | error e => simp [hr, bind, Except.bind] at h
        | ok rest =>
          simp [hr, bind, Except.bind, pure, Except.pure] at h
          subst h
          intro e he
          rcases List.mem_cons.1 he with rfl | he
          · exact ⟨x.contentId, by rw [← idx.get_eq]; exact ho⟩
          · exact decodeEntries_spec objs idx rev xs (i + 1) hr e he

theorem decodeRev_spec {objs : List (String × SemObject)} {hobjs : ∀ x ∈ objs, (contentIdOf x.2).hex = x.1} {idx : ObjIdx objs} {i : Nat} {row : RevRow} {es : List EntryRow}
    {r : Revision} (h : decodeRev objs hobjs idx i row es = .ok r) : r.id = i ∧ RevOk objs r := by
  unfold decodeRev at h
  split at h
  · contradiction
  split at h
  · contradiction
  split at h
  · contradiction
  split at h
  · contradiction
  split at h
  · contradiction
  next hbp =>
  split at h
  · contradiction
  split at h
  · contradiction
  split at h
  · contradiction
  split at h
  · contradiction
  · next entries hE =>
    dsimp only at h
    split at h
    · next hw =>
      split at h
      · next hs =>
        simp only [pure, Except.pure, Except.ok.injEq] at h
        subst h
        have hent : (Snapshot.ofList entries).entries = entries := Snapshot.ofList_entries hw
        refine ⟨rfl, ?_, Snapshot.wf _, ?_, fun e he => decodeEntries_spec objs idx i es 0 hE e
          (by have he' : e ∈ (Snapshot.ofList entries).entries := he
              rwa [hent] at he')⟩
        · intro p hp
          have := List.find?_eq_none.1 hbp p hp
          simpa using this
        · show (⟨row.snapshotId⟩ : ContentId) = snapshotId (Snapshot.ofList entries)
          rw [← snapshotIdOfCids_eq, hent, ← decodeEntries_cids idx hobjs i es 0 hE]
          cases hh : snapshotIdOfCids (List.map Prod.fst entries) (cidsOfRows es)
          simp only [hh] at hs
          simp [hs]
      · contradiction
    · contradiction

theorem decodeRevs_spec (objs : List (String × SemObject)) (hobjs : ∀ x ∈ objs, (contentIdOf x.2).hex = x.1)
    (idx : ObjIdx objs) :
    ∀ (rows : List RevRow) (i : Nat) (es : List EntryRow) {rs : List Revision} {left : List EntryRow},
      decodeRevs objs hobjs idx i rows es = .ok (rs, left) →
      rs.map (·.id) = List.range' i rs.length ∧ ∀ r ∈ rs, RevOk objs r
  | [], i, es, rs, left, h => by
    simp [decodeRevs] at h
    obtain ⟨rfl, rfl⟩ := h
    simp
  | row :: rows, i, es, rs, left, h => by
    unfold decodeRevs at h
    cases hr : decodeRev objs hobjs idx i row (es.takeWhile fun e => e.rev == i) with
    | error e => simp [hr, bind, Except.bind] at h
    | ok r =>
      cases hs : decodeRevs objs hobjs idx (i + 1) rows (es.dropWhile fun e => e.rev == i) with
      | error e => simp [hr, hs, bind, Except.bind] at h
      | ok p =>
        obtain ⟨rs', left'⟩ := p
        simp [hr, hs, bind, Except.bind, pure, Except.pure] at h
        obtain ⟨rfl, rfl⟩ := h
        obtain ⟨hid, hok⟩ := decodeRev_spec hr
        obtain ⟨ih1, ih2⟩ := decodeRevs_spec objs hobjs idx rows (i + 1) _ hs
        refine ⟨?_, ?_⟩
        · simp [List.range'_succ, hid, ih1]
        · intro x hx
          rcases List.mem_cons.1 hx with rfl | hx
          · exact hok
          · exact ih2 x hx

theorem decodeBranches_spec (n : Nat) :
    ∀ (bs : List BranchRow) (i : Nat) {out : List (String × RevId)},
      decodeBranches n i bs = .ok out → (out.map Prod.fst).Nodup ∧ ∀ x ∈ out, x.2 < n
  | [], i, out, h => by
    simp [decodeBranches] at h; subst h; simp
  | b :: bs, i, out, h => by
    unfold decodeBranches at h
    split at h
    · contradiction
    split at h
    · contradiction
    next _ hge =>
    cases hr : decodeBranches n (i + 1) bs with
    | error e => simp [hr, bind, Except.bind] at h
    | ok rest =>
      simp only [hr, bind, Except.bind] at h
      split at h
      · contradiction
      · next hany =>
        simp only [pure, Except.pure, Except.ok.injEq] at h
        subst h
        obtain ⟨ih1, ih2⟩ := decodeBranches_spec n bs (i + 1) hr
        refine ⟨?_, ?_⟩
        · rw [List.map_cons, List.nodup_cons]
          refine ⟨?_, ih1⟩
          intro hm
          apply hany
          rw [List.mem_map] at hm
          obtain ⟨x, hx, hxe⟩ := hm
          simp only [List.any_eq_true]
          exact ⟨x, hx, by simpa using hxe⟩
        · intro x hx
          rcases List.mem_cons.1 hx with rfl | hx
          · simpa using hge
          · exact ih2 x hx

/-- The pieces of a successful decode. -/
theorem decodeStore_spec {r : Rows} {s : Store} (h : decodeStore r = .ok s) :
    ∃ objs, ∃ hobjs : (∀ x ∈ objs, (contentIdOf x.2).hex = x.1), ∃ revs brs props,
      decodeObjects r.objects = .ok objs ∧ decodeRevs objs hobjs (ObjIdx.build objs) 0 r.revisions r.entries = .ok (revs, []) ∧
      decodeBranches revs.length 0 r.branches = .ok brs ∧ decodeProposals 0 r.proposals = .ok props ∧
      s = { revs := revs, branches := brs, proposals := props, nextProposal := r.nextProposal,
            clock := r.clock } := by
  unfold decodeStore at h
  by_cases hv : r.version = currentVersion
  case neg => simp [hv, bind, Except.bind] at h
  simp only [hv, ne_eq, not_true_eq_false, ↓reduceIte, bind, Except.bind, pure, Except.pure] at h
  split at h
  · contradiction
  next objs hobj =>
  cases hrv : decodeRevs objs (objs_hex hobj) (ObjIdx.build objs) 0 r.revisions r.entries with
  | error e => simp [hobj, hrv, bind, Except.bind] at h
  | ok p =>
  obtain ⟨revs, left⟩ := p
  by_cases hl : left = []
  · subst hl
    cases hbr : decodeBranches revs.length 0 r.branches with
    | error e => simp [hobj, hrv, hbr, bind, Except.bind] at h
    | ok brs =>
    cases hpr : decodeProposals 0 r.proposals with
    | error e => simp [hobj, hrv, hbr, hpr, bind, Except.bind] at h
    | ok props =>
    simp only [hobj, hrv, hbr, hpr, bind, Except.bind, pure, Except.pure, ne_eq, not_true_eq_false,
      ↓reduceIte] at h
    refine ⟨objs, objs_hex hobj, revs, brs, props, hobj, hrv, hbr, rfl, ?_⟩
    revert h
    split <;> try (intro h; contradiction)
    split <;> try (intro h; contradiction)
    split <;> try (intro h; contradiction)
    split <;> try (intro h; contradiction)
    split <;> try (intro h; contradiction)
    intro h
    simp only [Except.ok.injEq] at h
    exact h.symm
  · simp [hobj, hrv, hl, bind, Except.bind] at h

/-- Anything `decodeStore` accepts satisfies the persistence invariant. -/
theorem decodeStore_persistValid {r : Rows} {s : Store} (h : decodeStore r = .ok s) : PersistValid s := by
  obtain ⟨objs, hhex, revs, brs, props, hobj, hrv, hbr, _, rfl⟩ := decodeStore_spec h
  obtain ⟨hids, hok⟩ := decodeRevs_spec objs hhex (ObjIdx.build objs) _ _ _ hrv
  obtain ⟨hnd, hlt⟩ := decodeBranches_spec _ _ _ hbr
  have hgetRev : ∀ i x, (Store.mk revs brs props r.nextProposal r.clock).getRev i = some x →
      x ∈ revs ∧ x.id = i := by
    intro i x hx
    simp only [Store.getRev] at hx
    obtain ⟨hi, rfl⟩ := List.getElem?_eq_some_iff.1 hx
    refine ⟨List.getElem_mem hi, ?_⟩
    have := congrArg (fun l => l[i]?) hids
    simp [List.getElem?_range', hi] at this
    simpa using this
  refine ⟨⟨?_, ?_, ?_, ?_⟩, ?_, hnd, ?_⟩
  · intro i x hx; exact (hgetRev i x hx).2
  · intro i x hx p hp
    obtain ⟨hm, hid⟩ := hgetRev i x hx
    have := (hok x hm).1 p hp
    rw [← hid]; exact this
  · intro i x hx
    exact (hok x (hgetRev i x hx).1).2.1
  · intro b i hb
    have := lookup_mem hb
    exact hlt (b, i) this
  · intro x hx; exact (hok x hx).2.2.1
  · intro o₁ h₁ o₂ h₂ he
    simp only [allObjs, List.mem_flatMap, List.mem_map] at h₁ h₂
    obtain ⟨x₁, hx₁, e₁, he₁, rfl⟩ := h₁
    obtain ⟨x₂, hx₂, e₂, he₂, rfl⟩ := h₂
    obtain ⟨c₁, hc₁⟩ := (hok x₁ hx₁).2.2.2 e₁ he₁
    obtain ⟨c₂, hc₂⟩ := (hok x₂ hx₂).2.2.2 e₂ he₂
    have k₁ := hhex (c₁, e₁.2) (lookup_mem hc₁)
    have k₂ := hhex (c₂, e₂.2) (lookup_mem hc₂)
    simp only at k₁ k₂
    have : c₁ = c₂ := by rw [← k₁, ← k₂]; exact he
    subst this
    rw [hc₁] at hc₂
    exact Option.some.inj hc₂

/-- **Soundness**: every store `decodeStore` accepts satisfies `Store.Valid`. -/
theorem decodeStore_valid {r : Rows} {s : Store} (h : decodeStore r = .ok s) : s.Valid :=
  (decodeStore_persistValid h).base

end Noema.Persist
