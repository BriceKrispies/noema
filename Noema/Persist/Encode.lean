import Noema.Persist.Rows
import Noema.Graph.Hash
/-!
# Store to rows

`encodeStore` is the whole-store image; `rowsForCommit` is the part a commit
must write.  Snapshots are stored in full per revision (`revision_entries`:
one row per entry); objects are stored once per content id (`objects`).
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

def objRow (o : SemObject) : ObjRow :=
  { contentId := (contentIdOf o).hex, kind := o.kind, bytes := hexStr (encObject o) }

def entryRowsFrom (rev : Nat) : Nat → List (ObjId × SemObject) → List EntryRow
  | _, [] => []
  | i, e :: es => { rev := rev, pos := i, objId := e.1, contentId := (contentIdOf e.2).hex } ::
      entryRowsFrom rev (i + 1) es

def entryRows (r : Revision) : List EntryRow := entryRowsFrom r.id 0 r.snapshot.entries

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

/-- Rows to write when store `s` grows into `s'` by appending revisions. -/
def rowsForCommit (s s' : Store) : Delta :=
  let new := s'.revs.drop s.revs.length
  { objects := new.flatMap objRowsOf
    revisions := new.map revRow
    entries := new.flatMap entryRows
    branches := if branchRowsFrom 0 s'.branches = branchRowsFrom 0 s.branches then none
                else some (branchRowsFrom 0 s'.branches)
    proposals := if proposalRowsFrom 0 s'.proposals = proposalRowsFrom 0 s.proposals then none
                 else some (proposalRowsFrom 0 s'.proposals)
    clock := s'.clock
    nextProposal := s'.nextProposal }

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
  simp only [Rows.merge, rowsForCommit, encodeStore, objectRows, hd, hb, hp, h, List.map_append,
    List.flatMap_append, List.foldl_append]

end Noema.Persist
