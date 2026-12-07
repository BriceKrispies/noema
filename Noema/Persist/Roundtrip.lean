import Noema.Persist.Decode
/-!
# `decodeStore (encodeStore s) = s`

The persistence invariant `PersistValid` is `Store.Valid` plus three facts the
store invariant does not state but the database image needs:

* every revision's `snapId` is the hash of its snapshot (`snapshotId`), so the
  stored snapshot id can be recomputed and compared;
* branch names are distinct (primary key of `branches`);
* no two different objects of the store share a content id (`CollisionFree`).
  This is the hashing assumption of `Noema.Graph.Hash`; it is decidable for a
  concrete store and the shell refuses to write a colliding object.
-/
set_option linter.unusedSimpArgs false

namespace Noema.Persist
open Noema.Canon Noema.Hash

/-- Every object occurring in some revision's snapshot. -/
def allObjs (s : Store) : List SemObject := s.revs.flatMap fun r => r.snapshot.entries.map Prod.snd

def CollisionFree (s : Store) : Prop :=
  ∀ o₁ ∈ allObjs s, ∀ o₂ ∈ allObjs s, (contentIdOf o₁).hex = (contentIdOf o₂).hex → o₁ = o₂

structure PersistValid (s : Store) : Prop where
  base : s.Valid
  snapIds : ∀ r ∈ s.revs, r.snapId = snapshotId r.snapshot
  branchesNodup : (s.branches.map Prod.fst).Nodup
  collisionFree : CollisionFree s

/-! ## Generic lemmas -/

theorem mapME_ok {α β ε : Type} {f : α → Except ε β} {g : α → β} {l : List α}
    (h : ∀ x ∈ l, f x = .ok (g x)) : mapME f l = .ok (l.map g) := by
  induction l with
  | nil => rfl
  | cons a as ih =>
    have ha := h a (List.mem_cons_self ..)
    have hs := ih (fun x hx => h x (List.mem_cons_of_mem _ hx))
    simp [mapME, ha, hs, bind, Except.bind, pure, Except.pure]

theorem mem_foldl_addNew {α : Type} [DecidableEq α] (l : List α) :
    ∀ (acc : List α) (x : α), x ∈ l.foldl addNew acc ↔ x ∈ acc ∨ x ∈ l := by
  induction l with
  | nil => intro acc x; simp
  | cons a as ih =>
    intro acc x
    simp only [List.foldl_cons, ih, addNew]
    by_cases h : a ∈ acc
    · simp only [h, ↓reduceIte, List.mem_cons]
      constructor
      · rintro (h1 | h1)
        · exact Or.inl h1
        · exact Or.inr (Or.inr h1)
      · rintro (h1 | h1 | h1)
        · exact Or.inl h1
        · subst h1; exact Or.inl h
        · exact Or.inr h1
    · simp only [h, ↓reduceIte, List.mem_append, List.mem_cons, List.not_mem_nil, or_false]
      constructor
      · rintro ((h1 | h1) | h1)
        · exact Or.inl h1
        · exact Or.inr (Or.inl h1)
        · exact Or.inr (Or.inr h1)
      · rintro (h1 | h1 | h1)
        · exact Or.inl (Or.inl h1)
        · exact Or.inl (Or.inr h1)
        · exact Or.inr h1

theorem nodup_foldl_addNew {α : Type} [DecidableEq α] (l : List α) :
    ∀ (acc : List α), acc.Nodup → (l.foldl addNew acc).Nodup := by
  induction l with
  | nil => intro acc h; exact h
  | cons a as ih =>
    intro acc h
    simp only [List.foldl_cons]
    apply ih
    unfold addNew
    split
    · exact h
    · rw [List.nodup_append]
      refine ⟨h, by simp, ?_⟩
      intro x hx y hy hxy
      simp at hy; subst hy; subst hxy; contradiction

