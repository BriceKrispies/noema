import Noema.Graph.DataEval
import Noema.Ingest.CallSemantics
import Noema.Layer1.Model
import Noema.Semantics.Equiv

/-!
# Formal file coverage (WG-7156)

Use `score` for formal credit. The generic `formalFile` below proves only
closure relative to a supplied checker. It cannot select the meaning of a file.

The verifier owns the inventory, the live snapshot, the expected pins and the
meaning of each obligation. Only the certificates are untrusted input. The
inventory must come from independent enumeration of the source, compiler and
build graph. This theorem does not establish the fidelity of an enumerator.

Certificates can cover a subset of the inventory. The subset must contain
every obligation of the scored file and be closed under the inventory's live
edges. This works for cycles without treating a back edge as proof. Every
vertex still needs its own replay. Open items have no certificate.
-/
namespace Noema.Ingest.FormalCoverage

/-- Identities of the trusted replay inputs. Even an empty assumption list
has an explicit identity. The shell authenticates these inputs independently. -/
structure Pins where
  snapshotRoot : String
  tools : String
  imports : String
  environment : String
  target : String
  observers : String
  models : String
  checker : String
  assumptions : String
  deriving DecidableEq

def Pins.present (p : Pins) : Bool :=
  [p.snapshotRoot, p.tools, p.imports, p.environment, p.target, p.observers,
    p.models, p.checker, p.assumptions].all fun s => !s.isEmpty

inductive Kind where
  | reconstruction | source | allInputs | semantics | effect | foreignSymbol
  | buildDependency | unsupported
  deriving DecidableEq

/-- An independently named claim about a particular object. Dependencies
are obligation keys, including any cross-file or cross-language obligations. -/
structure Obligation where
  owner : String
  kind : Kind
  statement : String
  objectId : ObjId
  deps : List String
  deriving DecidableEq

abbrev Inventory := List (String × Obligation)

structure Certificate (α : Type) where
  pins : Pins
  obligation : Obligation
  stored : SemObject
  payload : α

abbrev Certificates (α : Type) := List (String × Certificate α)

/-- Fix the semantic claim independently of the submitted proof. In
particular an all-input claim must quantify over the intended input domain. -/
abbrev Meaning := Pins → Snapshot → String → Obligation → Prop

/-- A checker must establish that replay proves the specified claim for
the exact live object. An RPC success bit supplies no such implication. -/
structure Checker (α : Type) (holds : Meaning) where
  replay : Pins → Snapshot → String → Obligation → SemObject → α → Bool
  sound : ∀ p s k o obj w, s.get? o.objectId = some obj →
    replay p s k o obj w = true → holds p s k o

/-- Specification of the required closure, independent of the certificates.
A missing dependency is still required, even if it has no inventory entry. -/
inductive Required (items : Inventory) (path : String) : String → Prop where
  | root {k o} : (k, o) ∈ items → o.owner = path → Required items path k
  | edge {k o d} : Required items path k → (k, o) ∈ items →
      d ∈ o.deps → Required items path d

variable {α : Type} {holds : Meaning}

private def validItem (index : OMap Obligation) (k : String) (o : Obligation) : Bool :=
  !k.isEmpty && !o.owner.isEmpty && !o.statement.isEmpty && !o.objectId.isEmpty &&
  decide o.deps.Nodup && o.deps.all fun d => (index.get? d).isSome

private def checkOne (checker : Checker α holds) (p : Pins) (s : Snapshot)
    (index : OMap Obligation) (proofs : OMap (Certificate α))
    (k : String) (c : Certificate α) : Bool :=
  decide (c.pins = p) &&
  decide (index.get? k = some c.obligation) &&
  decide (c.obligation.kind ≠ .unsupported) &&
  decide (s.get? c.obligation.objectId = some c.stored) &&
  c.obligation.deps.all (fun d => (proofs.get? d).isSome) &&
  checker.replay p s k c.obligation c.stored c.payload

/-- Reuse one snapshot check and one set of replays across all paths. -/
structure Report where
  private mk ::
  verdict : String → Bool

/-- Strict key order prevents either table from shadowing an earlier entry
when indexed. A file needs both exact reconstruction and a semantic claim.
Every other obligation owned by the file is also mandatory. -/
def checkBatch (checker : Checker α holds) (p : Pins) (s : Snapshot)
    (items : Inventory) (certs : Certificates α) : Report :=
  let index := OMap.ofList items
  let proofs := OMap.ofList certs
  let valid := p.present && decide (p.snapshotRoot = (Hash.snapshotId s).hex) &&
    decide (SortedL items) && decide (SortedL certs) &&
    items.all (fun e => validItem index e.1 e.2) &&
    certs.all (fun e => checkOne checker p s index proofs e.1 e.2)
  ⟨fun path =>
    valid &&
    items.any (fun e => decide (e.2.owner = path ∧ e.2.kind = .reconstruction)) &&
    items.any (fun e => decide (e.2.owner = path ∧
      (e.2.kind = .semantics ∨ e.2.kind = .allInputs))) &&
    items.all (fun e => decide (e.2.owner = path → (proofs.get? e.1).isSome = true))⟩

