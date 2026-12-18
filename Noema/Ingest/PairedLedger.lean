import Noema.Ingest.LiveLink
import Noema.Ingest.ObligationGraph
import Noema.Proof.Decide
import Noema.Rev.Snap
import Noema.Semantics.Machine

/-!
# Independent edit obligation replay (WG-7210)

The verifier supplies two authenticated tables and the owner's exact change
set, key relation and trust pins. The submitter supplies only a ledger and
proofs. Enumerate both snapshots in full, so even disconnected proofs,
removed callers and newly reachable helpers receive dispositions. Record
the reverse impact set and its forward closure separately on each side.
Replay *all* rows, including those outside the impact set. Check the
verifier's file table in both directions against canonical source objects.

Native replay supports closed first-order results, finite propositions with
stored decision proofs and machine invariants under runtime enforcement.
External roles require Graph witnesses at each original and candidate key.
Use `checkWithModels` for ordinary edits and `checkSourcePairs` for edited
source pairs when the same role interpretations must survive the edit.
The underlying `check` establishes replay separately under each table.
Opaque values such as compiler proof receipts can be carried unchanged.
Changing one requires an independently replayed interpretation on each
side where the value exists. Type checking alone supplies no such proof.
This checks ledger completeness and replay, not application proof transport,
authorization to promote, or the authenticity of the verifier's inputs.
-/
namespace Noema.Ingest.PairedLedger

open FormalCoverage

abbrev Relation := List (String × String)

structure Change where
  key : ObjId
  original : Option SemObject
  candidate : Option SemObject
  deriving DecidableEq

structure Approval where
  /-- Pinned original context. Only the snapshot root may vary. -/
  trust : Pins
  changes : List Change
  objects : Relation
  roles : Relation
  fuel : Nat

/-- Independently supplied partition of the *whole* file table. All imports
and other unedited files belong in `pinned`. Only local files expressly
authorized for a content change may appear in `edits`. The verifier owns
this classification, just as it owns the import and checker identities. -/
structure SourceApproval where
  pinned : List SourceDecl
  edits : List (SourceDecl × SourceDecl)

def sourceKey (s : SourceDecl) := sourceId s.repo s.mode s.gitBlob s.path

private def sourceEdit (edits : List (SourceDecl × SourceDecl)) (x y : SemObject) : Bool :=
  !edits.isEmpty && match x, y with
  | .source s, .source t => decide ((s, t) ∈ edits)
  | _, _ => false

/-- Old and new keys occupy different columns. A merge retains a separate
original row for each predecessor and lists all of them on the new row. -/
structure Disposition where
  key : ObjId
  obj : SemObject
  counterparts : List ObjId
  deriving DecidableEq

structure Side where
  pins : Pins
  callers : List ObjId
  closure : List ObjId
  objects : List Disposition
  invariants : List (ObjId × Expr × Nat)
  roles : Inventory
  deriving DecidableEq

structure Ledger where
  original : Side
  candidate : Side
  roleMoves : Relation
  deriving DecidableEq

abbrev Proofs (t : Graph.Table) := Certificates (Graph.Witness t)

private def peers (other : Snapshot) (moves : Relation) (key : ObjId) : List ObjId :=
  if (other.get? key).isSome then [key]
  else moves.filterMap fun p => if p.1 = key then some p.2 else none

private def side (t : Graph.Table) (other : Snapshot) (moves : Relation)
    (changed : List ObjId) : Side :=
  let s := t.snapshot
  let callers := s.affected changed
  let rows := s.entries.map fun (k, o) => Disposition.mk k o (peers other moves k)
  let invs := s.entries.flatMap fun (k, o) => match o with
    | .machine m => m.invariants.zipIdx.map fun i => (k, i)
    | _ => []
  ⟨t.pins, callers, s.closure callers, rows, invs, t.inventory⟩

def derive (a : Approval) (old new : Graph.Table) : Ledger :=
  let changed := changedIds old.snapshot new.snapshot
  ⟨side old new.snapshot a.objects changed,
   side new old.snapshot (a.objects.map Prod.swap) changed, a.roles⟩

