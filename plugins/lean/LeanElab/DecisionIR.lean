import Noema.Ingest.IR

/-! WG-7152. Boolean equality observation over a flat, monomorphic record. -/
namespace LeanElab.Decision
open Noema.Ingest

private def scalar : String → Option IngestTy
  | "Bool" => some .bool
  | "Nat" => some .nat
  | "Int" => some .int
  | "String" => some .str
  | "UInt8" => some .u8
  | _ => none

/-- This exact IR is also the input of the linked lowering theorem. Keep
the source field order and use separate binders even for repeated types. -/
def declarations (entry carrier ctor : String) (fields : List String) : Option (List IngestDecl) := do
  guard (!fields.isEmpty && fields.length ≤ 64)
  let types ← fields.mapM scalar
  let xs := fields.mapIdx fun i _ => "x" ++ toString i
  let ys := fields.mapIdx fun i _ => "y" ++ toString i
  let mut body : Option IngestTerm := none
  for f in fields.reverse, x in xs.reverse, y in ys.reverse do
    let test := IngestTerm.prim (f ++ ".eq") [.var x,.var y]
    body := some (match body with
      | none => test
      | some tail => .ite test tail (.boolLit false))
  let some comparisons := body | none
  let right := IngestTerm.matchE carrier (.var "y") [.mk ctor ys comparisons]
  let record := IngestTy.adt carrier []
  return [.type carrier [] [⟨ctor,types⟩],
    .func entry [] [("x",record),("y",record)] .bool (.matchE carrier (.var "x") [.mk ctor xs right])]

end LeanElab.Decision
