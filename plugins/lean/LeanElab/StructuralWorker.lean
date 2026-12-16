import LeanElab.Structural
import LeanElab.DataReflection
import LeanElab.BlockerWorker

/-! Invert a checked Noema structural program at its Lean domain and range.
Compare the result against the original safe kernel declaration, either as
a whole or by all its constructor equations at the decreasing parameter. -/
namespace LeanElab.Structural
open Lean Noema Noema.Layer1
open LeanElab.DataReflection
open Blocker (stop)

private structure Root where
  name : Name
  domains : Array Lean.Expr
  range : Lean.Expr

private structure Context where
  env : Environment
  pre : String
  prog : Noema.Program
  domains : Array Lean.Expr
  recursiveRoot : Option Root := none

private def obj (pre : String) (n : Name) := Noema.Ingest.objId pre (NoemaShell.Ingest.irName n)

/-- Only transparent type synonyms are unfolded. No arbitrary reduction
or instance search is necessary to identify a data carrier. -/
private def expose (env : Environment) : Nat → Lean.Expr → Option Lean.Expr
  | 0,_ => none
  | n+1,e => do
    let e := e.consumeMData
    let .const name us := e.getAppFn | none
    if NoemaShell.Ingest.builtinRepr name then return e
    match env.find? name with
    | some (.inductInfo _) => return e
    | some (.defnInfo d) =>
      guard (d.safety == .safe && d.hints.isAbbrev && d.levelParams.length == us.length)
      expose env n ((d.value.instantiateLevelParams d.levelParams us).beta e.getAppArgs)
    | _ => none

private def scalar : Name → Option Ty
  | ``Nat | ``Int => some .int
  | ``Bool => some .bool
  | ``Unit | ``PUnit => some .unit
  | ``String => some .str
  | ``Char => some .char
  | ``UInt8 => some .u8
  | ``UInt16 => some .u16
  | ``UInt32 => some .u32
  | ``UInt64 => some .u64
  | ``ByteArray => some .bytes
  | _ => none

private def carrier (ctx : Context) : Nat → Lean.Expr → Option Ty
  | 0,_ => none
  | depth+1,e => do
    let e ← expose ctx.env 16 e
    let .const n us := e.getAppFn | none
    let args ← e.getAppArgs.toList.mapM (carrier ctx depth)
    if let some t := scalar n then
      guard args.isEmpty
      return t
    if n == ``Array then
      let [a] := args | none
      return .array a
    let some (.inductInfo ind) := ctx.env.find? n | none
    let id := obj ctx.pre n
    let td ← ctx.prog.type? id
    guard (!ind.isUnsafe && ind.numIndices == 0 && us.length == ind.levelParams.length &&
      ind.numParams == args.length && td.arity == ind.numParams)
    return .adt id args

private structure Constructor where
  owner : Name
  head : Lean.Expr
  fields : Array Lean.Expr

/-- Recover the actual constructor and every closed, nondependent field type
from the environment. Cross-check index, arity and order against Noema. -/
private def checkConstructor (ctx : Context) (ty : Lean.Expr) (ts : List Ty)
    (k : Nat) (cname : Name) (cd : CtorDecl) : Option Constructor := do
  let .const n us := ty.getAppFn | none
  let some (.ctorInfo c) := ctx.env.find? cname | none
  guard (!c.isUnsafe && c.induct == n && c.cidx == k && c.numParams == ts.length &&
    c.levelParams.length == us.length && c.numFields == cd.fields.length && cname.toString == cd.name)
  let mut sig := c.type.instantiateLevelParams c.levelParams us
  let mut head := mkConst cname us
  for x in ty.getAppArgs do
    let .forallE _ _ body _ := sig | none
    head := mkApp head x
    sig := body.instantiate1 x
  let mut fields := #[]
  for field in cd.inst ts do
    let .forallE _ dom body _ := sig | none
    guard (!body.hasLooseBVars && carrier ctx 32 dom == some field)
    fields := fields.push dom
    sig := body
  guard (sig == ty)
  return ⟨n,head,fields⟩