private def target (moves : Relation) (k : String) := (moves.lookup k).getD k

/-- Keep direct object references, explicit role links, additional subject
dependencies and the graph's expanded role links at approved destinations.
An inferred and an explicit edge can mask each other in the expansion. -/
structure EdgeContinuity (a : Approval) (old new : Graph.Table) : Prop where
  live : ∀ k x y, old.snapshot.get? k = some x →
    new.snapshot.get? ((a.objects.lookup k).getD k) = some y →
    y.deps = x.deps.map (fun d => (a.objects.lookup d).getD d)
  declared : ∀ k b, (k, b) ∈ old.rows → ∃ c,
    new.rows.lookup ((a.roles.lookup k).getD k) = some c ∧
    c.edges = b.edges.map (fun d => (a.roles.lookup d).getD d) ∧
    c.subject.deps = b.subject.deps.map (fun d => (a.objects.lookup d).getD d)
  expanded : ∀ k o, (k, o) ∈ old.inventory → ∃ r,
    new.inventory.lookup ((a.roles.lookup k).getD k) = some r ∧
    r.deps = o.deps.map (fun d => (a.roles.lookup d).getD d)

/-- There is no permission to rewrite inherited dependencies in Approval.
Preserve order and multiplicity, including after many-to-one object moves.
If a move would require folding distinct edges, refuse that move. -/
private def edgesOk (a : Approval) (old new : Graph.Table) : Bool :=
  old.snapshot.entries.all (fun (k, x) =>
    (new.snapshot.get? (target a.objects k)).all fun y =>
      decide (y.deps = x.deps.map (target a.objects))) &&
  old.rows.all (fun (k, b) =>
    (new.rows.lookup (target a.roles k)).any fun c =>
      decide (c.edges = b.edges.map (target a.roles) ∧
        c.subject.deps = b.subject.deps.map (target a.objects))) &&
  old.inventory.all fun (k, o) =>
    (new.inventory.lookup (target a.roles k)).any fun r =>
      decide (r.deps = o.deps.map (target a.roles))

/-- A move must leave its old slot and enter a fresh slot. Shared destinations
are allowed only for exact copies. Never fold evidence or role identities. -/
private def movesOk (edits : List (SourceDecl × SourceDecl))
    (a : Approval) (old new : Graph.Table) : Bool :=
  decide (a.objects.map Prod.fst).Nodup &&
  a.objects.all (fun (k, v) =>
    (new.snapshot.get? k).isNone && (old.snapshot.get? v).isNone &&
    match old.snapshot.get? k, new.snapshot.get? v with
    | some x, some y => (decide (x = y) || sourceEdit edits x y) &&
        (match x with
        | .defn _ => true
        | _ => (a.objects.filter fun p => p.2 == v).length == 1)
    | _, _ => false) &&
  decide (a.roles.map Prod.fst).Nodup && decide (a.roles.map Prod.snd).Nodup &&
  a.roles.all (fun (k, v) => (old.inventory.lookup k).isSome &&
    (old.inventory.lookup v).isNone && (new.inventory.lookup k).isNone &&
    (new.inventory.lookup v).isSome) &&
  edgesOk a old new &&
  old.inventory.all fun (k, o) =>
    (new.inventory.lookup (target a.roles k)).any fun r =>
      decide (r.kind = o.kind ∧ r.owner = o.owner ∧ r.statement = o.statement ∧
        r.objectId = target a.objects o.objectId)

