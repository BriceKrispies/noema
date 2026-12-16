import LeanElab.Finite
import LeanElab.DefinitionWorker
import LeanElab.Export

namespace LeanElab.Finite
open Lean Noema Noema.Layer1
open Noema.Json (J)

private def domains (d : DefinitionVal) : Option (List String) := do
  guard (d.safety == .safe && d.levelParams.isEmpty)
  let mut ty := d.type
  let mut dom := #[]
  for _ in [:7] do
    let .forallE _ arg body _ := ty | break
    guard ([``Bool,``Unit,``Nat,``Int,``String].any arg.isConstOf)
    dom := dom.push arg.constName!.toString
    ty := body
  guard ([``Bool,``Unit,``Nat,``Int,``String,``Char,``UInt8,``UInt16,``UInt32,``UInt64].any ty.isConstOf)
  -- Kernel reduction of chained String.append materializes character lists
  -- for each prefix. Only literal string results enter automatic replay.
  if ty.isConstOf ``String && dom.all (fun a => a == "Bool" || a == "Unit") then
    guard (d.value.consumeMData matches .lit (.strVal _))
  return dom.toList

/-- Follow only closed constructor definitions and their algebraic types.
Reject arbitrary functions, recursive code and effects before asking for a
translation. Bound the closure so an unsupported library cannot turn a
single closed value into a traversal of every definition in the project. -/
private def constructorData (env : Environment) (d : DefinitionVal) : Bool := Id.run do
  unless d.safety == .safe && d.levelParams.isEmpty do return false
  let .const ty _ := d.type.getAppFn | return false
  let .const n _ := d.value.consumeMData.getAppFn | return false
  let some (.ctorInfo c) := env.find? n | return false
  return c.induct == ty && !NoemaShell.Ingest.builtinRepr ty

private def dataDecls (root : Name) : MetaM (Option (List Noema.Ingest.IngestDecl)) := do
  let env ← getEnv
  let mut st : NoemaShell.Ingest.St := {pending := [root],seen := {root}}
  for _ in [:128] do
    let n :: rest := st.pending | return some st.decls.toList
    match env.find? n with
    | some (.inductInfo _) => pure ()
    | some (.defnInfo d) => unless constructorData env d do return none
    | _ => return none
    let (.ok (),next) ← (NoemaShell.Ingest.ingestOne n).run.run {st with pending := rest} | return none
    st := next
  return none

private def literalTerm (ty : Lean.Expr) : Noema.Lit → Option Lean.Expr
  | .str s => if ty.isConstOf ``String then some (mkStrLit s) else none
  | .bool b => if ty.isConstOf ``Bool then some (toExpr b) else none
  | .int n =>
    if ty.isConstOf ``Nat && n >= 0 then some (mkNatLit n.toNat)
    else if ty.isConstOf ``Int then some (toExpr n) else none
  | .unit => if ty.isConstOf ``Unit then some (mkConst ``Unit.unit) else none
  | .u8 n => if ty.isConstOf ``UInt8 then some (toExpr n) else none
  | .u16 n => if ty.isConstOf ``UInt16 then some (toExpr n) else none
  | .u32 n => if ty.isConstOf ``UInt32 then some (toExpr n) else none
  | .u64 n => if ty.isConstOf ``UInt64 then some (toExpr n) else none
  | _ => none

/-- Invert an evaluated constructor tree using Lean's actual constructor
order, universe parameters and instantiated field types. Do not inspect
the Lean body to manufacture an expected result. -/
private def dataTerm (env : Environment) (pre : String) :
    Nat → Lean.Expr → DataVal → Option Lean.Expr
  | 0,_,_ => none
  | _+1,ty,.lit l => literalTerm ty l
  | fuel+1,ty,.con id k fields => do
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

private def packProgram (table : DataVal) (objects : List (ObjId × SemObject)) : DataVal :=
  let members := objects.toArray.map fun (key,o) =>
    DataVal.con "Object" 0 [strD key,bytesD (Fast.encObjectBA o)]
  .con "Program" 0 [table,SourceSeq.pack members]

