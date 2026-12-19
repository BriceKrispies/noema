import Noema.Ingest.PairedLedger

/-!
# Cross-version executable contracts (WG-7210)

The verifier fixes the original function specification. Only the exact
translation field varies on the candidate side. A single source interpreter
may still give different answers on two files, so each translation must be
accurate and the source meanings must agree on every input.

These are semantic consequences of independent witnesses. They do not
authorize a change or relax the paired ledger's context and role checks.
-/
namespace Noema.Ingest.ExecutableContract

open FormalCoverage PairedLedger

/-- The exact source and definition for one side, in its own live snapshot. -/
def Bound (a : Reference) (key : ObjId) (src : SourceDecl) (f : FunctionSpec) : Prop :=
  a.files.get? src.path = some src ∧
  Layer1.sourceObject src.repo src.mode src.path ⟨src.bytes.toArray⟩ = .source src ∧
  a.snapshot.get? (sourceKey src) = some (.source src) ∧
  a.snapshot.get? key = some (.defn f.translation) ∧
  AllInputs a.snapshot key src f

/-- Every well-typed argument tuple on either side belongs to the same
domain. Both calls return the original encoded result at all sufficiently
large fuel budgets. The threshold may depend on the tuple. -/
def SameCalls (s t : Snapshot) (k l : ObjId) (src : SourceDecl) (f : FunctionSpec) : Prop :=
  (∀ args, ValsTy s.toProgram args f.domains ↔ ValsTy t.toProgram args f.domains) ∧
  ∀ args, ValsTy s.toProgram args f.domains →
    ∃ x, f.arguments x = args ∧ ∃ bound, ∀ fuel ≥ bound,
      (run s.toProgram fuel (callConfig k args)).1 = .value (f.result (f.source src x)) ∧
      (run t.toProgram fuel (callConfig l args)).1 = .value (f.result (f.source src x))

private theorem bound_of_accurate {a : Reference} {k : ObjId} {b : Subject}
    {src : SourceDecl} {f : FunctionSpec} (proof : Accurate a k b)
    (role : b.role = .executable f) (file : a.files.get? b.owner = some src) :
    Bound a k src f := by
  obtain ⟨s, obj, atPath, owner, exactSource, present, live, checked⟩ := proof
  cases Option.some.inj (file.symm.trans atPath)
  rw [role] at checked
  obtain ⟨rfl, all⟩ := checked
  exact ⟨by rw [owner, file], exactSource, present, live, all⟩

private theorem more_fuel {p : Program} {n m : Nat} {c : Config} {v : Value}
    (ok : (run p n c).1 = .value v) (le : n ≤ m) : (run p m c).1 = .value v := by
  obtain ⟨extra, rfl⟩ := Nat.exists_eq_add_of_le le
  rw [run_add]
  cases h : run p n c with
  | mk outcome count =>
    rw [h] at ok
    change outcome = .value v at ok
    subst outcome
    rfl

/-- With both exact translations proved, cross-version agreement on the
entire original machine domain is equivalent to agreement of the fixed
source interpreter on these particular files. -/
theorem equivalent_iff {old new : Reference} {k l : ObjId} {b c : Subject}
    {src dst : SourceDecl} {f : FunctionSpec} {d : DefDecl}
    (before : Accurate old k b) (after : Accurate new l c)
    (original : b.role = .executable f)
    (candidate : c.role = .executable {f with translation := d})
    (leftFile : old.files.get? b.owner = some src)
    (rightFile : new.files.get? c.owner = some dst) :
    Bound old k src f ∧ Bound new l dst {f with translation := d} ∧
    ((∀ x, f.source src x = f.source dst x) ↔ SameCalls old.snapshot new.snapshot k l src f) := by
  have left := bound_of_accurate before original leftFile
  have right := bound_of_accurate after candidate rightFile
  have a := left.2.2.2.2
  have z := right.2.2.2.2
  refine ⟨left, right, ?_, ?_⟩
  · intro same
    constructor
    · intro args
      constructor
      · intro typed
        obtain ⟨x, rfl⟩ := a.exhaustive args typed
        exact z.wellTyped x
      · intro typed
        obtain ⟨x, rfl⟩ := z.exhaustive args typed
        exact a.wellTyped x
    · intro args typed
      obtain ⟨x, rfl⟩ := a.exhaustive args typed
      obtain ⟨m, h⟩ := a.agrees x
      obtain ⟨n, g⟩ := z.agrees x
      refine ⟨x, rfl, max m n, fun fuel le => ⟨more_fuel h (Nat.le_trans (Nat.le_max_left ..) le), ?_⟩⟩
      rw [same]
      exact more_fuel g (Nat.le_trans (Nat.le_max_right ..) le)
  · intro calls x
    obtain ⟨y, eq, n, both⟩ := calls.2 _ (a.wellTyped x)
    cases a.inputs eq
    exact a.outputs (call_unique (z.agrees x) (both n (Nat.le_refl _)).2)

private theorem accurate_of_replay {t : Graph.Table} {proofs : Proofs t} {fuel : Nat}
    {side : Side} {k : String} {b : Graph.Binding}
    (checked : Replayed t proofs fuel side) (row : (k, b) ∈ t.rows) :
    Accurate t.reference b.objectId b.subject := by
  have member : ∃ o, (k, o) ∈ t.inventory := by
    unfold Graph.Table.inventory
    exact ⟨_, List.mem_map.mpr ⟨(k, b), row, rfl⟩⟩
  obtain ⟨o, mem⟩ := member
  exact (checked.roles k o mem k (.root mem rfl)).accurate b row

/-- Apply the semantic result at the approved role and object destinations
of two replayed sides. The caller still owes the verifier's edit policy. -/
theorem replay_equivalent {a : Approval} {old new : Graph.Table} {ledger : Ledger}
    {before : Proofs old} {after : Proofs new} {k : String} {b c : Graph.Binding}
    {src dst : SourceDecl} {f : FunctionSpec} {d : DefDecl}
    (left : Replayed old before a.fuel ledger.original)
    (right : Replayed new after a.fuel ledger.candidate)
    (oldRow : (k, b) ∈ old.rows)
    (newRow : ((a.roles.lookup k).getD k, c) ∈ new.rows)
    (mapped : c.objectId = (a.objects.lookup b.objectId).getD b.objectId)
    (original : b.subject.role = .executable f)
    (candidate : c.subject.role = .executable {f with translation := d})
    (leftFile : old.files.get? b.subject.owner = some src)
    (rightFile : new.files.get? c.subject.owner = some dst)
    (same : ∀ x, f.source src x = f.source dst x) :
    Bound old.reference b.objectId src f ∧
    Bound new.reference ((a.objects.lookup b.objectId).getD b.objectId) dst
      {f with translation := d} ∧
    SameCalls old.snapshot new.snapshot b.objectId
      ((a.objects.lookup b.objectId).getD b.objectId) src f := by
  rw [← mapped]
  obtain ⟨l, r, iff⟩ := equivalent_iff (accurate_of_replay left oldRow)
    (accurate_of_replay right newRow) original candidate leftFile rightFile
  exact ⟨l, r, iff.mp same⟩

end Noema.Ingest.ExecutableContract