private theorem edges_of_moves {a : Approval} {old new : Graph.Table}
    {edits : List (SourceDecl × SourceDecl)} (h : movesOk edits a old new = true) :
    EdgeContinuity a old new := by
  simp only [movesOk, Bool.and_eq_true] at h
  have links := h.1.2
  simp only [edgesOk, Bool.and_eq_true, List.all_eq_true] at links
  constructor
  · intro k x y live next
    have row := links.1.1 (k, x) (Snapshot.mem_of_get? live)
    simp [target, next] at row
    exact row
  · intro k b mem
    have row := links.1.2 (k, b) mem
    cases dest : new.rows.lookup ((a.roles.lookup k).getD k) with
    | none => simp [target, dest] at row
    | some c =>
      refine ⟨c, rfl, ?_⟩
      simp [target, dest] at row
      exact row
  · intro k o mem
    have row := links.2 (k, o) mem
    cases dest : new.inventory.lookup ((a.roles.lookup k).getD k) with
    | none => simp [target, dest] at row
    | some r =>
      refine ⟨r, rfl, ?_⟩
      simp [target, dest] at row
      exact row

private def typed (p : Program) (ctx : List Ty) (e : Expr) (ty : Ty) : Bool :=
  (Check.wfTy p 0 "claim" ty).isEmpty && (Check.wfExpr p 0 e).isEmpty &&
    (Check.infer p ctx [] e).toOption == some ty

private def typedClaim (p : Program) (ctx : List Ty) : PropExpr → Bool
  | .holds e => typed p ctx e .bool
  | .all ty body => (enumerate p ty).toOption.any (fun vs => !vs.isEmpty) &&
      typedClaim p (ty :: ctx) body
  | .obsEq x y => (Check.infer p ctx [] x).toOption.any fun ty =>
      (Check.wfExpr p 0 x).isEmpty && typed p ctx y ty
  | .imp x y | .and x y => typedClaim p ctx x && typedClaim p ctx y

private def decided (s : Snapshot) (fuel : Nat) (p : PropExpr) : Bool :=
  decide (checkDecide s.toProgram fuel [] p = .proven)

private def hasProof (s : Snapshot) (k : ObjId) : Bool :=
  (s.dependents k).any fun d => match s.get? d with
    | some (.evidence ⟨prop, .decide _⟩) => k == prop
    | _ => false

private def observation (s : Snapshot) (fuel : Nat) (k : ObjId) : Option ObsVal :=
  match (run s.toProgram fuel (LiveLink.config k [] [])).1 with
  | .value v => if v.observe.firstOrder then some v.observe else none
  | _ => none

private def replayObject (t : Graph.Table) (fuel : Nat) (k : ObjId) (o : SemObject) : Bool :=
  let s := t.snapshot
  match o with
  | .defn _ =>
    LiveLink.checkContext s s k [] [] &&
      ((observation s fuel k).isSome || t.inventory.any fun (_, r) =>
        r.objectId == k && decide (r.kind = .allInputs))
  | .prop p =>
    let attached := match p.role with
      | .invariant m => match s.get? m with | some (.machine _) => true | _ => false
      | _ => true
    attached && hasProof s k && typedClaim s.toProgram [] p.stmt && decided s fuel p.stmt
  | .evidence ⟨prop, .decide n⟩ => match s.get? prop with
    | some (.prop p) => n ≤ fuel && decided s n p.stmt
    | _ => false
  | .machine m =>
    typed s.toProgram [] m.init m.state &&
    decide (m.transitions.map TransitionDecl.name).Nodup &&
    m.transitions.all (fun tr => tr.eff.isEmpty &&
      typed s.toProgram [] tr.guard (.arrow m.state [] (.arrow tr.param [] .bool)) &&
      typed s.toProgram [] tr.update (.arrow m.state [] (.arrow tr.param [] m.state))) &&
    (initState s.toProgram m fuel).any fun v => m.invariants.all fun inv =>
      typed s.toProgram [] inv (.arrow m.state [] .bool) && invHolds s.toProgram fuel inv v
  | .type _ => true
  | .value v => DataVal.check s.toProgram v.ty v.val
  | .source src => decide (k = sourceId src.repo src.mode src.gitBlob src.path) &&
      decide (t.files.get? src.path = some src) &&
      t.inventory.any fun (_, r) => r.owner == src.path && decide (r.kind = .reconstruction)
  | _ => false

