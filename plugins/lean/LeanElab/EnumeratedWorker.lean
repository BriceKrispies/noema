import LeanElab.Enumerated
import LeanElab.DataReflection
import LeanElab.BlockerWorker
import LeanElab.FiniteAudit

/-! Check every application of a translated finite-domain Lean function
against its logical definition. No compiled implementation is invoked. -/
namespace LeanElab.Enumerated
open Lean Noema Noema.Layer1
open LeanElab.DataReflection
open Blocker (stop)

private structure Domain where
  source : Lean.Expr
  target : Ty
  declarations : List (String × TypeDecl)
  values : List DataVal

/-- Translate a first-order type independently, including the *generic*
constructor fields. The field at position i sees i previous field binders
above its parameters. References to these fields would be dependent types. -/
private def carrier? (env : Environment) (pre : String) (arity previous : Nat) :
    Nat → Lean.Expr → Option Ty
  | 0,_ => none
  | fuel+1,t => do
    let t := headType env t
    if let .bvar i := t then
      guard (previous <= i && i < previous+arity)
      return .tvar (previous+arity-i-1)
    if t.isConstOf ``Nat || t.isConstOf ``Int then return .int
    if t.isConstOf ``Bool then return .bool
    if t.isConstOf ``Unit then return .unit
    if t.isConstOf ``Char then return .char
    if t.isConstOf ``String then return .str
    if t.isConstOf ``UInt8 then return .u8
    if t.isConstOf ``UInt16 then return .u16
    if t.isConstOf ``UInt32 then return .u32
    if t.isConstOf ``UInt64 then return .u64
    let .const n _ := t.getAppFn | none
    guard (!NoemaShell.Ingest.builtinRepr n)
    let some (.inductInfo ind) := env.find? n | none
    guard (!ind.isUnsafe && !ind.type.isProp && ind.numIndices == 0 && ind.numParams == t.getAppNumArgs)
    let args ← t.getAppArgs.toList.mapM (carrier? env pre arity previous fuel)
    return .adt (Noema.Ingest.objId pre (NoemaShell.Ingest.irName n)) args

/-- The worker builds the product left to right from Lean constructors.
Replay independently folds the Noema fields in the opposite direction. -/
private def extend (cases : Array (List DataVal)) (values : List DataVal) :
    Option (Array (List DataVal)) := do
  guard (!values.isEmpty && cases.size * values.length <= maxCases)
  let mut next := #[]
  for xs in cases do
    for v in values do next := next.push (xs ++ [v])
  return next

private def domain? (env : Environment) (pre : String) :
    Nat → Nat → Lean.Expr → Option (Domain × Nat)
  | 0,_,_ | _,0,_ => none
  | depth+1,n+1,ty => do
    let t := headType env ty
    if t.isConstOf ``Bool then return (⟨t,.bool,[],[.lit (.bool false),.lit (.bool true)]⟩,n)
    if t.isConstOf ``Unit then return (⟨t,.unit,[],[.lit .unit]⟩,n)
    let .const name levels := t.getAppFn | none
    guard (!NoemaShell.Ingest.builtinRepr name)
    let some (.inductInfo ind) := env.find? name | none
    let params := t.getAppArgs
    guard (!ind.isUnsafe && !ind.isRec && !ind.type.isProp && ind.numIndices == 0 &&
      ind.numParams == params.size && params.size <= maxArity && !ind.ctors.isEmpty &&
      ind.ctors.length <= maxCases && ind.levelParams.length == levels.length)
    let id := Noema.Ingest.objId pre (NoemaShell.Ingest.irName name)
    let mut remaining := n
    let mut decls := #[]
    let mut args := #[]
    for param in params do
      let (a,left) ← domain? env pre depth remaining param
      remaining := left
      args := args.push a.target
      decls := decls ++ a.declarations.toArray
    let mut ctors := #[]
    let mut values := #[]
    for ctor in ind.ctors, k in [:ind.ctors.length] do
      let some (.ctorInfo c) := env.find? ctor | none
      guard (!c.isUnsafe && c.induct == name && c.cidx == k && c.numParams == ind.numParams &&
        c.numFields <= maxArity && c.levelParams.length == levels.length)
      let mut raw := c.type.instantiateLevelParams c.levelParams levels
      let mut sig := raw
      for param in params do
        let .forallE _ sort body _ := sig | none
        let .forallE _ _ template _ := raw | none
        guard sort.isSort
        sig := body.instantiate1 param
        raw := template
      let mut templates := #[]
      let mut tuples := #[[]]
      for i in [:c.numFields] do
        let .forallE _ field body bi := sig | none
        let .forallE _ scheme other _ := raw | none
        guard (!bi.isInstImplicit && !body.hasLooseBVars)
        let template ← carrier? env pre ind.numParams i maxDomainDepth scheme
        let (child,left) ← domain? env pre depth remaining field
        guard (template.subst args.toList == child.target)
        remaining := left
        templates := templates.push template
        decls := decls ++ child.declarations.toArray
        tuples ← extend tuples child.values
        sig := body
        raw := other
      guard (sig == t && values.size + tuples.size <= maxCases)
      ctors := ctors.push (CtorDecl.mk ctor.toString templates.toList)
      for fields in tuples do values := values.push (DataVal.con id k fields)
    let td := TypeDecl.mk ind.numParams ctors.toList
    return (⟨t,.adt id args.toList,(id,td) :: decls.toList,values.toList⟩,remaining)

