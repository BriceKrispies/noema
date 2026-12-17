import LeanElab.Finite
import LeanElab.DecisionIR

/-! WG-7152. Lower the Boolean observation of a regenerated DecidableEq
instance. Neither the dependent method nor the dictionary has this type.
The observation therefore owns a separate entry and is never an executable
declaration in the source census. -/
namespace LeanElab.Decision
open Noema Noema.Ingest Noema.Layer1

def operation := "Decidable.decide"
def entry (method : String) := method ++ "._decision"

structure Shape where
  ctor : String
  fields : List String

/-- Rebuild both objects on readback. The constructor and true field
carriers are checked independently against the source graph and terms. -/
def Shape.program (s : Shape) (digest carrier method : String) : Option (List (ObjId × SemObject)) := do
  guard (s.ctor.toName.getPrefix == carrier.toName && s.ctor.toName.toString == s.ctor)
  let ds ← declarations (entry method) carrier s.ctor s.fields
  let pre := "lean.eval." ++ digest
  let objects ← (translate pre ds).toOption
  let snap := Snapshot.ofList objects
  let .ok _ := Check.checkSnapshot snap | none
  guard ((Check.wfSnapshot snap).isEmpty && objects.length == 2)
  return objects

/-- Nat and Int share an erased type. Preserve the source carrier on each
edge, including fields after an earlier unequal comparison. -/
def Shape.layout (s : Shape) (tid : String) : Structural.Layout :=
  let leaves := s.fields.toArray.map fun f => Structural.Shape.mk f [] []
  let indices := s.fields.mapIdx fun i _ => i + 2
  ⟨[0,1,1], #[⟨"Bool",[],[]⟩,⟨tid,[],[indices]⟩] ++ leaves⟩

end LeanElab.Decision