/-- A ledger cannot delete a proof by removing its evidence, weakening the
claim, changing an invariant, replacing a caller with a different object
kind, or silently treating a closure as a first-order result. -/
private def preserved (a : Approval) (s u : Snapshot) (k : ObjId) (o : SemObject) : Bool :=
  let v := target a.objects k
  match o, u.get? v with
  | .defn x, some (.defn y) =>
    decide (x.ty = y.ty) &&
      match observation s a.fuel k, observation u a.fuel v with
      | some l, some r => decide (l = r)
      | none, none => LiveLink.checkContext s u k [] []
      | _, _ => false
  | .defn _, none => true -- only with the exact approved removal in changes
  | .value _, some (.value _) => true
  | _, some z => decide (o = z)
  | _, _ => false

/-- Graph replay starts at inventory rows. A file with no rows must not
vanish before replay, even if its path and the import pin stay the same.
Compare the complete source object, including bytes, at its canonical key. -/
private def filesBound (t : Graph.Table) : Bool :=
  t.files.toList.all fun (path, src) =>
    decide (src.path = path ∧
      t.snapshot.get? (sourceId src.repo src.mode src.gitBlob path) = some (.source src))

private def replaySide (t : Graph.Table) (fuel : Nat) (proofs : Proofs t) : Bool :=
  let s := t.snapshot
  let verdict := Graph.batch t proofs
  !s.entries.isEmpty && (Check.checkSnapshot s).toOption.isSome && (Check.wfSnapshot s).isEmpty &&
  decide (proofs.map Prod.fst = t.inventory.map Prod.fst) && filesBound t &&
  t.inventory.all (fun e => verdict e.2.owner) &&
  s.entries.all fun (k, o) => !k.isEmpty &&
    o.deps.all (fun d => (s.get? d).isSome) && replayObject t fuel k o

/-- A value can contain proof receipts and references invisible to
`SemObject.deps`. Only a verifier-owned reader or writer interprets it.
Require its own role, even for an addition or one endpoint of a rekey.
`replaySide` checks the witnesses at those exact keys on both sides. -/
private def valueCovered (roles : Inventory) (k : ObjId) : Option SemObject → Bool
  | some (.value _) => roles.any fun (_, r) =>
      r.objectId == k && decide (r.kind = .semantics ∨ r.kind = .reconstruction)
  | _ => true

private def approved (edits : List (SourceDecl × SourceDecl))
    (a : Approval) (old new : Graph.Table) : Bool :=
  let s := old.snapshot
  let u := new.snapshot
  let changes := (changedIds s u).map fun k => Change.mk k (s.get? k) (u.get? k)
  let originalRoles := old.inventory
  let candidateRoles := new.inventory
  a.trust.present && decide (old.pins = a.trust) &&
    decide (a.trust.snapshotRoot = (Hash.snapshotId s).hex) &&
    decide (new.pins = {a.trust with snapshotRoot := (Hash.snapshotId u).hex}) &&
    !changes.isEmpty && decide (a.changes = changes) && movesOk edits a old new &&
    changes.all (fun c => valueCovered originalRoles c.key c.original &&
      valueCovered candidateRoles c.key c.candidate) &&
    s.entries.all fun (k, o) => preserved a s u k o ||
      (u.get? (target a.objects k)).any (sourceEdit edits o)

/-- Replay under each verifier-supplied table separately. Equal trust pins
and role descriptions do not establish equality of the interpretation
functions. Use `checkWithModels` to require that additional guarantee.
No transaction verdict or submitted trust policy is read. -/
def check (a : Approval) (old new : Graph.Table) (ledger : Ledger)
    (before : Proofs old) (after : Proofs new) : Bool :=
  decide (ledger = derive a old new) && approved [] a old new &&
    replaySide old a.fuel before && replaySide new a.fuel after

