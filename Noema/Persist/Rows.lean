import Noema.Persist.Codec
/-!
# The row model

`Rows` is the pure image of a SQLite database: one list of rows per table, in
the order the shell reads them back (`ORDER BY` the key and `pos` columns).
SQLite is untrusted input, so everything the shell reads is turned into
`Rows` and then validated by `Noema.Persist.decodeStore`.

Tables (schema version 2; version 1 has no `deployments` table):

| table              | columns |
|--------------------|---------|
| `meta`             | `schema_version`, `clock`, `next_proposal` (key/value text) |
| `objects`          | `content_id` (PK), `kind`, `bytes` (hex of the canonical object encoding) |
| `revisions`        | `id` (PK), `parents` (hex), `snapshot_id`, `meta` (hex of `RevInfo`) |
| `revision_entries` | `rev`, `pos`, `obj_id`, `content_id`; one row per entry of the revision's snapshot: the logical image, stored by layout 3 as `revision_edits` (edits against the first parent, `Noema.Persist.EntryEdits`) |
| `branches`         | `name` (PK), `rev`, `pos` |
| `proposals`        | `id` (PK), `pos`, `state`, `body` (hex of the canonical `Proposal`) |
| `verification_results`, `traces`, `artifacts`, `provenance`, `deployments` | `rev`, `key`, `body` (hex): derived data filled by later layers |
-/
namespace Noema.Persist
open Noema.Canon

/-- Why a database image was refused. -/
inductive PersistError where
  | schemaVersion (found : Nat)
  | badHex (loc : String)
  | badEncoding (loc : String)
  | nonCanonical (loc : String)
  /-- An object's stored content id differs from the hash of its bytes: corruption. -/
  | hashMismatch (stored actual : String)
  | kindMismatch (id : String)
  /-- Two object rows with the same content id and the same bytes. -/
  | duplicateObject (id : String)
  /-- Two object rows with the same content id but different bytes. -/
  | hashCollision (id : String)
  | missingObject (rev : Nat) (id : String)
  | badRevisionId (index found : Nat)
  | badParent (rev parent : Nat)
  | snapshotNotWF (rev : Nat)
  | snapshotIdMismatch (rev : Nat)
  | badEntryOrder (rev : Nat)
  | danglingEntries
  | badBranchOrder (pos : Nat)
  | duplicateBranch (name : String)
  | danglingBranch (name : String) (rev : Nat)
  | badProposalOrder (pos : Nat)
  | badProposal (id : Nat)
  | danglingDerived (table : String)
  | migration (msg : String)
  deriving Repr, DecidableEq, Inhabited

structure ObjRow where
  contentId : String
  kind : String
  bytes : String
  deriving Repr, DecidableEq, Inhabited

structure RevRow where
  id : Nat
  parents : String
  snapshotId : String
  info : String
  deriving Repr, DecidableEq, Inhabited

structure EntryRow where
  rev : Nat
  pos : Nat
  objId : String
  contentId : String
  deriving Repr, DecidableEq, Inhabited

structure BranchRow where
  pos : Nat
  name : String
  rev : Nat
  deriving Repr, DecidableEq, Inhabited

structure ProposalRow where
  pos : Nat
  id : Nat
  state : String
  body : String
  deriving Repr, DecidableEq, Inhabited

/-- Rows of the derived-data tables (`verification_results`, ...). -/
structure DerivedRow where
  rev : Nat
  key : String
  body : String
  deriving Repr, DecidableEq, Inhabited

structure Rows where
  version : Nat
  clock : Nat
  nextProposal : Nat
  objects : List ObjRow
  revisions : List RevRow
  entries : List EntryRow
  branches : List BranchRow
  proposals : List ProposalRow
  verification : List DerivedRow
  traces : List DerivedRow
  artifacts : List DerivedRow
  provenance : List DerivedRow
  deployments : List DerivedRow
  deriving Repr, DecidableEq, Inhabited

/-! ## Single-file form

`encRows` is a canonical byte encoding of a whole database image, used for
`exportFile`/`importFile`.  `decRows_encRows` proves it round-trips. -/

def encObjRow (r : ObjRow) : Bytes := encStr r.contentId ++ encStr r.kind ++ encStr r.bytes
def decObjRow : Dec ObjRow := fun bs => do
  let (a, r) ← decStr bs
  let (b, r) ← decStr r
  let (c, r) ← decStr r
  some ({ contentId := a, kind := b, bytes := c }, r)
@[simp] theorem decObjRow_enc (x : ObjRow) (rest : Bytes) :
    decObjRow (encObjRow x ++ rest) = some (x, rest) := by
  cases x; simp [encObjRow, decObjRow, List.append_assoc]
@[simp] theorem rt_objRow : RT encObjRow decObjRow := decObjRow_enc

def encRevRow (r : RevRow) : Bytes := encNat r.id ++ encStr r.parents ++ encStr r.snapshotId ++ encStr r.info
def decRevRow : Dec RevRow := fun bs => do
  let (a, r) ← decNat bs
  let (b, r) ← decStr r
  let (c, r) ← decStr r
  let (d, r) ← decStr r
  some ({ id := a, parents := b, snapshotId := c, info := d }, r)
@[simp] theorem decRevRow_enc (x : RevRow) (rest : Bytes) :
    decRevRow (encRevRow x ++ rest) = some (x, rest) := by
  cases x; simp [encRevRow, decRevRow, List.append_assoc]
