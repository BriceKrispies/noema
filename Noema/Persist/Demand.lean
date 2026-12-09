import Noema.Persist.Lazy
/-!
# Reading a store on demand (WG-6473, WG-6616)

`decodeStore` reads and checks every row of a database image before anything is answered.  This module is the
specification of reading it on demand instead: the revision rows are checked on their own (`decodeHeads`), and
an object is read only when it is asked for: its entry is found among its revision's entry rows, its object row
by content id, and that row is checked exactly as `decodeStore` checks every row (`decObjRowE`).  A row that does
not pass is an error (`demandObject`), never a missing or assumed object.

What is proved, for a database image `r` that `decodeStore` accepts as the store `s`:

* `decodeHeads_eq`: the revision rows checked on their own give the revisions' ids, parents, metadata and
  stored snapshot ids;
* `demandObject_eq`, `demandCount_eq`: the object read on demand is the object of `s`, and the number of entry
  rows of a revision is the size of its snapshot;
* `demandObject_checked`: an object read on demand comes from an object row that passed `decObjRowE` with the
  content id its entry states (whether or not the rest of the image is sound);
* `demandObject_error`: an error on demand means `decodeStore` rejects the image too.

The shell (`NoemaShell.Store.Lazy`) runs these steps against SQLite: the entries of a revision come from its edit
script (`listingOf`, equal to `applyEdits`, which is how the image's entry rows are produced from the database),
and an object row is fetched by its primary key, `content_id`.
-/
namespace Noema.Persist
open Noema.Canon Noema.Hash

/-! ## Revision rows -/

/-- What a revision row holds, read off a revision. -/
def headOf (rv : Revision) : RevHead :=
  { id := rv.id, parents := rv.parents, info := rv.info, snapshotId := rv.snapId.hex }

/-- Every revision row checked on its own, in order. -/
def decodeHeads : Nat → List RevRow → Except PersistError (List RevHead)
  | _, [] => .ok []
  | i, row :: rows => do
    let h ← decodeRevHead i row
    let t ← decodeHeads (i + 1) rows
    pure (h :: t)

/-! ## Objects on demand -/

/-- The entry rows of revision `i`. -/
def revEntries (r : Rows) (i : Nat) : List EntryRow := r.entries.filter (·.rev == i)

/-- The object of a row found for content id `c` of revision `i`, checked as `decodeStore` checks every row. -/
def objOfRow (i : Nat) (c : String) : Option ObjRow → Except PersistError SemObject
  | none => .error (.missingObject i c)
  | some row =>
    match decObjRowE row with
    | .ok p => .ok p.2
    | .error e => .error e

/-- Object `k` of revision `i`, read on demand: its entry row, then its object row by content id, checked. -/
def demandObject (r : Rows) (i : Nat) (k : ObjId) : Except PersistError (Option SemObject) :=
  match (revEntries r i).find? (·.objId == k) with
  | none => .ok none
  | some e => (objOfRow i e.contentId (r.objects.find? (·.contentId == e.contentId))).map some

/-- The number of entries of revision `i`. -/
def demandCount (r : Rows) (i : Nat) : Nat := (revEntries r i).length

/-! ## Lemmas on the full decoder -/

theorem decObjRowE_fst {r : ObjRow} {p : String × SemObject} (h : decObjRowE r = .ok p) : p.1 = r.contentId := by
  unfold decObjRowE at h
  split at h <;> try contradiction
  split at h <;> try contradiction
  split at h <;> try contradiction
  split at h <;> try contradiction
  split at h <;> try contradiction
  simp only [Except.ok.injEq] at h
  subst h; rfl

/-- The decoded object table looks a content id up as the first row with that id, decoded. -/
theorem mapME_decObj_lookup : ∀ {l : List ObjRow} {objs : List (String × SemObject)},
    mapME decObjRowE l = .ok objs → ∀ c, (l.find? (·.contentId == c)).map decObjRowE = (objs.lookup c).map fun o => .ok (c, o)
  | [], objs, h, c => by simp [mapME] at h; subst h; rfl
  | a :: as, objs, h, c => by
    simp only [mapME] at h
    cases hb : decObjRowE a with
    | error e => simp [hb, bind, Except.bind] at h
    | ok b =>
      cases hs : mapME decObjRowE as with
      | error e => simp [hb, hs, bind, Except.bind] at h
      | ok bs =>
        simp [hb, hs, bind, Except.bind, pure, Except.pure] at h
        subst h
        have hf := decObjRowE_fst hb
        obtain ⟨b1, b2⟩ := b
        simp only at hf
        subst hf
        by_cases hc : a.contentId = c
        · subst hc
          simp [List.find?, List.lookup, hb]
        · have hc' : (c == a.contentId) = false := by simp [Ne.symm hc]
          have hc'' : (a.contentId == c) = false := by simp [hc]
          have := mapME_decObj_lookup hs c
          simp only [List.find?, List.lookup, hc', hc'']
          exact this

/-- Decoded entries look an id up as the first entry row with that id, its object from the table. -/
theorem decodeEntries_lookup {objs : List (String × SemObject)} (idx : ObjIdx objs) (rev : Nat) :
    ∀ (es : List EntryRow) (i : Nat) {out : List (ObjId × SemObject)},
      decodeEntries objs idx rev i es = .ok out →
      out.length = es.length ∧ (∀ e ∈ es, (objs.lookup e.contentId).isSome) ∧
      ∀ k, out.lookup k = (es.find? (·.objId == k)).bind fun e => objs.lookup e.contentId
  | [], i, out, h => by simp [decodeEntries] at h; subst h; simp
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
          obtain ⟨hl, hs, hk⟩ := decodeEntries_lookup idx rev xs (i + 1) hr
          rw [ObjIdx.get_eq] at ho
          refine ⟨by simp [hl], ?_, fun k => ?_⟩
          · intro e he
            rcases List.mem_cons.1 he with rfl | he
            · simp [ho]
            · exact hs e he
          by_cases hx : x.objId = k
          · subst hx; simp [List.lookup, List.find?, ho]
          · have h1 : (k == x.objId) = false := by simp [Ne.symm hx]
            have h2 : (x.objId == k) = false := by simp [hx]
            simp only [List.lookup, List.find?, h1, h2]
            exact hk k

/-- What a decoded revision says about its rows. -/
theorem decodeRev_demand {objs : List (String × SemObject)} {hobjs : ∀ x ∈ objs, (contentIdOf x.2).hex = x.1}
    {idx : ObjIdx objs} {i : Nat} {row : RevRow} {es : List EntryRow} {rv : Revision}
    (h : decodeRev objs hobjs idx i row es = .ok rv) :
    decodeRevHead i row = .ok (headOf rv) ∧ rv.snapshot.entries.length = es.length ∧
      (∀ e ∈ es, (objs.lookup e.contentId).isSome) ∧ ∀ k, rv.snapshot.get? k = (es.find? (·.objId == k)).bind fun e => objs.lookup e.contentId := by
  unfold decodeRev at h
  unfold decodeRevHead
  split at h
  · contradiction
  next h0 =>
  simp only [h0, ↓reduceIte]
  split at h
  · contradiction
  next pb hpb =>
  simp only [hpb]
  split at h
  · contradiction
  next ps hps =>
  simp only [hps]
  split at h
  · contradiction
  next h3 =>
  simp only [h3, ↓reduceIte]
  split at h
  · contradiction
  next hbp =>
  simp only [hbp]
  split at h
  · contradiction
  next ib hib =>
  simp only [hib]
  split at h
  · contradiction
  next info hinfo =>
  simp only [hinfo]
  split at h
  · contradiction
  next h7 =>
  simp only [h7, ↓reduceIte]
  split at h
  · contradiction
  next entries hE =>
  split at h
  · next hw =>
    dsimp only at h
    split at h
    · simp only [pure, Except.pure, Except.ok.injEq] at h
      subst h
      obtain ⟨hl, hs, hk⟩ := decodeEntries_lookup idx i es 0 hE
      refine ⟨rfl, ?_, hs, fun k => ?_⟩
      · show (Snapshot.ofList entries).entries.length = es.length
        rw [Snapshot.ofList_entries hw, hl]
      · show (Snapshot.ofList entries).get? k = _
        rw [Snapshot.get?_eq_lookup, Snapshot.ofList_entries hw, hk k]
    · contradiction
  · contradiction

/-- Every entry row a run of `decodeRevs` from revision `i` consumes belongs to revision `i` or later. -/
theorem decodeRevs_split {objs : List (String × SemObject)} {hobjs : ∀ x ∈ objs, (contentIdOf x.2).hex = x.1}
    {idx : ObjIdx objs} : ∀ {i : Nat} {rows : List RevRow} {es : List EntryRow} {revs : List Revision}
      {left : List EntryRow}, decodeRevs objs hobjs idx i rows es = .ok (revs, left) →
      ∃ used, es = used ++ left ∧ ∀ e ∈ used, i ≤ e.rev
  | i, [], es, revs, left, h => by
    simp [decodeRevs] at h
    exact ⟨[], by simp [h.2], by simp⟩
  | i, row :: rows, es, revs, left, h => by
    simp only [decodeRevs] at h
    cases hr : decodeRev objs hobjs idx i row (es.takeWhile fun e => e.rev == i) with
    | error e => simp [hr, bind, Except.bind] at h
    | ok r =>
      cases hs : decodeRevs objs hobjs idx (i + 1) rows (es.dropWhile fun e => e.rev == i) with
      | error e => simp [hr, hs, bind, Except.bind] at h
      | ok p =>
        obtain ⟨rs, l⟩ := p
        simp [hr, hs, bind, Except.bind, pure, Except.pure] at h
        obtain ⟨-, rfl⟩ := h
        obtain ⟨used, hu, hle⟩ := decodeRevs_split hs
        refine ⟨(es.takeWhile fun e => e.rev == i) ++ used, ?_, ?_⟩
        · rw [List.append_assoc, ← hu, List.takeWhile_append_dropWhile]
        · intro e he
          rcases List.mem_append.1 he with he | he
          · have := List.all_eq_true.1 (List.all_takeWhile (p := fun e : EntryRow => e.rev == i) (l := es)) e he
            simp at this; omega
          · have := hle e he; omega

/-- A run of `decodeRevs` from revision `i` decodes revision `i + j` from exactly the entry rows of that
revision, apart from those it leaves over. -/
theorem decodeRevs_at {objs : List (String × SemObject)} {hobjs : ∀ x ∈ objs, (contentIdOf x.2).hex = x.1}
    {idx : ObjIdx objs} : ∀ {i : Nat} {rows : List RevRow} {es : List EntryRow} {revs : List Revision}
      {left : List EntryRow}, decodeRevs objs hobjs idx i rows es = .ok (revs, left) →
      revs.length = rows.length ∧ decodeHeads i rows = .ok (revs.map headOf) ∧
      ∀ j rv, revs[j]? = some rv → ∃ row es', rows[j]? = some row ∧
        decodeRev objs hobjs idx (i + j) row es' = .ok rv ∧
        es.filter (·.rev == i + j) = es' ++ left.filter (·.rev == i + j)
  | i, [], es, revs, left, h => by
    simp [decodeRevs] at h
    obtain ⟨rfl, rfl⟩ := h
    simp [decodeHeads]
  | i, row :: rows, es, revs, left, h => by
    simp only [decodeRevs] at h
    cases hr : decodeRev objs hobjs idx i row (es.takeWhile fun e => e.rev == i) with
    | error e => simp [hr, bind, Except.bind] at h
    | ok r =>
      cases hs : decodeRevs objs hobjs idx (i + 1) rows (es.dropWhile fun e => e.rev == i) with
      | error e => simp [hr, hs, bind, Except.bind] at h
      | ok p =>
        obtain ⟨rs, l⟩ := p
        simp [hr, hs, bind, Except.bind, pure, Except.pure] at h
        obtain ⟨rfl, rfl⟩ := h
        obtain ⟨hlen, hheads, hat⟩ := decodeRevs_at hs
        obtain ⟨used, hu, hle⟩ := decodeRevs_split hs
        have htw : ∀ e ∈ es.takeWhile (fun e => e.rev == i), e.rev = i := by
          intro e he
          have := List.all_eq_true.1 (List.all_takeWhile (p := fun e : EntryRow => e.rev == i) (l := es)) e he
          simpa using this
        refine ⟨by simp [hlen], ?_, ?_⟩
        · simp only [decodeHeads, (decodeRev_demand hr).1, hheads, bind, Except.bind, pure, Except.pure,
            List.map_cons]
        · intro j rv hj
          cases j with
          | zero =>
            simp only [List.getElem?_cons_zero, Option.some.injEq] at hj
            subst hj
            refine ⟨row, _, rfl, by simpa using hr, ?_⟩
            conv => lhs; rw [← List.takeWhile_append_dropWhile (p := fun e => e.rev == i) (l := es)]
            rw [List.filter_append, hu, List.filter_append]
            have h1 : (es.takeWhile fun e => e.rev == i).filter (·.rev == i + 0) = es.takeWhile fun e => e.rev == i := by
              rw [List.filter_eq_self]; intro e he; simp [htw e he]
            have h2 : used.filter (·.rev == i + 0) = [] := by
              rw [List.filter_eq_nil_iff]; intro e he; have := hle e he; simp; omega
            rw [h1, h2, List.nil_append]
          | succ j =>
            simp only [List.getElem?_cons_succ] at hj
            obtain ⟨row', es', hrow, hdec, hf⟩ := hat j rv hj
            have hij : i + 1 + j = i + (j + 1) := by omega
            rw [hij] at hdec hf
            refine ⟨row', es', by simpa using hrow, hdec, ?_⟩
            conv => lhs; rw [← List.takeWhile_append_dropWhile (p := fun e => e.rev == i) (l := es)]
            rw [List.filter_append, hf]
            have h1 : (es.takeWhile fun e => e.rev == i).filter (·.rev == i + (j + 1)) = [] := by
              rw [List.filter_eq_nil_iff]; intro e he; simp [htw e he]
            rw [h1, List.nil_append]

/-- What `decodeStore` accepting an image says about its rows, revision by revision. -/
theorem decodeStore_rows {r : Rows} {s : Store} (h : decodeStore r = .ok s) :
    ∃ objs, mapME decObjRowE r.objects = .ok objs ∧
      s.revs.length = r.revisions.length ∧ decodeHeads 0 r.revisions = .ok (s.revs.map headOf) ∧
      decodeBranches s.revs.length 0 r.branches = .ok s.branches ∧
      ∀ i rv, s.revs[i]? = some rv → rv.snapshot.entries.length = (revEntries r i).length ∧
        (∀ e ∈ revEntries r i, (objs.lookup e.contentId).isSome) ∧ ∀ k, rv.snapshot.get? k = ((revEntries r i).find? (·.objId == k)).bind fun e => objs.lookup e.contentId := by
  unfold decodeStore at h
  have hv : r.version = currentVersion := by
    by_cases hv : r.version = currentVersion
    · exact hv
    · simp [hv, bind, Except.bind] at h
  simp only [hv, ne_eq, not_true_eq_false, ↓reduceIte, bind, Except.bind, pure, Except.pure] at h
  split at h
  · contradiction
  next objs hobj =>
  have hm : mapME decObjRowE r.objects = .ok objs := by
    unfold decodeObjects at hobj
    cases hm : mapME decObjRowE r.objects with
    | error e => simp [hm, bind, Except.bind] at hobj
    | ok m =>
      cases hd : dupCheck m with
      | error e => simp [hm, hd, bind, Except.bind] at hobj
      | ok u => simp [hm, hd, bind, Except.bind, pure, Except.pure] at hobj; rw [hobj]
  split at h
  · contradiction
  next p hrevs =>
  obtain ⟨revs, left⟩ := p
  split at h
  · contradiction
  next hleft =>
  split at h
  · contradiction
  next bs hbs =>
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
  split at h
  · contradiction
  simp only [Except.ok.injEq] at h
  subst h
  have hl : left = [] := by
    cases left with
    | nil => rfl
    | cons x xs => simp at hleft
  subst hl
  obtain ⟨hlen, hheads, hat⟩ := decodeRevs_at hrevs
  refine ⟨objs, hm, hlen, hheads, hbs, fun i rv hi => ?_⟩
  obtain ⟨row, es', _, hdec, hf⟩ := hat i rv hi
  simp only [Nat.zero_add, List.filter_nil, List.append_nil] at hdec hf
  have hre : revEntries r i = es' := hf
  obtain ⟨_, hlen', hs, hk⟩ := decodeRev_demand hdec
  rw [hre]
  exact ⟨hlen', hs, hk⟩

/-! ## The on-demand reads agree with `decodeStore` -/

/-- **Revision rows on their own**: on an image `decodeStore` accepts, checking each revision row by itself gives
every revision's id, parents, metadata and snapshot id. -/
theorem decodeHeads_eq {r : Rows} {s : Store} (h : decodeStore r = .ok s) :
    decodeHeads 0 r.revisions = .ok (s.revs.map headOf) := by
  obtain ⟨_, _, _, hh, _⟩ := decodeStore_rows h; exact hh

/-- On an image `decodeStore` accepts, its branch rows decode to the store's branches. -/
theorem decodeBranches_eq {r : Rows} {s : Store} (h : decodeStore r = .ok s) :
    decodeBranches s.revs.length 0 r.branches = .ok s.branches := by
  obtain ⟨_, _, _, _, hb, _⟩ := decodeStore_rows h; exact hb

/-- On an image `decodeStore` accepts, it has as many revisions as revision rows. -/
theorem decodeStore_revs_length {r : Rows} {s : Store} (h : decodeStore r = .ok s) :
    s.revs.length = r.revisions.length := by
  obtain ⟨_, _, hl, _⟩ := decodeStore_rows h; exact hl

/-- **An object read on demand is the decoded store's object**: on an image `decodeStore` accepts as `s`, reading
object `k` of revision `i` on demand gives `k`'s object in revision `i` of `s`. -/
theorem demandObject_eq {r : Rows} {s : Store} (h : decodeStore r = .ok s) {i : Nat} {rv : Revision}
    (hi : s.revs[i]? = some rv) (k : ObjId) : demandObject r i k = .ok (rv.snapshot.get? k) := by
  obtain ⟨objs, hm, -, -, -, hat⟩ := decodeStore_rows h
  obtain ⟨-, hs, hk⟩ := hat i rv hi
  rw [hk k]
  unfold demandObject
  split
  · next hn => rw [hn]; rfl
  · next e he =>
    rw [he]
    have hl := mapME_decObj_lookup hm e.contentId
    obtain ⟨o, ho⟩ := Option.isSome_iff_exists.1 (hs e (List.mem_of_find?_eq_some he))
    rw [ho] at hl
    cases hf : r.objects.find? (·.contentId == e.contentId) with
    | none => rw [hf] at hl; simp at hl
    | some row =>
      rw [hf] at hl
      simp only [Option.map_some, Option.some.injEq] at hl
      simp [objOfRow, hl, ho, Except.map]

/-- On an image `decodeStore` accepts, the number of entry rows of a revision is the size of its snapshot. -/
theorem demandCount_eq {r : Rows} {s : Store} (h : decodeStore r = .ok s) {i : Nat} {rv : Revision}
    (hi : s.revs[i]? = some rv) : demandCount r i = rv.snapshot.entries.length := by
  obtain ⟨_, _, _, _, _, hat⟩ := decodeStore_rows h; exact (hat i rv hi).1.symm

/-- **Checked on first read**: an object read on demand comes from an entry row of its revision with its id and
from the object row of that entry's content id, and that row passed `decObjRowE`, the check `decodeStore` makes
of every object row: the object hashes to the content id.  This holds of any image, sound or not. -/
theorem demandObject_checked {r : Rows} {i : Nat} {k : ObjId} {o : SemObject}
    (h : demandObject r i k = .ok (some o)) :
    ∃ e ∈ r.entries, e.rev = i ∧ e.objId = k ∧ ∃ row ∈ r.objects, row.contentId = e.contentId ∧
      decObjRowE row = .ok (e.contentId, o) ∧ (contentIdOf o).hex = e.contentId := by
  unfold demandObject at h
  split at h
  · simp at h
  · next e he =>
    have hmem := List.mem_of_find?_eq_some he
    have hk := List.find?_some he
    simp only [revEntries, List.mem_filter, beq_iff_eq] at hmem
    simp only [beq_iff_eq] at hk
    refine ⟨e, hmem.1, hmem.2, hk, ?_⟩
    cases hf : r.objects.find? (·.contentId == e.contentId) with
    | none => simp [hf, objOfRow, Except.map] at h
    | some row =>
      have hrow := List.find?_some hf
      simp only [beq_iff_eq] at hrow
      simp only [hf, objOfRow] at h
      cases hd : decObjRowE row with
      | error x => simp [hd, Except.map] at h
      | ok p =>
        simp [hd, Except.map] at h
        have h1 := decObjRowE_fst hd
        obtain ⟨c, o'⟩ := p
        simp only at h h1
        subst h; subst h1
        exact ⟨row, List.mem_of_find?_eq_some hf, hrow, by rw [hd, hrow], by rw [← hrow]; exact decObjRowE_ok hd⟩

/-- **Errors are real**: an error reading an object of an existing revision on demand means `decodeStore` rejects
the image; a sound image never fails on demand. -/
theorem demandObject_error {r : Rows} {i : Nat} {k : ObjId} {e : PersistError}
    (he : demandObject r i k = .error e) (hi : i < r.revisions.length) : ∀ s, decodeStore r ≠ .ok s := by
  intro s h
  have hl := decodeStore_revs_length h
  obtain ⟨rv, hrv⟩ : ∃ rv, s.revs[i]? = some rv := ⟨s.revs[i], List.getElem?_eq_getElem (by omega)⟩
  rw [demandObject_eq h hrv] at he
  contradiction

end Noema.Persist