private def sourcesOk (a : Approval) (src : SourceApproval) (old new : Graph.Table) : Bool :=
  let paths := src.pinned.map SourceDecl.path ++ src.edits.map (·.1.path)
  !src.edits.isEmpty && decide paths.Nodup &&
    old.files.toList.all (fun e => decide (e.1 ∈ paths)) &&
    new.files.toList.all (fun e => decide (e.1 ∈ paths)) &&
    src.pinned.all (fun s => decide (old.files.get? s.path = some s ∧
      new.files.get? s.path = some s)) &&
    src.edits.all fun (s, t) => decide (
      old.files.get? s.path = some s ∧ new.files.get? s.path = some t ∧
      s.path = t.path ∧ s.repo = t.repo ∧ s.mode = t.mode ∧ s.bytes ≠ t.bytes ∧
      sourceKey s ≠ sourceKey t ∧ a.objects.lookup (sourceKey s) = some (sourceKey t))

/-- The original verifier-owned model must be used again at the approved
role key. This equality includes the actual reader function, writer grammar
and pin, or executable specification. It cannot be checked by comparing
statement text, so the verifier supplies a kernel-checked equality. -/
def SameModels (a : Approval) (old new : Graph.Table) : Prop :=
  ∀ k b, (k, b) ∈ old.rows → ∃ c,
    new.rows.lookup ((a.roles.lookup k).getD k) = some c ∧
    c.subject.role = b.subject.role

/-- Ordinary replay with the verifier's proof of inherited role identity.
Original files remain fixed. The proof is a kernel prerequisite, so a
Boolean result from `check` alone cannot attest to model continuity. -/
def checkWithModels (a : Approval) (old new : Graph.Table)
    (_models : SameModels a old new)
    (ledger : Ledger) (before : Proofs old) (after : Proofs new) : Bool :=
  check a old new ledger before after

/-- Replay an approved change of source content. The exact change set and
the source partition are separate from the submitted ledger. Keys in an
edited pair must move one-to-one. All other moves use strict replay. -/
def checkSourcePairs (a : Approval) (src : SourceApproval) (old new : Graph.Table)
    (_models : SameModels a old new)
    (ledger : Ledger) (before : Proofs old) (after : Proofs new) : Bool :=
  decide (ledger = derive a old new) && sourcesOk a src old new &&
    approved src.edits a old new && replaySide old a.fuel before && replaySide new a.fuel after

/-- In particular, all propositions are true in the program on their own
side. Every role in the external inventory has a proof for its closure. -/
structure Replayed (t : Graph.Table) (proofs : Proofs t) (fuel : Nat) (rows : Side) : Prop where
  objects : ∀ k o, t.snapshot.get? k = some o → ∃ peers, ⟨k, o, peers⟩ ∈ rows.objects
  files : ∀ path src, t.files.get? path = some src →
    src.path = path ∧
    t.snapshot.get? (sourceId src.repo src.mode src.gitBlob path) = some (.source src) ∧
    ∃ e ∈ t.inventory, e.2.owner = path ∧ e.2.kind = .reconstruction
  claims : ∀ k p, t.snapshot.get? k = some (.prop p) →
    p.stmt.denote t.snapshot.toProgram []
  machines : ∀ k m, t.snapshot.get? k = some (.machine m) →
    ∃ v, initState t.snapshot.toProgram m fuel = some v ∧
      ∀ (σ : Type) (host : Handler σ) (hs : σ) (requests : List TransReq),
        ∀ s ∈ statesFrom t.snapshot.toProgram m fuel host (hs, v) requests,
          m.InvOk t.snapshot.toProgram fuel s
  roles : ∀ k o, (k, o) ∈ t.inventory → ∀ d, Required t.inventory o.owner d →
    Graph.Covered t o.owner proofs d