private def constructor (ctx : Context) (ty : Lean.Expr) (k : Nat) : Option Constructor := do
  let ty ← expose ctx.env 16 ty
  let .const n _ := ty.getAppFn | none
  let .adt id ts ← carrier ctx 32 ty | none
  let td ← ctx.prog.type? id
  let some (.inductInfo ind) := ctx.env.find? n | none
  guard (td.ctors.length == ind.ctors.length)
  checkConstructor ctx ty ts k (← ind.ctors[k]?) (← td.ctors[k]?)

private structure Builder where
  seen : Std.HashMap Lean.Expr Nat := {}
  nodes : Array Shape := #[]
  work : Nat := 0

/-- A carrier's identity includes its instantiated source arguments. Expose
safe abbreviations there too, without erasing distinctions such as Nat and
Int. Charge every occurrence in the expanded type and leave recursive
constructor fields to the graph builder. -/
private def normalizeCarrier (env : Environment) : Nat → Lean.Expr → StateT Nat Option Lean.Expr
  | 0,_ => failure
  | depth+1,x => do
    let left+1 ← get | failure
    set left
    let some ty := expose env 16 x | failure
    let args ← ty.getAppArgs.mapM (normalizeCarrier env depth)
    return mkAppN ty.getAppFn args

/-- Retain the source carrier even for fields the function never reads.
Register the node before its children, so an occurrence of List α in the
tail of a cons cell reuses the same concrete carrier. -/
private def intern (ctx : Context) : Nat → Lean.Expr → StateT Builder Option Nat
  | 0,_ => failure
  | depth+1,x => do
    let b ← get
    guard (b.work < maxLayoutWork)
    set {b with work := b.work + 1}
    let some ty := (normalizeCarrier ctx.env 32 x).run' 4096 | failure
    guard (ty == x || Lean.Kernel.isDefEqGuarded ctx.env {} ty x)
    let state ← get
    if let some i := state.seen[ty]? then return i
    let some t := carrier ctx 32 ty | failure
    let i := state.nodes.size
    guard (i < maxLayoutNodes)
    set {state with seen := state.seen.insert ty i, nodes := state.nodes.push default}
    let params ← ty.getAppArgs.toList.mapM (intern ctx depth)
    let mut branches := #[]
    let mut tag := ty.getAppFn.constName!.toString
    if let .adt id ts := t then
      tag := id
      let some td := ctx.prog.type? id | failure
      let some (.inductInfo ind) := ctx.env.find? ty.getAppFn.constName! | failure
      -- Check both lengths before the lockstep traversal. Indexing two
      -- linked lists once per constructor would be quadratic in the width.
      let count := td.ctors.length
      let b ← get
      guard (count == ind.ctors.length && b.work + count ≤ maxLayoutWork)
      set {b with work := b.work + count}
      for cname in ind.ctors, cd in td.ctors, k in [:count] do
        let some c := checkConstructor ctx ty ts k cname cd | failure
        branches := branches.push (← c.fields.toList.mapM (intern ctx depth))
    modify fun b => {b with nodes := b.nodes.set! i ⟨tag,params,branches.toList⟩}
    return i

private def layout (ctx : Context) (roots : List Lean.Expr) : Option Layout := do
  let (ids,state) ← (roots.mapM (intern ctx 96)).run {}
  return ⟨ids,state.nodes⟩

/-- After symbolic reduction, projections are rooted only in an input.
Their Lean types are inferred from that input, independently of the requested
result type (in particular, Nat and Int have the same Noema carrier). -/
private def pathTerm (ctx : Context) : Nat → Symbol → Option (Lean.Expr × Lean.Expr)
  | 0,_ => none
  | _+1,.arg i t => do
    let ty ← ctx.domains[i]?
    guard (carrier ctx 32 ty == some t)
    return (mkBVar (ctx.domains.size - i - 1),ty)
  | depth+1,.field parent i t => do
    let (x,ty) ← pathTerm ctx depth parent
    let c ← constructor ctx ty 0
    let some (.inductInfo ind) := ctx.env.find? c.owner | none
    guard (ind.ctors.length == 1)
    let field ← c.fields[i]?
    guard (carrier ctx 32 field == some t)
    return (mkProj c.owner i x,field)
  | _,_ => none

