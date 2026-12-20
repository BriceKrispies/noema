import Noema.Persist.Rows
import Noema.Graph.Hash
import Noema.Persist.HexFast
/-!
# Store to rows

`encodeStore` is the whole-store image; `rowsForCommit` is the part a commit
must write.  The row model holds snapshots in full per revision (`revision_entries`:
one row per entry; the shell stores them as edits against the first parent,
`Noema.Persist.EntryEdits`); objects are stored once per content id (`objects`).
Reconstruction of a revision's snapshot is therefore a plain read of its
entries, and `decodeStore_encodeStore` is its correctness theorem.

Append-only tables (`objects`, `revisions`, `revision_entries`) only gain
rows on a commit; `branches`, `proposals` and `meta` are small mutable tables
that a commit may replace (`Delta`).
-/
namespace Noema.Persist
open Noema.Canon Noema.Hash

/-- Current schema version. -/
def currentVersion : Nat := 2

/-! ## Rows of one revision -/

/-- The hexadecimal text of an object's canonical encoding: the `bytes` column of its row. -/
def objHex (o : SemObject) : String := hexStr (encObject o)

/-- `objHex`, from the encoding as a byte array (WG-6436); its compiled code. -/
def objHexBA (o : SemObject) : String := hexStrBA (Fast.encObjectBA o)

@[csimp] theorem objHex_eq_objHexBA : @objHex = @objHexBA := by
  funext o; simp only [objHex, objHexBA, hexStrBA_eq, Fast.encObjectBA_bytes]

def objRow (o : SemObject) : ObjRow :=
  { contentId := (contentIdOf o).hex, kind := o.kind, bytes := objHex o }

def entryRowsFrom (rev : Nat) : Nat → List (ObjId × SemObject) → List EntryRow
  | _, [] => []
  | i, e :: es => { rev := rev, pos := i, objId := e.1, contentId := (contentIdOf e.2).hex } ::
      entryRowsFrom rev (i + 1) es

/-- The entry rows from the entries' content ids as given (not hashed again). -/
def entryRowsC (rev : Nat) : Nat → List (ObjId × SemObject) → List ContentId → List EntryRow
  | i, e :: es, c :: cs => { rev := rev, pos := i, objId := e.1, contentId := c.hex } ::
      entryRowsC rev (i + 1) es cs
  | _, _, _ => []

theorem entryRowsC_eq (rev : Nat) : ∀ (es : List (ObjId × SemObject)) (i : Nat),
    entryRowsC rev i es (es.map fun e => contentIdOf e.2) = entryRowsFrom rev i es
  | [], _ => rfl
  | e :: es, i => by simp [entryRowsC, entryRowsFrom, entryRowsC_eq rev es (i + 1)]

/-- A revision's entry rows, from the content ids it carries. -/
def entryRows (r : Revision) : List EntryRow := entryRowsC r.id 0 r.snapshot.entries r.cids

theorem entryRows_eq (r : Revision) : entryRows r = entryRowsFrom r.id 0 r.snapshot.entries := by
  unfold entryRows; rw [r.cids_eq]; exact entryRowsC_eq _ _ _

/-- The object rows a revision needs (with repetitions). -/
def objRowsOf (r : Revision) : List ObjRow := r.snapshot.entries.map fun e => objRow e.2

def revRow (r : Revision) : RevRow :=
  { id := r.id, parents := hexStr (encParents r.parents), snapshotId := r.snapId.hex,
    info := hexStr (encRevInfo r.info) }

def branchRowsFrom : Nat → List (String × RevId) → List BranchRow
  | _, [] => []
  | i, b :: bs => { pos := i, name := b.1, rev := b.2 } :: branchRowsFrom (i + 1) bs

def proposalRowsFrom : Nat → List Proposal → List ProposalRow
  | _, [] => []
  | i, p :: ps => { pos := i, id := p.id, state := pstateName p.state, body := hexStr (encProposal p) } ::
      proposalRowsFrom (i + 1) ps

