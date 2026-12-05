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

theorem mapME_mem {α β ε : Type} {f : α → Except ε β} :
    ∀ {l : List α} {m : List β}, mapME f l = .ok m → ∀ y ∈ m, ∃ x ∈ l, f x = .ok y
  | [], m, h, y, hy => by
    simp [mapME] at h; subst h; simp at hy
  | a :: as, m, h, y, hy => by
    simp only [mapME] at h
    cases hb : f a with
    | error e => simp [hb, bind, Except.bind] at h
    | ok b =>
      cases hs : mapME f as with
      | error e => simp [hb, hs, bind, Except.bind] at h
      | ok bs =>
        simp [hb, hs, bind, Except.bind, pure, Except.pure] at h
        subst h
        rcases List.mem_cons.1 hy with rfl | hy
        · exact ⟨a, List.mem_cons_self .., hb⟩
        · obtain ⟨x, hx, hfx⟩ := mapME_mem hs y hy
          exact ⟨x, List.mem_cons_of_mem _ hx, hfx⟩

theorem decObjRowE_ok {r : ObjRow} {c : String} {o : SemObject} (h : decObjRowE r = .ok (c, o)) :
    (contentIdOf o).hex = c := by
  unfold decObjRowE at h
  split at h <;> try contradiction
  split at h <;> try contradiction
  split at h <;> try contradiction
  split at h <;> try contradiction
  split at h <;> try contradiction
  simp only [Except.ok.injEq, Prod.mk.injEq] at h
  obtain ⟨rfl, rfl⟩ := h
  simp_all

theorem lookup_mem {β : Type} {k : String} {v : β} :
    ∀ {l : List (String × β)}, l.lookup k = some v → (k, v) ∈ l
  | [], h => by simp [List.lookup] at h
  | (k', v') :: rest, h => by
    simp only [List.lookup] at h
    split at h
    · next hk =>
      simp at hk h; subst hk; subst h; simp
    · exact List.mem_cons_of_mem _ (lookup_mem h)

/-- Properties of decoded revisions. -/
def RevOk (objs : List (String × SemObject)) (r : Revision) : Prop :=
  (∀ p ∈ r.parents, p < r.id) ∧ r.snapshot.WF ∧ r.snapId = snapshotId r.snapshot ∧
    ∀ e ∈ r.snapshot.entries, ∃ c, objs.lookup c = some e.2

theorem decodeEntries_spec (objs : List (String × SemObject)) (rev : Nat) :
    ∀ (es : List EntryRow) (i : Nat) {out : List (ObjId × SemObject)},
      decodeEntries objs rev i es = .ok out → ∀ e ∈ out, ∃ c, objs.lookup c = some e.2
  | [], i, out, h => by
    simp [decodeEntries] at h; subst h; simp
  | x :: xs, i, out, h => by
    unfold decodeEntries at h
    split at h
    · contradiction
    · split at h
      · contradiction
      · next o ho =>
        cases hr : decodeEntries objs rev (i + 1) xs with
        | error e => simp [hr, bind, Except.bind] at h
        | ok rest =>
          simp [hr, bind, Except.bind, pure, Except.pure] at h
          subst h
          intro e he
          rcases List.mem_cons.1 he with rfl | he
          · exact ⟨x.contentId, ho⟩
          · exact decodeEntries_spec objs rev xs (i + 1) hr e he

theorem decodeRev_spec {objs : List (String × SemObject)} {i : Nat} {row : RevRow} {es : List EntryRow}
    {r : Revision} (h : decodeRev objs i row es = .ok r) : r.id = i ∧ RevOk objs r := by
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
  cases hE : decodeEntries objs i 0 es with
  | error e => simp [hE, bind, Except.bind] at h
  | ok entries =>
    simp only [hE, bind, Except.bind] at h
    split at h
    · next hw =>
      split at h
      · next hs =>
        simp only [pure, Except.pure, Except.ok.injEq] at h
        subst h
        refine ⟨rfl, ?_, hw, ?_, decodeEntries_spec objs i es 0 hE⟩
        · intro p hp
          have := List.find?_eq_none.1 hbp p hp
          simpa using this
        · show (⟨row.snapshotId⟩ : ContentId) = snapshotId ⟨entries⟩
          cases hh : snapshotId ⟨entries⟩
          simp only [hh] at hs
          simp [hs]
      · contradiction
    · contradiction

