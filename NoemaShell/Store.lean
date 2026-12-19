import NoemaShell.Sqlite
import NoemaShell.Telemetry
import Noema.Persist.Ops
import Noema.Persist.EntryEdits
import Noema.Persist.Lazy
/-!
# Persistent store (imperative shell)

The only module that talks to SQLite about stores.  It moves rows between the
database and `Noema.Persist.Rows` and nothing else: every semantic decision is
made by the proven pure functions (`decodeStore`, `rowsForCommit`, `gc`,
`migrate`).  The database is never trusted: `loadStore` rebuilds the store with
`decodeStore`, which re-checks hashes, ids, parents, snapshots and branches.

Concurrency: `appendCommit` runs in `BEGIN IMMEDIATE` and refuses (and rolls
back) when the stored revision count, clock, proposals or branch heads differ from the
base the caller's commit was computed from (optimistic concurrency).
-/
namespace NoemaShell.Store
open Noema Noema.Persist Noema.Canon NoemaShell.Sqlite

inductive StoreError where
  /-- The database image failed validation (see `PersistError`). -/
  | persist (e : PersistError)
  | sql (msg : String)
  | badCell (msg : String)
  /-- Another writer committed first, or the base the caller assumed is stale. -/
  | conflict (msg : String)
  | integrity (msg : String)
  | notAppend (msg : String)
  | file (msg : String)
  deriving Repr

abbrev M := ExceptT StoreError IO

def StoreError.describe : StoreError → String
  | .persist e => s!"persist: {repr e}"
  | .sql m => s!"sql: {m}"
  | .badCell m => s!"badCell: {m}"
  | .conflict m => s!"conflict: {m}"
  | .integrity m => s!"integrity: {m}"
  | .notAppend m => s!"notAppend: {m}"
  | .file m => s!"file: {m}"

/-! ## Plumbing -/

def liftIO {α : Type} (x : IO α) : M α :=
  ExceptT.mk (do
    try pure (.ok (← x))
    catch e => pure (.error (.sql (toString e))))

/-- Run an action, returning its outcome instead of propagating the error. -/
def attempt {α : Type} (x : M α) : M (Except StoreError α) :=
  ExceptT.mk (do pure (.ok (← x.run)))

