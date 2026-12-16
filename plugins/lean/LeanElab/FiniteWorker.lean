import LeanElab.Finite
import LeanElab.Proof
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

/-- The result carrier selects candidates. A constructor tree can come from
an application, a lambda passed to a fold, or a shared compiler let. -/
private def closedData (env : Environment) (d : DefinitionVal) : Bool := Id.run do
  unless d.safety == .safe && d.levelParams.isEmpty do return false
  let t := headType env d.type
  let .const ty _ := t.getAppFn | return false
  if NoemaShell.Ingest.builtinRepr ty then return false
  let some (.inductInfo ind) := env.find? ty | return false
  return !ind.isUnsafe && ind.numIndices == 0 && !ind.type.isProp && t.getAppNumArgs == ind.numParams

private def bounded (e : Lean.Expr) (nodes : Nat := 16384) : Bool := Id.run do
  if e.approxDepth > 1024 then return false
  let mut work := [e]
  for _ in [:nodes] do
    let v :: rest := work | return true
    work := match v with
      | .app a b | .lam _ a b _ | .forallE _ a b _ => a :: b :: rest
      | .letE _ t x b _ => t :: x :: b :: rest
      | .mdata _ b | .proj _ _ b => b :: rest
      | _ => rest
  return work.isEmpty

private def supported (env : Environment) (d : DefinitionVal) (finite closedRoot : Bool) : Bool := Id.run do
  -- A closed table repeats implicit type arguments at each constructor.
  -- Allow extra source nodes once at the entry point, never per dependency.
  -- Evaluation and the expanded value still have independent limits.
  let nodes := if closedRoot then 65536 else 16384
  unless d.safety == .safe && !NoemaShell.Ingest.isMachinery d.name &&
      !NoemaShell.Ingest.hasInstBinder d.type && bounded d.type && bounded d.value nodes &&
      (Proof.axiomDependencies env d.name).all Proof.allowed.contains do return false
  -- The frontend can recover recursive equations from a compiler companion.
  -- This only supplies a candidate for bounded, exhaustive evaluation.
  let twin := d.name ++ `_unsafe_rec
  match env.find? twin with
  | none => return true
  | some (.defnInfo f) =>
    let some owner := env.getModuleIdxFor? d.name | return false
    return finite && env.getModuleIdxFor? twin == some owner && f.safety == .partial &&
      f.type == d.type && f.levelParams == d.levelParams && bounded f.value
  | _ => return false

/-- Symbolic specialization must be acyclic even when a recursive edge is
hidden in an unused function argument. Type declarations are not calls. -/
private def acyclic (ds : Array Noema.Ingest.IngestDecl) : Bool := Id.run do
  let mut done : Std.HashSet String := {}
  for d in ds do
    if d matches .type .. then done := done.insert d.name
  for _ in [:ds.size] do
    let before := done.size
    for d in ds do
      if !done.contains d.name && d.refs.all done.contains then done := done.insert d.name
    if done.size == before then break
  return done.size == ds.size

/-- Only a closed call or a complete finite table can use recursive
equations. All other functions must specialize to a bounded symbolic
program. Each helper is translated with its own type parameters. -/
private def declarations (root : Name) (finite : Bool) : MetaM (Option (List Noema.Ingest.IngestDecl)) := do
  let env ← getEnv
  let mut st : NoemaShell.Ingest.St := {pending := [root],seen := {root}}
  let mut names : Std.HashSet String := {}
  for _ in [:128] do
    let n :: rest := st.pending | break
    let ir := NoemaShell.Ingest.irName n
    if names.contains ir || NoemaShell.Ingest.baseName n != n then return none
    names := names.insert ir
    match env.find? n with
    | some (.inductInfo ind) =>
      if ind.isUnsafe || ind.numIndices != 0 || ind.numParams > 32 || ind.ctors.length > 512 then return none
      for ctor in ind.ctors do
        let some (.ctorInfo c) := env.find? ctor | return none
        if c.isUnsafe || c.numFields > 128 || !bounded c.type then return none
    | some (.defnInfo d) =>
      unless supported env d finite (n == root && finite && !d.type.isForall) do return none
    | _ => return none
    let (.ok (),next) ← (NoemaShell.Ingest.ingestOne n).run.run {st with pending := rest} | return none
    if next.seen.size > 128 || !next.unsupported.isEmpty then return none
    st := next
  unless st.pending.isEmpty && (finite || acyclic st.decls) do return none
  return some st.decls.toList

private def lowerData (env : Environment) (d : DefinitionVal) (pre : String) : IO (Option DataVal) := do
  let ctx : Lean.Core.Context := {fileName := d.name.toString,fileMap := FileMap.ofString ""}
  let (some decls,_) ← (declarations d.name true).run'.toIO ctx {env} | return none
  let .ok objects := Noema.Ingest.translate pre decls | return none
  let snap := Snapshot.ofList objects
  if let .error _ := Check.checkSnapshot snap then return none
  unless (Check.wfSnapshot snap).isEmpty do return none
  let id := Noema.Ingest.objId pre (NoemaShell.Ingest.irName d.name)
  let some (.defn body) := snap.get? id | return none
  unless body.params == 0 && (body.ty matches .adt ..) do return none
  let some result := closedResult snap.toProgram id body.ty | return none
  unless checkedClosed env d pre result do return none
  let table := DataVal.con dataTy 0 [strD d.name.toString,strD id,
    strD (Hash.contentIdOfBA (.defn body)).hex,bytesD (Fast.encodeDataBA result)]
  return some (packProgram table objects)

/-- Only the entry point needs a monomorphic first-order signature.
Symbolic reflection checks every specialized application of a helper. -/
private def scalarDecls (root : Name) (finite : Bool) :
    MetaM (Option (List Noema.Ingest.IngestDecl)) := do
  let env ← getEnv
  let some (.defnInfo d) := env.find? root | return none
  unless (domains d).isSome do return none
  declarations root finite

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
  unless (Check.wfSnapshot snap).isEmpty do return none
  let id := pre ++ "." ++ ir
  let prog := snap.toProgram
  let mut calls := #[]
  for args in finite.getD [] do
    let lits := args.map Api.encLit
    let result ← if args.isEmpty then do
        let some body := prog.def? id | return none
        let some (.lit l) := closedResult prog id body.ty | return none
        unless checkedClosed env d pre (.lit l) do return none
        pure (Api.encLit l)
      else do
        let .ok reply := Definition.compareCall env d prog id lits | return none
        let some result := reply.get? "result" | return none
        pure result
    calls := calls.push (.con callTy 0 [SourceSeq.pack (lits.toArray.map (strD ∘ J.render)),strD result.render])
  let table ← if finite.isSome then
      pure (DataVal.con tableTy 0 [strD n.toString,strD id,SourceSeq.pack (dom.toArray.map strD),
        SourceSeq.pack calls])
    else do
      let some (.defn body) := snap.get? id | return none
      let result := resultTy.constName!.toString
      unless Symbolic.checkedBody env d body dom result snap do return none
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
    unless dom.isSome || d.type.isForall || closedData env d do continue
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
        unless (Proof.axiomDependencies env d.name).all Proof.allowed.contains do continue
        tables := tables.push v
    catch e =>
      if verbose then IO.eprintln s!"  unsupported {d.name}: {e}"
  return tables

end LeanElab.Finite