private def lambdas (domains : Array Lean.Expr) (body : Lean.Expr) :=
  domains.foldr (fun t b => mkLambda `x .default t b) body

private def arrows (domains : Array Lean.Expr) (result : Lean.Expr) :=
  domains.foldr (fun t b => mkForall `x .default t b) result

private def within (depth nodes : Nat) (e : Lean.Expr) : Bool := Id.run do
  if e.approxDepth.toNat > depth then return false
  let mut work := [e]
  for _ in [:nodes] do
    let x :: rest := work | return true
    work := match x with
      | .app a b | .lam _ a b _ | .forallE _ a b _ => a :: b :: rest
      | .letE _ t v b _ => t :: v :: b :: rest
      | .mdata _ b | .proj _ _ b => b :: rest
      | _ => rest
  return work.isEmpty

/-- Ask the kernel to check a closed term at an explicit type. Use a
temporary declaration so that kernel reduction itself has heartbeat and
stack limits. The resulting environment is discarded on every call. -/
private def checked (env : Environment) (levels : List Name) (ty value : Lean.Expr) :
    Option Unit := do
  guard (within 384 32768 ty && within 384 32768 value)
  let decl := Declaration.defnDecl {
    name := `LeanElab.Structural._check, levelParams := levels, type := ty, value,
    hints := .opaque, safety := .safe }
  guard (checkTemporary env 2000000 512 decl)

/-- The kernel accepts reflexivity at this equality precisely when both
terms have the required type and are definitionally equal. The type is a
closed function space over checked data, with no recursive computations. -/
private def equality (env : Environment) (ty lhs rhs : Lean.Expr) : Option Unit := do
  guard (within 256 8192 ty)
  let .ok (.sort u) := Lean.Kernel.check env {} ty | none
  checked env [] (mkApp3 (mkConst ``Eq [u]) ty lhs rhs) (mkApp2 (mkConst ``Eq.refl [u]) ty lhs)

private def scalarTerm (ctx : Context) (reify : Lean.Expr → Symbol → Option Lean.Expr) :
    Nat → Symbol → Option Symbolic.Scalar
  | 0,_ => none
  | _+1,.lit l => Symbolic.literal l
  | depth+1,.compute op args name t => do
    let out ← op.apply (← args.mapM (scalarTerm ctx reify depth))
    guard (out.ty == name && Symbolic.carrier name.toString == some (name,t))
    return out
  | _+1,x@(.split _ _ _ (some name)) => do
    Symbolic.ofTerm name (← reify (mkConst name) x)
  | _+1,x@(.recur ..) => do
    let root ← ctx.recursiveRoot
    let .const name _ ← expose ctx.env 16 root.range | none
    Symbolic.ofTerm name (← reify root.range x)
  | _+1,x => do
    let (term,actual) ← pathTerm ctx 96 x
    let .const ty _ ← expose ctx.env 16 actual | none
    Symbolic.ofTerm ty term

/-- Check the eliminator equations on *arbitrary* handlers and fields.
The type and the equality of each closed lambda are checked by the kernel.
Looking up a declaration whose name ends in casesOn is insufficient. -/
private def eliminator (ctx : Context) (subject result : Lean.Expr) (shapes : Array Constructor) :
    Option Lean.Expr := do
  let ty ← expose ctx.env 16 subject
  let .const owner us := ty.getAppFn | none
  let n := mkCasesOnName owner
  let some (.defnInfo fn) := ctx.env.find? n | none
  guard (fn.safety == .safe && fn.levelParams.length == us.length + 1)
  let .ok (.sort u) := Lean.Kernel.check ctx.env {} result | none
  let motive := mkLambda `x .default ty result
  let elim := mkApp (mkAppN (mkConst n (u :: us)) ty.getAppArgs) motive
  guard (!shapes.isEmpty && shapes.size ≤ maxCaseArms)
  let minors := shapes.map fun c => arrows c.fields result
  for c in shapes, k in [:shapes.size] do
    let count := c.fields.size
    let fieldVars := (Array.range count).map fun i => mkBVar (count - 1 - i)
    let handlers := (Array.range shapes.size).map fun i => mkBVar (count + shapes.size - 1 - i)
    let some branch := handlers[k]? | none
    let scope := minors ++ c.fields
    let lhs := lambdas scope (mkAppN (mkApp elim (mkAppN c.head fieldVars)) handlers)
    let rhs := lambdas scope (mkAppN branch fieldVars)
    equality ctx.env (arrows scope result) lhs rhs
  return elim

private def reflect (ctx : Context) : Nat → Lean.Expr → Symbol → Option Lean.Expr
  | 0,_,_ => none
  | depth+1,expected,x => do
    let ty ← expose ctx.env 16 expected
    guard (carrier ctx 32 ty == some x.ty)
    let evalScalar := scalarTerm ctx (reflect ctx depth) 96
    match x with
    | .lit l => dataTerm ctx.env ctx.pre 2 ty (.lit l)
    | .arg .. | .field .. =>
      let (term,actual) ← pathTerm ctx 96 x
      if Lean.Kernel.isDefEqGuarded ctx.env {} actual ty then return term
      let .const name _ := ty | none
      Symbolic.asType name (← evalScalar x)
    | .compute .. =>
      let .const name _ := ty | none
      Symbolic.asType name (← evalScalar x)
    | .recur args _ =>
      let root ← ctx.recursiveRoot
      guard (args.length == root.domains.size)
      let mut call := mkConst root.name
      for a in args, domain in root.domains do
        call := mkApp call (← reflect ctx depth domain a)
      if Lean.Kernel.isDefEqGuarded ctx.env {} root.range ty then return call
      let .const source _ ← expose ctx.env 16 root.range | none
      let .const target _ := ty | none
      Symbolic.asType target (← Symbolic.ofTerm source call)
    | .branch cond yes no =>
      let c ← evalScalar cond
      guard (c.ty == ``Bool)
      let t ← reflect ctx depth ty yes
      let f ← reflect ctx depth ty no
      let .ok (.sort u) := Lean.Kernel.check ctx.env {} ty | none
      if let some (prop,dec) := c.decision then
        return mkApp5 (mkConst ``ite [u]) ty prop dec t f
      return mkApp4 (mkConst ``cond [u]) ty c.term t f
    | .ctor _ _ k args =>
      let c ← constructor ctx ty k
      guard (args.length == c.fields.size)
      let mut out := c.head
      for a in args, field in c.fields do
        out := mkApp out (← reflect ctx depth field a)
      return out
    | .split major arms .. =>
      let (scrut,subject) ← pathTerm ctx 96 major
      let shapes ← (Array.range arms.length).mapM (constructor ctx subject)
      let f ← eliminator ctx subject ty shapes
      let mut out := mkApp f scrut
      for arm in arms, shape in shapes do
        let inner := {ctx with domains := ctx.domains ++ shape.fields}
        let term ← reflect inner depth ty arm
        out := mkApp out (lambdas shape.fields term)
      return out

/-- The symbolic checker proved that recursive calls decrease at this
position. Assume the original function at those smaller inputs. Kernel
equality of every constructor equation then establishes agreement by
structural induction, even when the original body uses course-of-values
recursion. Quantify over every other argument, including accumulators. -/
private def equations (ctx : Context) (d : DefinitionVal) (term : Lean.Expr) (axis : Nat) :
    Option Unit := do
  let subject ← ctx.domains[axis]?
  let .adt id _ ← carrier ctx 32 subject | none
  let td ← ctx.prog.type? id
  guard (!td.ctors.isEmpty && td.ctors.length ≤ maxCaseArms)
  let root ← ctx.recursiveRoot
  let before := ctx.domains.extract 0 axis
  let after := ctx.domains.extract (axis+1) ctx.domains.size
  for k in [:td.ctors.length] do
    let c ← constructor ctx subject k
    let binders := before ++ c.fields ++ after
    let vars := (Array.range binders.size).map fun i => mkBVar (binders.size - 1 - i)
    let endFields := axis + c.fields.size
    let major := mkAppN c.head (vars.extract axis endFields)
    let args := (vars.extract 0 axis).push major ++ vars.extract endFields vars.size
    let lhs := lambdas binders (mkAppN d.value args)
    let rhs := lambdas binders (mkAppN term args)
    equality ctx.env (arrows binders root.range) lhs rhs

private def signature (env : Environment) (d : DefinitionVal) :
    Option (Array Lean.Expr × Lean.Expr) := do
  guard (d.safety == .safe && d.levelParams.isEmpty && !d.type.hasLooseBVars)
  let mut dom := #[]
  let mut ty := d.type
  for _ in [:12] do
    let .forallE _ arg rest info := ty | break
    guard (!info.isInstImplicit && !rest.hasLooseBVars)
    dom := dom.push arg
    ty := rest
  guard (!dom.isEmpty)
  let mut hasData := false
  for t in dom.push ty do
    let x ← expose env 16 t
    if !NoemaShell.Ingest.builtinRepr x.getAppFn.constName! then hasData := true
  guard hasData
  return (dom,ty)

private def bounded := within 96 1024

/-- Bound both the size of an individual declaration and the number of
declarations the translator may visit. Lean emits a partial executable
twin for recursive definitions. Permit one such helper in addition to the
root, each at the safe declaration's polymorphic type. The reducer must
eliminate the helper or establish structural descent after specialization.
All kernel equations use the original safe root. -/
private def collect (root : Name) : ExceptT Blocker MetaM (List Noema.Ingest.IngestDecl) := do
  let env ← getEnv
  let mut st : NoemaShell.Ingest.St := {pending := [root],seen := {root}}
  let mut names : Std.HashSet String := {}
  let mut recursiveHelper := false
  let mut used := 0
  for _ in [:65] do
    let n :: rest := st.pending | return st.decls.toList
    let ir := NoemaShell.Ingest.irName n
    if names.contains ir || NoemaShell.Ingest.baseName n != n then
      stop "dependency" "ambiguous-name" "A dependency lacks a unique canonical IR name" n.toString
    names := names.insert ir
    match env.find? n with
    | some (.inductInfo ind) =>
      if ind.isUnsafe then stop "dependency" "unsafe-inductive" "Unsafe inductive declaration" n.toString
      if ind.numIndices != 0 then stop "signature" "indexed-type" "Indexed inductive family" n.toString
      used := used + ind.numParams
      unless ind.numParams ≤ maxLayoutParams && used ≤ maxLayoutWork do
        stop "dependency" "layout-limit" s!"Exceeded {maxLayoutParams} parameters or {maxLayoutWork} layout units" n.toString
      for name in ind.ctors do
        let some (.ctorInfo c) := env.find? name
          | stop "dependency" "missing-constructor" "Missing constructor metadata" name.toString
        if c.isUnsafe then stop "dependency" "unsafe-constructor" "Unsafe constructor" name.toString
        let some next := chargeConstructor used c.numFields
          | stop "dependency" "layout-limit" s!"Exceeded {maxLayoutFields} fields or {maxLayoutWork} layout units" name.toString
        used := next
        unless bounded c.type do
          stop "dependency" "layout-limit" "Constructor type exceeds depth 96 or 1024 nodes" name.toString
    | some (.defnInfo fn) =>
      unless fn.safety == .safe do
        stop "dependency" "unsafe-dependency" "Expected a safe total definition" n.toString
      unless bounded fn.value && bounded fn.type do
        stop "dependency" "expression-limit" "Structural type or body exceeds depth 96 or 1024 nodes" n.toString
      if NoemaShell.Ingest.hasInstBinder fn.type then
        stop "signature" "instance-binder" "The function has an implicit typeclass argument" n.toString
      if NoemaShell.Ingest.isMachinery n then
        stop "dependency" "recursor" "Recursion machinery cannot supply executable code" n.toString
      if let some ci := env.find? (n ++ `_unsafe_rec) then
        let .defnInfo twin := ci
          | stop "dependency" "recursion-companion" "Expected a recursive definition" ci.name.toString
        if n != root then
          if recursiveHelper then
            stop "dependency" "recursive-helper-limit" "More than one recursive structural helper" n.toString
          recursiveHelper := true
        unless twin.safety == .partial && twin.all == [twin.name] &&
            twin.levelParams.length == fn.levelParams.length && twin.levelParams.length ≤ 32 &&
            bounded twin.type && bounded twin.value do
          stop "dependency" "recursion-companion" "Recursive companion failed shape or size checks" twin.name.toString
        let original := mkConst n (twin.levelParams.map Level.param)
        unless (checked env twin.levelParams twin.type original).isSome do
          stop "kernel" "recursion-companion" "Cannot confirm the recursive companion type" twin.name.toString
    | _ => stop "dependency" "unsupported-dependency" "Expected an inductive type or definition" n.toString
    st ← Blocker.ingest n {st with pending := rest}
    unless st.seen.size ≤ 64 do
      stop "dependency" "dependency-limit" "More than 64 structural members" n.toString
  stop "dependency" "dependency-limit" "Unprocessed structural declarations"

def attempt (env : Environment) (d : DefinitionVal) (pre : String) : ExceptT Blocker IO DataVal := do
  unless env.find? d.name == some (.defnInfo d) do
    stop "eligibility" "declaration-mismatch" "Declaration differs from the environment"
  let some (domains,range) := signature env d
    | stop "signature" "structural-signature" "Expected a closed first-order signature with an algebraic data type"
  let core : Lean.Core.Context := {fileName := d.name.toString,fileMap := FileMap.ofString ""}
  let (found,_) ← (collect d.name).run.run'.toIO core {env}
  let objects ← Blocker.translate pre (← ofExcept found)
  let id := obj pre d.name
  let ctx : Context := {env,pre,prog := (Snapshot.ofList objects).toProgram,domains}
  let some graph := layout ctx (range :: domains.toList)
    | stop "validation" "structural-layout" "Cannot establish matching bounded Lean and Noema carrier graphs"
  let some (table,result) := certificate d.name.toString id objects (some graph)
    | stop "validation" "structural-certificate" "The program did not pass bounded structural certification"
  unless domains.toList.mapM (carrier ctx 32) == some result.domains &&
      carrier ctx 32 range == some result.result do
    stop "validation" "structural-signature-mismatch" "The checked program and Lean signature disagree"
  let ctx := {ctx with recursiveRoot := result.recArg.map fun _ => ⟨d.name,domains,range⟩}
  let some body := reflect ctx 96 range result.body
    | stop "reflection" "structural-body" "Could not reconstruct a Lean term within the structural bounds"
  let term := lambdas domains body
  if let some axis := result.recArg then
    unless (checked env [] d.type term).isSome do
      stop "kernel" "structural-type" "Could not certify the reflected recursive function's type"
    unless (equations ctx d term axis).isSome do
      stop "kernel" "structural-equations" s!"Could not certify every constructor equation at argument {axis+1}"
  else
    unless (equality env d.type term d.value).isSome do
      stop "kernel" "structural-agreement" "Could not certify equality of the reflected structural body"
  return packProgram table objects

def lower? (env : Environment) (d : DefinitionVal) (pre : String) : IO (Option DataVal) := do
  return (← (attempt env d pre).run).toOption

end LeanElab.Structural
