import Noema.Rev.Listing
import Noema.Txn.View
/-!
# Revisions, branches and the store

A `Store` holds an append-only list of immutable `Revision`s (revision `i` is
at index `i`; ids are assigned sequentially, so they are deterministic),
named branch pointers, pending proposals and a logical clock.  Branches are
pointers, so creating one is O(1) and shares every revision and snapshot
structurally.

All writes go through `Store.commitRev`, which appends one revision and moves
one branch.  Its laws (`commitRev_immutable`, `commitRev_branch_isolation`,
`commitRev_get`, `commitRev_valid`) are lifted to the transaction pipeline in
`Noema.Txn.Pipeline`.

`Store.Valid` is the store invariant: ids equal positions, parents have
smaller ids (history is acyclic), every snapshot is well formed and every
branch points to an existing revision.  `initial_valid` and `commitRev_valid`
show every store built by these operations satisfies it.
-/
namespace Noema

structure RevInfo where
  author : String
  message : String
  /-- Logical time supplied by the caller. -/
  time : Nat
  /-- Sequence number of the transaction that produced the revision. -/
  txnId : Nat
  /-- Verification summary: the status of every obligation of the commit. -/
  summary : List (PropId × VStatus)
  deriving Repr, DecidableEq, Inhabited

/-- Construct the fallback without forcing a stored revision. Capturing
`fullDelta snap.get` directly would expand every historical snapshot as
soon as the store was opened, even when nobody asks for its delta. -/
@[noinline] def deferredDelta (snap : Thunk Snapshot) (base : Snapshot) :
    { rows : List (ObjId × SemObject) // rows = changedEntries base snap.get } :=
  fullDelta snap.get base

/-- An immutable revision.  Its snapshot, its content-id map and its snapshot id are kept lazily (`Thunk`):
a revision read from a store is built only when it is first read, and history nobody reads costs nothing
(WG-6473).  The accessors `snapshot`, `snapId` and `cids` read them. -/
structure Revision where
  id : RevId
  parents : List RevId
  snap : Thunk Snapshot
  /-- The content id of every entry's object, by object id (`CidMap`), shared with the parent's map, so that
  neither a commit nor a load hashes the unchanged objects of a snapshot again (WG-6431, WG-6473). -/
  cmap : Thunk CidMap
  cmap_of : cmap.get.Of snap.get
  sid : Thunk Hash.ContentId
  info : RevInfo
  delta : EntryDelta snap.get := deferredDelta snap
  /-- A dormant revision never needs to materialize its validation index. -/
  validation : Thunk (Txn.ValidationView snap.get) :=
    Thunk.mk fun _ => Selection.fresh Txn.validationRow snap.get
  /-- Loaded revisions need not build any derived row index or checkpoint
  until the first write using them as a base. -/
  listing : Thunk (Listing.Receipt cmap.get) :=
    Thunk.mk fun _ => Listing.initial cmap.get

@[simp] theorem thunk_get_pure {α : Type} (a : α) : (Thunk.pure a).get = a := rfl

@[simp] theorem thunk_get_mk {α : Type} (f : Unit → α) : (Thunk.mk f).get = f () := rfl

namespace Revision

def snapshot (r : Revision) : Snapshot := r.snap.get

def snapId (r : Revision) : Hash.ContentId := r.sid.get

@[simp] theorem snapshot_mk (i : RevId) (p : List RevId) (s : Thunk Snapshot) (c : Thunk CidMap) (h : c.get.Of s.get)
    (d : Thunk Hash.ContentId) (m : RevInfo) (f : EntryDelta s.get)
    (v : Thunk (Txn.ValidationView s.get)) (q : Thunk (Listing.Receipt c.get)) :
    (Revision.mk i p s c h d m f v q).snapshot = s.get := rfl

@[simp] theorem snapId_mk (i : RevId) (p : List RevId) (s : Thunk Snapshot) (c : Thunk CidMap) (h : c.get.Of s.get)
    (d : Thunk Hash.ContentId) (m : RevInfo) (f : EntryDelta s.get)
    (v : Thunk (Txn.ValidationView s.get)) (q : Thunk (Listing.Receipt c.get)) :
    (Revision.mk i p s c h d m f v q).snapId = d.get := rfl

/-- The content ids of the entries, in entry order. -/
def cids (r : Revision) : List Hash.ContentId := r.cmap.get.toList.map Prod.snd

theorem cids_eq (self : Revision) : self.cids = self.snapshot.entries.map fun e => Hash.contentIdOf e.2 :=
  CidMap.cids_of self.cmap_of

/-- A revision is determined by its id, parents, snapshot, snapshot id and metadata. -/
theorem ext {a b : Revision} (hi : a.id = b.id) (hp : a.parents = b.parents) (hs : a.snapshot = b.snapshot)
    (hd : a.snapId = b.snapId) (hm : a.info = b.info) : a = b := by
  cases a with
  | mk ia pa sa ca hca da ma fa va qa =>
    cases b with
    | mk ib pb sb cb hcb db mb fb vb qb =>
      simp only [snapshot, snapId] at hi hp hs hd hm
      have hs' : sa = sb := Thunk.ext hs
      subst hi hp hm hs'
      have hc : ca = cb := Thunk.ext (CidMap.eq_of_of hca hcb)
      have hd' : da = db := Thunk.ext hd
      subst hc hd'
      have hf : fa = fb := funext fun base => Subtype.ext ((fa base).2.trans (fb base).2.symm)
      subst hf
      have hv : va = vb := Thunk.ext (Selection.unique _ _)
      subst hv
      have hq : qa = qb := Thunk.ext (Listing.unique _ _)
      subst hq
      rfl

instance : Repr Revision := ⟨fun r n => reprPrec (r.id, r.parents, r.snapshot, r.snapId, r.info) n⟩

end Revision

/-! ## Reusing the content ids of an earlier revision

A new snapshot almost always shares most of its entries with its parent's.  The content id of an entry
that is the parent's entry (same object id, equal object, usually the very same object in memory) is
the parent's; only the entries that differ are hashed. -/

/-- Entries of an earlier revision with their content ids. -/
abbrev Known := List ((ObjId × SemObject) × Hash.ContentId)

def Known.Sound (k : Known) : Prop := ∀ x ∈ k, x.2 = Hash.contentIdOf x.1.2

/-- Same entry: equal object ids and equal objects (the pointer test only makes the equal case fast). -/
def sameEntry (a b : ObjId × SemObject) : Bool :=
  a.1 == b.1 && withPtrEq a.2 b.2 (fun _ => decide (a.2 = b.2)) (fun h => by simp [h])

theorem sameEntry_eq {a b : ObjId × SemObject} (h : sameEntry a b = true) : a = b := by
  simp only [sameEntry, withPtrEq, Bool.and_eq_true, beq_iff_eq, decide_eq_true_eq] at h
  exact Prod.ext h.1 h.2

/-- Drop the entries below `id` (both lists are in object-id order; the order only matters for speed). -/
def Known.seek (id : ObjId) (k : Known) : Known := k.dropWhile fun x => decide (x.1.1 < id)

theorem Known.seek_mem {id : ObjId} {k : Known} {x} (h : x ∈ k.seek id) : x ∈ k :=
  (List.dropWhile_sublist _).mem h

theorem Known.seek_sound {id : ObjId} {k : Known} (h : k.Sound) : (k.seek id).Sound :=
  fun x hx => h x (Known.seek_mem hx)

/-- Whether entry `e` is the head of `k`. -/
def Known.hit (k : Known) (e : ObjId × SemObject) : Bool :=
  match k with
  | x :: _ => sameEntry x.1 e
  | [] => false

/-- The content ids of `es`, taken from `k` where the entry is known. -/
def reuseCids : Known → List (ObjId × SemObject) → List Hash.ContentId
  | _, [] => []
  | k, e :: es =>
    let k' := k.seek e.1
    (match k' with
      | x :: _ => if sameEntry x.1 e then x.2 else Hash.contentIdOf e.2
      | [] => Hash.contentIdOf e.2) :: reuseCids k' es

theorem reuseCids_eq : ∀ (k : Known) (es : List (ObjId × SemObject)), k.Sound →
    reuseCids k es = es.map fun e => Hash.contentIdOf e.2
  | _, [], _ => rfl
  | k, e :: es, hk => by
    have ih := reuseCids_eq (k.seek e.1) es (Known.seek_sound hk)
    simp only [reuseCids, List.map_cons, ih, List.cons.injEq, and_true]
    split
    · next x t hx =>
      split
      · next hs =>
        have h1 : x ∈ k.seek e.1 := by rw [hx]; exact List.mem_cons_self ..
        have := hk x (Known.seek_mem h1)
        rw [this, sameEntry_eq hs]
      · rfl
    · rfl

/-- The known entries of the first parent of a revision made from `s`. -/
def Known.ofParent (revs : List Revision) (parents : List RevId) : Known :=
  match parents.head? with
  | none => []
  | some p =>
    match revs[p]? with
    | none => []
    | some r => r.snapshot.entries.zip r.cids

theorem Known.sound_zip_map : ∀ es : List (ObjId × SemObject),
    Known.Sound (es.zip (es.map fun e => Hash.contentIdOf e.2))
  | [] => fun x hx => by simp at hx
  | e :: es => by
    intro x hx
    simp only [List.map_cons, List.zip_cons_cons, List.mem_cons] at hx
    rcases hx with rfl | hx
    · rfl
    · exact Known.sound_zip_map es x hx

theorem Known.sound_zip (r : Revision) : Known.Sound (r.snapshot.entries.zip r.cids) := by
  rw [r.cids_eq]; exact Known.sound_zip_map _

theorem Known.sound_ofParent (revs : List Revision) (parents : List RevId) :
    Known.Sound (Known.ofParent revs parents) := by
  unfold Known.ofParent
  split
  · intro x hx; simp at hx
  · split
    · intro x hx; simp at hx
    · exact Known.sound_zip _

structure Store where
  revs : List Revision
  branches : List (String × RevId)
  proposals : List Proposal
  nextProposal : Nat
  clock : Nat
  deriving Repr

namespace Store

def mainBranch : String := "main"

def rev0 : Revision :=
  { id := 0, parents := [], snap := Thunk.pure Snapshot.empty, cmap := Thunk.pure OMap.empty,
    cmap_of := CidMap.of_empty, sid := Thunk.pure (Hash.snapshotId Snapshot.empty),
    info := { author := "", message := "initial", time := 0, txnId := 0, summary := [] } }

/-- Revision 0 holds the empty snapshot; branch `main` points to it. -/
def initial : Store :=
  { revs := [rev0], branches := [(mainBranch, 0)], proposals := [], nextProposal := 0, clock := 1 }

def head (s : Store) (b : String) : Option RevId := s.branches.lookup b

def getRev (s : Store) (i : RevId) : Option Revision := s.revs[i]?

/-- Point branch `b` at `i` (replacing any previous pointer). -/
def setBranch (bs : List (String × RevId)) (b : String) (i : RevId) : List (String × RevId) :=
  (b, i) :: bs.filter (·.1 != b)

theorem lookup_filter_ne {b b' : String} :
    ∀ bs : List (String × RevId), (bs.filter (·.1 != b)).lookup b' = if b' = b then none else bs.lookup b'
  | [] => by simp [List.lookup]
  | (k, v) :: rest => by
    by_cases hk : k = b
    · subst hk
      have ih := lookup_filter_ne (b := k) (b' := b') rest
      by_cases hb : b' = k
      · subst hb; simp [ih]
      · have : (b' == k) = false := by simp [hb]
        simp [List.lookup, this, ih, hb]
    · have hkb : ((k, v) :: rest).filter (·.1 != b) = (k, v) :: rest.filter (·.1 != b) := by
        have hkb' : (k != b) = true := by simp [hk]
        simp [List.filter, hkb']
      rw [hkb]
      have ih := lookup_filter_ne (b := b) (b' := b') rest
      by_cases hb : b' = k
      · subst hb; simp [List.lookup, hk]
      · have : (b' == k) = false := by simp [hb]
        simp only [List.lookup, this, ih]

theorem lookup_setBranch (bs : List (String × RevId)) (b b' : String) (i : RevId) :
    (setBranch bs b i).lookup b' = if b' = b then some i else bs.lookup b' := by
  unfold setBranch
  by_cases h : b' = b
  · subst h; simp [List.lookup]
  · have : (b' == b) = false := by simp [h]
    simp [List.lookup, this, lookup_filter_ne, h]

/-- The content-id map of a new snapshot `snap` whose first parent is `ps.head?`: the parent's map with the
changed ids written (`cmapFrom`), or a map built from nothing when there is no parent. -/
def cmapFor (revs : List Revision) (ps : List RevId) (snap : Snapshot) : { m : CidMap // m.Of snap } :=
  match ps.head? with
  | none => cmapOf snap
  | some p =>
    match revs[p]? with
    | none => cmapOf snap
    | some r => cmapFrom r.snapshot r.cmap.get r.cmap_of snap

/-- The ordered content map already has both columns of the canonical
listing. Reuse it without traversing the snapshot again or sorting or
zipping separate columns. Every byte of the listing still gets hashed. -/
def listingId (cm : CidMap) : Hash.ContentId :=
  Hash.snapshotIdOfSortedBA (cm.toList.map fun e => (e.1, e.2.hex))

private def streamTree (t : OTree Hash.ContentId) : Hash.ContentId :=
  ⟨Hash.sha256HexBA (t.foldl (fun acc k c => Fast.pStrBA c.hex (Fast.pStrBA k acc))
    (Fast.pVarBA t.size ByteArray.empty))⟩

private theorem streamTree_eq (t : OTree Hash.ContentId) : streamTree t = listingId (OMap.ofTree t) := by
  have pairs (l : List (String × Hash.ContentId)) (b : ByteArray) :
      l.foldl (fun acc p => Fast.pStrBA p.2.hex (Fast.pStrBA p.1 acc)) b =
        Hash.pairsBA (l.map fun p => (p.1, p.2.hex)) b := by
    induction l generalizing b with
    | nil => rfl
    | cons p ps ih => simp only [List.foldl_cons, List.map_cons, Hash.pairsBA, ih]
  unfold streamTree listingId Hash.snapshotIdOfSortedBA
  rw [Std.TreeMap.foldl_eq_foldl_toList, pairs, OMap.toList_ofTree, List.length_map, Std.TreeMap.length_toList]

/-- Stream the persistent tree into the canonical buffer. Neither a list
of entries nor a second list of hex pairs survives a revision write. -/
def streamListing (cm : CidMap) : Hash.ContentId :=
  Quotient.lift streamTree (fun a b (h : a.toList = b.toList) => by
    rw [streamTree_eq, streamTree_eq, OMap.ext (a := OMap.ofTree a) (b := OMap.ofTree b) h]) cm

@[csimp] theorem listingId_stream : @listingId = @streamListing := by
  funext cm
  induction cm using Quotient.inductionOn with
  | _ t => exact (streamTree_eq t).symm

theorem listingId_eq {cm : CidMap} {s : Snapshot} (h : cm.Of s) :
    listingId cm = Hash.snapshotId s := by
  unfold listingId Hash.snapshotId
  rw [Hash.snapshotIdOfSortedBA_eq, CidMap.toList_of h, List.map_map]
  have sorted := sortedL_map_snd (fun o => (Hash.contentIdOf o).hex) s.wf
  have hp : List.Pairwise (fun a b : String × String => decide (a.1 ≤ b.1) = true)
      (s.entries.map fun e => (e.1, (Hash.contentIdOf e.2).hex)) := by
    unfold SortedL at sorted
    rw [List.pairwise_map] at sorted
    exact sorted.imp fun hlt => by simpa using Std.le_of_lt hlt
  simp only [List.mergeSort_of_pairwise hp, Function.comp_def]

/-- The single write primitive: append a revision and point branch `b` at it.
Parents that do not exist are dropped, so ids of parents are always smaller. -/
def newRev (s : Store) (parents : List RevId) (snap : Snapshot)
    (author message : String) (time : Nat) (summary : List (PropId × VStatus)) : Revision :=
  let ps := parents.filter (· < s.revs.length)
  let cm := cmapFor s.revs ps snap
  { id := s.revs.length, parents := ps, snap := Thunk.pure snap, cmap := Thunk.pure cm.1, cmap_of := cm.2,
    sid := Thunk.mk fun _ => listingId cm.1,
    info := { author, message, time, txnId := s.clock, summary } }

theorem newRev_snapId (s : Store) (parents : List RevId) (snap : Snapshot) (author message : String)
    (time : Nat) (summary : List (PropId × VStatus)) :
    (s.newRev parents snap author message time summary).snapId = Hash.snapshotId snap := by
  simp only [newRev, Revision.snapId, Thunk.get]
  exact listingId_eq (cmapFor s.revs _ snap).2

/-- Retain only the selected parent index and the current writes in the
closure. Capturing the store would keep every prior list spine alive. -/
@[noinline] private def deferredListing {old : CidMap} (prior : Thunk (Listing.Receipt old))
    (next : CidMap) (keys : List ObjId) (frame : ∀ k, k ∉ keys → old.get? k = next.get? k)
    (sameCount : Bool) : Thunk (Listing.Receipt next) :=
  Thunk.mk fun _ => Listing.advance prior.get next keys frame sameCount

/-- `newRev` when the ids at which `snap` can differ from its first parent's snapshot are known: only `touched` are
written into the content-id map, instead of comparing the two snapshots (`newRevT_eq`). -/
def newRevT (s : Store) (parents : List RevId) (snap : Snapshot)
    (author message : String) (time : Nat) (summary : List (PropId × VStatus)) (touched : List ObjId)
    (hu : ∀ p r, (parents.filter (· < s.revs.length)).head? = some p → s.revs[p]? = some r →
      ∀ k, k ∉ touched → r.snapshot.get? k = snap.get? k) : Revision :=
  let ps := parents.filter (· < s.revs.length)
  -- Resolve once, outside every delayed computation. In particular, an
  -- EntryDelta is a function and must never close over the revision list.
  let parent : Option { r : Revision // ∀ k, k ∉ touched → r.snapshot.get? k = snap.get? k } :=
    match hp : ps.head? with
    | none => none
    | some p =>
      match hr : s.revs[p]? with
      | none => none
      | some r => some ⟨r, hu p r hp hr⟩
  let cm : { m : CidMap // m.Of snap } :=
    match parent with
    | none => cmapOf snap
    | some r => cmapWith r.val.snapshot r.val.cmap.get r.val.cmap_of snap touched r.property
  let base : Option { b : Snapshot // ∀ k, k ∉ touched → b.get? k = snap.get? k } :=
    parent.map fun r => ⟨r.val.snapshot, r.property⟩
  let delta : EntryDelta snap :=
    match base with
    | none => fullDelta snap
    | some b => touchedDelta b.val snap touched b.property
  let validation : Thunk (Txn.ValidationView snap) :=
    match parent with
    | none => Thunk.mk fun _ => Selection.fresh Txn.validationRow snap
    | some r =>
      let prior := r.val.validation
      Thunk.mk fun _ => Selection.refresh prior.get snap touched r.property
  let listing : Thunk (Listing.Receipt cm.1) :=
    match parent with
    | none => Thunk.mk fun _ => Listing.initial cm.1
    | some r => deferredListing r.val.listing cm.1 touched
        (fun k hk => by
          rw [r.val.cmap_of k, cm.2 k]
          exact congrArg (Option.map Hash.contentIdOf) (r.property k hk))
        (r.val.snapshot.size == snap.size)
  { id := s.revs.length, parents := ps, snap := Thunk.pure snap, cmap := Thunk.pure cm.1, cmap_of := cm.2,
    sid := Thunk.mk fun _ => Listing.identity listing.get, listing := listing,
    delta := delta, validation := validation,
    info := { author, message, time, txnId := s.clock, summary } }

theorem newRevT_eq (s : Store) (parents : List RevId) (snap : Snapshot) (author message : String) (time : Nat)
    (summary : List (PropId × VStatus)) (touched : List ObjId) hu :
    s.newRevT parents snap author message time summary touched hu = s.newRev parents snap author message time summary := by
  apply Revision.ext
  · rfl
  · rfl
  · rfl
  · rw [newRev_snapId]
    simp only [newRevT, Revision.snapId, thunk_get_mk, Listing.identity_eq]
    change listingId _ = _
    split
    · exact listingId_eq (cmapOf snap).2
    · rename_i r _
      exact listingId_eq (cmapWith r.val.snapshot r.val.cmap.get r.val.cmap_of snap touched r.property).2
  · rfl

/-- `commitRev` with the ids the new snapshot can differ at (`commitRevT_eq`). -/
def commitRevT (s : Store) (b : String) (parents : List RevId) (snap : Snapshot)
    (author message : String) (time : Nat) (summary : List (PropId × VStatus)) (touched : List ObjId)
    (hu : ∀ p r, (parents.filter (· < s.revs.length)).head? = some p → s.revs[p]? = some r →
      ∀ k, k ∉ touched → r.snapshot.get? k = snap.get? k) : Store × RevId :=
  ({ s with revs := s.revs ++ [s.newRevT parents snap author message time summary touched hu],
             branches := setBranch s.branches b s.revs.length, clock := s.clock + 1 }, s.revs.length)

def commitRev (s : Store) (b : String) (parents : List RevId) (snap : Snapshot)
    (author message : String) (time : Nat) (summary : List (PropId × VStatus)) : Store × RevId :=
  ({ s with revs := s.revs ++ [s.newRev parents snap author message time summary],
             branches := setBranch s.branches b s.revs.length, clock := s.clock + 1 }, s.revs.length)

theorem commitRevT_eq (s : Store) (b : String) (parents : List RevId) (snap : Snapshot) (author message : String)
    (time : Nat) (summary : List (PropId × VStatus)) (touched : List ObjId) hu :
    s.commitRevT b parents snap author message time summary touched hu = s.commitRev b parents snap author message time summary := by
  simp only [commitRevT, commitRev, newRevT_eq]

/-! ## Laws of `commitRev` -/

section
variable (s : Store) (b : String) (ps : List RevId) (snap : Snapshot) (au msg : String) (tm : Nat)
  (sm : List (PropId × VStatus))

theorem commitRev_id : (s.commitRev b ps snap au msg tm sm).2 = s.revs.length := rfl

/-- Every existing revision is unchanged. -/
theorem commitRev_immutable {i : RevId} {r : Revision} (h : s.getRev i = some r) :
    (s.commitRev b ps snap au msg tm sm).1.getRev i = some r := by
  have hi : i < s.revs.length := by
    simp only [getRev] at h
    exact (List.getElem?_eq_some_iff.1 h).1
  simp only [commitRev, getRev] at h ⊢
  rw [List.getElem?_append_left hi]
  exact h

/-- Only branch `b` moves. -/
theorem commitRev_branch_isolation {b' : String} (hb : b' ≠ b) :
    (s.commitRev b ps snap au msg tm sm).1.head b' = s.head b' := by
  simp [commitRev, head, lookup_setBranch, hb]

theorem commitRev_head : (s.commitRev b ps snap au msg tm sm).1.head b =
    some (s.commitRev b ps snap au msg tm sm).2 := by
  simp [commitRev, head, lookup_setBranch]

/-- The new revision holds exactly the committed snapshot. -/
theorem commitRev_get :
    ∃ r, (s.commitRev b ps snap au msg tm sm).1.getRev (s.commitRev b ps snap au msg tm sm).2 = some r ∧
      r.snapshot = snap ∧ r.id = s.revs.length ∧ r.parents = ps.filter (· < s.revs.length) ∧
      r.snapId = Hash.snapshotId snap ∧ r.info.summary = sm := by
  refine ⟨s.newRev ps snap au msg tm sm, ?_, rfl, rfl, rfl, newRev_snapId .., rfl⟩
  simp [commitRev, getRev]

theorem commitRev_revs_length : (s.commitRev b ps snap au msg tm sm).1.revs.length = s.revs.length + 1 := by
  simp [commitRev]

theorem commitRev_proposals : (s.commitRev b ps snap au msg tm sm).1.proposals = s.proposals := rfl
end

/-! ## The store invariant -/

structure Valid (s : Store) : Prop where
  ids : ∀ i r, s.getRev i = some r → r.id = i
  parents : ∀ i r, s.getRev i = some r → ∀ p ∈ r.parents, p < i
  wf : ∀ i r, s.getRev i = some r → r.snapshot.WF
  branches : ∀ b i, s.head b = some i → i < s.revs.length

theorem getRev_lt {s : Store} {i : RevId} {r : Revision} (h : s.getRev i = some r) : i < s.revs.length :=
  (List.getElem?_eq_some_iff.1 h).1

theorem getRev_of_lt {s : Store} {i : RevId} (h : i < s.revs.length) : ∃ r, s.getRev i = some r :=
  ⟨s.revs[i], by simp [getRev, h]⟩

theorem initial_valid : initial.Valid where
  ids i r h := by
    simp only [initial, getRev] at h
    cases i with
    | zero => simp at h; subst h; rfl
    | succ n => simp at h
  parents i r h := by
    simp only [initial, getRev] at h
    cases i with
    | zero => simp at h; subst h; simp [rev0]
    | succ n => simp at h
  wf i r h := by
    simp only [initial, getRev] at h
    cases i with
    | zero => simp at h; subst h; exact Snapshot.empty_wf
    | succ n => simp at h
  branches b i h := by
    simp only [initial, head, List.lookup] at h
    split at h
    · simp at h; subst h; simp [initial]
    · simp at h

theorem getRev_commitRev_cases (s : Store) (b : String) (ps : List RevId) (snap : Snapshot)
    (au msg : String) (tm : Nat) (sm : List (PropId × VStatus)) {i : RevId} {r : Revision}
    (h : (s.commitRev b ps snap au msg tm sm).1.getRev i = some r) :
    s.getRev i = some r ∨
      (i = s.revs.length ∧ r.snapshot = snap ∧ r.id = i ∧ r.parents = ps.filter (· < s.revs.length)) := by
  simp only [commitRev, getRev] at h
  by_cases hi : i < s.revs.length
  · left; rw [List.getElem?_append_left hi] at h; exact h
  · right
    rw [List.getElem?_append_right (Nat.le_of_not_lt hi)] at h
    have hi' : i = s.revs.length := by
      have := (List.getElem?_eq_some_iff.1 h).1
      simp only [List.length_singleton] at this
      exact Nat.le_antisymm (Nat.sub_eq_zero_iff_le.1 (Nat.lt_one_iff.1 this)) (Nat.le_of_not_lt hi)
    subst hi'
    simp at h
    subst h
    exact ⟨rfl, rfl, rfl, rfl⟩

/-- `commitRev` preserves the invariant when the snapshot is well formed. -/
theorem commitRev_valid {s : Store} (hv : s.Valid) (b : String) (ps : List RevId) {snap : Snapshot}
    (hw : snap.WF) (au msg : String) (tm : Nat) (sm : List (PropId × VStatus)) :
    (s.commitRev b ps snap au msg tm sm).1.Valid where
  ids i r h := by
    rcases getRev_commitRev_cases s b ps snap au msg tm sm h with h | ⟨_, _, hid, _⟩
    · exact hv.ids i r h
    · exact hid
  parents i r h := by
    rcases getRev_commitRev_cases s b ps snap au msg tm sm h with h | ⟨hi, _, _, hp⟩
    · exact hv.parents i r h
    · intro p hpm; rw [hp] at hpm; subst hi; simpa using (List.mem_filter.1 hpm).2
  wf i r h := by
    rcases getRev_commitRev_cases s b ps snap au msg tm sm h with h | ⟨_, hs, _, _⟩
    · exact hv.wf i r h
    · rw [hs]; exact hw
  branches b' i h := by
    rw [commitRev_revs_length]
    by_cases hb : b' = b
    · subst hb; rw [commitRev_head] at h; simp at h; subst h; simp [commitRev]
    · rw [commitRev_branch_isolation _ _ _ _ _ _ _ _ hb] at h
      exact Nat.lt_succ_of_lt (hv.branches b' i h)

/-- **Ancestry consistency**: parents of a revision have smaller ids, so the
parent relation is well founded and history is acyclic. -/
theorem ancestry_consistent {s : Store} (hv : s.Valid) {i : RevId} {r : Revision}
    (h : s.getRev i = some r) {p : RevId} (hp : p ∈ r.parents) : p < i :=
  hv.parents i r h p hp

/-! ## Branches -/

/-- Create branch `name` at revision `src` (any revision).  O(1): a pointer. -/
def createBranch (s : Store) (name : String) (src : RevId) : Except Rejection Store :=
  if (s.head name).isSome then .error (.branchExists name)
  else if src < s.revs.length then .ok { s with branches := setBranch s.branches name src }
  else .error (.noRevision src)

def deleteBranch (s : Store) (name : String) : Except Rejection Store :=
  if (s.head name).isSome then .ok { s with branches := s.branches.filter (·.1 != name) }
  else .error (.noBranch name)

theorem createBranch_head {s s' : Store} {name : String} {src : RevId}
    (h : s.createBranch name src = .ok s') : s'.head name = some src := by
  unfold createBranch at h
  split at h
  · simp at h
  · split at h
    · simp only [Except.ok.injEq] at h; subst h; simp [head, lookup_setBranch]
    · simp at h

theorem createBranch_revs {s s' : Store} {name : String} {src : RevId}
    (h : s.createBranch name src = .ok s') : s'.revs = s.revs := by
  unfold createBranch at h
  split at h
  · simp at h
  · split at h
    · simp only [Except.ok.injEq] at h; subst h; rfl
    · simp at h

theorem createBranch_other {s s' : Store} {name b : String} {src : RevId}
    (h : s.createBranch name src = .ok s') (hb : b ≠ name) : s'.head b = s.head b := by
  unfold createBranch at h
  split at h
  · simp at h
  · split at h
    · simp only [Except.ok.injEq] at h; subst h; simp [head, lookup_setBranch, hb]
    · simp at h

theorem createBranch_valid {s s' : Store} (hv : s.Valid) {name : String} {src : RevId}
    (h : s.createBranch name src = .ok s') : s'.Valid := by
  have hr := createBranch_revs h
  have hlt : src < s.revs.length := by
    unfold createBranch at h
    split at h
    · simp at h
    · split at h
      · assumption
      · simp at h
  have hg : ∀ i, s'.getRev i = s.getRev i := fun i => by simp [getRev, hr]
  refine ⟨fun i r h => hv.ids i r (by rwa [← hg]), fun i r h => hv.parents i r (by rwa [← hg]),
    fun i r h => hv.wf i r (by rwa [← hg]), fun b i hb => ?_⟩
  rw [hr]
  by_cases hbn : b = name
  · subst hbn; rw [createBranch_head h] at hb; simp at hb; subst hb; exact hlt
  · rw [createBranch_other h hbn] at hb; exact hv.branches b i hb

theorem deleteBranch_head {s s' : Store} {name : String} (h : s.deleteBranch name = .ok s') :
    s'.head name = none := by
  unfold deleteBranch at h
  split at h
  · simp only [Except.ok.injEq] at h; subst h; simp [head, lookup_filter_ne]
  · simp at h

theorem deleteBranch_other {s s' : Store} {name b : String} (h : s.deleteBranch name = .ok s')
    (hb : b ≠ name) : s'.head b = s.head b := by
  unfold deleteBranch at h
  split at h
  · simp only [Except.ok.injEq] at h; subst h; simp [head, lookup_filter_ne, hb]
  · simp at h

/-! ## Ancestry -/

def parentsOf (s : Store) (i : RevId) : List RevId :=
  match s.getRev i with
  | some r => r.parents
  | none => []

/-- `IsAncestor s a b`: `a` is `b` or an ancestor of one of `b`'s parents. -/
inductive IsAncestor (s : Store) : RevId → RevId → Prop
  | refl : IsAncestor s a a
  | parent : s.getRev b = some r → p ∈ r.parents → IsAncestor s a p → IsAncestor s a b

theorem IsAncestor.of_parent {s : Store} {x i p : RevId} (hx : IsAncestor s x i)
    (hp : p ∈ s.parentsOf x) : IsAncestor s p i := by
  unfold parentsOf at hp
  split at hp
  · next r hr =>
    induction hx with
    | refl => exact .parent hr hp .refl
    | parent hb hpm _ ih => exact .parent hb hpm (ih hr)
  · simp at hp

/-- Breadth-first ancestor enumeration (worklist, visited list, fuel). -/
def ancIter (s : Store) : Nat → List RevId → List RevId → List RevId
  | 0, _, acc => acc
  | _ + 1, [], acc => acc
  | n + 1, x :: xs, acc =>
    if acc.contains x then ancIter s n xs acc
    else ancIter s n (xs ++ s.parentsOf x) (acc ++ [x])

/-- Enough fuel to visit every revision and every parent edge. -/
def fuel (s : Store) : Nat := s.revs.length + (s.revs.map (·.parents.length)).sum + 1

/-- Ancestors of `i` (including `i`), in breadth-first order. -/
def ancestors (s : Store) (i : RevId) : List RevId := ancIter s s.fuel [i] []

theorem ancIter_sound (s : Store) (i : RevId) :
    ∀ (n : Nat) (work acc : List RevId), (∀ x ∈ work, IsAncestor s x i) → (∀ x ∈ acc, IsAncestor s x i) →
      ∀ x ∈ ancIter s n work acc, IsAncestor s x i
  | 0, _, _, _, ha => ha
  | _ + 1, [], _, _, ha => ha
  | n + 1, y :: ys, acc, hw, ha => by
    simp only [ancIter]
    split
    · exact ancIter_sound s i n ys acc (fun x hx => hw x (List.mem_cons_of_mem _ hx)) ha
    · apply ancIter_sound s i n
      · intro x hx
        rcases List.mem_append.1 hx with hx | hx
        · exact hw x (List.mem_cons_of_mem _ hx)
        · exact IsAncestor.of_parent (hw y (by simp)) hx
      · intro x hx
        rcases List.mem_append.1 hx with hx | hx
        · exact ha x hx
        · simp at hx; subst hx; exact hw _ (by simp)

theorem ancestors_sound (s : Store) (i : RevId) {x : RevId} (h : x ∈ s.ancestors i) : IsAncestor s x i :=
  ancIter_sound s i _ [i] [] (by simp; exact .refl) (by simp) x h

/-- The log of a revision: its ancestors' revisions, breadth first. -/
def log (s : Store) (i : RevId) : List Revision := (s.ancestors i).filterMap s.getRev

def pickMax : List Nat → Option Nat
  | [] => none
  | x :: xs => match pickMax xs with
    | none => some x
    | some m => some (max x m)

theorem pickMax_mem : ∀ {l : List Nat} {m : Nat}, pickMax l = some m → m ∈ l
  | [], _, h => by simp [pickMax] at h
  | x :: xs, m, h => by
    simp only [pickMax] at h
    split at h
    · simp at h; subst h; simp
    · next m' hm' =>
      simp only [Option.some.injEq] at h
      subst h
      rcases Nat.le_total x m' with hle | hle
      · rw [Nat.max_eq_right hle]; exact List.mem_cons_of_mem _ (pickMax_mem hm')
      · rw [Nat.max_eq_left hle]; simp

/-- Common ancestors of `a` and `b`, choosing the one with the largest id
(deterministic tie-break; ids grow along history, so no other common ancestor
is a descendant of it).  Symmetric by construction. -/
def commonAncestor (s : Store) (a b : RevId) : Option RevId :=
  let lo := min a b
  let hi := max a b
  pickMax ((s.ancestors lo).filter fun x => (s.ancestors hi).contains x)

theorem commonAncestor_comm (s : Store) (a b : RevId) : s.commonAncestor a b = s.commonAncestor b a := by
  simp [commonAncestor, Nat.min_comm, Nat.max_comm]

/-- **Soundness of the common ancestor**: it is an ancestor of both inputs. -/
theorem commonAncestor_sound {s : Store} {a b c : RevId} (h : s.commonAncestor a b = some c) :
    IsAncestor s c a ∧ IsAncestor s c b := by
  have hm := pickMax_mem h
  rw [List.mem_filter] at hm
  have h1 := ancestors_sound s _ hm.1
  have h2 := ancestors_sound s _ (by simpa using hm.2)
  rcases Nat.le_total a b with hle | hle
  · rw [Nat.min_eq_left hle] at h1; rw [Nat.max_eq_right hle] at h2; exact ⟨h1, h2⟩
  · rw [Nat.min_eq_right hle] at h1; rw [Nat.max_eq_left hle] at h2; exact ⟨h2, h1⟩

/-- Object-level diff between two revisions. -/
def diffRevs (s : Store) (a b : RevId) : Option Diff :=
  match s.getRev a, s.getRev b with
  | some ra, some rb => some (diff ra.snapshot rb.snapshot)
  | _, _ => none

end Store
end Noema
