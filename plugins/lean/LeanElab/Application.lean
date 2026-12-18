import LeanElab.Proof
import Noema.Ingest.Application

/-!
Replay boundary for the monomorphic path in LeanElab.Catalog (WG-7203).
The module step has the kernel receipt and tables. Its local program has the
definitions and layouts on which Finite.replay and Finite.invoke operate.
The caller separately authenticates the latter against the translation.
-/
namespace LeanElab.Application
open Noema Noema.Ingest
open Noema.Json (J)

/-- The source receipt owns the particular table. Checking another valid
table, or preparing another tuple that happens to give the same answer,
does not establish this correspondence. -/
structure Bound (step localSnap : Snapshot) (sha name key : String)
    (table : DataVal) (args : List J) (inputs : List Value) : Prop where
  receipt : ∃ path link k bytes proof ty others,
    Proof.verifyStep step path sha link k bytes = .ok () ∧
    step.get? k = some (.value ⟨ty, proof⟩) ∧
    Proof.checkPrograms (some proof) (Finite.tableKey table :: others) = .ok ()
  stored : step.get? (Finite.tableKey table) = some (Finite.tableObject table)
  owner : ∃ tag signature checks,
    table = .con tag 0 [.lit (.str name), .lit (.str key), signature, checks]
  replay : ∃ description, Finite.replay localSnap table = .ok description
  decoded : ∃ ty layout, Finite.prepare localSnap table args = .ok (some ⟨key, inputs, ty, layout⟩)

/-- The reference-machine result covers every fuel and the entire source
domain. The bounded wire API may refuse even a representable source value.
The equality pins the whole reply, including ordered argument echo. -/
theorem invocation {step localSnap : Snapshot} {sha name key : String}
    {table : DataVal} {args : List J} {inputs : List Value} {out : Value}
    (bound : Bound step localSnap sha name key table args inputs)
    (result : Ingest.Application.Returns localSnap.toProgram (callConfig key inputs) out) :
    (∃ why, Finite.invoke localSnap table args = .error why) ∨
      Finite.invoke localSnap table args =
        .ok (.obj [("args", .arr args), ("result", Api.encValue out)]) := by
  cases h : Finite.invoke localSnap table args with
  | error why => exact .inl ⟨why, rfl⟩
  | ok reply =>
    obtain ⟨_, _, prepared⟩ := bound.decoded
    obtain ⟨v, rfl, _, hv⟩ := Finite.invoke_sound prepared h
    have same : v = out := call_unique result.success hv
    subst v
    exact .inr rfl

end LeanElab.Application