/-- The file verdict from the shared batch. -/
def formalFile (checker : Checker α holds) (p : Pins) (s : Snapshot)
    (items : Inventory) (path : String) (certs : Certificates α) : Bool :=
  (checkBatch checker p s items certs).verdict path

/-- What a positive verdict establishes for a single reachable key. -/
structure Verified (checker : Checker α holds) (p : Pins) (s : Snapshot)
    (items : Inventory) (certs : Certificates α) (k : String) (c : Certificate α) : Prop where
  submitted : (k, c) ∈ certs
  current : c.pins = p
  identified : (k, c.obligation) ∈ items
  supported : c.obligation.kind ≠ .unsupported
  live : s.get? c.obligation.objectId = some c.stored
  replayed : checker.replay p s k c.obligation c.stored c.payload = true
  proven : holds p s k c.obligation

private theorem indexed {β : Type} {xs : List (String × β)} (sorted : SortedL xs)
    {k : String} {v : β} : (OMap.ofList xs).get? k = some v ↔ (k, v) ∈ xs := by
  rw [OMap.get?_eq_lookup, OMap.toList_ofList sorted, lookup_eq_some_iff_mem sorted]

/-- A passing verdict has nonempty roots and a replayed proof of the
independently specified meaning of every required key, at any depth. -/
theorem formalFile_sound {checker : Checker α holds} {p : Pins} {s : Snapshot}
    {items : Inventory} {path : String} {certs : Certificates α}
    (ok : formalFile checker p s items path certs = true) :
    p.present = true ∧ p.snapshotRoot = (Hash.snapshotId s).hex ∧
    SortedL items ∧ SortedL certs ∧
    (∃ e ∈ items, e.2.owner = path ∧ e.2.kind = .reconstruction) ∧
    (∃ e ∈ items, e.2.owner = path ∧ (e.2.kind = .semantics ∨ e.2.kind = .allInputs)) ∧
    ∀ k, Required items path k → ∃ c, Verified checker p s items certs k c := by
  simp only [formalFile, checkBatch, Bool.and_eq_true, decide_eq_true_eq, List.any_eq_true,
    List.all_eq_true] at ok
  obtain ⟨⟨⟨valid, write⟩, meaning⟩, roots⟩ := ok
  obtain ⟨⟨⟨⟨⟨present, pinned⟩, ordered⟩, distinct⟩, _⟩, checked⟩ := valid
  refine ⟨present, pinned, ordered, distinct, write, meaning, ?_⟩
  intro k required
  simp only [checkOne, Bool.and_eq_true, decide_eq_true_eq, List.all_eq_true] at checked
  have found : ((OMap.ofList certs).get? k).isSome = true := by
    induction required with
    | root mem owner => exact roots _ mem owner
    | @edge parent o d _ mem dep ih =>
      obtain ⟨c, lookup⟩ := Option.isSome_iff_exists.mp ih
      obtain ⟨⟨⟨⟨⟨_, row⟩, _⟩, _⟩, closed⟩, _⟩ := checked _ ((indexed distinct).mp lookup)
      have same := Option.some.inj (row.symm.trans ((indexed ordered).mpr mem))
      exact closed d (same.symm ▸ dep)
  obtain ⟨c, lookup⟩ := Option.isSome_iff_exists.mp found
  have submitted := (indexed distinct).mp lookup
  obtain ⟨⟨⟨⟨⟨pin, row⟩, supported⟩, live⟩, _⟩, replay⟩ := checked _ submitted
  exact ⟨c, submitted, pin, (indexed ordered).mp row, supported, live, replay,
    checker.sound _ _ _ _ _ _ live replay⟩

/-! ## Scoring against an independent source and role inventory

The table is keyed by logical object identity. A statement and its class are
derived from the trusted row, never from the certificate. An object with no
supported role or no independent source interpretation must remain open.
The supported executable fragment consists of fully applied, pure, monomorphic,
total calls with first-order arguments and results.
-/

structure FunctionSpec where
  Input : Type
  Output : Type
  exampleInput : Input
  domains : List Ty
  codomain : Ty
  arguments : Input → List Value
  result : Output → Value
  source : SourceDecl → Input → Output
  translation : DefDecl