theorem lookup_of_mem_unique {β : Type} {k : String} {v : β} :
    ∀ {l : List (String × β)}, (k, v) ∈ l → (∀ p ∈ l, p.1 = k → p.2 = v) → l.lookup k = some v
  | [], h, _ => by simp at h
  | (k', v') :: rest, h, hu => by
    by_cases hk : k' = k
    · have : v' = v := hu (k', v') (by simp) hk
      subst hk; subst this
      simp [List.lookup]
    · have hne : (k == k') = false := by simp [Ne.symm hk]
      have hmem : (k, v) ∈ rest := by
        rcases List.mem_cons.1 h with h | h
        · exact absurd (congrArg Prod.fst h).symm hk
        · exact h
      simp only [List.lookup, hne]
      exact lookup_of_mem_unique hmem (fun p hp => hu p (List.mem_cons_of_mem _ hp))

theorem nodup_fst_inj {β : Type} : ∀ {l : List (String × β)}, (l.map Prod.fst).Nodup →
    ∀ {q b : String × β}, q ∈ l → b ∈ l → q.1 = b.1 → q = b
  | [], _, _, _, hq, _, _ => by simp at hq
  | x :: xs, h, q, b, hq, hb, hqb => by
    rw [List.map_cons, List.nodup_cons] at h
    rcases List.mem_cons.1 hq with rfl | hq'
    · rcases List.mem_cons.1 hb with rfl | hb'
      · rfl
      · exact absurd (List.mem_map.2 ⟨b, hb', hqb.symm⟩) h.1
    · rcases List.mem_cons.1 hb with rfl | hb'
      · exact absurd (List.mem_map.2 ⟨q, hq', hqb⟩) h.1
      · exact nodup_fst_inj h.2 hq' hb' hqb

theorem dupCheck_ok : ∀ {m : List (String × SemObject)}, (m.map Prod.fst).Nodup → dupCheck m = .ok ()
  | [], _ => rfl
  | (c, o) :: rest, h => by
    rw [List.map_cons, List.nodup_cons] at h
    have hnone : rest.find? (·.1 == c) = none := by
      rw [List.find?_eq_none]
      intro x hx hx'
      apply h.1
      rw [List.mem_map]
      exact ⟨x, hx, by simpa using hx'⟩
    simp only [dupCheck, hnone]
    exact dupCheck_ok h.2

/-! ## Objects -/

def objOf (r : ObjRow) : SemObject :=
  match (unhex r.bytes).bind decodeObject with
  | some o => o
  | none => default

theorem objOf_objRow (o : SemObject) : objOf (objRow o) = o := by
  simp [objOf, objRow, objHex, unhex_hexStr, decodeObject_encObject]

def objPair (r : ObjRow) : String × SemObject := (r.contentId, objOf r)

theorem objPair_objRow (o : SemObject) : objPair (objRow o) = ((contentIdOf o).hex, o) := by
  unfold objPair; rw [objOf_objRow]; rfl

theorem decObjRowE_objRow (o : SemObject) :
    decObjRowE (objRow o) = .ok ((objRow o).contentId, objOf (objRow o)) := by
  simp [decObjRowE, objRow, objHex, unhex_hexStr, decodeObject_encObject, objOf_objRow, objOf]

theorem mem_objectRows {s : Store} {r : ObjRow} (h : r ∈ objectRows s) :
    ∃ o ∈ allObjs s, r = objRow o := by
  unfold objectRows at h
  rw [mem_foldl_addNew] at h
  rcases h with h | h
  · simp at h
  · simp only [List.mem_flatMap, objRowsOf, List.mem_map] at h
    obtain ⟨rev, hr, e, he, rfl⟩ := h
    exact ⟨e.2, by simp only [allObjs, List.mem_flatMap, List.mem_map]; exact ⟨rev, hr, e, he, rfl⟩, rfl⟩

theorem objRow_mem_objectRows {s : Store} {o : SemObject} (h : o ∈ allObjs s) :
    objRow o ∈ objectRows s := by
  unfold objectRows
  rw [mem_foldl_addNew]
  right
  simp only [allObjs, List.mem_flatMap, List.mem_map] at h
  obtain ⟨rev, hr, e, he, rfl⟩ := h
  simp only [List.mem_flatMap, objRowsOf, List.mem_map]
  exact ⟨rev, hr, e, he, rfl⟩

theorem objectRows_nodup (s : Store) : (objectRows s).Nodup :=
  nodup_foldl_addNew _ [] List.nodup_nil

theorem decodeObjects_objectRows {s : Store} (hc : CollisionFree s) :
    decodeObjects (objectRows s) = .ok ((objectRows s).map objPair) := by
  have hm : mapME decObjRowE (objectRows s) = .ok ((objectRows s).map objPair) := by
    apply mapME_ok
    intro r hr
    obtain ⟨o, _, rfl⟩ := mem_objectRows hr
    rw [decObjRowE_objRow]
    rfl
  have hnd : (((objectRows s).map objPair).map Prod.fst).Nodup := by
    rw [List.map_map]
    unfold List.Nodup
    rw [List.pairwise_map]
    refine (objectRows_nodup s).imp_of_mem ?_
    intro x y hx hy hne hxy
    apply hne
    obtain ⟨o₁, ho₁, rfl⟩ := mem_objectRows hx
    obtain ⟨o₂, ho₂, rfl⟩ := mem_objectRows hy
    have : o₁ = o₂ := hc o₁ ho₁ o₂ ho₂ hxy
    rw [this]
  simp [decodeObjects, hm, dupCheck_ok hnd, bind, Except.bind, pure, Except.pure]

theorem lookup_objectRows {s : Store} (hc : CollisionFree s) {o : SemObject} (ho : o ∈ allObjs s) :
    ((objectRows s).map objPair).lookup (contentIdOf o).hex = some o := by
  apply lookup_of_mem_unique
  · rw [List.mem_map]
    exact ⟨objRow o, objRow_mem_objectRows ho, objPair_objRow o⟩
  · intro p hp hk
    rw [List.mem_map] at hp
    obtain ⟨r, hr, rfl⟩ := hp
    obtain ⟨o', ho', rfl⟩ := mem_objectRows hr
    have : o' = o := hc o' ho' o ho (by simpa [objPair, objRow] using hk)
    rw [objPair_objRow, this]

/-! ## Entries -/

theorem decodeEntries_entryRowsFrom (objs : List (String × SemObject)) (idx : ObjIdx objs) (rev : Nat) :
    ∀ (es : List (ObjId × SemObject)) (i : Nat),
      (∀ e ∈ es, objs.lookup (contentIdOf e.2).hex = some e.2) →
      decodeEntries objs idx rev i (entryRowsFrom rev i es) = .ok es
  | [], _, _ => rfl
  | e :: es, i, h => by
    have he := h e (List.mem_cons_self ..)
    have hs := decodeEntries_entryRowsFrom objs idx rev es (i + 1) (fun x hx => h x (List.mem_cons_of_mem _ hx))
    have he' : idx.get (contentIdOf e.2).hex = some e.2 := by rw [idx.get_eq]; exact he
    simp [entryRowsFrom, decodeEntries, he', hs, bind, Except.bind, pure, Except.pure]

theorem entryRowsFrom_rev {rev : Nat} :
    ∀ {es : List (ObjId × SemObject)} {i : Nat} {e : EntryRow}, e ∈ entryRowsFrom rev i es → e.rev = rev
  | [], _, _, h => by simp [entryRowsFrom] at h
  | _ :: es, i, e, h => by
    simp only [entryRowsFrom, List.mem_cons] at h
    rcases h with rfl | h
    · rfl
    · exact entryRowsFrom_rev h

theorem entryRows_rev {r : Revision} {e : EntryRow} (h : e ∈ entryRows r) : e.rev = r.id := by
  rw [entryRows_eq] at h; exact entryRowsFrom_rev h

/-! ## Revisions -/

theorem cidsOfRows_entryRowsC (rev : Nat) : ∀ (es : List (ObjId × SemObject)) (cs : List ContentId) (i : Nat),
    es.length = cs.length → cidsOfRows (entryRowsC rev i es cs) = cs
  | [], [], _, _ => rfl
  | [], _ :: _, _, h => by simp at h
  | _ :: _, [], _, h => by simp at h
  | e :: es, c :: cs, i, h => by
    have ih := cidsOfRows_entryRowsC rev es cs (i + 1) (by simpa using h)
    simp only [entryRowsC, cidsOfRows, List.map_cons] at ih ⊢
    rw [ih]

theorem cidsOfRows_entryRows (r : Revision) : cidsOfRows (entryRows r) = r.cids := by
  unfold entryRows
  apply cidsOfRows_entryRowsC
  rw [r.cids_eq]; simp

theorem decodeRev_revRow (objs : List (String × SemObject)) (hobjs : ∀ x ∈ objs, (contentIdOf x.2).hex = x.1)
    (idx : ObjIdx objs) (r : Revision)
    (hpar : ∀ p ∈ r.parents, p < r.id) (hwf : r.snapshot.WF)
    (hsid : r.snapId = snapshotId r.snapshot)
    (hlk : ∀ e ∈ r.snapshot.entries, objs.lookup (contentIdOf e.2).hex = some e.2) :
    decodeRev objs hobjs idx r.id (revRow r) (entryRows r) = .ok r := by
  have hbp : badParent? r.id r.parents = none := by
    unfold badParent?
    rw [List.find?_eq_none]
    intro p hp
    have := hpar p hp
    simp [this]
  have hen : decodeEntries objs idx r.id 0 (entryRows r) = .ok r.snapshot.entries := by
    rw [entryRows_eq]; exact decodeEntries_entryRowsFrom objs idx r.id r.snapshot.entries 0 hlk
  have hcs := cidsOfRows_entryRows r
  have hsn : (snapshotIdOfCids (r.snapshot.entries.map Prod.fst) (cidsOfRows (entryRows r))).hex = r.snapId.hex := by
    rw [hcs, r.cids_eq, snapshotIdOfCids_eq, hsid]
  cases r with
  | mk id parents snapshot snapId info cids cids_eq =>
    simp only at hbp hwf hsn hen hcs ⊢
    have hsorted : SortedL snapshot.entries := hwf
    simp [decodeRev, revRow, unhex_hexStr, decodeAll_enc rt_parents, decodeAll_enc rt_revInfo,
      hbp, bind, Except.bind, pure, Except.pure]
    split
    · next e he => rw [hen] at he; contradiction
    · next entries' he =>
      rw [hen] at he
      have hh : entries' = snapshot.entries := (Except.ok.inj he).symm
      subst hh
      rw [hcs] at hsn
      simp only [hcs]
      simp [hsorted, hsn, Snapshot.ofList_entries_self]

theorem ids_range {s : Store} (hv : s.Valid) : s.revs.map (·.id) = List.range' 0 s.revs.length := by
  apply List.ext_getElem
  · simp
  · intro j h1 h2
    have hj : j < s.revs.length := by simpa using h1
    have := hv.ids j s.revs[j] (by simp [Store.getRev, hj])
    simp [this]

theorem mem_getRev {s : Store} {r : Revision} (h : r ∈ s.revs) : ∃ i, s.getRev i = some r := by
  obtain ⟨i, hi, rfl⟩ := List.mem_iff_getElem.1 h
  exact ⟨i, by simp [Store.getRev, hi]⟩

theorem takeWhile_nil_of {α : Type} {p : α → Bool} : ∀ {l : List α}, (∀ x ∈ l, p x = false) →
    l.takeWhile p = []
  | [], _ => rfl
  | x :: xs, h => by simp [List.takeWhile_cons, h x (List.mem_cons_self ..)]

theorem dropWhile_self_of {α : Type} {p : α → Bool} : ∀ {l : List α}, (∀ x ∈ l, p x = false) →
    l.dropWhile p = l
  | [], _ => rfl
  | x :: xs, h => by simp [List.dropWhile_cons, h x (List.mem_cons_self ..)]

theorem decodeRevs_encode (objs : List (String × SemObject)) (hobjs : ∀ x ∈ objs, (contentIdOf x.2).hex = x.1)
    (idx : ObjIdx objs) :
    ∀ (revs : List Revision) (i : Nat), revs.map (·.id) = List.range' i revs.length →
      (∀ r ∈ revs, (∀ p ∈ r.parents, p < r.id) ∧ r.snapshot.WF ∧ r.snapId = snapshotId r.snapshot ∧
        ∀ e ∈ r.snapshot.entries, objs.lookup (contentIdOf e.2).hex = some e.2) →
      decodeRevs objs hobjs idx i (revs.map revRow) (revs.flatMap entryRows) = .ok (revs, [])
  | [], _, _, _ => rfl
  | r :: rs, i, hid, hr => by
    have hid' : r.id = i ∧ rs.map (·.id) = List.range' (i + 1) rs.length := by
      simpa [List.range'_succ] using hid
    obtain ⟨hri, hrs⟩ := hid'
    have hr0 := hr r (List.mem_cons_self ..)
    have hother : ∀ x ∈ rs.flatMap entryRows, (x.rev == i) = false := by
      intro x hx
      simp only [List.mem_flatMap] at hx
      obtain ⟨r', hr', hx⟩ := hx
      have h1 : x.rev = r'.id := entryRows_rev hx
      have h2 : r'.id ∈ rs.map (·.id) := List.mem_map.2 ⟨r', hr', rfl⟩
      rw [hrs, List.mem_range'] at h2
      obtain ⟨k, hk, hk2⟩ := h2
      have : x.rev ≠ i := by omega
      simpa using this
    have hmine : ∀ x ∈ entryRows r, (x.rev == i) = true := by
      intro x hx
      have := entryRows_rev hx
      simp [this, hri]
    have htw : List.takeWhile (fun e => e.rev == i) ((r :: rs).flatMap entryRows) = entryRows r := by
      rw [List.flatMap_cons, List.takeWhile_append_of_pos hmine, takeWhile_nil_of hother]
      simp
    have hdw : List.dropWhile (fun e => e.rev == i) ((r :: rs).flatMap entryRows) = rs.flatMap entryRows := by
      rw [List.flatMap_cons, List.dropWhile_append_of_pos hmine]
      -- remaining: dropWhile over the other revisions' entries
      exact dropWhile_self_of hother
    have hrev := decodeRev_revRow objs hobjs idx r hr0.1 hr0.2.1 hr0.2.2.1 hr0.2.2.2
    have hrec := decodeRevs_encode objs hobjs idx rs (i + 1) (by simpa using hrs)
      (fun x hx => hr x (List.mem_cons_of_mem _ hx))
    rw [← hri] at hrec
    simp only [List.map_cons, decodeRevs]
    rw [htw, hdw, ← hri]
    simp only [hrev, hrec]
    rfl

/-! ## Branches and proposals -/

theorem decodeBranches_rows (n : Nat) :
    ∀ (bs : List (String × RevId)) (i : Nat), (bs.map Prod.fst).Nodup → (∀ b ∈ bs, b.2 < n) →
      decodeBranches n i (branchRowsFrom i bs) = .ok bs
  | [], _, _, _ => rfl
  | b :: bs, i, hnd, hlt => by
    rw [List.map_cons, List.nodup_cons] at hnd
    have hb := hlt b (List.mem_cons_self ..)
    have hrec := decodeBranches_rows n bs (i + 1) hnd.2 (fun x hx => hlt x (List.mem_cons_of_mem _ hx))
    have hany : (bs.any (·.1 == b.1)) = false := by
      rw [Bool.eq_false_iff]
      intro h
      rw [List.any_eq_true] at h
      obtain ⟨x, hx, hxe⟩ := h
      exact hnd.1 (List.mem_map.2 ⟨x, hx, by simpa using hxe⟩)
    have hge : ¬ (n ≤ b.2) := Nat.not_le.2 hb
    simp [branchRowsFrom, decodeBranches, hrec, hany, hge, bind, Except.bind, pure, Except.pure]

theorem decodeProposals_rows :
    ∀ (ps : List Proposal) (i : Nat), decodeProposals i (proposalRowsFrom i ps) = .ok ps
  | [], _ => rfl
  | p :: ps, i => by
    have hrec := decodeProposals_rows ps (i + 1)
    simp [proposalRowsFrom, decodeProposals, unhex_hexStr, decodeAll_enc rt_proposal, hrec, Functor.map, Except.map]

/-! ## The round trip -/

/-- Entries of a valid store are reconstructed from the object table. -/
theorem lookup_entries {s : Store} (hc : CollisionFree s) {r : Revision} (hr : r ∈ s.revs) :
    ∀ e ∈ r.snapshot.entries, ((objectRows s).map objPair).lookup (contentIdOf e.2).hex = some e.2 := by
  intro e he
  apply lookup_objectRows hc
  simp only [allObjs, List.mem_flatMap, List.mem_map]
  exact ⟨r, hr, e, he, rfl⟩

/-- **Round trip**: a valid store survives encoding to rows and decoding back. -/
theorem decodeStore_encodeStore {s : Store} (h : PersistValid s) :
    decodeStore (encodeStore s) = .ok s := by
  have hobj := decodeObjects_objectRows h.collisionFree
  have hh := objs_hex hobj
  have hrevs : decodeRevs ((objectRows s).map objPair) hh (ObjIdx.build _) 0 (s.revs.map revRow) (s.revs.flatMap entryRows) =
      .ok (s.revs, []) := by
    apply decodeRevs_encode _ hh _ s.revs 0 (ids_range h.base)
    intro r hr
    obtain ⟨i, hi⟩ := mem_getRev hr
    have hid := h.base.ids i r hi
    refine ⟨fun p hp => ?_, h.base.wf i r hi, h.snapIds r hr, lookup_entries h.collisionFree hr⟩
    have := h.base.parents i r hi p hp
    rw [hid]; exact this
  have hbr : decodeBranches s.revs.length 0 (branchRowsFrom 0 s.branches) = .ok s.branches := by
    apply decodeBranches_rows _ _ _ h.branchesNodup
    intro b hb
    have : s.head b.1 = some b.2 := by
      apply lookup_of_mem_unique (l := s.branches)
      · simpa using hb
      · intro q hq hqb
        have := nodup_fst_inj h.branchesNodup hq hb hqb
        rw [this]
    exact h.base.branches b.1 b.2 this
  simp only [decodeStore, encodeStore, ne_eq, not_true_eq_false, ↓reduceIte, bind, Except.bind, pure, Except.pure]
  split
  · next e he => rw [hobj] at he; contradiction
  · next objs he =>
    rw [hobj] at he
    have hh' : objs = (objectRows s).map objPair := (Except.ok.inj he).symm
    subst hh'
    simp [hrevs, hbr, decodeProposals_rows, checkDerived, bind, Except.bind, pure, Except.pure]

end Noema.Persist
