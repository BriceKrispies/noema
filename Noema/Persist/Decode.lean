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

/-- `decObjRowE` on byte arrays (WG-6436): the row's text is parsed to a buffer and decoded to an object
that encodes back to exactly the buffer (`Fast.decodeCanonicalBA`); the row is accepted when the buffer
hashes to the stored content id and the object has the stored kind.  Then the specification accepts the row
with the same result (`decObjRowEFast_eq`): the text is the hex of the bytes, which decode to the object, which
encodes to them, whose digest is the content id.  Every other row, malformed or not, is answered by
`decObjRowE` itself, so the errors are the specification's. -/
def decObjRowEFast (r : ObjRow) : Except PersistError (String × SemObject) :=
  match unhexBA r.bytes with
  | none => decObjRowE r
  | some ba =>
    match Fast.decodeCanonicalBA ba with
    | none => decObjRowE r
    | some o =>
      if sha256HexBA ba == r.contentId && o.kind == r.kind then .ok (r.contentId, o) else decObjRowE r

theorem decObjRowEFast_eq (r : ObjRow) : decObjRowEFast r = decObjRowE r := by
  unfold decObjRowEFast
  cases hu : unhexBA r.bytes with
  | none => rfl
  | some ba =>
    simp only
    cases hd : Fast.decodeCanonicalBA ba with
    | none => rfl
    | some o =>
      simp only
      split
      · next h =>
        have hh : sha256HexBA ba = r.contentId ∧ o.kind = r.kind := by simpa using h
        have hu' : unhex r.bytes = some ba.bytes := by
          have := unhexBA_eq r.bytes; rw [hu] at this; simpa using this.symm
        obtain ⟨hd', he⟩ := Fast.decodeCanonicalBA_spec hd
        have hcid : (contentIdOf o).hex = r.contentId := by
          rw [← hh.1, contentIdOf, sha256Hex_eq, he, ← ba_eq_ofList]
        simp [decObjRowE, hu', hd', he, hcid, hh.2]
      · rfl

@[csimp] theorem decObjRowE_eq_decObjRowEFast : @decObjRowE = @decObjRowEFast := by
  funext r; exact (decObjRowEFast_eq r).symm