/-- The signature must be saturated. Stopping at a closure would prove only
that the machine constructs a function. Recursive checks also exclude
callbacks hidden in constructors and arrays on either side of the call. -/
structure AllInputs (s : Snapshot) (key : ObjId) (src : SourceDecl) (f : FunctionSpec) : Prop where
  monomorphic : f.translation.params = 0
  signature : f.translation.ty = f.domains.foldr (fun t u => .arrow t [] u) f.codomain
  saturated : ∀ dom eff cod, f.codomain ≠ .arrow dom eff cod
  noCallbacks : ∀ dom eff cod, Ty.arrow dom eff cod ∉ f.domains
  argumentData : ∀ x, ∀ v ∈ f.arguments x, v.observe.firstOrder = true
  resultData : ∀ y, (f.result y).observe.firstOrder = true
  inputs : Function.Injective f.arguments
  outputs : Function.Injective f.result
  wellTyped : ∀ x, ValsTy s.toProgram (f.arguments x) f.domains
  exhaustive : ∀ args, ValsTy s.toProgram args f.domains → ∃ x, f.arguments x = args
  resultTyped : ∀ y, ValTy s.toProgram (f.result y) f.codomain
  agrees : ∀ x, ∃ fuel, (run s.toProgram fuel (callConfig key (f.arguments x))).1 =
    .value (f.result (f.source src x))

inductive Role where
  | writer (grammar pin : String)
  | data (read : SourceDecl → Option ValueDecl)
  | schema (decl : TypeDecl)
  | executable (spec : FunctionSpec)
  | unsupported

structure Subject where
  owner : String
  statement : String
  role : Role
  /-- Additional source, item, region and build dependencies. -/
  deps : List ObjId

structure Reference where
  pins : Pins
  snapshot : Snapshot
  files : OMap SourceDecl
  subjects : List (ObjId × Subject)

def Role.kind : Role → Kind
  | .writer .. => .reconstruction
  | .data .. => .semantics
  | .schema .. => .source
  | .executable .. => .allInputs
  | .unsupported => .unsupported

def Reference.obligation (a : Reference) (k : ObjId) (r : Subject) : Obligation :=
  let live := ((a.snapshot.get? k).map SemObject.deps).getD []
  -- Repeated calls produce repeated live references. Preserve duplicates
  -- in the independent list so the inventory check can reject them.
  let extra := live.eraseDups.filter fun d => !r.deps.contains d
  ⟨r.owner, r.role.kind, r.statement, k, r.deps ++ extra⟩

def Reference.inventory (a : Reference) : Inventory :=
  a.subjects.map fun e => (e.1, a.obligation e.1 e.2)

private def fileValue (s : Snapshot) (allowed : List ObjId) (k : ObjId) : Option DataVal := do
  guard (k ∈ allowed)
  let .value v ← s.get? k | none
  return v.val

/-- A writer can read only objects listed as required dependencies. It must
print the whole file from a syntax model owned by the designated Git source. -/
def Reconstructs (s : Snapshot) (key : ObjId) (deps : List ObjId) (src : SourceDecl)
    (grammar pin : String) (obj : SemObject) : Prop :=
  key = Layer1.fileId src.repo src.path ∧ grammar ≠ "" ∧ pin ≠ "" ∧
  ∃ v info, obj = .value ⟨.adt Layer1.tFile [], v⟩ ∧ Layer1.fileInfo? v = some info ∧
    info.head.grammar = grammar ∧ info.head.pin = pin ∧ info.head.base = 0 ∧
    info.head.length = src.bytes.length ∧
    info.head.source = sourceId src.repo src.mode src.gitBlob src.path ∧
    Layer1.printFile (fileValue s deps) v = .ok ⟨src.bytes.toArray⟩

/-- The scoring relation has no caller-supplied predicate or success flag. -/
def Accurate (a : Reference) (key : ObjId) (r : Subject) : Prop :=
  ∃ src obj, a.files.get? r.owner = some src ∧ src.path = r.owner ∧
    Layer1.sourceObject src.repo src.mode src.path ⟨src.bytes.toArray⟩ = .source src ∧
    a.snapshot.get? (sourceId src.repo src.mode src.gitBlob src.path) = some (.source src) ∧
    a.snapshot.get? key = some obj ∧
    match r.role with
    | .writer grammar pin => Reconstructs a.snapshot key r.deps src grammar pin obj
    | .data read => ∃ v, read src = some v ∧ obj = .value v ∧
        DataVal.check a.snapshot.toProgram v.ty v.val = true
    | .schema decl => obj = .type decl
    | .executable f => obj = .defn f.translation ∧ AllInputs a.snapshot key src f
    | .unsupported => False