private theorem replayed {t : Graph.Table} {proofs : Proofs t} {fuel : Nat}
    (other : Snapshot) (moves : Relation) (changed : List ObjId)
    (h : replaySide t fuel proofs = true) : Replayed t proofs fuel (side t other moves changed) := by
  simp only [replaySide, Bool.and_eq_true, List.all_eq_true] at h
  constructor
  · intro k o hk
    exact ⟨peers other moves k, List.mem_map.mpr ⟨(k, o), Snapshot.mem_of_get? hk, rfl⟩⟩
  · intro path src file
    rw [OMap.get?_eq_lookup, lookup_eq_some_iff_mem t.files.sorted] at file
    have bound := h.1.1.2
    simp only [filesBound, List.all_eq_true, decide_eq_true_eq] at bound
    obtain ⟨same, live⟩ := bound (path, src) file
    change src.path = path at same
    have row := h.2 (_, .source src) (Snapshot.mem_of_get? live)
    simp only [replayObject, Bool.and_eq_true, List.any_eq_true, beq_iff_eq,
      decide_eq_true_eq] at row
    exact ⟨same, live, by simpa only [same] using row.2.2⟩
  · intro k p hk
    have row := h.2 (k, .prop p) (Snapshot.mem_of_get? hk)
    simp only [replayObject, Bool.and_eq_true, decided, decide_eq_true_eq] at row
    exact checkDecide_sound row.2.2
  · intro k m hk
    have row := h.2 (k, .machine m) (Snapshot.mem_of_get? hk)
    cases init : initState t.snapshot.toProgram m fuel with
    | none => simp [replayObject, init] at row
    | some v =>
      simp only [replayObject, init, Option.any, Bool.and_eq_true, List.all_eq_true] at row
      exact ⟨v, rfl, fun _ host hs =>
        reachable_from_init _ _ _ host hs v init (fun inv hi => (row.2.2 inv hi).2)⟩
  · intro k o mem
    exact (Graph.score_sound (t := t) (certs := proofs) (path := o.owner)
      (h.1.2 (k, o) mem)).2.2.2.2.2.2

theorem check_sound {a : Approval} {old new : Graph.Table} {ledger : Ledger}
    {before : Proofs old} {after : Proofs new}
    (ok : check a old new ledger before after = true) :
    ledger = derive a old new ∧ Replayed old before a.fuel ledger.original ∧
      Replayed new after a.fuel ledger.candidate := by
  simp only [check, Bool.and_eq_true, decide_eq_true_eq] at ok
  rw [ok.1.1.1]
  exact ⟨rfl, replayed _ _ _ ok.1.2, replayed _ _ _ ok.2⟩

theorem check_edges {a : Approval} {old new : Graph.Table} {ledger : Ledger}
    {before : Proofs old} {after : Proofs new}
    (ok : check a old new ledger before after = true) :
    EdgeContinuity a old new := by
  simp only [check, approved, Bool.and_eq_true] at ok
  exact edges_of_moves ok.1.1.2.1.1.2

/-- The verifier's model equality accompanies the independently replayed
ledger and the continuity of all inherited dependencies. -/
theorem checkWithModels_sound {a : Approval} {old new : Graph.Table}
    {models : SameModels a old new} {ledger : Ledger}
    {before : Proofs old} {after : Proofs new}
    (ok : checkWithModels a old new models ledger before after = true) :
    SameModels a old new ∧ EdgeContinuity a old new ∧ ledger = derive a old new ∧
      Replayed old before a.fuel ledger.original ∧ Replayed new after a.fuel ledger.candidate :=
  ⟨models, check_edges ok, check_sound ok⟩

