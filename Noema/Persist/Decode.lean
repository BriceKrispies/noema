import Noema.Persist.Encode
/-!
# Rows to store, with full validation

`decodeStore` never trusts its input.  It checks the schema version; decodes
every object row from hex and canonical form, recomputes its content id and
compares (corruption: `hashMismatch`; two different objects under one id:
`hashCollision`); rebuilds every revision's snapshot from its entries and
checks identifiers, parent order, snapshot well-formedness and the stored
snapshot id; checks branches, proposals and derived-data references.
-/
namespace Noema.Persist
open Noema.Canon Noema.Hash

/-- Monadic `map` in `Except`. -/
def mapME {α β ε : Type} (f : α → Except ε β) : List α → Except ε (List β)
  | [] => .ok []
  | a :: as => do
    let b ← f a
    let bs ← mapME f as
    pure (b :: bs)

instance (s : Snapshot) : Decidable s.WF :=
  inferInstanceAs (Decidable (List.Pairwise (· < ·) (s.entries.map Prod.fst)))

/-! ## Objects -/

def decObjRowE (r : ObjRow) : Except PersistError (String × SemObject) :=
  match unhex r.bytes with
  | none => .error (.badHex s!"object {r.contentId}")
  | some bs =>
    match decodeObject bs with
    | none => .error (.badEncoding s!"object {r.contentId}")
    | some o =>
      if encObject o ≠ bs then .error (.nonCanonical s!"object {r.contentId}")
      else if (contentIdOf o).hex ≠ r.contentId then
        .error (.hashMismatch r.contentId (contentIdOf o).hex)
      else if o.kind ≠ r.kind then .error (.kindMismatch r.contentId)
      else .ok (r.contentId, o)

/-- No content id occurs twice; a repeated id with different content is a hash collision. -/
def dupCheck : List (String × SemObject) → Except PersistError Unit
  | [] => .ok ()
  | (c, o) :: rest =>
    match rest.find? (·.1 == c) with
    | some (_, o') => if o = o' then .error (.duplicateObject c) else .error (.hashCollision c)
    | none => dupCheck rest

def decodeObjects (rows : List ObjRow) : Except PersistError (List (String × SemObject)) := do
  let objs ← mapME decObjRowE rows
  dupCheck objs
  pure objs

/-! ## Revisions -/

def decodeEntries (objs : List (String × SemObject)) (rev : Nat) :
    Nat → List EntryRow → Except PersistError (List (ObjId × SemObject))
  | _, [] => .ok []
  | i, e :: es =>
    if e.pos ≠ i then .error (.badEntryOrder rev)
    else match objs.lookup e.contentId with
      | none => .error (.missingObject rev e.contentId)
      | some o => do
        let rest ← decodeEntries objs rev (i + 1) es
        pure ((e.objId, o) :: rest)

def badParent? (i : Nat) (ps : List RevId) : Option RevId := ps.find? fun p => !decide (p < i)

def decodeRev (objs : List (String × SemObject)) (i : Nat) (row : RevRow) (es : List EntryRow) :
    Except PersistError Revision :=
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
                else do
                  let entries ← decodeEntries objs i 0 es
                  let snap : Snapshot := ⟨entries⟩
                  if snap.WF then
                    if (snapshotId snap).hex = row.snapshotId then
                      pure { id := i, parents := ps, snapshot := snap, snapId := ⟨row.snapshotId⟩, info := info }
                    else .error (.snapshotIdMismatch i)
                  else .error (.snapshotNotWF i)

/-- Revisions in id order; each consumes the leading run of entry rows of its id.
Returns the entry rows left over. -/
def decodeRevs (objs : List (String × SemObject)) :
    Nat → List RevRow → List EntryRow → Except PersistError (List Revision × List EntryRow)
  | _, [], es => .ok ([], es)
  | i, row :: rows, es => do
    let r ← decodeRev objs i row (es.takeWhile fun e => e.rev == i)
    let (rs, left) ← decodeRevs objs (i + 1) rows (es.dropWhile fun e => e.rev == i)
    pure (r :: rs, left)

/-! ## Branches, proposals, derived tables -/

def decodeBranches (nrevs : Nat) : Nat → List BranchRow → Except PersistError (List (String × RevId))
  | _, [] => .ok []
  | i, b :: bs =>
    if b.pos ≠ i then .error (.badBranchOrder i)
    else if b.rev ≥ nrevs then .error (.danglingBranch b.name b.rev)
    else do
      let rest ← decodeBranches nrevs (i + 1) bs
      if rest.any (·.1 == b.name) then .error (.duplicateBranch b.name)
      else pure ((b.name, b.rev) :: rest)

def decodeProposals : Nat → List ProposalRow → Except PersistError (List Proposal)
  | _, [] => .ok []
  | i, row :: rows =>
    if row.pos ≠ i then .error (.badProposalOrder i)
    else match unhex row.body with
      | none => .error (.badHex s!"proposal {row.id}")
      | some bb =>
        match decodeAll decProposal bb with
        | none => .error (.badEncoding s!"proposal {row.id}")
        | some p =>
          if encProposal p ≠ bb then .error (.nonCanonical s!"proposal {row.id}")
          else if p.id ≠ row.id ∨ pstateName p.state ≠ row.state then .error (.badProposal row.id)
          else do
            let rest ← decodeProposals (i + 1) rows
            pure (p :: rest)

def checkDerived (table : String) (nrevs : Nat) (rows : List DerivedRow) : Except PersistError Unit :=
  if rows.all (fun d => decide (d.rev < nrevs) && (unhex d.body).isSome) then .ok ()
  else .error (.danglingDerived table)

/-- Validate and rebuild a store from a database image.  Never trusts its input. -/
def decodeStore (r : Rows) : Except PersistError Store := do
  if r.version ≠ currentVersion then .error (.schemaVersion r.version) else pure ()
  let objs ← decodeObjects r.objects
  let (revs, left) ← decodeRevs objs 0 r.revisions r.entries
  if left ≠ [] then .error .danglingEntries else pure ()
  let branches ← decodeBranches revs.length 0 r.branches
  let proposals ← decodeProposals 0 r.proposals
  checkDerived "verification_results" revs.length r.verification
  checkDerived "traces" revs.length r.traces
  checkDerived "artifacts" revs.length r.artifacts
  checkDerived "provenance" revs.length r.provenance
  checkDerived "deployments" revs.length r.deployments
  pure { revs := revs, branches := branches, proposals := proposals,
         nextProposal := r.nextProposal, clock := r.clock }

end Noema.Persist
