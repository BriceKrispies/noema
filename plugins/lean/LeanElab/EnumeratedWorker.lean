import LeanElab.Enumerated
import LeanElab.DataReflection
import LeanElab.AxiomIndex

/-! Check every application of a translated finite-domain Lean function
against its logical definition. No compiled implementation is invoked. -/
namespace LeanElab.Enumerated
open Lean Noema Noema.Layer1
open LeanElab.DataReflection

private structure Domain where
  source : Lean.Expr
  target : Ty
  constructors : List String
  size : Nat

/-- Match the entire first-order result type, even type arguments which a
particular constructor (such as an empty list) never exhibits at run time. -/
private def resultType? (env : Environment) (pre : String) : Nat → Lean.Expr → Option Ty
  | 0,_ => none
  | fuel+1,t => do
    let t := t.consumeMData
    if t.isConstOf ``Nat || t.isConstOf ``Int then return .int
    if t.isConstOf ``Bool then return .bool
    if t.isConstOf ``Unit then return .unit
    if t.isConstOf ``String then return .str
    if t.isConstOf ``UInt8 then return .u8
    if t.isConstOf ``UInt16 then return .u16
    if t.isConstOf ``UInt32 then return .u32
    if t.isConstOf ``UInt64 then return .u64
    let .const n _ := t.getAppFn | none
    guard (!NoemaShell.Ingest.builtinRepr n)
    let some (.inductInfo ind) := env.find? n | none
    guard (!ind.isUnsafe && !ind.type.isProp && ind.numIndices == 0 && ind.numParams == t.getAppNumArgs)
    let args ← t.getAppArgs.toList.mapM (resultType? env pre fuel)
    return .adt (Noema.Ingest.objId pre (NoemaShell.Ingest.irName n)) args

private def domain? (env : Environment) (pre : String) (t : Lean.Expr) : Option Domain := do
  if t.isConstOf ``Bool then return ⟨t,.bool,[],2⟩
  if t.isConstOf ``Unit then return ⟨t,.unit,[],1⟩
  let .const name levels := t | none
  guard (!NoemaShell.Ingest.builtinRepr name)
  let some (.inductInfo ind) := env.find? name | none
  guard (!ind.isUnsafe && !ind.type.isProp && ind.numParams == 0 && ind.numIndices == 0 &&
    !ind.ctors.isEmpty && ind.ctors.length <= maxCases && ind.levelParams.length == levels.length)
  for ctor in ind.ctors, k in [:ind.ctors.length] do
    let some (.ctorInfo c) := env.find? ctor | none
    guard (!c.isUnsafe && c.induct == name && c.cidx == k && c.numParams == 0 && c.numFields == 0 &&
      c.levelParams.length == levels.length && c.type.instantiateLevelParams c.levelParams levels == t)
  let id := Noema.Ingest.objId pre (NoemaShell.Ingest.irName name)
  return ⟨t,.adt id [],ind.ctors.map Name.toString,ind.ctors.length⟩

/-- Reject irrelevant signatures before traversing any definition body.
Instantiated data results are allowed, dependent binders are not. -/
private def signature? (env : Environment) (d : DefinitionVal) (pre : String) :
    Option (List Domain × Lean.Expr × Ty × Nat) := do
  guard (d.safety == .safe && d.levelParams.isEmpty && d.type.isForall)
  let mut ty := d.type
  let mut count := 1
  let mut args := #[]
  for _ in [:maxArity] do
    let .forallE _ dom body bi := ty | break
    guard (!bi.isInstImplicit && !body.hasLooseBVars)
    let a ← domain? env pre dom.consumeMData
    count := count * a.size
    guard (count <= maxCases)
    args := args.push a
    ty := body.consumeMData
  let result ← resultType? env pre 64 ty
  guard ((result matches .adt ..) || args.any (fun a => !a.constructors.isEmpty))
  return (args.toList,ty,result,count)

/-- Follow the normal ingestion worklist up to a fixed closure bound. No
unsafe recursion twin, unresolved dependency or unsupported declaration can
supply an executable member. The kernel checks the original application. -/
private def decls? (root : Name) : MetaM (Option (List Noema.Ingest.IngestDecl)) := do
  let env ← getEnv
  let mut st : NoemaShell.Ingest.St := {pending := [root],seen := {root}}
  let mut names : Std.HashSet String := {}
  for _ in [:maxMembers] do
    let n :: rest := st.pending | break
    let ir := NoemaShell.Ingest.irName n
    if names.contains ir || NoemaShell.Ingest.baseName n != n then return none
    names := names.insert ir
    match env.find? n with
    | some (.inductInfo ind) => if ind.isUnsafe then return none
    | some (.defnInfo d) =>
      if d.safety != .safe || (env.find? (n ++ `_unsafe_rec)).isSome then return none
    | _ => return none
    let (.ok (),next) ← (NoemaShell.Ingest.ingestOne n).run.run {st with pending := rest} | return none
    if next.seen.size > maxMembers then return none
    st := next
  unless st.pending.isEmpty && st.unsupported.isEmpty do return none
  return some st.decls.toList

private def agrees (env : Environment) (pre : String) (d : DefinitionVal)
    (domains : List Domain) (resultTy : Lean.Expr) (args : List DataVal) (result : DataVal) : Bool := Id.run do
  unless args.length == domains.length do return false
  let mut source := mkConst d.name
  for dom in domains, arg in args do
    let some reflected := dataTerm env pre 2 dom.source arg | return false
    source := mkApp source reflected
  let some expected := dataTerm env pre 128 resultTy result | return false
  let .ok actualTy := Lean.Kernel.check env {} source | return false
  let .ok expectedTy := Lean.Kernel.check env {} expected | return false
  return Lean.Kernel.isDefEqGuarded env {} actualTy resultTy &&
    Lean.Kernel.isDefEqGuarded env {} expectedTy resultTy &&
    Lean.Kernel.isDefEqGuarded env {} source expected

def lower? (env : Lean.Environment) (d : Lean.DefinitionVal) (pre : String) : IO (Option DataVal) := do
  let some (domains,resultTy,target,count) := signature? env d pre | return none
  unless env.find? d.name == some (.defnInfo d) && (Proof.axiomDependencies env d.name).isEmpty do return none
  let ctx : Lean.Core.Context := {fileName := d.name.toString,fileMap := FileMap.ofString ""}
  let (some decls,_) ← (decls? d.name).run'.toIO ctx {env} | return none
  let .ok objects := Noema.Ingest.translate pre decls | return none
  let id := Noema.Ingest.objId pre (NoemaShell.Ingest.irName d.name)
  let .ok p := plan (Snapshot.ofList objects) d.name.toString id | return none
  unless p.domains == domains.map (·.target) && p.result == target && p.cases.length == count do return none
  for dom in domains do
    if let .adt name [] := dom.target then
      let some (.type t) := p.program.get? name | return none
      unless t.ctors.map (·.name) == dom.constructors do return none
  let mut calls := #[]
  for args in p.cases do
    let .ok result := evaluate p args | return none
    unless (Fast.encodeDataBA result).size <= maxResultBytes &&
        agrees env pre d domains resultTy args result do return none
    calls := calls.push (row args result)
  let table := DataVal.con tableTy 0 [strD d.name.toString,strD id,strD p.digest,SourceSeq.pack calls]
  return some (packProgram table p.program.entries)

end LeanElab.Enumerated