/-- Append `x` unless it is already present (first occurrence wins). -/
def addNew {α : Type} [DecidableEq α] (acc : List α) (x : α) : List α :=
  if x ∈ acc then acc else acc ++ [x]

/-- The object table: one row per distinct object, in order of first use. -/
def objectRows (s : Store) : List ObjRow := (s.revs.flatMap objRowsOf).foldl addNew []

def encodeStore (s : Store) : Rows where
  version := currentVersion
  clock := s.clock
  nextProposal := s.nextProposal
  objects := objectRows s
  revisions := s.revs.map revRow
  entries := s.revs.flatMap entryRows
  branches := branchRowsFrom 0 s.branches
  proposals := proposalRowsFrom 0 s.proposals
  verification := []
  traces := []
  artifacts := []
  provenance := []
  deployments := []

/-! ## Incremental writes -/

/-- The object rows of entries `es` (with content ids `cs`) that are not the entry at the head of `k` once
`k` is advanced to the entry's id: those of an unchanged entry are already stored, and nothing is hashed or
encoded for them.  This is what keeps the cost of a commit independent of the size of the snapshot. -/
def freshRows : Known → List (ObjId × SemObject) → List ContentId → List ObjRow
  | k, e :: es, c :: cs =>
    let k' := k.seek e.1
    (if k'.hit e then [] else [{ contentId := c.hex, kind := e.2.kind, bytes := objHex e.2 }]) ++
      freshRows k' es cs
  | _, _, _ => []

/-- The object rows revision `r` adds to those of the revisions `pre` before it. -/
def freshObjRows (pre : List Revision) (r : Revision) : List ObjRow :=
  match r.parents.head?.bind (fun i => pre[i]?) with
  | none => objRowsOf r
  | some p => (r.delta p.snapshot).val.map fun e =>
    { contentId := (match r.cmap.get.get? e.1 with | some c => c.hex | none => (contentIdOf e.2).hex), kind := e.2.kind, bytes := objHex e.2 }

/-- The object rows of the new revisions `new` (after `pre`) that their parents do not already have. -/
def deltaObjs : List Revision → List Revision → List ObjRow
  | _, [] => []
  | pre, r :: rs => freshObjRows pre r ++ deltaObjs (pre ++ [r]) rs

/-- What a commit writes: new object rows (to be inserted unless already
present), the new revisions with their entries, and replacements for the
small mutable tables when they changed. -/
structure Delta where
  objects : List ObjRow
  revisions : List RevRow
  entries : List EntryRow
  branches : Option (List BranchRow)
  proposals : Option (List ProposalRow)
  clock : Nat
  nextProposal : Nat
  deriving Repr, DecidableEq

/-- Common commit data. A row image needs all entries. The edit-script
writer consumes the same objects and metadata but represents entries by
parent-relative edits and never materializes their expanded rows. -/
def commitDelta (s s' : Store) (expand : List Revision → List EntryRow) : Delta :=
  let new := s'.revs.drop s.revs.length
  { objects := deltaObjs s.revs new
    revisions := new.map revRow
    entries := expand new
    branches := if branchRowsFrom 0 s'.branches = branchRowsFrom 0 s.branches then none
                else some (branchRowsFrom 0 s'.branches)
    proposals := if proposalRowsFrom 0 s'.proposals = proposalRowsFrom 0 s.proposals then none
                 else some (proposalRowsFrom 0 s'.proposals)
    clock := s'.clock
    nextProposal := s'.nextProposal }

def rowsForCommit (s s' : Store) : Delta :=
  commitDelta s s' (·.flatMap entryRows)

def rowsForEdits (s s' : Store) : Delta :=
  commitDelta s s' (fun _ => [])

/-- Apply a delta to a database image (what the SQL of `appendCommit` does). -/
def Rows.merge (r : Rows) (d : Delta) : Rows :=
  { r with
    clock := d.clock
    nextProposal := d.nextProposal
    objects := d.objects.foldl addNew r.objects
    revisions := r.revisions ++ d.revisions
    entries := r.entries ++ d.entries
    branches := d.branches.getD r.branches
    proposals := d.proposals.getD r.proposals }

theorem addNew_of_mem {α : Type} [DecidableEq α] {acc : List α} {x : α} (h : x ∈ acc) : addNew acc x = acc := by
  simp [addNew, h]

theorem mem_addNew_of_mem {α : Type} [DecidableEq α] {acc : List α} {x y : α} (h : x ∈ acc) :
    x ∈ addNew acc y := by
  unfold addNew; split <;> simp_all

theorem mem_foldl_addNew_of_mem {α : Type} [DecidableEq α] {x : α} :
    ∀ (l acc : List α), x ∈ acc → x ∈ l.foldl addNew acc
  | [], _, h => h
  | _ :: l, _, h => mem_foldl_addNew_of_mem l _ (mem_addNew_of_mem h)

theorem mem_foldl_addNew_of_mem_list {α : Type} [DecidableEq α] {x : α} :
    ∀ (l acc : List α), x ∈ l → x ∈ l.foldl addNew acc
  | [], _, h => by simp at h
  | a :: l, acc, h => by
    rw [List.foldl_cons]
    rcases List.mem_cons.1 h with rfl | h
    · refine mem_foldl_addNew_of_mem l _ ?_
      unfold addNew; split <;> simp_all
    · exact mem_foldl_addNew_of_mem_list l _ h

/-- Leaving out the object rows of unchanged entries changes nothing once the rows of the entries they
equal are in the table. -/
theorem freshRows_fold : ∀ (es : List (ObjId × SemObject)) (k : Known) (acc : List ObjRow),
    (∀ x ∈ k, objRow x.1.2 ∈ acc) →
    (freshRows k es (es.map fun e => contentIdOf e.2)).foldl addNew acc =
      (es.map fun e => objRow e.2).foldl addNew acc
  | [], _, _, _ => rfl
  | e :: es, k, acc, hk => by
    have hk' : ∀ x ∈ k.seek e.1, objRow x.1.2 ∈ acc := fun x hx => hk x (Known.seek_mem hx)
    simp only [List.map_cons, freshRows, List.foldl_append, List.foldl_cons]
    by_cases hh : (k.seek e.1).hit e = true
    · have hmem : objRow e.2 ∈ acc := by
        unfold Known.hit at hh
        split at hh
        · next x t hx =>
          have h1 : x ∈ k.seek e.1 := by rw [hx]; exact List.mem_cons_self ..
          have := sameEntry_eq hh
          rw [← this]; exact hk' x h1
        · contradiction
      simp only [hh, ↓reduceIte, addNew_of_mem hmem]
      exact freshRows_fold es (k.seek e.1) acc hk'
    · simp only [hh, ↓reduceIte, Bool.false_eq_true, objRow]
      exact freshRows_fold es (k.seek e.1) _ (fun x hx => mem_addNew_of_mem (hk' x hx))

private theorem changed_fold (p : Snapshot) (es : List (ObjId × SemObject)) (acc : List ObjRow)
    (h : ∀ e ∈ p.entries, objRow e.2 ∈ acc) :
    ((es.filter fun e => !sameAt p e).map fun e => objRow e.2).foldl addNew acc =
      (es.map fun e => objRow e.2).foldl addNew acc := by
  induction es generalizing acc with
  | nil => rfl
  | cons e es ih =>
    cases he : sameAt p e with
    | true =>
      have hm : objRow e.2 ∈ acc := h _ (Snapshot.mem_of_get? (sameAt_eq he))
      simp only [List.filter_cons, he, Bool.not_true, Bool.false_eq_true, ↓reduceIte,
        List.map_cons, List.foldl_cons, addNew_of_mem hm, ih acc h]
    | false =>
      simp only [List.filter_cons, he, Bool.not_false, ↓reduceIte, List.map_cons, List.foldl_cons]
      exact ih _ fun x hx => mem_addNew_of_mem (h x hx)

theorem deltaObjs_fold : ∀ (new pre : List Revision) (acc : List ObjRow),
    (∀ q ∈ pre, ∀ x ∈ objRowsOf q, x ∈ acc) →
    (deltaObjs pre new).foldl addNew acc = (new.flatMap objRowsOf).foldl addNew acc
  | [], _, _, _ => rfl
  | r :: rs, pre, acc, h => by
    simp only [deltaObjs, List.flatMap_cons, List.foldl_append]
    have h1 : (freshObjRows pre r).foldl addNew acc = (objRowsOf r).foldl addNew acc := by
      unfold freshObjRows objRowsOf
      split
      · rfl
      next p hp =>
        obtain ⟨i, _, hi⟩ := Option.bind_eq_some_iff.mp hp
        have hm : p ∈ pre := List.mem_of_getElem? hi
        rw [(r.delta p.snapshot).2]
        unfold changedEntries
        refine Eq.trans (congrArg (fun rows : List ObjRow => rows.foldl addNew acc) ?_) (changed_fold p.snapshot r.snapshot.entries acc ?_)
        · apply List.map_congr_left
          intro e he
          have hg : r.snapshot.get? e.1 = some e.2 := by
            rw [Snapshot.get?_eq_lookup]
            exact (lookup_eq_some_iff_mem r.snapshot.wf).2 (List.mem_filter.mp he).1
          unfold Revision.snapshot at hg
          rw [r.cmap_of e.1, hg]
          rfl
        · exact fun e he => h p hm _ (List.mem_map.mpr ⟨e, he, rfl⟩)
    rw [h1]
    apply deltaObjs_fold rs (pre ++ [r])
    intro q hq x hx
    rcases List.mem_append.1 hq with hq | hq
    · exact mem_foldl_addNew_of_mem _ _ (h q hq x hx)
    · rw [List.mem_singleton.1 hq] at hx
      exact mem_foldl_addNew_of_mem_list _ _ hx

/-- **Incremental write equivalence**: writing only the delta of a commit gives
exactly the image of rewriting the whole store. -/
theorem merge_rowsForCommit {s s' : Store} {new : List Revision} (h : s'.revs = s.revs ++ new) :
    (encodeStore s).merge (rowsForCommit s s') = encodeStore s' := by
  have hd : List.drop s.revs.length (s.revs ++ new) = new := by simp
  have hb : (if branchRowsFrom 0 s'.branches = branchRowsFrom 0 s.branches then none
      else some (branchRowsFrom 0 s'.branches) : Option (List BranchRow)).getD (branchRowsFrom 0 s.branches)
      = branchRowsFrom 0 s'.branches := by
    split <;> simp_all
  have hp : (if proposalRowsFrom 0 s'.proposals = proposalRowsFrom 0 s.proposals then none
      else some (proposalRowsFrom 0 s'.proposals) : Option (List ProposalRow)).getD (proposalRowsFrom 0 s.proposals)
      = proposalRowsFrom 0 s'.proposals := by
    split <;> simp_all
  have hdo : (deltaObjs s.revs new).foldl addNew (objectRows s) =
      (new.flatMap objRowsOf).foldl addNew (objectRows s) := by
    apply deltaObjs_fold
    intro q hq x hx
    unfold objectRows
    exact mem_foldl_addNew_of_mem_list _ _ (List.mem_flatMap.2 ⟨q, hq, hx⟩)
  simp only [Rows.merge, rowsForCommit, commitDelta, encodeStore, hd, hb, hp, h, List.map_append]
  rw [hdo]
  simp only [objectRows, h, List.flatMap_append, List.foldl_append]

end Noema.Persist