/-- No content id occurs twice; a repeated id with different content is a hash collision. -/
def dupCheck : List (String × SemObject) → Except PersistError Unit
  | [] => .ok ()
  | (c, o) :: rest =>
    match rest.find? (·.1 == c) with
    | some (_, o') => if o = o' then .error (.duplicateObject c) else .error (.hashCollision c)
    | none => dupCheck rest

/-- `dupCheck`, from the right: the table holds, for each content id, the object of its first occurrence in the
rest of the list, so each element is checked in constant time (WG-6473). -/
def dupScan : List (String × SemObject) → Std.HashMap String SemObject × Except PersistError Unit
  | [] => (∅, .ok ())
  | (c, o) :: rest =>
    match dupScan rest with
    | (m, res) =>
      -- the lookup comes first: the table is then used once more, by the insertion, which can update it in place
      let verdict : Except PersistError Unit :=
        match m[c]? with
        | some o' => if o = o' then .error (.duplicateObject c) else .error (.hashCollision c)
        | none => res
      (m.insert c o, verdict)

def dupCheckFast (l : List (String × SemObject)) : Except PersistError Unit := (dupScan l).2

theorem dupScan_spec : ∀ (l : List (String × SemObject)),
    (∀ k, (dupScan l).1[k]? = (l.find? (·.1 == k)).map Prod.snd) ∧ (dupScan l).2 = dupCheck l
  | [] => by simp [dupScan, dupCheck]
  | (c, o) :: rest => by
    obtain ⟨ih1, ih2⟩ := dupScan_spec rest
    refine ⟨fun k => ?_, ?_⟩
    · simp only [dupScan, Std.HashMap.getElem?_insert, List.find?_cons]
      by_cases hk : c = k
      · subst hk; simp
      · have h1 : (c == k) = false := by simp [hk]
        have h2 : (k == c) = false := by simp [Ne.symm hk]
        simp [h1, ih1 k]
    · simp only [dupScan, dupCheck, ih1 c, ih2]
      cases rest.find? (·.1 == c) with
      | none => rfl
      | some p => rfl

@[csimp] theorem dupCheck_eq_dupCheckFast : @dupCheck = @dupCheckFast := by
  funext l; exact (dupScan_spec l).2.symm

def decodeObjects (rows : List ObjRow) : Except PersistError (List (String × SemObject)) := do
  let objs ← mapME decObjRowE rows
  dupCheck objs
  pure objs

theorem mapME_mem {α β ε : Type} {f : α → Except ε β} :
    ∀ {l : List α} {m : List β}, mapME f l = .ok m → ∀ y ∈ m, ∃ x ∈ l, f x = .ok y
  | [], m, h, y, hy => by
    simp [mapME] at h; subst h; simp at hy
  | a :: as, m, h, y, hy => by
    simp only [mapME] at h
    cases hb : f a with
    | error e => simp [hb, bind, Except.bind] at h
    | ok b =>
      cases hs : mapME f as with
      | error e => simp [hb, hs, bind, Except.bind] at h
      | ok bs =>
        simp [hb, hs, bind, Except.bind, pure, Except.pure] at h
        subst h
        rcases List.mem_cons.1 hy with rfl | hy
        · exact ⟨a, List.mem_cons_self .., hb⟩
        · obtain ⟨x, hx, hfx⟩ := mapME_mem hs y hy
          exact ⟨x, List.mem_cons_of_mem _ hx, hfx⟩

theorem decObjRowE_ok {r : ObjRow} {c : String} {o : SemObject} (h : decObjRowE r = .ok (c, o)) :
    (contentIdOf o).hex = c := by
  unfold decObjRowE at h
  split at h <;> try contradiction
  split at h <;> try contradiction
  split at h <;> try contradiction
  split at h <;> try contradiction
  split at h <;> try contradiction
  simp only [Except.ok.injEq, Prod.mk.injEq] at h
  obtain ⟨rfl, rfl⟩ := h
  simp_all

theorem objs_hex {rows : List ObjRow} {objs : List (String × SemObject)}
    (h : decodeObjects rows = .ok objs) : ∀ x ∈ objs, (contentIdOf x.2).hex = x.1 := by
  unfold decodeObjects at h
  cases hm : mapME decObjRowE rows with
  | error e => simp [hm, bind, Except.bind] at h
  | ok m =>
    simp only [hm, bind, Except.bind] at h
    split at h
    · contradiction
    · simp only [pure, Except.pure, Except.ok.injEq] at h
      subst h
      intro x hx
      obtain ⟨row, _, hr⟩ := mapME_mem hm x hx
      exact decObjRowE_ok hr

/-! ## The object table's index (WG-6473)

Every entry row names its object by content id.  Finding the object in the list of decoded objects costs the
length of the list for each entry, so the whole decoding is quadratic.  `ObjIdx` is a hash index of the list that
answers exactly as `List.lookup` does (`ObjIdx.get_eq`: the first pair of a key wins), built once. -/

theorem foldr_insert_get : ∀ (l : List (String × SemObject)) (k : String),
    (l.foldr (fun p m => m.insert p.1 p.2) (∅ : Std.HashMap String SemObject))[k]? = l.lookup k
  | [], k => by simp [List.lookup]
  | (a, b) :: rest, k => by
    simp only [List.foldr_cons, Std.HashMap.getElem?_insert, foldr_insert_get rest k, List.lookup]
    by_cases hk : a = k
    · subst hk; simp
    · have h1 : (a == k) = false := by simp [hk]
      have h2 : (k == a) = false := by simp [Ne.symm hk]
      simp [h1, h2]

/-- A hash index of an object table, equal to its lookup. -/
structure ObjIdx (objs : List (String × SemObject)) where
  map : Std.HashMap String SemObject
  eq : ∀ k, map[k]? = objs.lookup k

def ObjIdx.build (objs : List (String × SemObject)) : ObjIdx objs :=
  ⟨objs.foldr (fun p m => m.insert p.1 p.2) ∅, foldr_insert_get objs⟩

def ObjIdx.get {objs : List (String × SemObject)} (idx : ObjIdx objs) (k : String) : Option SemObject := idx.map[k]?

theorem ObjIdx.get_eq {objs : List (String × SemObject)} (idx : ObjIdx objs) (k : String) :
    idx.get k = objs.lookup k := idx.eq k

/-! ## Revisions -/

def decodeEntries (objs : List (String × SemObject)) (idx : ObjIdx objs) (rev : Nat) :
    Nat → List EntryRow → Except PersistError (List (ObjId × SemObject))
  | _, [] => .ok []
  | i, e :: es =>
    if e.pos ≠ i then .error (.badEntryOrder rev)
    else match idx.get e.contentId with
      | none => .error (.missingObject rev e.contentId)
      | some o => do
        let rest ← decodeEntries objs idx rev (i + 1) es
        pure ((e.objId, o) :: rest)

theorem lookup_mem {β : Type} {k : String} {v : β} :
    ∀ {l : List (String × β)}, l.lookup k = some v → (k, v) ∈ l
  | [], h => by simp [List.lookup] at h
  | (k', v') :: rest, h => by
    simp only [List.lookup] at h
    split at h
    · next hk =>
      simp at hk h; subst hk; subst h; simp
    · exact List.mem_cons_of_mem _ (lookup_mem h)

/-- The content ids the entry rows state. -/
def cidsOfRows (es : List EntryRow) : List ContentId := es.map fun e => ⟨e.contentId⟩

/-- Entries found in a sound object table have the content ids their rows state: nothing is hashed. -/
theorem decodeEntries_cids {objs : List (String × SemObject)} (idx : ObjIdx objs)
    (hobjs : ∀ x ∈ objs, (contentIdOf x.2).hex = x.1)
    (rev : Nat) : ∀ (es : List EntryRow) (i : Nat) {out : List (ObjId × SemObject)},
      decodeEntries objs idx rev i es = .ok out → cidsOfRows es = out.map fun e => contentIdOf e.2
  | [], i, out, h => by
    simp [decodeEntries] at h; subst h; rfl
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
          have h1 := hobjs _ (lookup_mem (by rw [← idx.get_eq]; exact ho))
          have h2 := decodeEntries_cids idx hobjs rev xs (i + 1) hr
          simp only [cidsOfRows, List.map_cons] at h2 ⊢
          rw [h2]
          simp only [List.cons.injEq, and_true]
          cases hc : contentIdOf o
          simp [hc] at h1
          simp [h1]

theorem zip_map_fst {α β : Type} (f : α → β) :
    ∀ l : List (String × α), (l.map Prod.fst).zip (l.map fun e => f e.2) = l.map fun e => (e.1, f e.2)
  | [] => rfl
  | e :: es => by simp [zip_map_fst f es]

/-- The content-id map of entries with the content ids their rows state: nothing is hashed. -/
def cmapOfRows (entries : List (ObjId × SemObject)) (cs : List ContentId) : CidMap :=
  OMap.ofList ((entries.map Prod.fst).zip cs)

theorem cmapOfRows_of {entries : List (ObjId × SemObject)} (hw : SortedL entries) {cs : List ContentId}
    (hc : cs = entries.map fun e => contentIdOf e.2) : (cmapOfRows entries cs).Of (Snapshot.ofList entries) := by
  intro k
  subst hc
  rw [cmapOfRows, zip_map_fst, OMap.get?_eq_lookup, OMap.toList_ofList (sortedL_map_snd _ hw), lookup_map_snd,
    Snapshot.get?_eq_lookup, Snapshot.ofList_entries hw]

def badParent? (i : Nat) (ps : List RevId) : Option RevId := ps.find? fun p => !decide (p < i)

def decodeRev (objs : List (String × SemObject)) (hobjs : ∀ x ∈ objs, (contentIdOf x.2).hex = x.1)
    (idx : ObjIdx objs) (i : Nat) (row : RevRow) (es : List EntryRow) :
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
                else match hE : decodeEntries objs idx i 0 es with
                  | .error e => .error e
                  | .ok entries =>
                    if hw : SortedL entries then
                      let snap : Snapshot := Snapshot.ofList entries
                      -- the snapshot id is checked from the content ids of the entry rows, which the
                      -- object table has verified: no object is hashed here
                      if (snapshotIdOfCids (entries.map Prod.fst) (cidsOfRows es)).hex = row.snapshotId then
                        pure { id := i, parents := ps, snap := Thunk.pure snap,
                               cmap := Thunk.pure (cmapOfRows entries (cidsOfRows es)),
                               cmap_of := cmapOfRows_of hw (decodeEntries_cids idx hobjs i es 0 hE),
                               sid := Thunk.pure ⟨row.snapshotId⟩, info := info }
                      else .error (.snapshotIdMismatch i)
                    else .error (.snapshotNotWF i)

/-- Revisions in id order; each consumes the leading run of entry rows of its id.
Returns the entry rows left over. -/
def decodeRevs (objs : List (String × SemObject)) (hobjs : ∀ x ∈ objs, (contentIdOf x.2).hex = x.1)
    (idx : ObjIdx objs) :
    Nat → List RevRow → List EntryRow → Except PersistError (List Revision × List EntryRow)
  | _, [], es => .ok ([], es)
  | i, row :: rows, es => do
    let r ← decodeRev objs hobjs idx i row (es.takeWhile fun e => e.rev == i)
    let (rs, left) ← decodeRevs objs hobjs idx (i + 1) rows (es.dropWhile fun e => e.rev == i)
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
  match hobj : decodeObjects r.objects with
  | .error e => .error e
  | .ok objs =>
  let (revs, left) ← decodeRevs objs (objs_hex hobj) (ObjIdx.build objs) 0 r.revisions r.entries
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
