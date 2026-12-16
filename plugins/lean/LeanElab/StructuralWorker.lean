import LeanElab.Structural
import LeanElab.DataReflection

/-! Invert a checked Noema structural program at its Lean domain and range.
The only use of the original body in the comparison is the final kernel
definitional equality. Neither the spelling of an accessor nor a test input
determines which field is selected. -/
namespace LeanElab.Structural
open Lean Noema Noema.Layer1
open LeanElab.DataReflection

private structure Context where
  env : Environment
  pre : String
  prog : Noema.Program
  domains : Array Lean.Expr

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
      ind.numParams == args.length && td.arity == ind.numParams && td.ctors.length == ind.ctors.length)
    return .adt id args

private structure Constructor where
  owner : Name
  head : Lean.Expr
  fields : Array Lean.Expr

/-- Recover the actual constructor and every closed, nondependent field type
from the environment. Cross-check index, arity and order against Noema. -/
private def constructor (ctx : Context) (ty : Lean.Expr) (k : Nat) : Option Constructor := do
  let ty ← expose ctx.env 16 ty
  let .const n us := ty.getAppFn | none
  let .adt id ts ← carrier ctx 32 ty | none
  let td ← ctx.prog.type? id
  let cd ← td.ctors[k]?
  let some (.inductInfo ind) := ctx.env.find? n | none
  let cname ← ind.ctors[k]?
  let some (.ctorInfo c) := ctx.env.find? cname | none
  guard (!c.isUnsafe && c.induct == n && c.cidx == k && c.numParams == ind.numParams &&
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

/-- Validate the entire data representation of every input and the result,
including fields not inspected by the function. Repeated recursive instances
are visited only once. An expanding instantiation must hit the bound. -/
private def validate (ctx : Context) (roots : List Lean.Expr) : Option Unit := do
  let mut pending := roots
  let mut seen : Std.HashSet Lean.Expr := {}
  for _ in [:512] do
    let x :: rest := pending | return ()
    pending := rest
    let ty ← expose ctx.env 16 x
    if seen.contains ty then continue
    seen := seen.insert ty
    let t ← carrier ctx 32 ty
    pending := ty.getAppArgs.toList ++ pending
    if let .adt id _ := t then
      let td ← ctx.prog.type? id
      for k in [:td.ctors.length] do
        let c ← constructor ctx ty k
        pending := c.fields.toList ++ pending
  failure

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
  let minors := shapes.map fun c => c.fields.foldr (fun t b => mkForall `x .default t b) result
  for c in shapes, k in [:shapes.size] do
    let count := c.fields.size
    let fieldVars := (Array.range count).map fun i => mkBVar (count - 1 - i)
    let handlers := (Array.range shapes.size).map fun i => mkBVar (count + shapes.size - 1 - i)
    let some branch := handlers[k]? | none
    let scope := minors ++ c.fields
    let lhs := lambdas scope (mkAppN (mkApp elim (mkAppN c.head fieldVars)) handlers)
    let rhs := lambdas scope (mkAppN branch fieldVars)
    let .ok a := Lean.Kernel.check ctx.env {} lhs | none
    let .ok b := Lean.Kernel.check ctx.env {} rhs | none
    guard (Lean.Kernel.isDefEqGuarded ctx.env {} a b && Lean.Kernel.isDefEqGuarded ctx.env {} lhs rhs)
  return elim

private def reflect (ctx : Context) : Nat → Lean.Expr → Symbol → Option Lean.Expr
  | 0,_,_ => none
  | depth+1,expected,x => do
    let ty ← expose ctx.env 16 expected
    guard (carrier ctx 32 ty == some x.ty)
    match x with
    | .lit l => dataTerm ctx.env ctx.pre 2 ty (.lit l)
    | .arg .. | .field .. =>
      let (term,actual) ← pathTerm ctx 96 x
      guard (Lean.Kernel.isDefEqGuarded ctx.env {} actual ty)
      return term
    | .ctor _ _ k args =>
      let c ← constructor ctx ty k
      guard (args.length == c.fields.size)
      let mut out := c.head
      for a in args, field in c.fields do
        out := mkApp out (← reflect ctx depth field a)
      return out
    | .split major arms _ =>
      let (scrut,subject) ← pathTerm ctx 96 major
      let shapes ← (Array.range arms.length).mapM (constructor ctx subject)
      let f ← eliminator ctx subject ty shapes
      let mut out := mkApp f scrut
      for arm in arms, shape in shapes do
        let inner := {ctx with domains := ctx.domains ++ shape.fields}
        let term ← reflect inner depth ty arm
        out := mkApp out (lambdas shape.fields term)
      return out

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

private def bounded (e : Lean.Expr) : Bool := Id.run do
  if e.approxDepth > 96 then return false
  let mut work := [e]
  for _ in [:1024] do
    let x :: rest := work | return true
    work := match x with
      | .app a b | .lam _ a b _ | .forallE _ a b _ => a :: b :: rest
      | .letE _ t v b _ => t :: v :: b :: rest
      | .mdata _ b | .proj _ _ b => b :: rest
      | _ => rest
  return work.isEmpty

/-- Bound both the size of an individual declaration and the number of
declarations the translator may visit. Do not ingest recursor machinery or
accept an executable twin in place of the kernel definition. -/
private def collect (root : Name) : MetaM (Option (List Noema.Ingest.IngestDecl)) := do
  let env ← getEnv
  let mut st : NoemaShell.Ingest.St := {pending := [root],seen := {root}}
  let mut names : Std.HashSet String := {}
  for _ in [:65] do
    let n :: rest := st.pending | return some st.decls.toList
    let ir := NoemaShell.Ingest.irName n
    if names.contains ir || NoemaShell.Ingest.baseName n != n then return none
    names := names.insert ir
    match env.find? n with
    | some (.inductInfo ind) =>
      unless !ind.isUnsafe && ind.numIndices == 0 && ind.numParams ≤ 32 && ind.ctors.length ≤ 64 do
        return none
      for name in ind.ctors do
        let some (.ctorInfo c) := env.find? name | return none
        unless !c.isUnsafe && c.numFields ≤ 64 && bounded c.type do return none
    | some (.defnInfo fn) =>
      unless fn.safety == .safe && bounded fn.value && bounded fn.type &&
          !NoemaShell.Ingest.hasInstBinder fn.type && !NoemaShell.Ingest.isMachinery n &&
          (env.find? (n ++ `_unsafe_rec)).isNone do return none
    | _ => return none
    let (.ok (),next) ← (NoemaShell.Ingest.ingestOne n).run.run {st with pending := rest} | return none
    unless next.seen.size ≤ 64 && next.unsupported.isEmpty do return none
    st := next
  return none

def lower? (env : Environment) (d : DefinitionVal) (pre : String) : IO (Option DataVal) := do
  unless env.find? d.name == some (.defnInfo d) do return none
  let some (domains,range) := signature env d | return none
  let core : Lean.Core.Context := {fileName := d.name.toString,fileMap := FileMap.ofString ""}
  let (some decls,_) ← (collect d.name).run'.toIO core {env} | return none
  let .ok objects := Noema.Ingest.translate pre decls | return none
  let id := obj pre d.name
  let some (table,result) := certificate d.name.toString id objects | return none
  let ctx : Context := ⟨env,pre,(Snapshot.ofList objects).toProgram,domains⟩
  unless domains.toList.mapM (carrier ctx 32) == some result.domains &&
      carrier ctx 32 range == some result.result && (validate ctx (range :: domains.toList)).isSome do
    return none
  let some body := reflect ctx 96 range result.body | return none
  let term := lambdas domains body
  let .ok ty := Lean.Kernel.check env {} term | return none
  unless Lean.Kernel.isDefEqGuarded env {} ty d.type &&
      Lean.Kernel.isDefEqGuarded env {} term d.value do return none
  return some (packProgram table objects)

end LeanElab.Structural
