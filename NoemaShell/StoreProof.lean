import Noema.Persist.Transaction
import NoemaShell.Store

/-!
# Transaction control at the store boundary

The command tree below has two readings. The first provably yields the
actual shell action. The second records control statements and the body
as one event each, for any history of returned responses. The body includes
all reads and writes between BEGIN and COMMIT. Its internal SQL statements
are absent from the trace. The base checks do not establish equality of all
stored rows. SQLite, transport of edits, telemetry, durability and crash
recovery remain external.
-/
namespace NoemaShell.StoreProof

open Noema Noema.Persist Noema.Txn NoemaShell.Store NoemaShell.Sqlite

abbrev Cells := Array (Array (Option String))
abbrev Reply (α : Type) := Except StoreError α

/-- A control statement, the transaction body, or a terminal outcome. BEGIN
propagates failures directly. The other actions use the shell's attempt. -/
inductive Plan (α : Type) where
  | start (statement : String) (next : Plan α)
  | body (next : Reply α → Plan α)
  | commit (next : Reply Cells → Plan α)
  | rollback (next : Plan α)
  | ok (a : α)
  | fail (e : StoreError)

def transaction (statement : String) : Plan α :=
  .start statement (.body fun
    | .ok a => .commit fun
      | .ok _ => .ok a
      | .error e => .rollback (.fail e)
    | .error e => .rollback (.fail e))

/-- Use precisely the shell's SQL and error handlers. -/
def action (db : Db) (write : M α) : Plan α → M α
  | .start q next => do let _ ← sql db q; action db write next
  | .body next => do action db write (next (← attempt write))
  | .commit next => do action db write (next (← attempt (sql db "COMMIT")))
  | .rollback next => do let _ ← attempt (sql db "ROLLBACK"); action db write next
  | .ok a => pure a
  | .fail e => throw e

theorem transaction_action (db : Db) (statement : String) (write : M α) :
    withTx db statement write = action db write (transaction statement) := by
  simp only [withTx, transaction, action]
  congr 1
  funext _
  congr 1
  funext res
  cases res with
  | error => rfl
  | ok a =>
    simp only [action]
    congr 1
    funext result
    cases result <;> rfl

/-- A history includes even unused replies. The trace selects only responses
actually requested by the control tree. -/
structure History (α : Type) where
  start : Reply Cells
  body : Reply α
  commit : Reply Cells
  rollback : Reply Cells

inductive Event (α : Type) where
  | sql (statement : String) (reply : Reply Cells)
  | body (reply : Reply α)

def observe (h : History α) : Plan α → List (Event α) × Reply α
  | .start q next =>
    let r : List (Event α) × Reply α := match h.start with
      | .error e => ([], .error e)
      | .ok _ => observe h next
    (.sql q h.start :: r.1, r.2)
  | .body next =>
    let r := observe h (next h.body)
    (.body h.body :: r.1, r.2)
  | .commit next =>
    let r := observe h (next h.commit)
    (.sql "COMMIT" h.commit :: r.1, r.2)
  | .rollback next =>
    let r := observe h next
    (.sql "ROLLBACK" h.rollback :: r.1, r.2)
  | .ok a => ([], .ok a)
  | .fail e => ([], .error e)

/-- The successful trace ends with COMMIT, leaving the rollback reply unused. -/
theorem commit_trace (q : String) (a : α) (b c : Cells) (unused : Reply Cells) :
    observe ⟨.ok b, .ok a, .ok c, unused⟩ (transaction q) =
      ([.sql q (.ok b), .body (.ok a), .sql "COMMIT" (.ok c)], .ok a) := rfl

/-- A failed BEGIN reaches neither the body nor transaction cleanup. -/
theorem begin_error (q : String) (e : StoreError) (write : Reply α) (c r : Reply Cells) :
    observe ⟨.error e, write, c, r⟩ (transaction q) =
      ([.sql q (.error e)], .error e) := rfl

/-- Even if rollback fails, the shell returns the original body error. -/
theorem body_error (q : String) (b : Cells) (e : StoreError) (unused r : Reply Cells) :
    observe (α := α) ⟨.ok b, .error e, unused, r⟩ (transaction q) =
      ([.sql q (.ok b), .body (.error e), .sql "ROLLBACK" r], .error e) := rfl

/-- A failed COMMIT attempts exactly one rollback, preserving the commit error. -/
theorem commit_error (q : String) (b : Cells) (a : α) (e : StoreError) (r : Reply Cells) :
    observe ⟨.ok b, .ok a, .error e, r⟩ (transaction q) =
      ([.sql q (.ok b), .body (.ok a), .sql "COMMIT" (.error e), .sql "ROLLBACK" r],
       .error e) := rfl

