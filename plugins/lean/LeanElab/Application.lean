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
structure Bound (step : Snapshot) (sha name : String)
    (table : DataVal) (call : Finite.MonoCall) : Prop where
  receipt : ∃ path link k bytes proof ty others,
    Proof.verifyStep step path sha link k bytes = .ok () ∧
    step.get? k = some (.value ⟨ty, proof⟩) ∧
    Proof.checkPrograms (some proof) (Finite.tableKey table :: others) = .ok ()
  stored : step.get? (Finite.tableKey table) = some (Finite.tableObject table)
  owner : ∃ tag signature checks,
    table = .con tag 0 [.lit (.str name), .lit (.str call.key), signature, checks]
  replay : ∃ description, Finite.replay (Finite.programOfStep step) table = .ok description
  decoded : Finite.prepare (Finite.programOfStep step) table (call.inputs.map Api.encValue) =
    .ok (some call)

/-- A prepared call has a specified outcome at each of the two remaining
checks. The success reply includes the ordered canonical arguments. -/
def Reply (step : Snapshot) (table : DataVal) (call : Finite.MonoCall) (out : Value) : Prop :=
    let snap := Finite.programOfStep step
    let args := call.inputs.map Api.encValue
    Finite.invoke snap table args =
      match BoundedEval.run snap.toProgram (callConfig call.key call.inputs) with
      | none => .error "checked call exceeded the execution bound"
      | some _ => do
        call.checkResult snap.toProgram out
        return .obj [("args", .arr args), ("result", Api.encValue out)]

/-- The reference-machine result covers every fuel and the entire source
domain. The bounded wire API may refuse even a representable source value. -/
theorem invocation {step : Snapshot} {sha name : String}
    {table : DataVal} {call : Finite.MonoCall} {out : Value}
    (bound : Bound step sha name table call)
    (result : Ingest.Application.Returns (Finite.programOfStep step).toProgram
      (callConfig call.key call.inputs) out) :
    Reply step table call out := by
  unfold Reply
  dsimp only
  apply Finite.invoke_exact bound.decoded
  intro _ h
  obtain ⟨_, hv⟩ := BoundedEval.run_sound h
  exact call_unique result.success hv

end LeanElab.Application
