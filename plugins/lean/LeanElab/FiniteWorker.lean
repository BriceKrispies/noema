import LeanElab.Finite
import LeanElab.BlockerWorker
import LeanElab.Proof
import LeanElab.DataReflection
import LeanElab.EnumeratedWorker
import LeanElab.StructuralWorker

namespace LeanElab.Finite
open Lean Noema Noema.Layer1 LeanElab.DataReflection
open Blocker (stop)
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

private def checkAxioms [Monad m] [MonadExceptOf Blocker m] (audit : Audit) (n : Name) : m Unit := do
  let assumptions ← match audit.axioms n with
    | .ok axs => pure axs
    | .error why => stop "dependency" "invalid-axiom-closure" why n.toString
  let denied := assumptions.filter (!Proof.allowed.contains ·)
  if let some ax := (denied.qsort Name.lt)[0]? then
    stop "dependency" "disallowed-axiom" s!"{n} depends on an assumption outside the allowed set" ax.toString

private def supported (audit : Audit) (d : DefinitionVal) (finite closedRoot : Bool) :
    ExceptT Blocker MetaM Unit := do
  let env := audit.env
  -- A closed table repeats implicit type arguments at each constructor.
  -- Allow extra source nodes once at the entry point, never per dependency.
  let nodes := if closedRoot then 65536 else 16384
  let name := d.name.toString
  unless d.safety == .safe do
    stop "dependency" "unsafe-dependency" "Expected a safe total definition" name
  if NoemaShell.Ingest.isMachinery d.name then
    stop "dependency" "recursor" "Recursion machinery cannot supply executable code" name
  if NoemaShell.Ingest.hasInstBinder d.type then
    stop "signature" "instance-binder" "The function has an implicit typeclass argument" name
  unless bounded d.type && bounded d.value nodes do
    stop "dependency" "expression-limit"
      s!"Definition exceeds depth 1024, 16384 type nodes or {nodes} body nodes" name
  checkAxioms audit d.name
  let twin := d.name ++ `_unsafe_rec
  match env.find? twin with
  | none => pure ()
  | some (.defnInfo f) =>
    unless finite do
      stop "dependency" "symbolic-recursion" "Scalar symbolic reflection excludes recursive companions" name
    let some owner := env.getModuleIdxFor? d.name
      | stop "dependency" "recursion-owner" "Cannot identify the recursive definition's module" name
    unless env.getModuleIdxFor? twin == some owner && f.safety == .partial &&
        f.type == d.type && f.levelParams == d.levelParams do
      stop "dependency" "recursion-companion" "Recursive companion failed identity or signature checks" twin.toString
    unless bounded f.value do
      stop "dependency" "expression-limit" "Recursive body exceeds depth 1024 or 16384 nodes" twin.toString
  | _ => stop "dependency" "recursion-companion" "Expected a recursive definition" twin.toString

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

/-- A closed call or a complete table may consider recursive equations.
Other scalar functions require a bounded acyclic symbolic program. -/
private def declarations (audit : Audit) (root : Name) (finite : Bool) :
    ExceptT Blocker MetaM (List Noema.Ingest.IngestDecl) := do
  let env ← getEnv
  let mut st : NoemaShell.Ingest.St := {pending := [root],seen := {root}}
  let mut names : Std.HashSet String := {}
  for _ in [:128] do
    let n :: rest := st.pending | break
    let ir := NoemaShell.Ingest.irName n
    if names.contains ir || NoemaShell.Ingest.baseName n != n then
      stop "dependency" "ambiguous-name" "A dependency lacks a unique canonical IR name" n.toString
    names := names.insert ir
    match env.find? n with
    | some (.inductInfo ind) =>
      if ind.isUnsafe then stop "dependency" "unsafe-inductive" "Unsafe inductive declaration" n.toString
      if ind.numIndices != 0 then stop "signature" "indexed-type" "Indexed inductive family" n.toString
      if ind.numParams > 32 || ind.ctors.length > 512 then
        stop "dependency" "layout-limit" "Type exceeds 32 parameters or 512 constructors" n.toString
      for ctor in ind.ctors do
        let some (.ctorInfo c) := env.find? ctor
          | stop "dependency" "missing-constructor" "Missing constructor metadata" ctor.toString
        if c.isUnsafe then stop "dependency" "unsafe-constructor" "Unsafe constructor" ctor.toString
        if c.numFields > 128 || !bounded c.type then
          stop "dependency" "layout-limit" "Constructor exceeds field or type bounds" ctor.toString
    | some (.defnInfo d) => supported audit d finite (n == root && finite && !d.type.isForall)
    | _ => stop "dependency" "unsupported-dependency" "Expected an inductive type or definition" n.toString
    st ← Blocker.ingest n {st with pending := rest}
    if st.seen.size > 128 then stop "dependency" "dependency-limit" "More than 128 members" n.toString
  unless st.pending.isEmpty do stop "dependency" "dependency-limit" "Unprocessed members after 128 declarations"
  unless finite || acyclic st.decls do
    stop "dependency" "symbolic-recursion" "A symbolic helper cycle remains in the lowered program"
  return st.decls.toList

private def programFor (audit : Audit) (d : DefinitionVal) (pre : String) (finite : Bool) :
    ExceptT Blocker IO (List (ObjId × SemObject) × Snapshot × String) := do
  let ctx : Lean.Core.Context := {fileName := d.name.toString,fileMap := FileMap.ofString ""}
  let (result,_) ← (declarations audit d.name finite).run.run'.toIO ctx {env := audit.env}
  let decls ← ofExcept result
  let objects ← Blocker.translate pre decls
  let snap := Snapshot.ofList objects
  if let .error issues := Check.checkSnapshot snap then
    let some (k,diag) := issues.head? | stop "validation" "type-check" "Snapshot did not type-check"
    stop "validation" "type-check" s!"{k}: {(reprStr diag).take 384}"
  if let (k,diag) :: _ := Check.wfSnapshot snap then
    stop "validation" "well-formedness" s!"{k}: {(reprStr diag).take 384}"
  return (objects,snap,Noema.Ingest.objId pre (NoemaShell.Ingest.irName d.name))

private def checkedValue (env : Environment) (d : DefinitionVal) (pre : String)
    (prog : Noema.Program) (id : String) (ty : Ty) : ExceptT Blocker IO DataVal := do
  let some result := closedResult prog id ty
    | stop "evaluation" "closed-result" "No typed first-order result under bounded reference evaluation"
  unless checkedClosed env d pre result do
    stop "kernel" "closed-agreement" "Could not reflect the result and certify its equality to the original definition"
  return result

private def lowerData (audit : Audit) (d : DefinitionVal) (pre : String) : ExceptT Blocker IO DataVal := do
  let (objects,snap,id) ← programFor audit d pre true
  let some (.defn body) := snap.get? id
    | stop "validation" "missing-entry" "The translated program has no entry point"
  unless body.params == 0 && (body.ty matches .adt ..) do
    stop "validation" "closed-data" "Expected a closed algebraic data value"
  let result ← checkedValue audit.env d pre snap.toProgram id body.ty
  let table := DataVal.con dataTy 0 [strD d.name.toString,strD id,
    strD (Hash.contentIdOfBA (.defn body)).hex,bytesD (Fast.encodeDataBA result)]
  return packProgram table objects

private def lower (audit : Audit) (d : DefinitionVal) (dom : List String)
    (pre : String) : ExceptT Blocker IO DataVal := do
  let env := audit.env
  let resultTy := dom.foldl (fun t _ => t.bindingBody!) d.type
  -- Reducing a chain of closed string appends in the kernel materializes
  -- every intermediate prefix. Compare such bodies symbolically instead.
  let finite := if resultTy.isConstOf ``String && !(d.value.consumeMData matches .lit (.strVal _))
    then none else (inputs dom).toOption
  let (objects,snap,id) ← programFor audit d pre finite.isSome
  let some (.defn body) := snap.get? id
    | stop "validation" "missing-entry" "The translated program has no entry point"
  let prog := snap.toProgram
  let mut calls := #[]
  for args in finite.getD [] do
    let lits := args.map Api.encLit
    let result ← if args.isEmpty then do
        let .lit l ← checkedValue env d pre prog id body.ty
          | stop "evaluation" "non-scalar" "A scalar result was required"
        pure (Api.encLit l)
      else do
        match Definition.compareCall env d prog id lits with
        | .error e =>
          let stage := if e.startsWith "Lean's kernel" then "kernel" else "evaluation"
          stop stage "scalar-call" s!"Case {calls.size + 1}: {e.take 384}"
        | .ok reply =>
          let some result := reply.get? "result"
            | stop "evaluation" "missing-result" "No scalar call result"
          pure result
    calls := calls.push (.con callTy 0 [SourceSeq.pack (lits.toArray.map (strD ∘ J.render)),strD result.render])
  let table ← if finite.isSome then
      pure (DataVal.con tableTy 0 [strD d.name.toString,strD id,SourceSeq.pack (dom.toArray.map strD),
        SourceSeq.pack calls])
    else do
      let result := resultTy.constName!.toString
      unless Symbolic.checkedBody env d body dom result snap do
        stop "reflection" "symbolic-body" "Bounded scalar reflection and kernel comparison did not certify the body"
      pure (DataVal.con symbolicTy 0 [strD d.name.toString,strD id,SourceSeq.pack ((result :: dom).toArray.map strD),
        strD (Hash.contentIdOfBA (.defn body)).hex])
  return packProgram table objects

/-- Explain only properties visible in the actual signature. A failed
attempt is not proof of nontermination or of inequivalence. -/
private def signatureReason (env : Environment) (d : DefinitionVal) : Blocker := Id.run do
  let mut t := d.type.consumeMData
  let mut args := #[]
  for i in [:12] do
    let .forallE _ arg body info := t | break
    let name := (arg.consumeMData.getAppFn.constName?.map Name.toString).getD ""
    if info.isInstImplicit then
      return ⟨"signature","instance-binder",s!"Argument {i+1} requires a typeclass instance",name⟩
    if body.hasLooseBVars then
      return ⟨"signature","dependent-type",s!"The remaining type depends on argument {i+1}",name⟩
    if arg.consumeMData.isForall then
      return ⟨"signature","higher-order-domain",s!"Argument {i+1} is a function",name⟩
    if arg.consumeMData.isSort then
      return ⟨"signature","type-parameter",s!"Argument {i+1} ranges over a universe",name⟩
    args := args.push arg
    t := body.consumeMData
  if t.isForall then return ⟨"signature","arity-limit","More than 12 function arguments",""⟩
  if t.isSort then return ⟨"signature","type-valued","The declaration returns a type or proposition",""⟩
  if args.size > 7 && (args.push t).all (fun a => a.isConst && (Symbolic.carrier a.constName!.toString).isSome) then
    return ⟨"signature","arity-limit","More than seven scalar arguments",""⟩
  for arg in args.push t, i in [:args.size+1] do
    let position := if i == args.size then "Result" else s!"Argument {i+1}"
    if let some n := arg.consumeMData.getAppFn.constName? then
      if [``IO, ``EIO, ``BaseIO, ``ST].contains n then
        return ⟨"signature","effectful-type",s!"{position} uses an effect carrier",n.toString⟩
    let unfolded := headType env arg
    let some name := unfolded.getAppFn.constName?
      | return ⟨"signature","unsupported-carrier",s!"{position} has no first-order type head",""⟩
    if let some (.inductInfo ind) := env.find? name then
      if ind.numIndices != 0 then
        return ⟨"signature","indexed-type",s!"{position} uses an indexed inductive family",name.toString⟩
      if ind.type.isProp then
        return ⟨"signature","proposition",s!"{position} is proposition-valued",name.toString⟩
    else if !NoemaShell.Ingest.builtinRepr name then
      return ⟨"signature","unsupported-carrier",s!"{position} does not resolve to a supported data carrier",name.toString⟩
  let name := (t.getAppFn.constName?.map Name.toString).getD ""
  if args.isEmpty then
    return ⟨"signature","unsupported-result",s!"No closed scalar or algebraic result verifier for {name}",name⟩
  return ⟨"signature","unsupported-signature",
    s!"No supported scalar, finite or structural signature for {args.size} arguments and result {name}",""⟩

/-- Recognize the kernel projection itself. Neither the declaration name nor
its erased type determines which of two same-typed fields it returns. -/
private def parametricProjection (env : Environment) (d : DefinitionVal) (pre : String) :
    Option DataVal := do
  let pr ← env.getProjectionFnInfo? d.name
  guard (pr.numParams > 0 && pr.numParams <= 32 && !pr.fromClass)
  let .ctorInfo cv ← env.find? pr.ctorName | none
  let .inductInfo iv ← env.find? cv.induct | none
  let info ← getStructureInfo? env iv.name
  let n := iv.numParams
  guard (iv.all == [iv.name] && iv.ctors == [cv.name] && !iv.isRec && !iv.isUnsafe &&
    !iv.isReflexive && iv.numIndices == 0 && iv.numNested == 0 && iv.levelParams.isEmpty &&
    cv.levelParams.isEmpty && !cv.isUnsafe && n == pr.numParams && n == cv.numParams &&
    cv.numFields <= 64 && info.parentInfo.isEmpty && info.fieldNames.size == cv.numFields &&
    info.getProjFn? pr.i == some d.name && env.getModuleIdxFor? d.name == env.getModuleIdxFor? iv.name)
  let mut family := iv.type
  let mut ctor := cv.type
  let mut ty := d.type
  let mut value := d.value
  for _ in [:n] do
    let .forallE _ a r _ := family | none
    let .forallE _ b s .implicit := ctor | none
    let .forallE _ c u .implicit := ty | none
    let .lam _ e v .default := value | none
    guard (a == mkSort .one && b == a && c == a && e == a)
    family := r
    ctor := s
    ty := u
    value := v
  let dom := mkAppN (mkConst iv.name) ((Array.range n).reverse.map mkBVar)
  let .forallE _ arg result .default := ty | none
  let .lam _ input body .default := value | none
  guard (family == mkSort .one && dom == arg && dom == input &&
    body == .proj iv.name pr.i (.bvar 0))
  let mut fields := #[]
  let mut names := #[]
  for x in info.fieldNames, i in [:cv.numFields] do
    let .forallE y a rest _ := ctor | none
    let p := iv.name ++ x
    guard (x == y && info.getProjFn? i == some p)
    let carrier ← match a with
      | .bvar j => do
        guard (i <= j && j < n + i)
        pure ("$" ++ toString (n + i - 1 - j))
      | .const _ [] => projectionCarriers.find? fun c =>
        Lean.Kernel.isDefEqGuarded env {} a (mkConst c.toName)
      | _ => none
    if i == pr.i then guard (result == (a.lowerLooseBVars i i).liftLooseBVars 0 1)
    fields := fields.push carrier
    names := names.push p.toString
    ctor := rest
  guard (ctor == dom.liftLooseBVars 0 cv.numFields)
  let shape : Projection := ⟨cv.name.toString,n,names.toList,fields.toList⟩
  let name := d.name.toString
  let id := pre ++ "." ++ name
  let objects ← shape.objects name id
  let snapshot := Snapshot.ofList objects
  guard ((Check.wfSnapshot snapshot).isEmpty)
  discard (Check.checkSnapshot snapshot).toOption
  return packProgram (shape.table name id) objects

private def attempt (audit : Audit) (d : DefinitionVal) (pre : String) : ExceptT Blocker IO DataVal := do
  let env := audit.env
  unless env.find? d.name == some (.defnInfo d) do
    stop "eligibility" "declaration-mismatch" "Compiler declaration differs from the environment"
  match d.safety with
  | .unsafe => stop "eligibility" "unsafe-definition" "Unsafe definitions cannot supply kernel agreement"
  | .partial => stop "eligibility" "partial-definition" "Partial definitions lack a total body for kernel comparison"
  | .safe => pure ()
  unless d.levelParams.isEmpty do
    stop "signature" "polymorphic-definition" s!"Entry point has {d.levelParams.length} universe parameters"
  if let some program := parametricProjection env d pre then return program
  let mut failure? := none
  if let some dom := domains d then
    match ← liftM (m := IO) (lower audit d dom pre).run with
    | .ok v => return v
    | .error reason => failure? := some reason
  if !d.type.isForall then
    if let some reason := failure? then throwThe Blocker reason
    if closedData env d then return ← lowerData audit d pre
    throwThe Blocker (signatureReason env d)
  -- The more general verifier can still certify a function if a previous
  -- strategy failed. Preserve the first applicable failure when all fail.
  match ← liftM (m := IO) (Enumerated.attemptAudited audit d pre).run with
  | .ok v => return v
  | .error reason =>
    if failure?.isNone && reason.code != "enumerated-signature" then failure? := some reason
  match ← liftM (m := IO) (Structural.attempt env d pre).run with
  | .ok v => return v
  | .error reason =>
    if failure?.isNone && reason.code != "structural-signature" then failure? := some reason
  if let some reason := failure? then throwThe Blocker reason
  throwThe Blocker (signatureReason env d)

/-- A spanless definition can belong to an independently regenerated
deriving group, or be a projection of a source type in its own module.
Either origin only makes it a candidate for ordinary verification. -/
private def sourceMember (env : Environment) (ci : ConstantInfo) (derived : NameSet) : Bool := Id.run do
  if (rangeOf env ci).isSome then return true
  let .defnInfo d := ci | return false
  if derived.contains d.name then return true
  let some pr := env.getProjectionFnInfo? d.name | return false
  let some (.ctorInfo ctor) := env.find? pr.ctorName | return false
  let some owner := env.find? ctor.induct | return false
  return env.getModuleIdxFor? d.name == env.getModuleIdxFor? owner.name && (rangeOf env owner).isSome

private def verifyOne (audit : Audit) (ci : ConstantInfo) (pre : String) : ExceptT Blocker IO DataVal := do
  match ci with
  | .defnInfo d =>
    let v ← attempt audit d pre
    checkAxioms audit d.name
    return v
  | .opaqueInfo _ => stop "eligibility" "opaque-declaration" "An opaque declaration has no unfoldable logical definition"
  | .axiomInfo _ => stop "eligibility" "axiom-declaration" "An assumption has no executable definition"
  | .inductInfo _ =>
    stop "eligibility" "inductive-declaration" "Checking individual uses does not verify the entire inductive declaration"
  | _ => stop "eligibility" "unsupported-declaration" "Unsupported executable declaration kind"

/-- Return the original verified programs and one diagnostic per rejected
source declaration. Only pass derived names replayed against this module
and environment. Unattributed helpers are checked through their callers. -/
def diagnoseAudited (audit : Audit) (defs : Array ConstantInfo) (digest : String)
    (derived : NameSet := {}) :
    IO (Array DataVal × Array DataVal) := do
  let env := audit.env
  let mut tables := #[]
  let mut blockers := #[]
  let mut seen : NameSet := {}
  let verbose := (← IO.getEnv "NOEMA_CATALOG_TRACE") == some "1"
  let pre := "lean.eval." ++ digest
  for ci in defs do
    unless ci matches .defnInfo _ | .opaqueInfo _ | .axiomInfo _ | .inductInfo _ do continue
    unless !seen.contains ci.name && sourceMember env ci derived do continue
    seen := seen.insert ci.name
    if verbose then IO.eprintln s!"  translating {ci.name}"
    let checked ← try (verifyOne audit ci pre).run catch _ =>
      pure (.error ⟨"worker","verification-exception","The verifier raised an exception before producing evidence",""⟩)
    match checked with
    | .ok table => tables := tables.push table
    | .error b =>
      if verbose then IO.eprintln s!"  unsupported {ci.name}: {b.code} ({b.detail})"
      blockers := blockers.push (b.record ci.name)
  return (tables,blockers)

def diagnose (env : Environment) (defs : Array ConstantInfo) (digest : String)
    (derived : NameSet := {}) : IO (Array DataVal × Array DataVal) :=
  diagnoseAudited (Audit.create env (Audit.roots defs)) defs digest derived

/-- Only programs that survived translation, snapshot checking, reduction
and Lean kernel equality on all inputs are exported as agreements. -/
def verified (env : Environment) (defs : Array ConstantInfo) (digest : String)
    (derived : NameSet := {}) : IO (Array DataVal) := do
  return (← diagnose env defs digest derived).1

end LeanElab.Finite