private def lowerData (env : Environment) (d : DefinitionVal) (pre : String) : IO (Option DataVal) := do
  let ctx : Lean.Core.Context := {fileName := d.name.toString,fileMap := FileMap.ofString ""}
  let (some decls,_) ← (dataDecls d.name).run'.toIO ctx {env} | return none
  let .ok objects := Noema.Ingest.translate pre decls | return none
  let snap := Snapshot.ofList objects
  if let .error _ := Check.checkSnapshot snap then return none
  let id := Noema.Ingest.objId pre (NoemaShell.Ingest.irName d.name)
  let some (.defn body) := snap.get? id | return none
  let some result := dataResult snap id | return none
  let some term := dataTerm env pre 256 d.type result | return none
  let .ok ty := Lean.Kernel.check env {} term | return none
  unless Lean.Kernel.isDefEqGuarded env {} ty d.type &&
      Lean.Kernel.isDefEqGuarded env {} term d.value do return none
  let table := DataVal.con dataTy 0 [strD d.name.toString,strD id,
    strD (Hash.contentIdOfBA (.defn body)).hex,bytesD (Fast.encodeDataBA result)]
  return some (packProgram table objects)

private def lower (env : Environment) (d : DefinitionVal) (dom : List String)
    (pre : String) : IO (Option DataVal) := do
  let finite := (inputs dom).toOption
  let n := d.name
  let ctx : Lean.Core.Context := {fileName := n.toString,fileMap := FileMap.ofString ""}
  let ir := NoemaShell.Ingest.irName n
  let decls ← if finite.isSome then do
      let (found,_) ← ((NoemaShell.Ingest.ingest [n]).run').toIO ctx {env}
      let tree := found.pruneTo [ir]
      unless tree.unsupported.isEmpty do return none
      pure tree.decls
    else do
      -- A reflected lambda cannot call another function. Do not chase an
      -- unbounded dependency closure only to discover an unsupported body.
      let action := (NoemaShell.Ingest.ingestOne n).run.run {}
      let ((.ok (),st),_) ← action.run'.toIO ctx {env} | return none
      unless st.pending.isEmpty do return none
      pure st.decls.toList
  let .ok objects := Noema.Ingest.translate pre decls | return none
  let snap := Snapshot.ofList objects
  if let .error _ := Check.checkSnapshot snap then return none
  let id := pre ++ "." ++ ir
  let prog := snap.toProgram
  let mut calls := #[]
  for args in finite.getD [] do
    let lits := args.map Api.encLit
    let .ok reply := Definition.compareCall env d prog id lits | return none
    let some result := reply.get? "result" | return none
    calls := calls.push (.con callTy 0 [SourceSeq.pack (lits.toArray.map (strD ∘ J.render)),strD result.render])
  let table ← if finite.isSome then
      pure (DataVal.con tableTy 0 [strD n.toString,strD id,SourceSeq.pack (dom.toArray.map strD),
        SourceSeq.pack calls])
    else do
      let some (.defn body) := snap.get? id | return none
      let result := (dom.foldl (fun t _ => t.bindingBody!) d.type).constName!.toString
      let some term := reflectBody body dom result | return none
      let .ok ty := Lean.Kernel.check env {} term | return none
      unless Lean.Kernel.isDefEqGuarded env {} ty d.type &&
          Lean.Kernel.isDefEqGuarded env {} term d.value do return none
      pure (DataVal.con symbolicTy 0 [strD n.toString,strD id,SourceSeq.pack ((result :: dom).toArray.map strD),
        strD (Hash.contentIdOfBA (.defn body)).hex])
  return some (packProgram table objects)

/-- Only definitions that survived translation, snapshot checking, reduction
and Lean kernel equality on all inputs are exported. This does not establish
a claim about the other declarations in the same source file. -/
def verified (env : Environment) (defs : Array ConstantInfo) (digest : String) : IO (Array DataVal) := do
  let mut tables := #[]
  let verbose := (← IO.getEnv "NOEMA_CATALOG_TRACE") == some "1"
  for ci in defs do
    let .defnInfo d := ci | continue
    let dom := domains d
    unless dom.isSome || constructorData env d do continue
    if (rangeOf env ci).isNone then continue
    if verbose then IO.eprintln s!"  translating {d.name}"
    try
      let pre := "lean.eval." ++ digest
      let checked ← match dom with
        | some ds => lower env d ds pre
        | none => lowerData env d pre
      if let some v := checked then tables := tables.push v
    catch e =>
      if verbose then IO.eprintln s!"  unsupported {d.name}: {e}"
  return tables

end LeanElab.Finite