variable {V : Verifier} {P : CommitPolicy} {approvals : List String}
  {s s' : Store} {t : Txn} {id : RevId}

/-- A cached writer checks the connection version inside the immediate
transaction, before checking the logical base or staging the delta. -/
private theorem append_action_with_version (db : Db) (version : Option Nat)
    (hc : commitWith V P approvals s t = .ok (s', id)) :
    appendCommitAtVersion db s s' version = ExceptT.mk (Telemetry.span "store.persist.tx"
      (action db (match version with
        | none => appendBody db s s'
        | some expected => do
          unless (← sessionVersion db) == expected do
            throw (.conflict "database changed during this session")
          appendBody db s s') (transaction "BEGIN IMMEDIATE")).run) := by
  obtain ⟨r, h, _⟩ := txn_append hc
  have pref : s'.revs.take s.revs.length = s.revs := by rw [h, List.take_left]
  have len : ¬ s'.revs.length < s.revs.length := by simp [h]
  cases version <;> simp [appendCommitAtVersion, pref, len, transaction_action]

/-- A successful commit passes the shell's append check. The transaction
body still checks the live count, clock and branch rows inside the lock. -/
theorem append_action (db : Db) (hc : commitWith V P approvals s t = .ok (s', id)) :
    appendCommit db s s' = ExceptT.mk (Telemetry.span "store.persist.tx"
      (action db (appendBody db s s') (transaction "BEGIN IMMEDIATE")).run) :=
  append_action_with_version db none hc

/-- Number pairs in replay order, starting at the supplied position. -/
def numberEntries (rev : Nat) : Nat → List NoemaShell.Store.Pair → List EntryRow
  | _, [] => []
  | pos, (id, cid) :: ps =>
    { rev, pos, objId := id, contentId := cid } :: numberEntries rev (pos + 1) ps

private theorem numbered (rev : Nat) (es : List (ObjId × SemObject)) (pos : Nat) :
    numberEntries rev pos (es.map fun e => (e.1, (Hash.contentIdOf e.2).hex)) =
      entryRowsFrom rev pos es := by
  induction es generalizing pos with
  | nil => rfl
  | cons e es ih => simp only [List.map_cons, numberEntries, entryRowsFrom, ih]

/-- Replay the actual parent-relative edit script on the same base pairs.
The resulting numbered rows equal the logical entries of the revision. -/
theorem edit_rows (store : Store) (r : Revision) {base : List NoemaShell.Store.Pair}
    (same : base = (editPairs store r).1) :
    (applyEdits (diffEdits pairLt (editPairs store r).1 (editPairs store r).2) base).map
      (numberEntries r.id 0) = some (entryRows r) := by
  rw [same, applyEdits_diffEdits, entryRows_eq]
  change some (numberEntries r.id 0 (pairsOfRev r)) = _
  rw [pairsOfRev, OMap.project_eq, CidMap.toList_of r.cmap_of, List.map_map]
  exact congrArg some (numbered r.id r.snapshot.entries 0)

/-- For the single appended revision, the script generated by the writer
reconstructs all the entry rows in the logical delta. -/
theorem appended_edits (hc : commitWith V P approvals s t = .ok (s', id)) :
    ∃ r, s'.revs.drop s.revs.length = [r] ∧
      (applyEdits (diffEdits pairLt (editPairs s' r).1 (editPairs s' r).2)
        (editPairs s' r).1).map (numberEntries r.id 0) = some (rowsForCommit s s').entries := by
  obtain ⟨r, h, _⟩ := txn_append hc
  have suffix : s'.revs.drop s.revs.length = [r] := by rw [h, List.drop_left]
  refine ⟨r, suffix, ?_⟩
  rw [edit_rows s' r rfl]
  simp [rowsForCommit, commitDelta, suffix]

/-- Connect the checked append action and the exact logical image of an
accepted rollback. This equation requires no access to a database handle's
contents. Its image is conditional on starting from the encoded base. -/
theorem stored_rollback (db : Db) {b : String} {target : RevId} {author role : String} {time : Nat}
    (hv : PersistValid s) (ht : rollbackTxn s b target author role time = .ok t)
    (hc : commit V P s t = .ok (s', id)) :
    appendCommit db s s' = ExceptT.mk (Telemetry.span "store.persist.tx"
      (action db (appendBody db s s') (transaction "BEGIN IMMEDIATE")).run) ∧
    decodeStore ((encodeStore s).merge (rowsForCommit s s')) = .ok s' ∧
    ∃ r tr, s'.revs = s.revs ++ [r] ∧ s.getRev target = some tr ∧
      r.snapshot = tr.snapshot ∧ id = s.revs.length ∧ s'.head b = some id := by
  exact ⟨append_action db hc, (rollback_image hv ht hc).2⟩

/-- Successful timing of a pure computation preserves its result. This
covers both telemetry settings, including the delta and edit pair thunks. -/
theorem measured_value (name : Unit → String) (f : Unit → α) (w w' : Void IO.RealWorld)
    (v : α) (ok : (liftIO (Telemetry.spanPure name f)).run w = .ok (.ok v) w') :
    v = f () := by
  change EST.tryCatch (EST.bind (Telemetry.spanPure name f) (fun a => EST.pure (.ok a : Reply α)))
    (fun e => EST.pure (.error (.sql (toString e)))) w = .ok (.ok v) w' at ok
  simp only [EST.tryCatch, EST.bind, EST.pure] at ok
  cases hs : Telemetry.spanPure name f w with
  | error e u => rw [hs] at ok; cases ok
  | ok a u =>
    rw [hs] at ok
    cases ok
    unfold Telemetry.spanPure at hs
    split at hs
    · change EST.bind (Telemetry.beginRaw (name ())) (fun i =>
        EST.bind (Telemetry.endRaw i) (fun _ => EST.pure (f ()))) w = _ at hs
      simp only [EST.bind, EST.pure] at hs
      split at hs
      · split at hs <;> cases hs
        rfl
      · contradiction
    · cases hs
      rfl

private theorem measured_bind (name : Unit → String) (f : Unit → α) (k : α → M β) :
    (liftIO (Telemetry.spanPure name f) >>= k) =
      (liftIO (Telemetry.spanPure name f) >>= fun _ => k (f ())) := by
  funext w
  change EST.bind (liftIO (Telemetry.spanPure name f)).run _ w =
    EST.bind (liftIO (Telemetry.spanPure name f)).run _ w
  unfold EST.bind
  cases hh : (liftIO (Telemetry.spanPure name f)).run w with
  | error => rfl
  | ok reply w' =>
    cases reply with
    | error => rfl
    | ok v => rw [measured_value name f w w' v hh]; rfl

/-- Omitting expanded entry rows does not change the SQL program. -/
theorem stage_edits_eq (db : Db) (s s' : Store) :
    stageDelta db s.revs.length s' (rowsForEdits s s') =
    stageDelta db s.revs.length s' (rowsForCommit s s') := by
  rfl

/-- The action stages the same delta used by the logical row proof. The
checks and telemetry still run and may short circuit before staging. -/
theorem append_body_delta (db : Db) (s s' : Store) :
    appendBody db s s' = (do
      checkAppendBase db s
      let _ ← liftIO (Telemetry.spanPure (fun _ => "store.persist.delta")
        (fun _ => rowsForEdits s s'))
      stageDelta db s.revs.length s' (rowsForCommit s s')) := by
  unfold appendBody
  apply congrArg (fun k => checkAppendBase db s >>= k)
  funext _
  rw [← stage_edits_eq]
  exact measured_bind (fun _ => "store.persist.delta") (fun _ => rowsForEdits s s')
    (stageDelta db s.revs.length s')

/-- The command tree and logical rollback contract have a common witness.
The history demonstrates a possible sequence of returned values only. It
does not claim that a particular SQLite connection produces these replies. -/
theorem rollback_witness (verifier : Verifier) :
    ∃ t s' id, rollbackTxn Store.initial Store.mainBranch 0 "operator" "reader" 0 = .ok t ∧
      commit verifier { roles := [] } Store.initial t = .ok (s', id) ∧
      decodeStore ((encodeStore Store.initial).merge (rowsForCommit Store.initial s')) = .ok s' ∧
      (∀ db, appendCommit db Store.initial s' = ExceptT.mk (Telemetry.span "store.persist.tx"
        (action db (appendBody db Store.initial s') (transaction "BEGIN IMMEDIATE")).run)) ∧
      observe ⟨.ok #[], .ok (), .ok #[], .ok #[]⟩ (transaction "BEGIN IMMEDIATE") =
        ([.sql "BEGIN IMMEDIATE" (.ok #[]), .body (.ok ()), .sql "COMMIT" (.ok #[])], .ok ()) := by
  obtain ⟨t, s', id, ht, hc⟩ := initial_rollback verifier
  exact ⟨t, s', id, ht, hc, (rollback_image initial_persistValid ht hc).2.1,
    fun db => append_action db hc, commit_trace _ _ _ _ _⟩

end NoemaShell.StoreProof