def sql (db : Db) (q : String) (ps : Array (Option String) := #[]) : M (Array (Array (Option String))) :=
  ExceptT.mk (do
    try pure (.ok (← query db q ps))
    catch e => pure (.error (.sql s!"{e} [{q}]")))

def cellStr (row : Array (Option String)) (i : Nat) : M String :=
  match row[i]? with
  | some (some s) => pure s
  | _ => throw (.badCell s!"column {i} is NULL or missing")

def cellNat (row : Array (Option String)) (i : Nat) : M Nat := do
  let s ← cellStr row i
  match s.toNat? with
  | some n => pure n
  | none => throw (.badCell s!"column {i} is not a natural number: {s}")

/-- Run `body` inside a transaction (`BEGIN` or `BEGIN IMMEDIATE`); roll back on any error. -/
def withTx {α : Type} (db : Db) (begin_ : String) (body : M α) : M α := do
  let _ ← sql db begin_
  let res ← attempt body
  match res with
  | .ok a =>
    match ← attempt (sql db "COMMIT") with
    | .ok _ => pure a
    | .error e =>
      let _ ← attempt (sql db "ROLLBACK")
      throw e
  | .error e =>
    let _ ← attempt (sql db "ROLLBACK")
    throw e

/-! ## Schema -/

def ddlCommon : List String := [
  "CREATE TABLE meta(key TEXT PRIMARY KEY, value TEXT NOT NULL) WITHOUT ROWID",
  "CREATE TABLE objects(content_id TEXT PRIMARY KEY, kind TEXT NOT NULL, bytes TEXT NOT NULL)",
  "CREATE TABLE revisions(id INTEGER PRIMARY KEY, parents TEXT NOT NULL, snapshot_id TEXT NOT NULL, meta TEXT NOT NULL)",
  "CREATE TABLE branches(name TEXT PRIMARY KEY, rev INTEGER NOT NULL REFERENCES revisions(id), pos INTEGER NOT NULL)",
  "CREATE TABLE proposals(id INTEGER PRIMARY KEY, pos INTEGER NOT NULL, state TEXT NOT NULL, body TEXT NOT NULL)",
  "CREATE TABLE verification_results(rev INTEGER NOT NULL REFERENCES revisions(id), key TEXT NOT NULL, body TEXT NOT NULL, PRIMARY KEY(rev, key))",
  "CREATE TABLE traces(rev INTEGER NOT NULL REFERENCES revisions(id), key TEXT NOT NULL, body TEXT NOT NULL, PRIMARY KEY(rev, key))",
  "CREATE TABLE artifacts(rev INTEGER NOT NULL REFERENCES revisions(id), key TEXT NOT NULL, body TEXT NOT NULL, PRIMARY KEY(rev, key))",
  "CREATE TABLE provenance(rev INTEGER NOT NULL REFERENCES revisions(id), key TEXT NOT NULL, body TEXT NOT NULL, PRIMARY KEY(rev, key))"]

/-- Version 1 and 2: one row per entry of every revision's snapshot (quadratic in the commits). -/
def ddlEntriesV2 : String :=
  "CREATE TABLE revision_entries(rev INTEGER NOT NULL REFERENCES revisions(id), pos INTEGER NOT NULL, obj_id TEXT NOT NULL, content_id TEXT NOT NULL REFERENCES objects(content_id), PRIMARY KEY(rev, pos))"

/-- Version 3: a revision's snapshot as the edits that turn its first parent's snapshot into it
(`Noema.Persist.diffEdits`): `op` is `k` (keep `n` entries of the parent), `d` (drop `n`) or `i` (insert
the entry `obj_id`, `content_id`). -/
def ddlEdits : String :=
  "CREATE TABLE revision_edits(rev INTEGER NOT NULL REFERENCES revisions(id), seq INTEGER NOT NULL, op TEXT NOT NULL, n INTEGER NOT NULL, obj_id TEXT, content_id TEXT REFERENCES objects(content_id), PRIMARY KEY(rev, seq))"

/-- Added by the version 1 to 2 migration. -/
def ddlDeployments : String :=
  "CREATE TABLE deployments(rev INTEGER NOT NULL REFERENCES revisions(id), key TEXT NOT NULL, body TEXT NOT NULL, PRIMARY KEY(rev, key))"

/-- Schema of a given version (1, 2 or 3). -/
def ddl (version : Nat) : List String :=
  if version ≥ 3 then ddlCommon ++ [ddlEdits, ddlDeployments]
  else if version ≥ 2 then ddlCommon ++ [ddlEntriesV2, ddlDeployments]
  else ddlCommon ++ [ddlEntriesV2]

def tableExists (db : Db) (name : String) : M Bool := do
  let r ← sql db "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?" #[some name]
  pure (!r.isEmpty)

/-! ## Reading rows -/

def readMeta (db : Db) (key : String) : M Nat := do
  let r ← sql db "SELECT value FROM meta WHERE key = ?" #[some key]
  match r[0]? with
  | some row => cellNat row 0
  | none => throw (.badCell s!"meta key missing: {key}")

def derivedRows (db : Db) (table : String) : M (List DerivedRow) := do
  if !(← tableExists db table) then return []
  let r ← sql db s!"SELECT rev, key, body FROM {table} ORDER BY rev, key"
  let rows ← r.mapM fun row => do
    pure ({ rev := ← cellNat row 0, key := ← cellStr row 1, body := ← cellStr row 2 } : DerivedRow)
  pure rows.toList

/-! ## Entries as edits -/

/-- An entry of a snapshot: object id and content id (hex). -/
abbrev Pair := String × String

def pairLt (a b : Pair) : Bool := decide (a.1 < b.1)

/-- The first parent of a revision row, when the row's `parents` column decodes. -/
def firstParentOf (parents : String) : Option Nat :=
  match unhex parents with
  | none => none
  | some bs =>
    match decodeAll decParents bs with
    | some (p :: _) => some p
    | _ => none

def pairsOfRows (es : List EntryRow) : List Pair := es.map fun e => (e.objId, e.contentId)

/-- The entries of a revision as (object id, content id): its content-id map's listing, which is
`pairsOfRows (entryRows r)` (`CidMap.toList_of`), without building the entry rows. -/
def pairsOfRev (r : Revision) : List Pair := r.cmap.get.toList.map fun p => (p.1, p.2.hex)

def insertEdit (db : Db) (rev seq : Nat) (e : Edit Pair) : M Unit := do
  let (op, n, o, c) : String × Nat × Option String × Option String := match e with
    | .keep n => ("k", n, none, none)
    | .drop n => ("d", n, none, none)
    | .ins (o, c) => ("i", 0, some o, some c)
  let _ ← sql db "INSERT INTO revision_edits(rev, seq, op, n, obj_id, content_id) VALUES(?, ?, ?, ?, ?, ?)"
    #[some (toString rev), some (toString seq), some op, some (toString n), o, c]

/-- Write the script from `base` (the first parent's entries) to `new` for revision `rev`. -/
def insertEdits (db : Db) (rev : Nat) (base new : List Pair) : M Unit := do
  let mut seq := 0
  for e in diffEdits pairLt base new do
    insertEdit db rev seq e
    seq := seq + 1

/-- Read the edit rows of every revision, ordered by revision and sequence. -/
def readEdits (db : Db) (nrev : Nat) : M (Array (Array (Edit Pair))) := do
  let rows ← sql db "SELECT rev, seq, op, n, obj_id, content_id FROM revision_edits ORDER BY rev, seq"
  let mut per : Array (Array (Edit Pair)) := Array.replicate nrev #[]
  for row in rows do
    let rev ← cellNat row 0
    let op ← cellStr row 2
    let n ← cellNat row 3
    let e : Edit Pair ← match op with
      | "k" => pure (.keep n)
      | "d" => pure (.drop n)
      | "i" => do pure (.ins (← cellStr row 4, ← cellStr row 5))
      | _ => throw (.badCell s!"unknown edit op {op}")
    if h : rev < per.size then per := per.set rev (per[rev].push e)
    else throw (.persist .danglingEntries)  -- edits of a revision that has no row: as layout 2's entry rows
  pure per

/-- Expand the edits into the full entry rows of the row model; the rows are validated by `decodeStore`
afterwards, so a wrong expansion can only be refused, never accepted. -/
def expandEdits (revisions : List RevRow) (per : Array (Array (Edit Pair))) : M (List EntryRow) := do
  let mut snaps : Array (List Pair) := #[]
  let mut out : Array EntryRow := #[]
  let mut i := 0
  for r in revisions do
    let base := match firstParentOf r.parents with
      | some p => if p < i then snaps[p]?.getD [] else []
      | none => []
    match applyEdits (per[i]?.getD #[]).toList base with
    | none => throw (.persist (.badEntryOrder i))
    | some ps =>
      snaps := snaps.push ps
      let mut pos := 0
      for (o, c) in ps do
        out := out.push { rev := i, pos := pos, objId := o, contentId := c }
        pos := pos + 1
    i := i + 1
  pure out.toList

/-- Group full entry rows by revision, in revision order (`n` revisions). -/
def groupEntries (n : Nat) (es : List EntryRow) : Array (List Pair) := Id.run do
  let mut per : Array (Array Pair) := Array.replicate n #[]
  for e in es do
    if h : e.rev < per.size then per := per.set e.rev (per[e.rev].push (e.objId, e.contentId))
  pure (per.map (·.toList))

/-- Write the edits of every revision from the full entry rows (rows of the row model). -/
def insertAllEdits (db : Db) (revisions : List RevRow) (es : List EntryRow) : M Unit := do
  let per := groupEntries revisions.length es
  let mut i := 0
  for r in revisions do
    let base := match firstParentOf r.parents with
      | some p => if p < i then per[p]?.getD [] else []
      | none => []
    insertEdits db i base (per[i]?.getD [])
    i := i + 1

private def readProposalRows (db : Db) : M (List ProposalRow) := do
  let rows ← (← sql db "SELECT pos, id, state, body FROM proposals ORDER BY pos").mapM fun row => do
    pure ({ pos := ← cellNat row 0, id := ← cellNat row 1, state := ← cellStr row 2,
            body := ← cellStr row 3 } : ProposalRow)
  pure rows.toList

/-- Read every table into the row model.  No validation: that is `decodeStore`'s job. -/
def readRows (db : Db) : M Rows := do
  let physical ← readMeta db "schema_version"
  let clock ← readMeta db "clock"
  let nextProposal ← readMeta db "next_proposal"
  let objects ← (← sql db "SELECT content_id, kind, bytes FROM objects ORDER BY content_id").mapM fun row => do
    pure ({ contentId := ← cellStr row 0, kind := ← cellStr row 1, bytes := ← cellStr row 2 } : ObjRow)
  let revisions ← (← sql db "SELECT id, parents, snapshot_id, meta FROM revisions ORDER BY id").mapM fun row => do
    pure ({ id := ← cellNat row 0, parents := ← cellStr row 1, snapshotId := ← cellStr row 2,
            info := ← cellStr row 3 } : RevRow)
  let entries ←
    if ← tableExists db "revision_edits" then
      -- The edits are keyed by revision position, so the revision ids must be positions before they can be
      -- expanded: report a gap with the same diagnostic `decodeStore` gives layout 2 (`badRevisionId`).
      let mut i := 0
      for r in revisions do
        if r.id ≠ i then throw (.persist (.badRevisionId i r.id))
        i := i + 1
      expandEdits revisions.toList (← readEdits db revisions.size)
    else
      let rs ← (← sql db "SELECT rev, pos, obj_id, content_id FROM revision_entries ORDER BY rev, pos").mapM fun row => do
        pure ({ rev := ← cellNat row 0, pos := ← cellNat row 1, objId := ← cellStr row 2,
                contentId := ← cellStr row 3 } : EntryRow)
      pure rs.toList
  let branches ← (← sql db "SELECT pos, name, rev FROM branches ORDER BY pos").mapM fun row => do
    pure ({ pos := ← cellNat row 0, name := ← cellStr row 1, rev := ← cellNat row 2 } : BranchRow)
  let proposals ← readProposalRows db
  -- the row model's version is that of the logical image (full entry rows); layout 3 stores them as edits
  let version := if physical == 3 then currentVersion else physical
  pure { version, clock, nextProposal, objects := objects.toList, revisions := revisions.toList,
         entries, branches := branches.toList, proposals,
         verification := ← derivedRows db "verification_results", traces := ← derivedRows db "traces",
         artifacts := ← derivedRows db "artifacts", provenance := ← derivedRows db "provenance",
         deployments := ← derivedRows db "deployments" }

/-! ## Writing rows -/

def setMeta (db : Db) (key : String) (v : Nat) : M Unit := do
  let _ ← sql db "INSERT OR REPLACE INTO meta(key, value) VALUES(?, ?)" #[some key, some (toString v)]

def insertObj (db : Db) (o : ObjRow) : M Unit := do
  let _ ← sql db "INSERT INTO objects(content_id, kind, bytes) VALUES(?, ?, ?)"
    #[some o.contentId, some o.kind, some o.bytes]

def insertRev (db : Db) (r : RevRow) : M Unit := do
  let _ ← sql db "INSERT INTO revisions(id, parents, snapshot_id, meta) VALUES(?, ?, ?, ?)"
    #[some (toString r.id), some r.parents, some r.snapshotId, some r.info]

def insertEntry (db : Db) (e : EntryRow) : M Unit := do
  let _ ← sql db "INSERT INTO revision_entries(rev, pos, obj_id, content_id) VALUES(?, ?, ?, ?)"
    #[some (toString e.rev), some (toString e.pos), some e.objId, some e.contentId]

def insertBranch (db : Db) (b : BranchRow) : M Unit := do
  let _ ← sql db "INSERT INTO branches(name, rev, pos) VALUES(?, ?, ?)"
    #[some b.name, some (toString b.rev), some (toString b.pos)]

def insertProposal (db : Db) (p : ProposalRow) : M Unit := do
  let _ ← sql db "INSERT INTO proposals(id, pos, state, body) VALUES(?, ?, ?, ?)"
    #[some (toString p.id), some (toString p.pos), some p.state, some p.body]

def insertDerived (db : Db) (table : String) (d : DerivedRow) : M Unit := do
  let _ ← sql db s!"INSERT INTO {table}(rev, key, body) VALUES(?, ?, ?)"
    #[some (toString d.rev), some d.key, some d.body]

/-- The layout version the shell writes. -/
def layoutVersion : Nat := 3

/-- Create the (empty) current schema and fill it with `rows`.  Inside a transaction. -/
def writeRows (db : Db) (rows : Rows) : M Unit := do
  for q in ddl layoutVersion do
    let _ ← sql db q
  setMeta db "schema_version" layoutVersion
  setMeta db "clock" rows.clock
  setMeta db "next_proposal" rows.nextProposal
  for o in rows.objects do insertObj db o
  for r in rows.revisions do insertRev db r
  insertAllEdits db rows.revisions rows.entries
  for b in rows.branches do insertBranch db b
  for p in rows.proposals do insertProposal db p
  for d in rows.verification do insertDerived db "verification_results" d
  for d in rows.traces do insertDerived db "traces" d
  for d in rows.artifacts do insertDerived db "artifacts" d
  for d in rows.provenance do insertDerived db "provenance" d
  for d in rows.deployments do insertDerived db "deployments" d

/-! ## Opening, loading -/

/-- SQLite changes this connection's counter when another connection commits.
Compare only on the connection that read the original value. -/
def sessionVersion (db : Db) : M Nat := do
  let rows ← sql db "PRAGMA data_version"
  cellNat (rows[0]?.getD #[]) 0

/-- Open (creating if absent) a store database: create the schema, or migrate an older one, in one transaction. -/
def openStore (path : String) : M Db := do
  let db ← liftIO (openDb path)
  let r ← attempt (do
    let _ ← sql db "PRAGMA foreign_keys = ON"
    withTx db "BEGIN IMMEDIATE" do
      if !(← tableExists db "meta") then
        writeRows db (encodeStore Store.initial)
      else
        let v ← readMeta db "schema_version"
        if v ≠ 1 && v ≠ 2 && v ≠ layoutVersion then throw (.persist (.schemaVersion v))
        if v == 1 then
          -- the pure migration decides; the SQL below is its image
          match migrate (← readRows db) with
          | .error e => throw (.persist e)
          | .ok _ =>
            let _ ← sql db ddlDeployments
            setMeta db "schema_version" 2
        if v ≤ 2 then
          -- layout 2 to 3: the full snapshot rows become edits (the logical image is unchanged)
          if ← tableExists db "revision_entries" then
            let rows ← readRows db
            let _ ← sql db ddlEdits
            insertAllEdits db rows.revisions rows.entries
            let _ ← sql db "DROP TABLE revision_entries"
          setMeta db "schema_version" layoutVersion)
  match r with
  | .ok _ => pure db
  | .error e =>
    liftIO (close db)
    throw e

/-- Read the whole database and rebuild the store with full validation. -/
def loadStore (db : Db) : M Store := do
  let rows ← withTx db "BEGIN" (readRows db)
  match decodeStore rows with
  | .ok s => pure s
  | .error e => throw (.persist e)

/-! ## Opening lazily (WG-6473)

`loadStore` reads every row and rebuilds every revision (`decodeStore`), so opening a store costs its size times
its history.  `Lazy` opens a store by reading what is needed and checking each thing the first time it is read:

* `openLazy` reads the revision rows (each checked as `decodeRev` checks it, `decodeRevHead`), the branches and the
  proposals (as `decodeStore` checks them), and nothing else.
* `listing i` is revision `i`'s entries (object id, content id): its edit script run over its first parent's
  entries (`listingOf`), checked once against the revision's stored snapshot id (`checkListing`), then kept.
* `object c` reads one object row by content id, checks it exactly as `decodeStore` does (`checkObjRow`), then
  keeps it.  `get i id` is a lookup in the listing followed by `object`.
* `toStore` makes the pure store for the transaction pipeline: every object row checked, every edit script
  run once (`checkScripts`), the branch heads' snapshot ids checked; each revision's snapshot is built when it
  is first read (`lazyRev`), so history nobody reads is never built.

`decodeStore` remains the full check (`integrityCheck`). -/

/-- A store opened lazily. -/
structure Lazy where
  db : Db
  heads : Array RevHead
  branches : List (String × RevId)
  proposals : List Proposal
  clock : Nat
  nextProposal : Nat
  /-- Objects read so far, checked, by content id. -/
  objs : IO.Ref ObjTable
  /-- Every revision's edit script, read on first need. -/
  edits : IO.Ref (Option (Array (List (Edit Pair))))
  /-- Listings read so far, checked against their snapshot ids. -/
  listings : IO.Ref (Std.HashMap Nat (Array Pair))

def liftE {α : Type} (x : Except PersistError α) : M α :=
  match x with
  | .ok a => pure a
  | .error e => throw (.persist e)

/-- Shared header checks for lazy sessions and single-transaction read views. -/
private def readHeaders (db : Db) : M (Array RevHead × List (String × RevId)) := do
  let v ← readMeta db "schema_version"
  if v ≠ layoutVersion then throw (.persist (.schemaVersion v))
  let rows ← (← sql db "SELECT id, parents, snapshot_id, meta FROM revisions ORDER BY id").mapM fun row => do
    pure ({ id := ← cellNat row 0, parents := ← cellStr row 1, snapshotId := ← cellStr row 2,
            info := ← cellStr row 3 } : RevRow)
  let mut heads : Array RevHead := Array.mkEmpty rows.size
  for row in rows do
    heads := heads.push (← liftE (decodeRevHead heads.size row))
  let branches ← liftE (decodeBranches heads.size 0 (← readBranchRows' db))
  return (heads, branches)
where
  readBranchRows' (db : Db) : M (List BranchRow) := do
    let rs ← (← sql db "SELECT pos, name, rev FROM branches ORDER BY pos").mapM fun row => do
      pure ({ pos := ← cellNat row 0, name := ← cellStr row 1, rev := ← cellNat row 2 } : BranchRow)
    pure rs.toList

/-- Open a store lazily: revision rows, branches and proposals, each checked. -/
def openLazy (db : Db) : M Lazy := withTx db "BEGIN" do
  let (heads, branches) ← readHeaders db
  let clock ← readMeta db "clock"
  let nextProposal ← readMeta db "next_proposal"
  let proposals ← liftE (decodeProposals 0 (← readProposalRows db))
  pure { db, heads, branches, proposals, clock, nextProposal,
         objs := ← liftIO (IO.mkRef {}), edits := ← liftIO (IO.mkRef none),
         listings := ← liftIO (IO.mkRef {}) }

/-- Use the same measurement boundary for a demanded row and a full load. -/
private def validateRow (r : ObjRow) : M CObj := do
  let result ← liftIO <| Telemetry.span "store.object.check" do
    Telemetry.attr "kind" fun _ => r.kind
    Telemetry.attr "content" fun _ => r.contentId
    Telemetry.attrNat "bytes" fun _ => r.bytes.utf8ByteSize
    pure (checkObjRow r)
  liftE result

private def checkedObject (db : Db) (objs : IO.Ref ObjTable) (rev : Nat) (c : String)
    (keep : Bool) : M SemObject := do
  if let some o := (← liftIO objs.get)[c]? then return o.1.2
  let rows ← sql db "SELECT content_id, kind, bytes FROM objects WHERE content_id = ?" #[some c]
  let some row := rows[0]? | throw (.persist (.missingObject rev c))
  if rows.size != 1 then throw (.persist (.duplicateObject c))
  let r : ObjRow := { contentId := ← cellStr row 0, kind := ← cellStr row 1, bytes := ← cellStr row 2 }
  unless r.contentId == c do throw (.persist (.missingObject rev c))
  let o ← validateRow r
  if keep then liftIO (objs.modify (·.insert c o))
  pure o.1.2

namespace Lazy

def head (l : Lazy) (b : String) : Option RevId := l.branches.lookup b

def allEdits (l : Lazy) : M (Array (List (Edit Pair))) := do
  match ← liftIO l.edits.get with
  | some es => pure es
  | none =>
    let per ← withTx l.db "BEGIN" (readEdits l.db l.heads.size)
    let es := per.map (·.toList)
    liftIO (l.edits.set (some es))
    pure es

/-- The entries of revision `i` (object id, content id), checked against its stored snapshot id once. -/
def listing (l : Lazy) (i : Nat) : M (Array Pair) := do
  if let some ls := (← liftIO l.listings.get)[i]? then return ls
  let some h := l.heads[i]? | throw (.persist (.badRevisionId i i))
  let es ← l.allEdits
  let some ls := listingOf l.heads es i | throw (.persist (.badEntryOrder i))
  liftE (checkListing i h.snapshotId ls)
  liftIO (l.listings.modify (·.insert i ls))
  pure ls

/-- One object by content id, checked as `decodeStore` checks it, then kept. -/
def object (l : Lazy) (rev : Nat) (c : String) (keep : Bool := true) : M SemObject :=
  checkedObject l.db l.objs rev c keep

/-- The first position whose key is not below `k` (binary search in a listing). -/
def lowerBound (ls : Array Pair) (k : String) : Nat := Id.run do
  let mut lo := 0
  let mut hi := ls.size
  for _ in [0:64] do
    if lo < hi then
      let mid := (lo + hi) / 2
      match ls[mid]? with
      | some p => if p.1 < k then lo := mid + 1 else hi := mid
      | none => hi := mid
  pure lo

def lookupCid (ls : Array Pair) (id : ObjId) : Option String :=
  match ls[lowerBound ls id]? with
  | some p => if p.1 == id then some p.2 else none
  | none => none

/-- The content id of object `id` in revision `i`. -/
def cidOf (l : Lazy) (i : Nat) (id : ObjId) : M (Option String) := do
  return lookupCid (← l.listing i) id

/-- Object `id` of revision `i`. -/
def get (l : Lazy) (i : Nat) (id : ObjId) (keep : Bool := true) : M (Option SemObject) := do
  match ← l.cidOf i id with
  | some c => pure (some (← l.object i c keep))
  | none => pure none

/-- The entries of revision `i` whose object id starts with `pre`, in order. -/
def withPrefix (l : Lazy) (i : Nat) (pre : String) : M (Array Pair) := do
  let ls ← l.listing i
  let mut out := #[]
  let mut j := lowerBound ls pre
  while j < ls.size do
    match ls[j]? with
    | some p => if p.1.startsWith pre then out := out.push p; j := j + 1 else j := ls.size
    | none => j := ls.size
  pure out

/-- The pure store, for the transaction pipeline.  Every object row is checked (`checkObjRow`) and every edit
script run once (`checkScripts`); the branch heads' listings are checked against their snapshot ids; every
other revision's snapshot is built when first read. -/
def toStore (l : Lazy) : M Store := do
  let es ← l.allEdits
  let mut tbl ← liftIO l.objs.get
  let rows ← withTx l.db "BEGIN" (sql l.db "SELECT content_id, kind, bytes FROM objects")
  for row in rows do
    let c ← cellStr row 0
    if !tbl.contains c then
      let r : ObjRow := { contentId := c, kind := ← cellStr row 1, bytes := ← cellStr row 2 }
      tbl ← liftE (ObjTable.add tbl (← validateRow r))
  liftIO (l.objs.set tbl)
  liftE (checkScripts l.heads es tbl)
  for t in ["verification_results", "traces", "artifacts", "provenance", "deployments"] do
    liftE (checkDerived t l.heads.size (← derivedRows l.db t))
  for (_, b) in l.branches do
    discard <| l.listing b
  let known ← liftIO l.listings.get
  let revs := l.heads.toList.map fun h =>
    match known[h.id]? with
    | some ls => lazyRev h (Thunk.mk fun _ => snapOfListing tbl ls)
    | none => lazyRev h (Thunk.mk fun _ => snapOfListing tbl ((listingOf l.heads es h.id).getD #[]))
  pure { revs, branches := l.branches, proposals := l.proposals, nextProposal := l.nextProposal, clock := l.clock }

end Lazy

/-- A fresh read-only transaction binds the branch, sorted ID listing and
point reads to the same committed database image. The listing authenticates
membership against the caller's snapshot pin. Only requested objects are
decoded. No partially populated Store or session cache can escape. -/
def withPinnedRead {α : Type} (path branch pin : String)
    (use : (ObjId → M (Option SemObject)) → M α) : M α := do
  let db ← liftIO (openReadOnly path)
  try
    withTx db "BEGIN" do
      let (heads, branches) ← readHeaders db
      let some i := branches.lookup branch | throw (.integrity s!"no current revision on '{branch}'")
      let some h := heads[i]? | throw (.persist (.badRevisionId i i))
      unless h.snapshotId == pin do throw (.persist (.snapshotIdMismatch i))
      let edits := (← readEdits db heads.size).map (·.toList)
      let some ls := listingOf heads edits i | throw (.persist (.badEntryOrder i))
      liftE (checkListing i pin ls)
      let objs ← liftIO (IO.mkRef ({} : ObjTable))
      use fun id => do
        let some c := Lazy.lookupCid ls id | return none
        return some (← checkedObject db objs i c true)
  finally
    liftIO (close db)

/-! ## Appending a commit -/

def readBranchRows (db : Db) : M (List BranchRow) := do
  let rs ← (← sql db "SELECT pos, name, rev FROM branches ORDER BY pos").mapM fun row => do
    pure ({ pos := ← cellNat row 0, name := ← cellStr row 1, rev := ← cellNat row 2 } : BranchRow)
  pure rs.toList

/-- Check the caller's base inside the write transaction before computing its delta. -/
def checkAppendBase (db : Db) (s : Store) : M Unit := do
  let n := s.revs.length
  let cnt ← cellNat ((← sql db "SELECT COUNT(*) FROM revisions")[0]?.getD #[]) 0
  if cnt != n then
    throw (.conflict s!"database holds {cnt} revisions, the commit was prepared on {n}")
  let clock ← readMeta db "clock"
  if clock != s.clock then
    throw (.conflict s!"database clock is {clock}, the commit was prepared at {s.clock}")
  if (← readBranchRows db) != branchRowsFrom 0 s.branches then
    throw (.conflict "branch heads moved since the commit was prepared")
  -- A proposal or review can change without appending a revision or moving
  -- a branch. Replacing this table from stale state would lose that review.
  if (← readMeta db "next_proposal") != s.nextProposal ||
      (← readProposalRows db) != proposalRowsFrom 0 s.proposals then
    throw (.conflict "proposals changed since the commit was prepared")

/-- The parent-relative input and output of the revision edit script. -/
def editPairs (s : Store) (r : Revision) : List Pair × List Pair :=
  let base := match r.parents.head? with
    | some p => if p < r.id then (s.getRev p).map pairsOfRev |>.getD [] else []
    | none => []
  (base, pairsOfRev r)

/-- Stage a computed delta inside the checked transaction. Entry edits cover
the suffix starting at the old revision count. -/
def stageDelta (db : Db) (n : Nat) (s' : Store) (d : Delta) : M Unit := do
  let tspan {α : Type} (name : String) (x : M α) : M α := ExceptT.mk (Telemetry.span name x.run)
  liftIO (Telemetry.attrNat "objects" (fun _ => d.objects.length))
  tspan "store.persist.objects" do
    liftIO (Telemetry.attrNat "objects" (fun _ => d.objects.length))
    liftIO (Telemetry.attrNat "bytes" (fun _ => d.objects.foldl (fun a o => a + o.bytes.utf8ByteSize) 0))
    for o in d.objects do
      let ex ← sql db "SELECT bytes FROM objects WHERE content_id = ?" #[some o.contentId]
      match ex[0]? with
      | none => insertObj db o
      | some row =>
        if (← cellStr row 0) != o.bytes then
          throw (.persist (.hashCollision o.contentId))
  for r in d.revisions do insertRev db r
  for r in s'.revs.drop n do
    tspan "store.persist.edits" do
      let (base, now) ← liftIO (Telemetry.spanPure (fun _ => "store.persist.pairs") fun _ => editPairs s' r)
      liftIO (Telemetry.attrNat "base_pairs" (fun _ => base.length))
      liftIO (Telemetry.attrNat "new_pairs" (fun _ => now.length))
      insertEdits db r.id base now
  if let some bs := d.branches then
    let _ ← sql db "DELETE FROM branches"
    for b in bs do insertBranch db b
  if let some ps := d.proposals then
    let _ ← sql db "DELETE FROM proposals"
    for p in ps do insertProposal db p
  setMeta db "clock" d.clock
  setMeta db "next_proposal" d.nextProposal

/-- The body run after acquiring the immediate write transaction. -/
def appendBody (db : Db) (s s' : Store) : M Unit := do
  checkAppendBase db s
  let d ← liftIO (Telemetry.spanPure (fun _ => "store.persist.delta") (fun _ => rowsForCommit s s'))
  stageDelta db s.revs.length s' d

/-- Persist the step from `s` to `s'` (new revisions appended, branches moved).
A cached session supplies the version sampled on this same connection before
loading its headers. Check it under the write lock so a concurrent change
preserving all branch, proposal and revision counters cannot slip through. -/
def appendCommitAtVersion (db : Db) (s s' : Store) (version : Option Nat) : M Unit := do
  let n := s.revs.length
  -- the base's revisions must be a prefix of the new store's: compared by id, parents and metadata, which does
  -- not build their snapshots (the pure commit proves existing revisions unchanged, `commit_immutable`)
  let hdr := fun (r : Revision) => (r.id, r.parents, hexStr (encRevInfo r.info))
  if s'.revs.length < n || (s'.revs.take n).map hdr != s.revs.map hdr then
    throw (.notAppend "the new store does not extend the base store")
  let write := match version with
    | none => appendBody db s s'
    | some expected => do
      unless (← sessionVersion db) == expected do
        throw (.conflict "database changed during this session")
      appendBody db s s'
  ExceptT.mk (Telemetry.span "store.persist.tx" (withTx db "BEGIN IMMEDIATE" write).run)

/-- Ordinary append for callers without a cached connection version. -/
def appendCommit (db : Db) (s s' : Store) : M Unit := appendCommitAtVersion db s s' none

/-! ## Integrity, GC, backup, export -/

/-- SQLite's own checks plus full validation of the contents; returns the validated store. -/
def integrityCheck (db : Db) : M Store := do
  let r ← sql db "PRAGMA integrity_check"
  if r != #[#[some "ok"]] then
    throw (.integrity s!"PRAGMA integrity_check: {repr r}")
  let s ← loadStore db
  let fk ← sql db "PRAGMA foreign_key_check"
  if !fk.isEmpty then
    throw (.integrity s!"PRAGMA foreign_key_check reported {fk.size} violation(s)")
  pure s

/-- Delete unreferenced object rows (never anything the pure `gc` would keep); returns how many.
The collected image must still decode, or nothing is deleted. -/
def gc (db : Db) : M Nat :=
  withTx db "BEGIN IMMEDIATE" do
    let rows ← readRows db
    let kept := Persist.gc rows
    match decodeStore kept with
    | .error e => throw (.persist e)
    | .ok _ =>
      let dead := rows.objects.filter fun o => !(kept.objects.contains o)
      for o in dead do
        let _ ← sql db "DELETE FROM objects WHERE content_id = ?" #[some o.contentId]
      pure dead.length

private def requireAbsent (path : String) : M Unit := do
  if ← liftIO (System.FilePath.pathExists path) then
    throw (.file s!"{path} already exists")

/-- Copy the database to `path` (`VACUUM INTO`), then check the copy loads to an equal store. -/
def backup (db : Db) (path : String) : M Unit := do
  requireAbsent path
  let _ ← sql db "VACUUM INTO ?" #[some path]
  let src ← loadStore db
  let copy ← liftIO (openDb path)
  let r ← attempt (loadStore copy)
  liftIO (close copy)
  match r with
  | .error e => throw e
  | .ok s =>
    if encodeStore s != encodeStore src then
      throw (.integrity "backup does not equal its source")

/-- Restore the backup at `backupPath` into a new database at `target` after validating it in full. -/
def restore (backupPath target : String) : M Store := do
  requireAbsent target
  let b ← liftIO (openDb backupPath)
  let r ← attempt (do
    let s ← integrityCheck b
    let _ ← sql b "VACUUM INTO ?" #[some target]
    pure s)
  liftIO (close b)
  match r with
  | .error e => throw e
  | .ok s => pure s

/-- Write the whole validated database as one canonical binary file (`exportBytes`). -/
def exportFile (db : Db) (path : String) : M Unit := do
  let rows ← withTx db "BEGIN" (readRows db)
  match decodeStore rows with
  | .error e => throw (.persist e)
  | .ok _ => liftIO (IO.FS.writeBinFile path (exportBytes rows))

/-- Read an exported file, validate it in full and create a new database at `dbPath` from it. -/
def importFile (path dbPath : String) : M Db := do
  let bytes ← liftIO (IO.FS.readBinFile path)
  match importBytes bytes with
  | none => throw (.file s!"{path} is not a Noema store file")
  | some rows =>
    match decodeStore rows with
    | .error e => throw (.persist e)
    | .ok _ =>
      requireAbsent dbPath
      let db ← liftIO (openDb dbPath)
      let r ← attempt (withTx db "BEGIN IMMEDIATE" (writeRows db rows))
      match r with
      | .ok _ => pure db
      | .error e =>
        liftIO (close db)
        throw e

end NoemaShell.Store
