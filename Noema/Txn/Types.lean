import Noema.Txn.Op
import Noema.Graph.Deps
import Noema.Graph.Hash
import Noema.Authority.Host
import Noema.Primitive.Admit
/-!
# Transactions: data types

The vocabulary shared by revisions (`Noema.Rev.Store`), the commit pipeline
(`Noema.Txn.Pipeline`) and merging (`Noema.Merge.ThreeWay`): commit policies
and roles, transactions, the structured reports of each lifecycle stage, the
pluggable evidence `Verifier`, rejections and proposals.

Evidence checking is a *parameter* (`Verifier`): the pipeline never decides
that a proposition holds by itself, it records what the verifier answers and
caps that answer by the strength of the submitted evidence (`clamp`).
-/
namespace Noema

/-- Revision identities: assigned sequentially by the store. -/
abbrev RevId := Nat

/-! ## Commit policy -/

/-- The trusted namespaces: no role can write objects whose identity starts
with `noema.` or `host.` through a transaction. -/
def trustedNs (id : ObjId) : Bool := id.startsWith "noema." || id.startsWith "host."

/-- A committer role: the identity prefixes (namespaces) it may write and the
host operations it may newly make reachable. -/
structure Role where
  name : String
  prefixes : List String
  hostOps : List EffId := []
  deriving Repr, DecidableEq, Inhabited

/-- Who may commit what, and what verification a commit needs. -/
structure CommitPolicy where
  roles : List Role
  /-- When true, an `unresolved` protected contract rejects the commit. -/
  requireProofs : Bool := true
  /-- Statuses accepted for protected contracts (`disproven` never is). -/
  accepted : List VStatus := [.proven]
  /-- Human approval required before a transaction can land. -/
  requireApproval : Bool := false
  minApprovals : Nat := 1
  /-- Statuses of agreement evidence accepted for a `primitive` object's fast path at commit
  (`Noema.Primitive.admission`).  A backend uses a fast path only under its own, separate
  operator policy (`Noema.Primitive.Policy`). -/
  primAccept : List VStatus := [.proven, .boundedVerified]
  /-- Primitives whose `proven` agreement proof the shell's checker accepted for the request
  being handled.  Set by the shell per request; empty otherwise, so a `proven` claim cannot
  be admitted by the pure core alone. -/
  primAttested : List (ObjId × PrimitiveDecl) := []
  deriving Repr, Inhabited

def CommitPolicy.role? (P : CommitPolicy) (name : String) : Option Role :=
  P.roles.find? (·.name == name)

/-- `id` is writable by `role`: outside the trusted namespaces and under one
of the role's prefixes. -/
def CommitPolicy.writable (P : CommitPolicy) (role : String) (id : ObjId) : Bool :=
  !trustedNs id && match P.role? role with
    | some r => r.prefixes.any fun p => id.startsWith p
    | none => false

def CommitPolicy.hostAllowed (P : CommitPolicy) (role : String) (op : EffId) : Bool :=
  match P.role? role with
  | some r => r.hostOps.contains op
  | none => false

/-- Status acceptable for a protected contract under the policy. -/
def CommitPolicy.contractOk (P : CommitPolicy) (st : VStatus) : Bool :=
  st != .disproven && (P.accepted.contains st || (st == .unresolved && !P.requireProofs))

def CommitPolicy.approvalsNeeded (P : CommitPolicy) : Nat :=
  if P.requireApproval then max 1 P.minApprovals else 0

theorem trusted_never_writable (P : CommitPolicy) (role : String) {id : ObjId}
    (h : trustedNs id = true) : P.writable role id = false := by
  simp [CommitPolicy.writable, h]

theorem contractOk_not_disproven {P : CommitPolicy} {st : VStatus} (h : P.contractOk st = true) :
    st ≠ .disproven := by
  intro he; subst he; simp [CommitPolicy.contractOk] at h

/-! ## Transactions -/

