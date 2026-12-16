import Noema.Ingest.IR

/-!
An independent meaning for first-order natural arithmetic in the ingestion IR.
No target expressions or machine values participate. A successful reduction
to the source result for arbitrary variables certifies the extracted term.
The depth index bounds nested calls, independently of the input values.
-/
namespace Noema.Ingest.NatEvaluation

private def operation : String → List Nat → Option Nat
  | "Nat.add", [x, y] => some (x + y)
  | "Nat.mul", [x, y] => some (x * y)
  | "Nat.sub", [x, y] => some (x - y)
  | "Nat.div", [x, y] => some (x / y)
  | "Nat.mod", [x, y] => some (x % y)
  | "Nat.succ", [x] => some x.succ
  | "Nat.pred", [x] => some x.pred
  | _, _ => none

private abbrev Bindings := List (String × Nat)
private abbrev Resolve := String → List Nat → Option Nat

mutual
private def term (resolve : Resolve) (env : Bindings) : IngestTerm → Option Nat
  | .var x => env.lookup x
  | .natLit n => some n
  | .letE x value body => do
    let n ← term resolve env value
    term resolve ((x, n) :: env) body
  | .prim op args => do operation op (← arguments resolve env args)
  | .call target [] args => do resolve target (← arguments resolve env args)
  | _ => none
private def arguments (resolve : Resolve) (env : Bindings) : List IngestTerm → Option (List Nat)
  | [] => some []
  | a :: rest => do return (← term resolve env a) :: (← arguments resolve env rest)
end

private def bindArgs : List (String × IngestTy) → List Nat → Bindings → Option Bindings
  | [], [], env => some env
  | (x, .nat) :: ps, n :: ns, env => bindArgs ps ns ((x, n) :: env)
  | _, _, _ => none

/-- Evaluate one named declaration and its dependencies in the same IR list.
The callee receives only the values bound to its own parameters. -/
def eval (ds : List IngestDecl) : Nat → String → List Nat → Option Nat
  | 0, _, _ => none
  | depth + 1, name, args => do
    let some (.func _ [] ps .nat body) := ds.find? (·.name == name) | none
    term (eval ds depth) (← bindArgs ps args []) body

end Noema.Ingest.NatEvaluation
