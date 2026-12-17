import Noema.Ingest.FormalCoverage
import Noema.Ingest.PrimitiveSemantics

/-!
# All-input coverage for signed integer arguments and natural results (WG-7157)

The verifier supplies the Lean declaration from the pinned source and the
resolved translation. Both sides of the stored arrow are kernel integers.
Only the result uses the nonnegative encoding. Restricting the argument to
that encoding would skip well-typed calls with negative inputs.
-/
namespace Noema.Ingest.FormalCoverage

/-- The source is a Lean constant selected by the independent inventory.
The source record supplies provenance in `Accurate`. -/
def intNatSpec (source : Int → Nat) (decl : DefDecl) : FunctionSpec where
  Input := Int
  Output := Nat
  exampleInput := 0
  domains := [.int]
  codomain := .int
  arguments x := [.lit (.int x)]
  result := natValue
  source _ := source
  translation := decl

/-- The typed tuples are exactly the single signed integer arguments. -/
theorem intArgs_iff {P : Program} {args : List Value} :
    ValsTy P args [.int] ↔ ∃ x : Int, [.lit (.int x)] = args := by
  constructor
  · intro typed
    cases typed with
    | cons head tail =>
      cases tail
      obtain ⟨x, rfl⟩ := head.int_inv
      exact ⟨x, rfl⟩
  · rintro ⟨x, rfl⟩
    exact .cons (.lit (l := .int x)) .nil

/-- Lift a successful reference-machine run for every signed input to the
full executable obligation. The fuel may depend on the input. -/
theorem intNat_allInputs {s : Snapshot} {key : ObjId} {src : SourceDecl}
    {source : Int → Nat} {decl : DefDecl}
    (mono : decl.params = 0) (sig : decl.ty = .arrow .int [] .int)
    (agree : ∀ x : Int, ∃ fuel, (run s.toProgram fuel (callConfig key [.lit (.int x)])).1 =
      .value (natValue (source x))) :
    AllInputs s key src (intNatSpec source decl) where
  monomorphic := mono
  signature := sig
  saturated := by simp [intNatSpec]
  noCallbacks := by simp [intNatSpec]
  argumentData := by
    intro x v mem
    obtain rfl := List.mem_singleton.mp mem
    rfl
  resultData := by intro y; rfl
  inputs := by simp [Function.Injective, intNatSpec]
  outputs := fun _ _ eq => Int.ofNat.inj (Lit.int.inj (Value.lit.inj eq))
  wellTyped x := intArgs_iff.mpr ⟨x, rfl⟩
  exhaustive _ := intArgs_iff.mp
  resultTyped y := .lit (l := .int (.ofNat y))
  agrees := agree

/-- Build the semantic evidence required by a scoring witness for this
executable role. The original source and exact stored definition must both
be present in the reference snapshot. -/
theorem intNat_accurate {a : Reference} {key : ObjId} {r : Subject}
    {src : SourceDecl} {source : Int → Nat} {decl : DefDecl}
    (role : r.role = .executable (intNatSpec source decl))
    (file : a.files.get? r.owner = some src) (owner : src.path = r.owner)
    (original : Layer1.sourceObject src.repo src.mode src.path ⟨src.bytes.toArray⟩ = .source src)
    (present : a.snapshot.get? (sourceId src.repo src.mode src.gitBlob src.path) = some (.source src))
    (live : a.snapshot.get? key = some (.defn decl))
    (all : AllInputs a.snapshot key src (intNatSpec source decl)) :
    Accurate a key r := by
  refine ⟨src, .defn decl, file, owner, original, present, live, ?_⟩
  rw [role]
  exact ⟨rfl, all⟩

end Noema.Ingest.FormalCoverage