/-- Reject irrelevant signatures before traversing any definition body.
Instantiated data results are allowed, dependent binders are not. -/
private def signature? (env : Environment) (d : DefinitionVal) (pre : String) :
    Option (List Domain × Lean.Expr × Ty × List (List DataVal)) := do
  guard (d.safety == .safe && d.levelParams.isEmpty && d.type.isForall)
  let mut ty := d.type
  let mut cases := #[[]]
  let mut budget := maxDomainNodes
  let mut args := #[]
  for _ in [:maxArity] do
    let .forallE _ dom body bi := ty | break
    guard (!bi.isInstImplicit && !body.hasLooseBVars)
    let (a,left) ← domain? env pre maxDomainDepth budget dom
    cases ← extend cases a.values
    budget := left
    args := args.push a
    ty := body.consumeMData
  let result ← carrier? env pre 0 0 64 ty
  guard ((result matches .adt ..) || args.any (fun a => !a.declarations.isEmpty))
  return (args.toList,ty,result,cases.toList)

/-- Follow the normal ingestion worklist up to a fixed closure bound. No
unsafe recursion twin, unresolved dependency or unsupported declaration can
supply an executable member. The kernel checks the original application. -/
private def decls (root : Name) : ExceptT Blocker MetaM (List Noema.Ingest.IngestDecl) := do
  let env ← getEnv
  let mut st : NoemaShell.Ingest.St := {pending := [root],seen := {root}}
  let mut names : Std.HashSet String := {}
  for _ in [:maxMembers] do
    let n :: rest := st.pending | break
    let ir := NoemaShell.Ingest.irName n
    if names.contains ir || NoemaShell.Ingest.baseName n != n then
      stop "dependency" "ambiguous-name" "A dependency lacks a unique canonical IR name" n.toString
    names := names.insert ir
    match env.find? n with
    | some (.inductInfo ind) =>
      if ind.isUnsafe then stop "dependency" "unsafe-inductive" "Unsafe inductive declaration" n.toString
    | some (.defnInfo d) =>
      if d.safety != .safe then
        stop "dependency" "unsafe-dependency" "Expected a safe total definition" n.toString
      if (env.find? (n ++ `_unsafe_rec)).isSome then
        stop "dependency" "enumerated-recursion" "A recursive companion cannot supply an enumeration" n.toString
    | _ => stop "dependency" "unsupported-dependency" "Expected an inductive type or definition" n.toString
    st ← Blocker.ingest n {st with pending := rest}
    if st.seen.size > maxMembers then
      stop "dependency" "dependency-limit" s!"More than {maxMembers} enumerated members" n.toString
  unless st.pending.isEmpty do stop "dependency" "dependency-limit" "Unprocessed enumerated declarations"
  return st.decls.toList

private def agrees (env : Environment) (pre : String) (d : DefinitionVal)
    (domains : List Domain) (resultTy : Lean.Expr) (args : List DataVal) (result : DataVal) : Bool := Id.run do
  unless args.length == domains.length do return false
  let mut source := mkConst d.name
  for dom in domains, arg in args do
    let some reflected := dataTerm env pre maxDomainDepth dom.source arg | return false
    source := mkApp source reflected
  let some expected := dataTerm env pre 128 resultTy result | return false
  let .ok actualTy := Lean.Kernel.check env {} source | return false
  let .ok expectedTy := Lean.Kernel.check env {} expected | return false
  return Lean.Kernel.isDefEqGuarded env {} actualTy resultTy &&
    Lean.Kernel.isDefEqGuarded env {} expectedTy resultTy &&
    Lean.Kernel.isDefEqGuarded env {} source expected

def attemptAudited (audit : Finite.Audit) (d : Lean.DefinitionVal) (pre : String) : ExceptT Blocker IO DataVal := do
  let env := audit.env
  let some (domains,resultTy,target,cases) := signature? env d pre
    | stop "signature" "enumerated-signature" "Cannot derive a bounded finite input product and data result"
  unless env.find? d.name == some (.defnInfo d) do
    stop "eligibility" "declaration-mismatch" "Declaration differs from the environment"
  let assumptions ← match audit.axioms d.name with
    | .ok axs => pure axs
    | .error why => stop "dependency" "invalid-axiom-closure" why d.name.toString
  if let some ax := (assumptions.qsort Name.lt)[0]? then
    stop "dependency" "enumeration-axiom" "Enumeration requires an axiom-free definition" ax.toString
  let ctx : Lean.Core.Context := {fileName := d.name.toString,fileMap := FileMap.ofString ""}
  let (found,_) ← (decls d.name).run.run'.toIO ctx {env}
  let objects ← Blocker.translate pre (← ofExcept found)
  let id := Noema.Ingest.objId pre (NoemaShell.Ingest.irName d.name)
  let p ← match plan (Snapshot.ofList objects) d.name.toString id with
    | .ok p => pure p
    | .error msg => stop "validation" "enumeration-plan" msg
  unless p.domains == domains.map (·.target) && p.result == target && p.cases == cases do
    stop "validation" "enumeration-product" "The independent Noema and Lean domains or result carriers differ"
  for dom in domains do
    for (name,td) in dom.declarations do
      unless p.program.get? name == some (.type td) do
        stop "validation" "enumeration-layout" s!"Mismatched enumeration type {name}"
  let mut calls := #[]
  for args in p.cases do
    let result ← match evaluate p args with
      | .ok result => pure result
      | .error msg => stop "evaluation" "enumerated-call" s!"Case {calls.size+1}: {msg}"
    unless (Fast.encodeDataBA result).size <= maxResultBytes do
      stop "evaluation" "result-limit" s!"Case {calls.size+1} exceeds {maxResultBytes} result bytes"
    unless agrees env pre d domains resultTy args result do
      stop "kernel" "enumerated-agreement" s!"Could not reflect and certify case {calls.size+1}"
    calls := calls.push (row args result)
  let table := DataVal.con tableTy 0 [strD d.name.toString,strD id,strD p.digest,SourceSeq.pack calls]
  return packProgram table p.program.entries

def attempt (env : Lean.Environment) (d : Lean.DefinitionVal) (pre : String) : ExceptT Blocker IO DataVal :=
  attemptAudited (Finite.Audit.create env #[d.name]) d pre

def lower? (env : Lean.Environment) (d : Lean.DefinitionVal) (pre : String) : IO (Option DataVal) := do
  return (← (attempt env d pre).run).toOption

end LeanElab.Enumerated
