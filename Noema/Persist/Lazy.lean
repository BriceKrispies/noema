import Noema.Persist.Decode
import Noema.Persist.EntryEdits
/-!
# Opening a store lazily (WG-6473)

`decodeStore` rebuilds every revision of a database image and checks all of it: every object row, every
revision's entries, every snapshot id.  Its cost is the size of the store times the number of revisions, paid
on every open.  This module holds the pure parts of the lazy open that the shell (`NoemaShell.Store`) uses
instead; `decodeStore` stays the specification and the full check (`noema --db integrity`).

* A revision row is checked on its own (`decodeRevHead`): the same checks `decodeRev` makes before the entries.
* A revision's entries are its edit script run over its first parent's entries (`listingOf`, over arrays:
  `applyEditsArr`, proved equal to `applyEdits`).
* An object row is checked exactly as `decodeStore` checks it (`decObjRowE`), and an object table holds every
  object with the proof that its content id is its own (`CObj`), so a revision's content-id map is read off the
  table: nothing is hashed again.
* `lazyRev` makes a `Revision` whose snapshot, content-id map and snapshot id are computed when first read, from
  a listing and the table.  Its snapshot id is computed from its entries, so it equals `snapshotId` of its
  snapshot by construction (`lazyRev_snapId`); the stored id is compared by whoever reads the row
  (`checkListing`).
-/
namespace Noema.Persist
open Noema.Canon Noema.Hash

/-- An entry of a stored snapshot as the edit rows hold it: object id and content id (hex). -/
abbrev Pair := String × String

/-! ## Revision rows -/

/-- A revision row, checked: what `decodeRev` checks before the entries, and the stored snapshot id. -/
structure RevHead where
  id : Nat
  parents : List RevId
  info : RevInfo
  snapshotId : String
  deriving Repr, Inhabited

/-- The checks of `decodeRev` on the row itself, in the same order and with the same errors. -/
def decodeRevHead (i : Nat) (row : RevRow) : Except PersistError RevHead :=
  if row.id ≠ i then .error (.badRevisionId i row.id)
  else match unhex row.parents with
    | none => .error (.badHex s!"revision {i} parents")
    | some pb =>
      match decodeAll decParents pb with
      | none => .error (.badEncoding s!"revision {i} parents")
      | some ps =>
        if encParents ps ≠ pb then .error (.nonCanonical s!"revision {i} parents")
        else match badParent? i ps with
          | some p => .error (.badParent i p)
          | none =>
            match unhex row.info with
            | none => .error (.badHex s!"revision {i} meta")
            | some ib =>
              match decodeAll decRevInfo ib with
              | none => .error (.badEncoding s!"revision {i} meta")
              | some info =>
                if encRevInfo info ≠ ib then .error (.nonCanonical s!"revision {i} meta")
                else .ok { id := i, parents := ps, info, snapshotId := row.snapshotId }

theorem decodeRevHead_parents {i : Nat} {row : RevRow} {h : RevHead} (hd : decodeRevHead i row = .ok h) :
    h.id = i ∧ ∀ p ∈ h.parents, p < i := by
  unfold decodeRevHead at hd
  split at hd
  · contradiction
  split at hd
  · contradiction
  split at hd
  · contradiction
  split at hd
  · contradiction
  split at hd
  · contradiction
  next hbp =>
  split at hd
  · contradiction
  split at hd
  · contradiction
  split at hd
  · contradiction
  simp only [Except.ok.injEq] at hd
  subst hd
  refine ⟨rfl, fun p hp => ?_⟩
  have := List.find?_eq_none.1 hbp p hp
  simpa using this

/-! ## The object table -/

