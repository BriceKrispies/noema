import Noema.Graph.Hash

/-!
# Formal file coverage (WG-7156)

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

end Noema.Ingest.FormalCoverage