@[simp] theorem rt_revRow : RT encRevRow decRevRow := decRevRow_enc

def encEntryRow (r : EntryRow) : Bytes := encNat r.rev ++ encNat r.pos ++ encStr r.objId ++ encStr r.contentId
def decEntryRow : Dec EntryRow := fun bs => do
  let (a, r) ← decNat bs
  let (b, r) ← decNat r
  let (c, r) ← decStr r
  let (d, r) ← decStr r
  some ({ rev := a, pos := b, objId := c, contentId := d }, r)
@[simp] theorem decEntryRow_enc (x : EntryRow) (rest : Bytes) :
    decEntryRow (encEntryRow x ++ rest) = some (x, rest) := by
  cases x; simp [encEntryRow, decEntryRow, List.append_assoc]
@[simp] theorem rt_entryRow : RT encEntryRow decEntryRow := decEntryRow_enc

def encBranchRow (r : BranchRow) : Bytes := encNat r.pos ++ encStr r.name ++ encNat r.rev
def decBranchRow : Dec BranchRow := fun bs => do
  let (a, r) ← decNat bs
  let (b, r) ← decStr r
  let (c, r) ← decNat r
  some ({ pos := a, name := b, rev := c }, r)
@[simp] theorem decBranchRow_enc (x : BranchRow) (rest : Bytes) :
    decBranchRow (encBranchRow x ++ rest) = some (x, rest) := by
  cases x; simp [encBranchRow, decBranchRow, List.append_assoc]
@[simp] theorem rt_branchRow : RT encBranchRow decBranchRow := decBranchRow_enc

def encProposalRow (r : ProposalRow) : Bytes := encNat r.pos ++ encNat r.id ++ encStr r.state ++ encStr r.body
def decProposalRow : Dec ProposalRow := fun bs => do
  let (a, r) ← decNat bs
  let (b, r) ← decNat r
  let (c, r) ← decStr r
  let (d, r) ← decStr r
  some ({ pos := a, id := b, state := c, body := d }, r)
@[simp] theorem decProposalRow_enc (x : ProposalRow) (rest : Bytes) :
    decProposalRow (encProposalRow x ++ rest) = some (x, rest) := by
  cases x; simp [encProposalRow, decProposalRow, List.append_assoc]
@[simp] theorem rt_proposalRow : RT encProposalRow decProposalRow := decProposalRow_enc

def encDerivedRow (r : DerivedRow) : Bytes := encNat r.rev ++ encStr r.key ++ encStr r.body
def decDerivedRow : Dec DerivedRow := fun bs => do
  let (a, r) ← decNat bs
  let (b, r) ← decStr r
  let (c, r) ← decStr r
  some ({ rev := a, key := b, body := c }, r)
@[simp] theorem decDerivedRow_enc (x : DerivedRow) (rest : Bytes) :
    decDerivedRow (encDerivedRow x ++ rest) = some (x, rest) := by
  cases x; simp [encDerivedRow, decDerivedRow, List.append_assoc]
@[simp] theorem rt_derivedRow : RT encDerivedRow decDerivedRow := decDerivedRow_enc

/-- File magic: the first bytes of an exported store. -/
def fileMagic : String := "NOEMA-STORE-FILE-1"

def encRows (r : Rows) : Bytes :=
  encStr fileMagic ++ encNat r.version ++ encNat r.clock ++ encNat r.nextProposal ++
    encList encObjRow r.objects ++ encList encRevRow r.revisions ++ encList encEntryRow r.entries ++
    encList encBranchRow r.branches ++ encList encProposalRow r.proposals ++
    encList encDerivedRow r.verification ++ encList encDerivedRow r.traces ++
    encList encDerivedRow r.artifacts ++ encList encDerivedRow r.provenance ++
    encList encDerivedRow r.deployments

def decRows : Dec Rows := fun bs => do
  let (m, r) ← decStr bs
  if m = fileMagic then
    let (ver, r) ← decNat r
    let (clk, r) ← decNat r
    let (np, r) ← decNat r
    let (ob, r) ← decList decObjRow r
    let (rv, r) ← decList decRevRow r
    let (en, r) ← decList decEntryRow r
    let (br, r) ← decList decBranchRow r
    let (pr, r) ← decList decProposalRow r
    let (v, r) ← decList decDerivedRow r
    let (tr, r) ← decList decDerivedRow r
    let (ar, r) ← decList decDerivedRow r
    let (pv, r) ← decList decDerivedRow r
    let (dp, r) ← decList decDerivedRow r
    some ({ version := ver, clock := clk, nextProposal := np, objects := ob, revisions := rv,
            entries := en, branches := br, proposals := pr, verification := v, traces := tr,
            artifacts := ar, provenance := pv, deployments := dp }, r)
  else none

@[simp] theorem decRows_enc (x : Rows) (rest : Bytes) :
    decRows (encRows x ++ rest) = some (x, rest) := by
  cases x
  simp [encRows, decRows, List.append_assoc]

theorem rt_rows : RT encRows decRows := decRows_enc

/-- Bytes of an exported store file. -/
def exportBytes (r : Rows) : ByteArray := ⟨(encRows r).toArray⟩

/-- Parse an exported store file (all input must be consumed). -/
def importBytes (b : ByteArray) : Option Rows := decodeAll decRows b.data.toList

theorem importBytes_exportBytes (r : Rows) : importBytes (exportBytes r) = some r := by
  have := decodeAll_enc rt_rows r
  simpa [importBytes, exportBytes] using this

end Noema.Persist