/-- Exact intent and the complete source partition, in addition to ordinary
two-sided replay. `original.files` and `candidate.files` put each of these
declarations at its canonical snapshot key and require a writer at its owner.
Their `roles` fields cover the full witnessed closure at that owner. -/
structure SourceReplay (a : Approval) (src : SourceApproval) (old new : Graph.Table)
    (ledger : Ledger) (before : Proofs old) (after : Proofs new) : Prop where
  exactLedger : ledger = derive a old new
  models : SameModels a old new
  edges : EdgeContinuity a old new
  original : Replayed old before a.fuel ledger.original
  candidate : Replayed new after a.fuel ledger.candidate
  trust : old.pins = a.trust ∧ new.pins = {a.trust with snapshotRoot := (Hash.snapshotId new.snapshot).hex}
  intent : a.changes = (changedIds old.snapshot new.snapshot).map fun k =>
    Change.mk k (old.snapshot.get? k) (new.snapshot.get? k)
  distinct : (src.pinned.map SourceDecl.path ++ src.edits.map (·.1.path)).Nodup
  complete : ∀ e ∈ old.files.toList ++ new.files.toList,
    e.1 ∈ src.pinned.map SourceDecl.path ++ src.edits.map (·.1.path)
  pinned : ∀ s ∈ src.pinned, old.files.get? s.path = some s ∧ new.files.get? s.path = some s
  edited : ∀ s t, (s, t) ∈ src.edits →
    old.files.get? s.path = some s ∧ new.files.get? s.path = some t ∧
    s.path = t.path ∧ s.repo = t.repo ∧ s.mode = t.mode ∧ s.bytes ≠ t.bytes ∧
    sourceKey s ≠ sourceKey t ∧ a.objects.lookup (sourceKey s) = some (sourceKey t)
  inherited : ∀ k o, (k, o) ∈ old.inventory → ∃ r,
    new.inventory.lookup ((a.roles.lookup k).getD k) = some r ∧
    r.kind = o.kind ∧ r.owner = o.owner ∧ r.statement = o.statement ∧
    r.objectId = (a.objects.lookup o.objectId).getD o.objectId
  evidence : ∀ k ev, old.snapshot.get? k = some (.evidence ev) →
    new.snapshot.get? ((a.objects.lookup k).getD k) = some (.evidence ev)

theorem checkSourcePairs_sound {a : Approval} {src : SourceApproval}
    {old new : Graph.Table} {models : SameModels a old new}
    {ledger : Ledger} {before : Proofs old} {after : Proofs new}
    (ok : checkSourcePairs a src old new models ledger before after = true) :
    SourceReplay a src old new ledger before after := by
  simp only [checkSourcePairs, Bool.and_eq_true, decide_eq_true_eq] at ok
  obtain ⟨⟨⟨⟨rfl, files⟩, auth⟩, left⟩, right⟩ := ok
  simp only [approved, sourcesOk, Bool.and_eq_true, decide_eq_true_eq,
    List.all_eq_true] at auth files
  obtain ⟨⟨⟨⟨⟨pin, _⟩, intent⟩, moves⟩, _⟩, kept⟩ := auth
  obtain ⟨⟨⟨⟨⟨_, distinct⟩, oldPaths⟩, newPaths⟩, fixed⟩, edits⟩ := files
  refine ⟨rfl, models, edges_of_moves moves, replayed _ _ _ left, replayed _ _ _ right, ?_, intent,
    distinct, ?_, fixed,
    fun s t => edits (s, t), ?_, ?_⟩
  · exact ⟨pin.1.1.2, pin.2⟩
  · intro e mem
    exact (List.mem_append.mp mem).elim (oldPaths e) (newPaths e)
  · intro k o mem
    simp only [movesOk, Bool.and_eq_true, List.all_eq_true] at moves
    have role := moves.2 (k, o) mem
    cases dest : new.inventory.lookup ((a.roles.lookup k).getD k) with
    | none => simp [target, dest] at role
    | some r =>
      refine ⟨r, rfl, ?_⟩
      simp [target, dest] at role
      exact of_decide_eq_true role
  · intro k ev live
    have h := kept (k, .evidence ev) (Snapshot.mem_of_get? live)
    cases dest : new.snapshot.get? ((a.objects.lookup k).getD k) with
    | none => simp [preserved, target, dest] at h
    | some obj =>
      simp [preserved, target, dest, sourceEdit] at h
      exact congrArg some h.symm

private theorem kept {a : Approval} {old new : Graph.Table} {ledger : Ledger}
    {before : Proofs old} {after : Proofs new}
    (ok : check a old new ledger before after = true)
    {key : ObjId} {obj : SemObject} (live : old.snapshot.get? key = some obj) :
    preserved a old.snapshot new.snapshot key obj = true := by
  simp only [check, approved, Bool.and_eq_true, List.all_eq_true] at ok
  have h := ok.1.1.2.2 (key, obj) (Snapshot.mem_of_get? live)
  cases dest : new.snapshot.get? (target a.objects key) <;> simpa [dest, sourceEdit] using h