theorem decodeRevs_spec (objs : List (String × SemObject)) :
    ∀ (rows : List RevRow) (i : Nat) (es : List EntryRow) {rs : List Revision} {left : List EntryRow},
      decodeRevs objs i rows es = .ok (rs, left) →
      rs.map (·.id) = List.range' i rs.length ∧ ∀ r ∈ rs, RevOk objs r
  | [], i, es, rs, left, h => by
    simp [decodeRevs] at h
    obtain ⟨rfl, rfl⟩ := h
    simp
  | row :: rows, i, es, rs, left, h => by
    unfold decodeRevs at h
    cases hr : decodeRev objs i row (es.takeWhile fun e => e.rev == i) with
    | error e => simp [hr, bind, Except.bind] at h
    | ok r =>
      cases hs : decodeRevs objs (i + 1) rows (es.dropWhile fun e => e.rev == i) with
      | error e => simp [hr, hs, bind, Except.bind] at h
      | ok p =>
        obtain ⟨rs', left'⟩ := p
        simp [hr, hs, bind, Except.bind, pure, Except.pure] at h
        obtain ⟨rfl, rfl⟩ := h
        obtain ⟨hid, hok⟩ := decodeRev_spec hr
        obtain ⟨ih1, ih2⟩ := decodeRevs_spec objs rows (i + 1) _ hs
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
    ∃ objs revs brs props,
      decodeObjects r.objects = .ok objs ∧ decodeRevs objs 0 r.revisions r.entries = .ok (revs, []) ∧
      decodeBranches revs.length 0 r.branches = .ok brs ∧ decodeProposals 0 r.proposals = .ok props ∧
      s = { revs := revs, branches := brs, proposals := props, nextProposal := r.nextProposal,
            clock := r.clock } := by
  unfold decodeStore at h
  split at h
  · simp [bind, Except.bind] at h
  cases hobj : decodeObjects r.objects with
  | error e => simp [hobj, bind, Except.bind] at h
  | ok objs =>
  cases hrv : decodeRevs objs 0 r.revisions r.entries with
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
    refine ⟨objs, revs, brs, props, rfl, hrv, hbr, rfl, ?_⟩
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

theorem objs_hex {rows : List ObjRow} {objs : List (String × SemObject)}
    (h : decodeObjects rows = .ok objs) : ∀ x ∈ objs, (contentIdOf x.2).hex = x.1 := by
  unfold decodeObjects at h
  cases hm : mapME decObjRowE rows with
  | error e => simp [hm, bind, Except.bind] at h
  | ok m =>
    simp only [hm, bind, Except.bind] at h
    split at h
    · contradiction
    · simp only [pure, Except.pure, Except.ok.injEq] at h
      subst h
      intro x hx
      obtain ⟨row, _, hr⟩ := mapME_mem hm x hx
      exact decObjRowE_ok hr

/-- Anything `decodeStore` accepts satisfies the persistence invariant. -/
theorem decodeStore_persistValid {r : Rows} {s : Store} (h : decodeStore r = .ok s) : PersistValid s := by
  obtain ⟨objs, revs, brs, props, hobj, hrv, hbr, _, rfl⟩ := decodeStore_spec h
  obtain ⟨hids, hok⟩ := decodeRevs_spec objs _ _ _ hrv
  obtain ⟨hnd, hlt⟩ := decodeBranches_spec _ _ _ hbr
  have hhex := objs_hex hobj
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
