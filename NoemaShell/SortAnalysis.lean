import NoemaShell.Ingest

/-!
# Locate sorts in elaborated Lean definitions (WG-7179)

The rank-1 frontend already consumes an initial segment of sort binders.
Inspect the remaining signature in frontend order, then the body used by the
frontend. Binder numbers are zero-based telescope positions, including the
initial segment. They are stable across renaming, shadowing and fresh locals.

This explains a reported dependency edge. It does not change the frontend's
verdict or establish that a body can be executed after erasure.
-/
namespace NoemaShell.SortAnalysis
open Lean Meta

structure Binder where
  index : Nat
  name : String
  visibility : String
  role : String
  dependencies : Array Nat
  arity : Nat
  codomainLevel : Option String
  deriving ToJson

structure Result where
  role : String
  dependencies : Array Nat
  level : Option String
  deriving ToJson

/-- The path starts at the indicated binder's type, the result, or the
body applied to the telescope. A local let's type is visited before its
value and continuation, so a local proposition survives in this report. -/
structure Site where
  owner : String
  location : String
  index : Option Nat
  path : List String
  localName : Option String
  sort : String
  level : String
  deriving ToJson

structure Diagnostic where
  name : String
  cause : String
  kind : String
  universes : List String
  isAbbrev : Bool
  binders : Array Binder
  result : Result
  firstSort : Option Site
  deriving ToJson

private def sortKind (u : Level) : String :=
  if u.isAlwaysZero then "prop" else if u.isNeverZero then "type" else "sort"

private def termRole (ty : Expr) : MetaM String := do
  let u ← getLevel ty
  return if u.isAlwaysZero then "proof" else if u.isNeverZero then "value" else "sortPolymorphic"

private def visibility : BinderInfo → String
  | .default => "explicit"
  | .implicit => "implicit"
  | .strictImplicit => "strictImplicit"
  | .instImplicit => "instance"

private def dependencies (xs : Array Expr) (e : Expr) : Array Nat := Id.run do
  let mut ds := #[]
  for x in xs, i in [:xs.size] do
    if e.containsFVar x.fvarId! then ds := ds.push i
  return ds

private def first (owner : Name) (location : String) (index : Option Nat)
    (e : Expr) : Option Site :=
  visit e [] none
where
  visit (e : Expr) (rev : List String) (localName : Option String) : Option Site :=
    match e with
    | .sort u => some ⟨owner.toString, location, index, rev.reverse, localName,
        sortKind u, toString u⟩
    | .app f a => visit f ("function" :: rev) localName <|> visit a ("argument" :: rev) localName
    | .forallE _ d b _ | .lam _ d b _ =>
      visit d ("domain" :: rev) localName <|> visit b ("body" :: rev) localName
    | .letE n t v b _ =>
      visit t ("letType" :: rev) (some n.eraseMacroScopes.toString) <|>
      visit v ("letValue" :: rev) localName <|> visit b ("letBody" :: rev) localName
    | .proj _ _ s => visit s ("structure" :: rev) localName
    | .mdata _ b => visit b rev localName
    | .const .. | .lit .. | .bvar .. | .fvar .. | .mvar .. => none

private def describeBinder (xs : Array Expr) (result x : Expr) (i params : Nat) :
    MetaM Binder := do
  let ld ← x.fvarId!.getDecl
  let ty := ld.type.consumeMData
  let arity := ty.getForallArity
  let level := match ty.getForallBody.consumeMData with
    | .sort u => some u
    | _ => none
  let role ← do
    if ld.binderInfo.isInstImplicit then pure "instance"
    else if let some u := level then
      if arity == 0 then
        pure (if i < params then "leadingParameter" else "sortParameter")
      else if (result.find? fun e => e.isApp && e.getAppFn == x).isSome then
        pure "motive"
      else pure (if u.isAlwaysZero then "predicate" else "family")
    else termRole ty
  return ⟨i, ld.userName.eraseMacroScopes.toString, visibility ld.binderInfo, role,
    dependencies xs ty, arity, level.map toString⟩

private def classify (bs : Array Binder) (res : Result) (site : Option Site) : String :=
  if res.level.isSome then
    if res.role == "prop" then (if bs.isEmpty then "propAlias" else "propFamily")
    else if bs.isEmpty then "typeAlias" else "typeFamily"
  else if bs.any (·.role == "motive") then "dependentMotive"
  else match site with
    | none => "ordinary"
    | some s =>
      if s.location == "body" then "bodySort"
      else if s.location == "binder" && s.path.isEmpty then "sortParameter"
      else "nestedSort"

private def inspect (name : Name) (inspectBody : Bool) : MetaM Diagnostic := do
  let .defnInfo dv ← getConstInfo name | throwError "expected a Lean definition: {name}"
  let params := Ingest.countTParams dv.type
  forallTelescope dv.type fun xs res => do
    let mut bs := #[]
    let mut site := none
    for x in xs, i in [:xs.size] do
      bs := bs.push (← describeBinder xs res x i params)
      if i ≥ params && site.isNone then
        site := first name "binder" (some i) (← inferType x)
    if site.isNone then site := first name "result" none res
    if site.isNone && inspectBody then
      -- Match ingestFunc's source of recursive bodies. Retain the owner so
      -- this evidence cannot be mistaken for the kernel definition's body.
      let source := match (← getEnv).find? (Compiler.mkUnsafeRecName name) with
        | some (.defnInfo twin) => twin
        | _ => dv
      site := first source.name "body" none (mkAppN source.value xs).headBeta
    let ds := dependencies xs res
    let result : Result ← match res.consumeMData with
      | .sort u => pure ⟨sortKind u, ds, some (toString u)⟩
      | _ => pure ⟨← termRole res, ds, none⟩
    return ⟨name.toString, name.toString, classify bs result site, dv.levelParams.map toString,
      dv.hints.isAbbrev, bs, result, site⟩

/-- Supply a root and its direct cause from `Refusals.rank`. The caller owns
the reachability evidence. For a transitive edge, the telescope describes
the requested definition and the sort location belongs to the direct cause. -/
def analyze (name cause : Name) : MetaM Diagnostic := do
  if name == cause then return ← inspect name true
  let root ← inspect name false
  let direct ← inspect cause true
  return { root with cause := direct.name, kind := "runtimeConsumer", firstSort := direct.firstSort }

end NoemaShell.SortAnalysis
