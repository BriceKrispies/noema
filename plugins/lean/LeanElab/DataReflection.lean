import LeanElab.DefinitionWorker
import LeanElab.Export

namespace LeanElab.DataReflection
open Lean Noema Noema.Layer1

/-- Match the same safe, reducible type abbreviations as the frontend.
Keep the expansion bounded and leave the final type check to Lean. -/
def headType (env : Environment) (ty : Lean.Expr) : Lean.Expr := Id.run do
  let mut current := ty.consumeMData
  for _ in [:32] do
    let .const name us := current.getAppFn | break
    if NoemaShell.Ingest.builtinRepr name then break
    let some (.defnInfo d) := env.find? name | break
    unless d.safety == .safe && d.hints.isAbbrev && d.levelParams.length == us.length do break
    current := ((d.value.instantiateLevelParams d.levelParams us).beta current.getAppArgs).consumeMData
  return current

private def literalTerm (ty : Lean.Expr) : Noema.Lit → Option Lean.Expr
  | .str s => if ty.isConstOf ``String then some (mkStrLit s) else none
  | .bool b => if ty.isConstOf ``Bool then some (toExpr b) else none
  | .int n =>
    if ty.isConstOf ``Nat && n >= 0 then some (mkNatLit n.toNat)
    else if ty.isConstOf ``Int then some (toExpr n) else none
  | .unit => if ty.isConstOf ``Unit then some (mkConst ``Unit.unit) else none
  | .char c => if ty.isConstOf ``Char then some (toExpr c) else none
  | .u8 n => if ty.isConstOf ``UInt8 then some (toExpr n) else none
  | .u16 n => if ty.isConstOf ``UInt16 then some (toExpr n) else none
  | .u32 n => if ty.isConstOf ``UInt32 then some (toExpr n) else none
  | .u64 n => if ty.isConstOf ``UInt64 then some (toExpr n) else none
  | _ => none

/-- Invert an evaluated constructor tree using Lean's actual constructor
order, universe parameters and instantiated field types. Do not inspect
the Lean body to manufacture an expected result. -/
def dataTerm (env : Environment) (pre : String) :
    Nat → Lean.Expr → DataVal → Option Lean.Expr
  | 0,_,_ => none
  | _+1,ty,.lit l => literalTerm (headType env ty) l
  | fuel+1,ty,.con id k fields => do
    let ty := headType env ty
    let .const name us := ty.getAppFn | none
    guard (id == Noema.Ingest.objId pre (NoemaShell.Ingest.irName name))
    let some (.inductInfo ind) := env.find? name | none
    guard (!ind.isUnsafe && ind.numIndices == 0 && ty.getAppNumArgs == ind.numParams)
    let ctor ← ind.ctors[k]?
    let some (.ctorInfo c) := env.find? ctor | none
    guard (!c.isUnsafe && c.induct == name && c.cidx == k && c.numFields == fields.length &&
      c.numParams == ind.numParams && c.levelParams.length == us.length)
    let mut out := mkConst ctor us
    let mut sig := c.type.instantiateLevelParams c.levelParams us
    for arg in ty.getAppArgs do
      let .forallE _ _ body _ := sig | none
      out := mkApp out arg
      sig := body.instantiate1 arg
    for field in fields do
      let .forallE _ dom body _ := sig | none
      let arg ← dataTerm env pre fuel dom field
      out := mkApp out arg
      sig := body.instantiate1 arg
    guard (sig == ty)
    return out

def packProgram (table : DataVal) (objects : List (ObjId × SemObject)) : DataVal :=
  let members := objects.toArray.map fun (key,o) =>
    DataVal.con "Object" 0 [strD key,bytesD (Fast.encObjectBA o)]
  .con "Program" 0 [table,SourceSeq.pack members]

/-- Use the same bounded reference evaluator during both certification
and replay. Only complete, well-typed results may be reified. -/
def closedResult (prog : Noema.Program) (id : String) (ty : Ty) : Option DataVal := do
  let value ← BoundedEval.run prog (Noema.Config.start (.ref id []))
  let data ← DataVal.ofValue? value
  guard (DataVal.check prog ty data)
  return data

/-- The native kernel counts heartbeats per thread, independently of the
Lean IO allocation counter. Each temporary check gets its own bounded
worker, joined immediately. Prior catalog entries cannot consume that
check's allowance and the temporary environment never leaves the worker. -/
def checkTemporary (env : Environment) (fuel depth : USize) (d : Declaration) : Bool :=
  (Task.spawn (fun _ => (env.toKernelEnv.addDeclCore fuel depth d none).isOk)
    Task.Priority.dedicated).get

/-- Ask the kernel to accept a closed reflexivity proof against the original
constant. Checking in a discarded environment provides a heartbeat and
recursion bound for conversion. No generated recursion twin or implementation
annotation appears in the proposition or the proof. -/
def checkedClosed (env : Environment) (d : DefinitionVal) (pre : String) (v : DataVal) : Bool := Id.run do
  unless d.safety == .safe && d.levelParams.isEmpty && env.find? d.name == some (.defnInfo d) do return false
  let some term := dataTerm env pre 512 d.type v | return false
  let .ok (.sort u) := Lean.Kernel.check env {} d.type | return false
  let statement := mkApp3 (mkConst ``Eq [u]) d.type (mkConst d.name) term
  let proof := mkApp2 (mkConst ``Eq.refl [u]) d.type term
  let cert := Declaration.thmDecl {
    name := d.name ++ `_noemaClosedAgreement
    levelParams := []
    type := statement
    value := proof }
  return checkTemporary env 4000000 2048 cert

end LeanElab.DataReflection