/-- Only a kernel-checked term at this exact reference can supply a witness.
The payload cannot be constructed by decoding a verdict from the store. -/
structure Witness (a : Reference) where
  key : ObjId
  present : ∃ r, (key, r) ∈ a.subjects
  checked : ∀ r, (key, r) ∈ a.subjects → Accurate a key r

def replayWitness (a : Reference) : Checker (Witness a)
    (fun _ _ k _ => ∀ r, (k, r) ∈ a.subjects → Accurate a k r) where
  replay := fun _ _ k _ _ w => decide (k = w.key)
  sound := by
    intro _ _ k _ _ w _ same
    exact (of_decide_eq_true same : k = w.key).symm ▸ w.checked

/-- The public scoring entry point fixes both the required graph and the
meaning of each row before accepting any proof-carrying certificates. -/
def score (a : Reference) (path : String) (certs : Certificates (Witness a)) : Bool :=
  formalFile (replayWitness a) a.pins a.snapshot a.inventory path certs

private theorem in_inventory {a : Reference} {k : ObjId} {r : Subject}
    (mem : (k, r) ∈ a.subjects) : (k, a.obligation k r) ∈ a.inventory :=
  List.mem_map.mpr ⟨(k, r), mem, rfl⟩

/-- Every reachable subject has checked evidence at the pinned reference.
Every live object edge leads to another required subject, even when the
independent table supplied no additional edge for it. -/
theorem score_sound {a : Reference} {path : String} {certs : Certificates (Witness a)}
    (ok : score a path certs = true) :
    (∃ e ∈ a.inventory, e.2.owner = path ∧ e.2.kind = .reconstruction) ∧
    (∃ e ∈ a.inventory, e.2.owner = path ∧ (e.2.kind = .semantics ∨ e.2.kind = .allInputs)) ∧
    ∀ k, Required a.inventory path k →
      (∃ c, Verified (replayWitness a) a.pins a.snapshot a.inventory certs k c) ∧
      (∀ r, (k, r) ∈ a.subjects → Accurate a k r) ∧
      (∀ obj, a.snapshot.get? k = some obj → ∀ d ∈ obj.deps, Required a.inventory path d) := by
  obtain ⟨_, _, _, _, write, meaning, proof⟩ := formalFile_sound ok
  refine ⟨write, meaning, ?_⟩
  intro k needed
  obtain ⟨c, checked⟩ := proof k needed
  refine ⟨⟨c, checked⟩, checked.proven, ?_⟩
  intro obj live d dep
  obtain ⟨⟨key, r⟩, mem, eq⟩ := List.mem_map.mp checked.identified
  have same : key = k := congrArg Prod.fst eq
  subst key
  apply Required.edge needed (in_inventory mem)
  by_cases declared : d ∈ r.deps <;> simp [Reference.obligation, live, dep, declared]

/-- Lift to the authoritative enumeration. Completeness is an explicit
external premise, never inferred from a catalog's own list of successes. -/
theorem score_covers {a : Reference} {path : String} {certs : Certificates (Witness a)}
    (authoritative : ObjId → Subject → Prop)
    (complete : ∀ k r, authoritative k r → (k, r) ∈ a.subjects)
    (ok : score a path certs = true) :
    ∀ k r, authoritative k r → r.owner = path → Accurate a k r := by
  intro k r required owner
  have mem := complete k r required
  exact ((score_sound ok).2.2 k (.root (in_inventory mem) owner)).2.1 r mem

/-- A data or writer proof cannot stand in for an executable. Even the
argument types of the actual stored call have an explicit inhabitant. -/
theorem score_executable {a : Reference} {path : String} {certs : Certificates (Witness a)}
    {k : ObjId} {r : Subject} {f : FunctionSpec}
    (ok : score a path certs = true) (mem : (k, r) ∈ a.subjects) (owner : r.owner = path)
    (role : r.role = .executable f) :
    (k, a.obligation k r) ∈ a.inventory ∧ (a.obligation k r).kind = .allInputs ∧
    a.snapshot.get? k = some (.defn f.translation) ∧
    (∃ args, ValsTy a.snapshot.toProgram args f.domains) ∧
    ∃ src, a.files.get? path = some src ∧ AllInputs a.snapshot k src f := by
  have proof := ((score_sound ok).2.2 k (.root (in_inventory mem) owner)).2.1 r mem
  obtain ⟨src, obj, file, _, _, _, live, actual⟩ := proof
  rw [role] at actual
  obtain ⟨object, all⟩ := actual
  rw [owner] at file
  exact ⟨in_inventory mem, by simp [Reference.obligation, role, Role.kind],
    live.trans (congrArg some object), ⟨_, all.wellTyped f.exampleInput⟩, src, file, all⟩

end Noema.Ingest.FormalCoverage