/-- A transaction against branch `branch`, prepared on revision `base`. -/
structure Txn where
  branch : String
  base : RevId
  /-- Additional parents (a merge commit's other side). -/
  extraParents : List RevId := []
  ops : List Op
  author : String
  /-- The committer's role in the commit policy. -/
  role : String
  message : String := ""
  /-- Logical time supplied by the caller. -/
  time : Nat := 0
  /-- Objects whose behaviour is explicitly allowed to change. -/
  authorizedChanges : List ObjId := []
  protectedContracts : List PropId := []
  requiredProps : List PropId := []
  evidence : List (PropId × Evidence) := []
  /-- Drafts may be previewed and validated but never committed. -/
  draft : Bool := false
  deriving Repr, Inhabited

/-- Identities the transaction writes. -/
def Txn.touched (t : Txn) : List ObjId := (t.ops.map Op.target).eraseDups

/-- Compute the same first-occurrence order as `List.eraseDups` while
indexing the targets already seen in a bulk write. The index is never
enumerated, so its iteration order cannot affect the transaction. -/
def Txn.touchedIdx (t : Txn) : List ObjId := go t.ops {} []
where
  go : List Op → Std.HashSet ObjId → List ObjId → List ObjId
    | [], _, acc => acc.reverse
    | op :: rest, seen, acc =>
      if seen.contains op.target then go rest seen acc
      else go rest (seen.insert op.target) (op.target :: acc)

private theorem touchedIdx_go (ops : List Op) (seen : Std.HashSet ObjId) (acc : List ObjId)
    (h : ∀ id, seen.contains id = true ↔ id ∈ acc) :
    List.eraseDupsBy.loop (· == ·) (ops.map Op.target) acc = Txn.touchedIdx.go ops seen acc := by
  induction ops generalizing seen acc with
  | nil => rfl
  | cons op rest ih =>
    have same : acc.any (op.target == ·) = seen.contains op.target := by
      apply Bool.eq_iff_iff.mpr
      simp [List.any_eq_true, h]
    simp only [List.map_cons, List.eraseDupsBy.loop, Txn.touchedIdx.go, same]
    cases hit : seen.contains op.target with
    | true => exact ih seen acc h
    | false =>
      apply ih
      intro id
      simp [Std.HashSet.contains_insert, h]
      rw [eq_comm (a := op.target) (b := id)]

/-- Compiling touched identities with an index preserves their exact order,
including repeated writes and removals of the same target. -/
@[csimp] theorem Txn.touched_eq_touchedIdx : @Txn.touched = @Txn.touchedIdx := by
  funext t
  exact touchedIdx_go t.ops {} [] (by simp)

theorem Txn.mem_touched {t : Txn} {op : Op} (h : op ∈ t.ops) : op.target ∈ t.touched := by
  simp only [Txn.touched, List.mem_eraseDups, List.mem_map]
  exact ⟨op, h, rfl⟩

/-! ## Stage reports -/

/-- Validation problems. -/
inductive Problem where
  | emptyId
  | removeMissing (id : ObjId)
  | notWF
  | danglingRef (src dst : ObjId)
  | typeErrors (ds : List (ObjId × Check.Diag))
  | requiredMissing (p : PropId)
  deriving Repr

/-- Classification of one touched identity. -/
inductive ChangeClass where
  | added
  | removed
  /-- Rewritten to an object with the same canonical encoding. -/
  | structural
  /-- Notes and evidence: no behaviour. -/
  | annotation
  | behavioural
  deriving Repr, DecidableEq, Inhabited

structure Analysis where
  classes : List (ObjId × ChangeClass)
  /-- Touched identities whose object actually changed. -/
  changed : List ObjId
  affectedOld : List ObjId
  affectedNew : List ObjId
  /-- Host operations referenced after the change but not before. -/
  newHostOps : List EffId
  deriving Repr

inductive ObKind where
  | contract
  | required
  | reverify
  | equivalence (obj : ObjId)
  deriving Repr, DecidableEq, Inhabited

def ObKind.isEquiv : ObKind → Bool
  | .equivalence _ => true
  | _ => false

/-- A proof obligation.  `stmt = none` when it cannot be stated (the object
is gone, or there is no equivalence notion for its kind); it is then
`unresolved`. -/
structure TxnObligation where
  key : PropId
  kind : ObKind
  stmt : Option PropExpr
  deriving Repr, DecidableEq, Inhabited

structure Verified where
  ob : TxnObligation
  status : VStatus
  msg : String
  deriving Repr, Inhabited

/-- The pluggable evidence checker (e.g. `Noema.Proof.checkEvidence`). -/
structure Verifier where
  check : Program → PropExpr → Evidence → VStatus × String

/-- Everything a transaction would do, computed without changing any state. -/
structure Preview where
  result : Snapshot
  diff : Diff
  problems : List Problem
  analysis : Analysis
  obligations : List TxnObligation
  verified : List Verified
  deriving Repr

inductive Rejection where
  | noBranch (b : String)
  | noRevision (r : RevId)
  | conflict (head : RevId)
  | draft
  | invalid (ps : List Problem)
  | needsApproval (got need : Nat)
  | unauthorizedWrite (ids : List ObjId)
  | authorityForbidden (ops : List EffId)
  | contractRemoved (ps : List PropId)
  | disproven (keys : List PropId)
  | contractUnverified (keys : List (PropId × VStatus))
  | unauthorizedChange (keys : List (PropId × VStatus))
  | rebaseConflict (ids : List ObjId)
  | branchExists (b : String)
  | proposal (msg : String)
  /-- A `primitive` whose fast path has no agreement evidence the policy accepts. -/
  | primitiveRefused (rs : List (ObjId × String))
  deriving Repr

/-! ## Proposals -/

inductive PState where
  | pending | approved | rejected | landed
  deriving Repr, DecidableEq, Inhabited

/-- A reviewable pending transaction (pull-request replacement). -/
structure Proposal where
  id : Nat
  txn : Txn
  preview : Preview
  approvals : List String
  state : PState
  deriving Repr

end Noema