/-- Every original evidence identity survives at its approved destination.
Another proof of the same statement cannot discharge this requirement. -/
theorem check_evidence {a : Approval} {old new : Graph.Table} {ledger : Ledger}
    {before : Proofs old} {after : Proofs new}
    (ok : check a old new ledger before after = true)
    {key : ObjId} {ev : EvidenceDecl} (live : old.snapshot.get? key = some (.evidence ev)) :
    new.snapshot.get? ((a.objects.lookup key).getD key) = some (.evidence ev) := by
  have keep := kept ok live
  unfold preserved target at keep
  cases dest : new.snapshot.get? ((a.objects.lookup key).getD key) with
  | none => simp [dest] at keep
  | some obj =>
    simp only [dest, decide_eq_true_eq] at keep
    exact congrArg some keep.symm

/-- A pinned source cannot be removed or rebound to different bytes under
the same path. This compares the source itself, without a hash assumption. -/
theorem check_file {a : Approval} {old new : Graph.Table} {ledger : Ledger}
    {before : Proofs old} {after : Proofs new}
    (ok : check a old new ledger before after = true)
    {path : String} {src : SourceDecl} (file : old.files.get? path = some src) :
    new.files.get? path = some src := by
  obtain ⟨same, live, _⟩ := (check_sound ok).2.1.files path src file
  have keep := kept ok live
  unfold preserved at keep
  let key := target a.objects (sourceId src.repo src.mode src.gitBlob path)
  have next : new.snapshot.get? key = some (.source src) := by
    cases dest : new.snapshot.get? key with
    | none => simp [key] at dest; simp [dest] at keep
    | some obj =>
      unfold key at dest
      simp only [dest, decide_eq_true_eq] at keep
      exact congrArg some keep.symm
  simp only [check, replaySide, Bool.and_eq_true, List.all_eq_true] at ok
  have row := ok.2.2 (key, .source src) (Snapshot.mem_of_get? next)
  simp only [replayObject, Bool.and_eq_true, decide_eq_true_eq, same] at row
  exact row.2.1.2

/-- Any live caller reaching a changed identity is marked on this side,
along with every helper reachable from that caller, including cycles. -/
private theorem impact (t : Graph.Table) (other : Snapshot) (moves : Relation)
    {changed : List ObjId} {caller key helper : ObjId}
    (live : caller ∈ t.snapshot.keys) (edited : key ∈ changed)
    (uses : Reach t.snapshot caller key) (needs : Reach t.snapshot caller helper) :
    caller ∈ (side t other moves changed).callers ∧
      helper ∈ (side t other moves changed).closure := by
  have h := t.snapshot.affected_complete changed live edited uses
  exact ⟨h, t.snapshot.closure_complete _ h needs⟩

theorem check_impact {a : Approval} {old new : Graph.Table} {ledger : Ledger}
    {before : Proofs old} {after : Proofs new}
    (ok : check a old new ledger before after = true)
    {caller key helper : ObjId} (edited : old.snapshot.get? key ≠ new.snapshot.get? key) :
    (caller ∈ old.snapshot.keys → Reach old.snapshot caller key → Reach old.snapshot caller helper →
      caller ∈ ledger.original.callers ∧ helper ∈ ledger.original.closure) ∧
    (caller ∈ new.snapshot.keys → Reach new.snapshot caller key → Reach new.snapshot caller helper →
      caller ∈ ledger.candidate.callers ∧ helper ∈ ledger.candidate.closure) := by
  rw [(check_sound ok).1]
  exact ⟨fun h => impact old _ _ h (mem_changedIds.mpr edited),
         fun h => impact new _ _ h (mem_changedIds.mpr edited)⟩

end Noema.Ingest.PairedLedger