/-- An object with its content id (hex), with the proof that the id is the object's. -/
abbrev CObj := { p : String × SemObject // (contentIdOf p.2).hex = p.1 }

/-- Objects by content id. -/
abbrev ObjTable := Std.HashMap String CObj

/-- Check one object row as `decodeStore` does (`decObjRowE`), with the proof of its content id. -/
def checkObjRow (r : ObjRow) : Except PersistError CObj :=
  match h : decObjRowE r with
  | .ok p => .ok ⟨p, decObjRowE_ok h⟩
  | .error e => .error e

/-- Add a checked object; a content id already present is a duplicate (equal objects) or a collision. -/
def ObjTable.add (t : ObjTable) (c : CObj) : Except PersistError ObjTable :=
  match t[c.1.1]? with
  | some c' => if c'.1.2 = c.1.2 then .error (.duplicateObject c.1.1) else .error (.hashCollision c.1.1)
  | none => .ok (t.insert c.1.1 c)

/-! ## Listings -/

/-- The first parent of a revision, when it is an earlier revision. -/
def firstParent (h : RevHead) : Option Nat := h.parents.head?

/-- The entries of revision `i`: its script (`edits[i]`) run over its first parent's entries.  `none` when a
script does not fit its base. -/
def listingOf (heads : Array RevHead) (edits : Array (List (Edit Pair))) (i : Nat) : Option (Array Pair) :=
  let base : Option (Array Pair) :=
    match heads[i]?.bind firstParent with
    | some p => if _h : p < i then listingOf heads edits p else none
    | none => some #[]
  base.bind (applyEditsArr ((edits[i]?).getD []))
termination_by i

/-- Keys strictly increasing, by adjacent pairs. -/
def sortedArr (l : Array Pair) : Bool :=
  (List.range (l.size - 1)).all fun j =>
    match l[j]?, l[j + 1]? with
    | some a, some b => decide (a.1 < b.1)
    | _, _ => false

/-- A listing as the rows of revision `i` stated it: keys in order and the stored snapshot id. -/
def checkListing (i : Nat) (stored : String) (l : Array Pair) : Except PersistError Unit :=
  if !sortedArr l then .error (.snapshotNotWF i)
  else if (snapshotIdOfCids (l.toList.map Prod.fst) (l.toList.map fun p => (⟨p.2⟩ : ContentId))).hex = stored
  then .ok ()
  else .error (.snapshotIdMismatch i)

/-! ## Revisions read on first use -/

/-- Entries and content ids of a listing, with the proof that each content id is its object's; `none` when an
object is missing from the table. -/
def entriesOf (tbl : ObjTable) :
    List Pair → Option { p : List (ObjId × SemObject) × List ContentId // p.2 = p.1.map fun e => contentIdOf e.2 }
  | [] => some ⟨([], []), rfl⟩
  | (id, c) :: rest =>
    match tbl[c]?, entriesOf tbl rest with
    | some o, some r => some ⟨((id, o.1.2) :: r.1.1, ⟨o.1.1⟩ :: r.1.2), by
        have h1 : (⟨o.1.1⟩ : ContentId) = contentIdOf o.1.2 := by
          cases hc : contentIdOf o.1.2
          have := o.2
          rw [hc] at this
          simp only at this
          rw [this]
        simp [h1, r.2]⟩
    | _, _ => none

/-- A snapshot with its content-id map. -/
abbrev SnapCids := (s : Snapshot) × { m : CidMap // m.Of s }

def SnapCids.empty : SnapCids := ⟨Snapshot.empty, OMap.empty, CidMap.of_empty⟩

/-- The snapshot of a listing from the table, with its content-id map (nothing hashed).  A listing that does not
fit (an object missing, keys out of order) gives the empty snapshot; the shell checks every listing before it
builds a revision from it (`checkScripts`), so that case is not reached. -/
def snapOfListing (tbl : ObjTable) (l : Array Pair) : SnapCids :=
  match entriesOf tbl l.toList with
  | some ⟨(es, cs), h⟩ => if hw : SortedL es then ⟨Snapshot.ofList es, cmapOfRows es cs, cmapOfRows_of hw h⟩
    else SnapCids.empty
  | none => SnapCids.empty

/-- A revision whose snapshot, content-id map and snapshot id are computed when first read. -/
def lazyRev (h : RevHead) (t : Thunk SnapCids) : Revision :=
  { id := h.id, parents := h.parents, info := h.info,
    snap := t.map (fun x : SnapCids => x.1), cmap := t.map (fun x : SnapCids => x.2.1),
    cmap_of := show t.get.2.1.Of t.get.1 from t.get.2.2,
    sid := t.map fun x => snapshotIdOfCids (x.1.entries.map Prod.fst) (x.2.1.toList.map Prod.snd) }

theorem lazyRev_snapshot (h : RevHead) (t : Thunk SnapCids) : (lazyRev h t).snapshot = t.get.1 := rfl

/-- The snapshot id of a lazily read revision is the id of its snapshot. -/
theorem lazyRev_snapId (h : RevHead) (t : Thunk SnapCids) : (lazyRev h t).snapId = snapshotId (lazyRev h t).snapshot := by
  show snapshotIdOfCids (t.get.1.entries.map Prod.fst) (t.get.2.1.toList.map Prod.snd) = snapshotId t.get.1
  rw [CidMap.cids_of t.get.2.2]
  exact snapshotIdOfCids_eq _

/-! ## Checking every script once -/

/-- The revisions whose listing is still needed as a first parent after revision `i`: the last revision that
names each one as its first parent. -/
def lastUse (heads : Array RevHead) : Array Nat := Id.run do
  let mut u : Array Nat := Array.replicate heads.size 0
  for h in heads do
    match firstParent h with
    | some p => u := u.setIfInBounds p h.id
    | none => pure ()
  pure u

/-- Run every revision's script once, in order, keeping a listing only while a later revision still needs it:
every script fits its base, every listing is in key order, and every content id a script inserts is in the
table.  The snapshot ids are not checked here (`checkListing` does that for a revision that is read). -/
def checkScripts (heads : Array RevHead) (edits : Array (List (Edit Pair))) (tbl : ObjTable) :
    Except PersistError Unit := Id.run do
  let use := lastUse heads
  let mut ls : Array (Option (Array Pair)) := Array.replicate heads.size none
  for h in heads do
    let i := h.id
    for e in (edits[i]?).getD [] do
      match e with
      | .ins (_, c) => if !tbl.contains c then return .error (.missingObject i c)
      | _ => pure ()
    let base? : Option (Array Pair) :=
      match firstParent h with
      | some p => (ls[p]?).join
      | none => some #[]
    match base? with
    | none => return .error (.badEntryOrder i)
    | some base =>
      match applyEditsArr ((edits[i]?).getD []) base with
      | none => return .error (.badEntryOrder i)
      | some l =>
        if !sortedArr l then return .error (.snapshotNotWF i)
        ls := ls.setIfInBounds i (if (use[i]?).getD 0 > i then some l else none)
        -- drop the parent's listing once its last child is done
        match firstParent h with
        | some p => if (use[p]?).getD 0 ≤ i then ls := ls.setIfInBounds p none
        | none => pure ()
  pure (.ok ())

end Noema.Persist
