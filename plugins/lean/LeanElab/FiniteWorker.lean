import LeanElab.Finite
import LeanElab.DataReflection
import LeanElab.EnumeratedWorker
import LeanElab.StructuralWorker

namespace LeanElab.Finite
open Lean Noema Noema.Layer1 LeanElab.DataReflection
open Noema.Json (J)

private def domains (d : DefinitionVal) : Option (List String) := do
  guard (d.safety == .safe && d.levelParams.isEmpty)
  let mut ty := d.type
  let mut dom := #[]
  for _ in [:7] do
    let .forallE _ arg body _ := ty | break
    guard (arg.isConst && (Symbolic.carrier arg.constName!.toString).isSome)
    dom := dom.push arg.constName!.toString
    ty := body
  guard ([``Bool,``Unit,``Nat,``Int,``String,``Char,``UInt8,``UInt16,``UInt32,``UInt64].any ty.isConstOf)
  return dom.toList

/-- Preserve compiler let bindings (including shared tails of long lists)
and composition of closed data values. Only a completely evaluated, typed
tree that rechecks against the original Lean definition can qualify. -/
private def constructorData (env : Environment) (d : DefinitionVal) : Bool := Id.run do
  unless d.safety == .safe && d.levelParams.isEmpty do return false
  let .const ty _ := (headType env d.type).getAppFn | return false
  if NoemaShell.Ingest.builtinRepr ty then return false
  let some (.inductInfo ind) := env.find? ty | return false
  if ind.isUnsafe || ind.numIndices != 0 || ind.type.isProp then return false
  let v := d.value.consumeMData
  if v.isLet then return true
  let .const n _ := v.getAppFn | return false
  if n == ``HAppend.hAppend || n == ``List.append then return ty == ``List
  match env.find? n with
  | some (.ctorInfo c) => return c.induct == ty
  | some (.defnInfo _) => return v.isConst
  | _ => return false

private def dataDecls (root : Name) : MetaM (Option (List Noema.Ingest.IngestDecl)) := do
  let env ← getEnv
  let mut st : NoemaShell.Ingest.St := {pending := [root],seen := {root}}
  for _ in [:128] do
    let n :: rest := st.pending | return some st.decls.toList
    match env.find? n with
    | some (.inductInfo _) => pure ()
    | some (.defnInfo d) =>
      unless d.safety == .safe && (n == ``List.append || env.isProjectionFn n || constructorData env d ||
          (!d.type.isForall && (domains d).isSome && d.value.consumeMData.isLit)) do return none
    | _ => return none
    let (.ok (),next) ← (NoemaShell.Ingest.ingestOne n).run.run {st with pending := rest} | return none
    st := next
  return none

private def lowerData (env : Environment) (d : DefinitionVal) (pre : String) : IO (Option DataVal) := do
  let ctx : Lean.Core.Context := {fileName := d.name.toString,fileMap := FileMap.ofString ""}
  let (some decls,_) ← (dataDecls d.name).run'.toIO ctx {env} | return none
  let .ok objects := Noema.Ingest.translate pre decls | return none
  let snap := Snapshot.ofList objects
  if let .error _ := Check.checkSnapshot snap then return none
  let id := Noema.Ingest.objId pre (NoemaShell.Ingest.irName d.name)
  let some (.defn body) := snap.get? id | return none
  let some result := dataResult snap id | return none
  let some term := dataTerm env pre 512 d.type result | return none
  let .ok ty := Lean.Kernel.check env {} term | return none
  unless Lean.Kernel.isDefEqGuarded env {} ty d.type &&
      Lean.Kernel.isDefEqGuarded env {} term d.value do return none
  let table := DataVal.con dataTy 0 [strD d.name.toString,strD id,
    strD (Hash.contentIdOfBA (.defn body)).hex,bytesD (Fast.encodeDataBA result)]
  return some (packProgram table objects)

/-- Bound the worklist before following dependencies. Symbolic composition
can only use monomorphic scalar definitions. Finite evaluation can use
additional data types, but its closed program must fit the same bound. -/
private def scalarDecls (root : Name) (finite : Bool) :
    MetaM (Option (List Noema.Ingest.IngestDecl)) := do
  let env ← getEnv
  let mut st : NoemaShell.Ingest.St := {pending := [root], seen := {root}}
  for _ in [:128] do
    let n :: rest := st.pending | return some st.decls.toList
    if !finite then
      let some (.defnInfo d) := env.find? n | return none
      unless (domains d).isSome do return none
    let (.ok (),next) ← (NoemaShell.Ingest.ingestOne n).run.run {st with pending := rest} | return none
    st := next
  return none

private def lower (env : Environment) (d : DefinitionVal) (dom : List String)
    (pre : String) : IO (Option DataVal) := do
  let resultTy := dom.foldl (fun t _ => t.bindingBody!) d.type
  -- Reducing a chain of closed string appends in the kernel materializes
  -- every intermediate prefix. Compare such bodies symbolically instead.
  let finite := if resultTy.isConstOf ``String && !(d.value.consumeMData matches .lit (.strVal _))
    then none else (inputs dom).toOption
  let n := d.name
  let ctx : Lean.Core.Context := {fileName := n.toString,fileMap := FileMap.ofString ""}
  let ir := NoemaShell.Ingest.irName n
  let (some decls,_) ← (scalarDecls n finite.isSome).run'.toIO ctx {env} | return none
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
      let result := resultTy.constName!.toString
      let some term := reflectBody body dom result snap | return none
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
    unless d.safety == .safe && d.levelParams.isEmpty && env.find? d.name == some ci do continue
    if (rangeOf env ci).isNone then
      -- Generated projections must belong to a source-declared type in
      -- this module, even when Lean gives them no independent span.
      let some pr := env.getProjectionFnInfo? d.name | continue
      let some (.ctorInfo ctor) := env.find? pr.ctorName | continue
      let some owner := env.find? ctor.induct | continue
      unless env.getModuleIdxFor? d.name == env.getModuleIdxFor? owner.name &&
          (rangeOf env owner).isSome do continue
    let dom := domains d
    unless dom.isSome || d.type.isForall || constructorData env d do continue
    if verbose then IO.eprintln s!"  translating {d.name}"
    try
      let pre := "lean.eval." ++ digest
      let mut checked ← match dom with
        | some ds => lower env d ds pre
        | none => if d.type.isForall then pure none else lowerData env d pre
      if checked.isNone && d.type.isForall then
        checked ← Enumerated.lower? env d pre
      if checked.isNone && d.type.isForall then
        checked ← Structural.lower? env d pre
      if let some v := checked then
        unless (Proof.axiomDependencies env d.name).all
            (fun n => [``propext,``Classical.choice,``Quot.sound].contains n) do continue
        tables := tables.push v
    catch e =>
      if verbose then IO.eprintln s!"  unsupported {d.name}: {e}"
  return tables

end LeanElab.Finite
