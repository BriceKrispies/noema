import Lean.Replay
import NoemaShell.Ingest
import LeanElab.AxiomIndex
import LeanElab.Proof
import LeanElab.ClosureWorker

/-! Construct trusted proof records at build time. Only the toolchain parser
is initialized. The project modules and their dependencies are loaded as data. -/
namespace LeanElab.Proof
open Lean Noema Noema.Layer1

def parserEnvironment (builtin : System.FilePath) : IO Environment := do
  let saved ← searchPathRef.get
  try
    searchPathRef.set [builtin]
    unsafe enableInitializersExecution
    importModules #[{module := `Lean}] {} (loadExts := true)
  finally
    searchPathRef.set saved

/-- Restrict full coverage to declarations with no attached attributes,
noncomputable/meta/unsafe modifiers, deriving commands, or external reads.
These can have effects separate from the kernel declaration itself. -/
private def commandName (scope : Name) (cmd : Syntax) : Option (Name × Nat) := do
  guard (cmd.isOfKind `Lean.Parser.Command.declaration)
  let k ← if cmd[1].isOfKind `Lean.Parser.Command.theorem then some 2 else
    if (cmd[1].isOfKind `Lean.Parser.Command.definition || cmd[1].isOfKind `Lean.Parser.Command.abbrev) &&
        cmd[1][4].getArgs.isEmpty then some 1 else none
  guard ([1,4,5,6].all (fun i => cmd[0][i].getArgs.isEmpty))
  let short := cmd[1][1][0].getId
  guard (!short.isAnonymous)
  return (scope ++ short,k)

private def commandReason (cmd : Syntax) : String := Id.run do
  unless cmd.isOfKind `Lean.Parser.Command.declaration do return cmd.getKind.toString
  if [1,4,5,6].any (fun i => !cmd[0][i].getArgs.isEmpty) then return "declaration-modifier"
  if cmd[1].isOfKind `Lean.Parser.Command.definition && !cmd[1][4].getArgs.isEmpty then
    return "deriving"
  return cmd[1].getKind.toString

private structure SectionVar where
  name : Name
  info : BinderInfo
  type : Syntax
  forced : Bool := false
  omitted : Bool := false

private structure Scope where
  ns : Name := .anonymous
  label : Name := .anonymous
  vars : Array SectionVar := #[]

/-- Keep the declaration order, independently of the order in an include.
An annotation change, anonymous instance or shadowed name needs elaborator
identities we cannot recover from a telescope. Refuse ambiguous scopes. -/
private def addBinders (s : Scope) (binders : Syntax) : Option Scope := do
  let mut vars := s.vars
  for b in binders.getArgs do
    let info ← match b.getKind with
      | `Lean.Parser.Term.explicitBinder => do
        guard b[3].getArgs.isEmpty
        pure BinderInfo.default
      | `Lean.Parser.Term.implicitBinder => some .implicit
      | `Lean.Parser.Term.strictImplicitBinder => some .strictImplicit
      | _ => none
    guard (!b[2].getArgs.isEmpty)
    for id in b[1].getArgs do
      guard (id.isIdent && id.getId.isAtomic && !vars.any (·.name == id.getId))
      vars := vars.push {name := id.getId, info, type := b[2]}
  return { s with vars }

private def variables (s : Scope) (cmd : Syntax) : Option Scope := do
  guard cmd[0].getArgs.isEmpty
  addBinders s cmd[2]

private def inclusion (s : Scope) (cmd : Syntax) : Option Scope := do
  let forced := cmd.isOfKind `Lean.Parser.Command.include
  guard (forced || cmd.isOfKind `Lean.Parser.Command.omit)
  let mut vars := s.vars
  for id in cmd[1].getArgs do
    guard id.isIdent
    let some i := vars.findFinIdx? (·.name == id.getId) | none
    vars := vars.set i { vars[i] with forced, omitted := !forced }
  return { s with vars }

private def mentions (stx : Syntax) (n : Name) : Bool :=
  (stx.find? (fun id => id.isIdent && id.getId.getRoot == n)).isSome

/-- Section parameters form a prefix, before the declaration's own binders.
An unforced theorem parameter must occur in the remaining kernel type
(including the types of later parameters). Omission forbids even a dependency.
Check source references as well so a missing parameter cannot disappear
along with all its occurrences in a mismatched compiler signature. -/
private def bindersMatch (s : Scope) (decl : Syntax) (ci : ConstantInfo) : Bool := Id.run do
  if s.vars.isEmpty then return true
  -- Unlike theorems, definitions also abstract variables used only in
  -- the body. A binder of an inferred function type can look identical
  -- to one of those parameters, even when the body shadows the variable.
  -- Without elaborator binding identities the telescope cannot decide.
  unless ci matches .thmInfo _ do return false
  let sig := decl[1][2]
  let shadow := fun id => Syntax.isIdent id && s.vars.any (·.name == id.getId)
  if sig[0].getArgs.any shadow || (sig.find? fun b =>
      [`Lean.Parser.Term.explicitBinder, `Lean.Parser.Term.implicitBinder,
       `Lean.Parser.Term.strictImplicitBinder, `Lean.Parser.Term.instBinder,
       `Lean.Parser.Term.forall].contains b.getKind && b[1].getArgs.any shadow).isSome then
    return false
  let mut ty := ci.type
  let mut skipped := #[]
  let mut matched := #[]
  for v in s.vars do
    if let .forallE n domain body bi := ty then
      if n == v.name then
        unless bi == v.info && !v.omitted && (v.forced || body.hasLooseBVar 0) &&
            !skipped.any (mentions v.type) do return false
        -- Only parameters actually abstracted by the compiler occupy
        -- de Bruijn slots. The most recent one is index zero in this domain.
        for previous in matched.reverse, index in [:matched.size] do
          if mentions v.type previous && !domain.hasLooseBVar index then return false
        matched := matched.push n
        ty := body
        continue
    if v.forced || mentions sig v.name then return false
    skipped := skipped.push v.name
  return !ty.getForallBinderNames.any (fun n => s.vars.any (·.name == n))

/-- Apply a constant to the parameters in declaration order, underneath
`offset` additional binders (fields of a constructor or a record value). -/
private def recordApp (c : ConstantVal) (count : Nat) (offset := 0) : Lean.Expr :=
  mkAppN (mkConst c.name (c.levelParams.map Level.param))
    ((Array.range count).reverse.map fun i => mkBVar (offset + i))

/-- Compare the complete lambda telescope as well as the body. -/
private def lambdaMatches (type value : Lean.Expr) (arity : Nat) (expected : Lean.Expr) : Bool := Id.run do
  let mut ty := type
  let mut val := value
  for _ in [:arity] do
    let .forallE _ dom rest _ := ty | return false
    let .lam _ arg body _ := val | return false
    unless dom == arg do return false
    ty := rest
    val := body
  return val == expected

/-- Only the flat constructor and the two eliminator abbreviations belong
to a plain proof record. Check the actual expansions. In particular a
definition under the record's namespace is not enough. -/
def proofRecordHelper (env : Environment) (ci : ConstantInfo) : Bool := Id.run do
  let .defnInfo d := ci | return false
  unless d.safety == .safe && d.hints.isAbbrev && env.find? d.name == some ci do return false
  let parent := d.name.getPrefix
  let flat := d.name == mkFlatCtorOfStructCtorName parent
  let n := if flat then parent.getPrefix else parent
  let some (.inductInfo iv) := env.find? n | return false
  let [ctor] := iv.ctors | return false
  let some (.ctorInfo cv) := env.find? ctor | return false
  unless !iv.isUnsafe && !iv.isRec && iv.numIndices == 0 && iv.type.getForallBody.isProp &&
      (getStructureInfo? env n).isSome && !cv.isUnsafe && cv.induct == n &&
      env.getModuleIdxFor? d.name == env.getModuleIdxFor? n do return false
  if flat then
    let arity := cv.numParams + cv.numFields
    return parent == ctor && d.type == cv.type && d.levelParams == cv.levelParams &&
      lambdaMatches d.type d.value arity (recordApp cv.toConstantVal arity)
  let some (.recInfo rv) := env.find? (mkRecName n) | return false
  unless isAuxRecursor env d.name && d.levelParams == rv.levelParams do return false
  if d.name == mkRecOnName n then
    let some (.defnInfo cases) := env.find? (mkCasesOnName n) | return false
    return d.type == cases.type && d.value == mkConst cases.name (rv.levelParams.map Level.param)
  unless d.name == mkCasesOnName n do return false
  -- casesOn swaps the final two binders of rec, then applies the minor
  -- premise to the projections of the major premise, in field order.
  let mut recTy := rv.type
  let mut casesTy := d.type
  for _ in [:iv.numParams + 1] do
    let .forallE _ a r _ := recTy | return false
    let .forallE _ b c _ := casesTy | return false
    unless a == b do return false
    recTy := r
    casesTy := c
  let .forallE _ minor (.forallE _ major _ _) _ := recTy | return false
  let .forallE _ self (.forallE _ branch result _) _ := casesTy | return false
  let args := (Array.range cv.numFields).map fun i => Lean.Expr.proj n i (.bvar 1)
  return major == self.liftLooseBVars 0 1 && branch == minor.liftLooseBVars 0 1 &&
    result == mkApp (.bvar 2) (.bvar 1) &&
    lambdaMatches d.type d.value (iv.numParams + 3) (mkAppN (.bvar 0) args)

/-- A bare proposition parameter must be the entire raw field domain, in
both directions. An occurrence under an operator does not suffice. For
compound types allow implicit arguments justified by the types of the
referenced parameters, e.g. the input type of a quantified function. -/
private def fieldDomainMatches (sig : Syntax) (domain : Lean.Expr)
    (previous : Array Name) (domains : Array Lean.Expr) : Bool := Id.run do
  let term := Parser.Term.dropParens sig[1][0][1]
  let bare := sig[0].getArgs.isEmpty && term.isIdent
  if let .bvar i := domain then
    return bare && previous.reverse[i]? == some term.getId
  if bare && previous.contains term.getId then return false
  if let .const n _ := domain then return bare && term.getId.isSuffixOf n
  if bare && [``True, ``False].contains term.getId then return false
  let shadow := fun id => Syntax.isIdent id && previous.contains id.getId
  if sig[0].getArgs.any shadow || (sig.find? fun b =>
      [`Lean.Parser.Term.explicitBinder, `Lean.Parser.Term.implicitBinder,
       `Lean.Parser.Term.strictImplicitBinder, `Lean.Parser.Term.instBinder,
       `Lean.Parser.Term.forall].contains b.getKind && b[1].getArgs.any shadow).isSome then
    return false
  let mut inferred : NameSet := {}
  for p in previous.reverse, ty in domains.reverse, i in [:previous.size] do
    let direct := mentions sig p
    let used := domain.hasLooseBVar i
    if direct && !used then return false
    if !direct && !inferred.contains p then
      if used then return false
      continue
    -- This binder's own type is underneath only the earlier binders.
    for q in (previous.take (previous.size - i - 1)).reverse, j in [:previous.size - i - 1] do
      if ty.hasLooseBVar j then inferred := inferred.insert q
  return true

/-- A section variable can occur only in a field, so check dependencies
in the constructor domains too. The constructor result mentions every
parameter automatically and cannot justify any of them. The structure's
own explicit binders may shadow section variables. -/
private def recordParameters (s : Scope) (params fields : Array SectionVar)
    (iv : InductiveVal) (cv : ConstructorVal) : Bool := Id.run do
  if iv.numParams < params.size then return false
  let sectionCount := iv.numParams - params.size
  let mut expected := #[]
  let mut names := iv.type.getForallBinderNames.take sectionCount
  for v in s.vars do
    if params.any (·.name == v.name) then continue
    if names.head? == some v.name then
      if v.omitted then return false
      expected := expected.push v
      names := names.drop 1
    else if v.forced || (params ++ fields ++ s.vars.filter (fun w => names.contains w.name)).any
        (fun w => mentions w.type v.name) then return false
  unless expected.size == sectionCount do return false
  let mut ty := iv.type
  let mut ctor := cv.type
  let mut previous := #[]
  let mut domains := #[]
  for v in expected ++ params do
    let .forallE x domain rest info := ty | return false
    let .forallE y arg body _ := ctor | return false
    unless x == v.name && x == y && domain == arg && info == v.info do return false
    for p in previous.reverse, i in [:previous.size] do
      if mentions v.type p && !domain.hasLooseBVar i then return false
    previous := previous.push x
    domains := domains.push domain
    if previous.size <= sectionCount && !v.forced then
      let mut used := false
      let mut remaining := body
      for i in [:iv.numParams + cv.numFields - previous.size] do
        let .forallE _ t rest _ := remaining | return false
        used := used || t.hasLooseBVar i
        remaining := rest
      unless used do return false
    ty := rest
    ctor := body
  for f in fields do
    let .forallE _ domain rest _ := ctor | return false
    if previous.contains f.name || !fieldDomainMatches f.type domain previous domains then return false
    previous := previous.push f.name
    domains := domains.push domain
    ctor := rest
  return ty.isProp

private def plainModifiers (mods : Syntax) : Bool :=
  mods.getArgs.drop 1 |>.all (·.getArgs.isEmpty)

/-- Read field names in source order, including grouped explicit fields.
Defaults, attributes and inheritance may introduce additional declarations. -/
private def recordFields (stx : Syntax) : Option (Array SectionVar) := do
  let mut fields := #[]
  for b in stx[4][2][0].getArgs do
    guard (plainModifiers b[0])
    let simple := b.isOfKind `Lean.Parser.Command.structSimpleBinder
    guard (simple || b.isOfKind `Lean.Parser.Command.structExplicitBinder)
    let sig := if simple then b[2] else b[3]
    guard (!sig[1].getArgs.isEmpty && (if simple then b[3] else b[4]).getArgs.isEmpty)
    let ids := if simple then #[b[1]] else b[2].getArgs
    for id in ids do
      guard (id.isIdent && id.getId.isAtomic)
      fields := fields.push {name := id.getId, info := .default, type := sig}
  guard (!fields.isEmpty)
  return fields

/-- Verify the source, structure extension, kernel telescopes and projection
registrations independently. The module replay later regenerates the kernel
constructor and recursor and checks every declaration against its imports. -/
private def proofRecord (env : Environment) (mn : Name) (localNames : NameMap ConstantInfo)
    (s : Scope) (decl : Syntax) : Option (Array Name) := do
  let stx := decl[1]
  guard (plainModifiers decl[0] && stx[0].isOfKind `Lean.Parser.Command.structureTk &&
    stx[3].getArgs.isEmpty && stx[5][0].getArgs.isEmpty)
  let params ← addBinders {} stx[2][0]
  let fields ← recordFields stx
  let n := s.ns ++ stx[1][0].getId
  let mut ctor := n ++ `mk
  if !stx[4][1].getArgs.isEmpty then
    let c := stx[4][1][0]
    guard (plainModifiers c[0] && c[1].getId.isAtomic && c[2].getArgs.isEmpty)
    ctor := n ++ c[1].getId
  let owner ← env.getModuleIdx? mn
  let member := fun (name : Name) => do
    let ci ← localNames.find? name
    guard (ci.name == name && env.getModuleIdxFor? name == some owner && env.find? name == some ci)
    return ci
  let .inductInfo iv ← member n | none
  let .ctorInfo cv ← member ctor | none
  let .recInfo rv ← member (mkRecName n) | none
  let [rule] := rv.rules | none
  let info ← getStructureInfo? env n
  guard (info.structName == n && info.parentInfo.isEmpty && info.fieldNames == fields.map (·.name) &&
    info.fieldInfo.size == fields.size && iv.ctors == [ctor] && iv.all == [n] && !iv.isUnsafe &&
    !iv.isRec && !iv.isReflexive && iv.numIndices == 0 && iv.numNested == 0 &&
    !cv.isUnsafe && cv.induct == n && cv.cidx == 0 && cv.numParams == iv.numParams &&
    cv.levelParams == iv.levelParams && cv.numFields == fields.size &&
    !rv.isUnsafe && rv.all == [n] && rv.numParams == iv.numParams && rv.numIndices == 0 &&
    rv.numMotives == 1 && rv.numMinors == 1 && rv.levelParams.length == iv.levelParams.length + 1 &&
    rule.ctor == ctor && rule.nfields == fields.size && recordParameters s params.vars fields iv cv)
  let mut names := #[n, ctor, rv.name]
  for name in [mkCasesOnName n, mkRecOnName n, mkFlatCtorOfStructCtorName ctor] do
    guard (proofRecordHelper env (← member name))
    names := names.push name
  let self := recordApp iv.toConstantVal iv.numParams
  -- Insert the projection's self binder. Each subsequent field can depend
  -- on previous ones, via their registered projection applications.
  let mut ty := (cv.type.getForallBodyMaxDepth iv.numParams).liftLooseBVars 0 1
  for f in fields, i in [:fields.size] do
    let .forallE x domain rest bi := ty | none
    let p := n ++ f.name
    let fi ← info.fieldInfo.find? (·.fieldName == x)
    let pi ← env.getProjectionFnInfo? p
    let .thmInfo th ← member p | none
    guard (x == f.name && bi == f.info && fi.binderInfo == bi && fi.subobject?.isNone &&
      fi.projFn == p && info.getProjFn? i == some p && pi.ctorName == ctor && pi.i == i &&
      pi.numParams == iv.numParams && !pi.fromClass && th.levelParams == iv.levelParams &&
      th.type.getForallBodyMaxDepth iv.numParams == mkForall `self .default self domain &&
      lambdaMatches th.type th.value (iv.numParams + 1) (.proj n i (.bvar 0)))
    ty := rest.instantiate1 (mkApp (recordApp th.toConstantVal iv.numParams 1) (.bvar 0))
    names := names.push p
  guard (ty == self.liftLooseBVars 0 1)
  return names

/-- Keep indexed relation eliminators separate from record helpers. The
command check also regenerates and compares the entire declaration, including
its body, before the classifier can assign a logical helper role. -/
def relationHelper (env : Environment) (ci : ConstantInfo) : Bool := Id.run do
  let .defnInfo d := ci | return false
  let n := d.name.getPrefix
  let some (.inductInfo iv) := env.find? n | return false
  let some owner := env.getModuleIdxFor? n | return false
  return iv.numIndices > 0 && !iv.isUnsafe && iv.type.getForallBody.isProp &&
    d.safety == .safe && d.hints.isAbbrev && env.find? d.name == some ci &&
    env.getModuleIdxFor? d.name == some owner && isAuxRecursor env d.name &&
    (d.name == mkCasesOnName n || d.name == mkRecOnName n)

/-- A source name may omit parameters inserted by elaboration. Every
argument left after consuming the written ones must be implicit. -/
private def relationConstant (env : Environment) (name : Name) (e : Lean.Expr) : Bool := Id.run do
  let some n := e.getAppFn.constName? | return false
  unless name.isSuffixOf n do return false
  let some ci := env.find? n | return false
  let mut ty := ci.type
  for _ in [:e.getAppNumArgs] do
    let .forallE _ _ rest bi := ty | return false
    if bi == .default then return false
    ty := rest
  return true

/-- Bind source arguments in order, including qualified constants, field
receivers, numerals and nested applications. Other notation and implicit
elaboration come from the source-pinned compiler. For those still check
that the elaborated term references every named parameter. -/
private def relationTerm (env : Environment) (stx : Syntax) (e : Lean.Expr) (vars : List Name)
    (strict := false) : Bool := Id.run do
  let mut pending := [(stx, e)]
  while let (s, term) :: rest := pending do
    pending := rest
    let t := Parser.Term.dropParens s
    let e := term.consumeMData
    if strict && t.isOfKind `Lean.Parser.Term.prop then
      unless e.isProp do return false
      continue
    if strict && t.isOfKind `Lean.Parser.Term.arrow then
      let .forallE _ dom body bi := e | return false
      unless bi == .default && !body.hasLooseBVar 0 do return false
      pending := (t[0], dom) :: (t[2], body.lowerLooseBVars 1 1) :: pending
      continue
    if t.isIdent then
      let root := t.getId.getRoot
      if vars.contains root then
        -- A dotted path is one source identifier. Every projection must
        -- consume the exact receiver, ending with the named variable.
        let mut receiver := e
        for field in (t.getId.components.drop 1).reverse do
          let .app f arg := receiver | return false
          unless relationConstant env field f do return false
          receiver := arg
        unless receiver == .bvar (vars.idxOf root) do return false
      else unless relationConstant env t.getId e do return false
      continue
    if t.isOfKind `Lean.Parser.Term.dotIdent then
      unless t[1].isIdent && relationConstant env t[1].getId e do return false
      continue
    if let some v := t.isNatLit? then
      let lit : Option Nat := (Meta.Sym.getNatValue? e).run
      unless lit == some v || e == mkRawNatLit v do return false
      continue
    if let some v := t.isStrLit? then
      unless e == mkStrLit v do return false
      continue
    if e.isBVar || e.isConst then return false
    -- A section with a centered dot elaborates to a lambda. Its written
    -- arguments occur under an additional compiler-introduced binder.
    let sectionFn := e.isLambda && (t.find? (·.isOfKind `Lean.Parser.Term.cdot)).isSome
    if t.isOfKind `Lean.Parser.Term.app && !sectionFn then
      -- In field notation the receiver occupies the first explicit slot
      -- of the owning type. It can come after the written arguments.
      let path := t[0].getId
      if t[0].isIdent && !path.isAtomic && vars.contains path.getRoot then
        let .str receiver method := path | return false
        let some n := e.getAppFn.constName? | return false
        unless n == .str n.getPrefix method do return false
        let some ci := env.find? n | return false
        let mut ty := ci.type
        let mut found := false
        let mut i := 0
        let args := t[1].getArgs
        for a in e.getAppArgs do
          let .forallE _ dom body bi := ty | return false
          if bi == .default then
            if !found && dom.getAppFn.isConstOf n.getPrefix then
              found := true
              pending := (mkIdent receiver, a) :: pending
            else
              let some arg := args[i]? | return false
              pending := (arg, a) :: pending
              i := i + 1
          ty := body
        unless found && i == args.size do return false
        continue
      let mut head := e
      for arg in t[1].getArgs.reverse do
        let .app f a := head | return false
        pending := (arg, a) :: pending
        head := f
      pending := (t[0], head) :: pending
      continue
    if t.getNumArgs == 3 then
      let op := match t[1].getAtomVal with
        | "+" => some ``HAdd.hAdd
        | "-" => some ``HSub.hSub
        | "*" => some ``HMul.hMul
        | "/" => some ``HDiv.hDiv
        | "%" => some ``HMod.hMod
        | "::" => some ``List.cons
        | "=" => some ``Eq
        | _ => none
      if let some n := op then
        let .app (.app f a) b := e | return false
        unless relationConstant env n f do return false
        pending := (t[0], a) :: (t[2], b) :: pending
        continue
    if t.isOfKind `«term-_» then
      let .app f a := e | return false
      unless relationConstant env ``Neg.neg f do return false
      pending := (t[1], a) :: pending
      continue
    if strict && t.isOfKind `«term__[_]_?» then
      let .app (.app f xs) i := e | return false
      unless relationConstant env ``GetElem?.getElem? f do return false
      pending := (t[0], xs) :: (t[3], i) :: pending
      continue
    if strict then return false
    for x in vars, i in [:vars.length] do
      if x.isAtomic && !x.isAnonymous && mentions t x && !e.hasLooseBVar i then return false
  return true

/-- A local predicate can supply a premise for a later family. Bind its
source arguments and simple proposition body before replaying the definition.
In particular, an inferred abbreviation can return a partially applied
relation. No opaque declarations, equation compilation or notation fallback
are admitted as dependencies here. -/
private def relationPredicate (env : Environment) (decl : Syntax) (d : DefinitionVal) : Option Declaration := do
  let stx := decl[1]
  let rhs := stx[3]
  guard (plainModifiers decl[0] && !isPrivateName d.name && d.safety == .safe &&
    d.hints.isAbbrev == stx.isOfKind `Lean.Parser.Command.abbrev &&
    d.type.getForallBody.isProp && rhs.isOfKind `Lean.Parser.Command.declValSimple &&
    rhs[2].getArgs.all (·.getArgs.isEmpty) && rhs[3].getArgs.isEmpty)
  let params ← addBinders {} stx[2][0]
  let mut vars : List Name := []
  let mut ty := d.type
  let mut value := d.value
  for p in params.vars do
    let .forallE n dom rest bi := ty | none
    let .lam x dom' body bi' := value | none
    guard (n == p.name && n == x && bi == p.info && bi == bi' && dom == dom' &&
      relationTerm env p.type[1] dom vars true)
    vars := n :: vars
    ty := rest
    value := body
  guard (stx[2][1].getArgs.isEmpty || relationTerm env stx[2][1][0][1] ty vars true)
  let mut t := Parser.Term.dropParens rhs[1]
  while t.isOfKind `Lean.Parser.Term.forall do
    guard (t[2].getArgs.isEmpty)
    for id in t[1].getArgs do
      let .forallE n _ body bi := value | none
      guard (id.isIdent && id.getId == n && !vars.contains n && bi == .default)
      vars := n :: vars
      value := body
    t := Parser.Term.dropParens t[4]
  guard (relationTerm env t value vars true)
  return .defnDecl d

/-- Lean may promote a uniform prefix of the written indices to kernel
parameters. Keep the source parameter count to bind constructor fields in
their original positions, including those promoted by the compiler. -/
private def relationHeader (env : Environment) (stx : Syntax) (iv : InductiveVal) : Option Nat := do
  let params ← addBinders {} stx[2][0]
  guard (iv.numIndices > 0 && iv.numParams >= params.vars.size &&
    !iv.isUnsafe && iv.type.getForallBody.isProp)
  let mut ty := iv.type
  let mut vars := []
  for p in params.vars do
    let .forallE n dom rest bi := ty | none
    guard (n == p.name && bi == p.info && relationTerm env p.type[1] dom vars)
    ty := rest
    vars := n :: vars
  let mut sig := Parser.Term.dropParens stx[2][1][0][1]
  for _ in [:iv.numParams + iv.numIndices - params.vars.size] do
    let .forallE n dom rest bi := ty | none
    guard (sig.isOfKind `Lean.Parser.Term.arrow && n.hasMacroScopes && bi == .default &&
      relationTerm env sig[0] dom vars)
    sig := Parser.Term.dropParens sig[2]
    ty := rest
    vars := n :: vars
  guard (ty.isProp && sig.isOfKind `Lean.Parser.Term.prop)
  return params.vars.size

/-- Constructors can have auto-implicit arguments. Compare the explicit
premise spine at the end of the telescope and bind each result index in
the full kernel context, including the auto-implicit arguments. -/
private def relationConstructor (env : Environment) (src : Syntax) (iv : InductiveVal)
    (cv : ConstructorVal) (sourceParams : Nat) : Option Unit := do
  guard (src.isOfKind `Lean.Parser.Command.ctor && plainModifiers src[2] &&
    src[3].isIdent && src[3].getId.isAtomic && cv.name == iv.name ++ src[3].getId &&
    !cv.isUnsafe && cv.induct == iv.name && cv.numParams == iv.numParams &&
    cv.levelParams == iv.levelParams && cv.type.getForallArity == cv.numParams + cv.numFields)
  let mut t := Parser.Term.dropParens src[4][1][0][1]
  let mut binders : Array SectionVar := #[]
  for b in src[4][0].getArgs do
    let info ← match b.getKind with
      | `Lean.Parser.Term.explicitBinder => do
        guard (b[3].getArgs.isEmpty)
        pure BinderInfo.default
      | `Lean.Parser.Term.implicitBinder => some .implicit
      | `Lean.Parser.Term.strictImplicitBinder => some .strictImplicit
      | _ => none
    for id in b[1].getArgs do
      guard (id.isIdent && id.getId.isAtomic && !binders.any (·.name == id.getId))
      binders := binders.push {name := id.getId, info, type := b[2]}
  let mut premises := #[]
  let sourceFields := cv.numParams + cv.numFields - sourceParams
  for _ in [:sourceFields] do
    if !t.isOfKind `Lean.Parser.Term.arrow then break
    premises := premises.push t[0]
    t := Parser.Term.dropParens t[2]
  let mut ty := cv.type
  let mut vars : List Name := []
  guard (binders.size + premises.size <= sourceFields)
  let start := cv.numParams + cv.numFields - premises.size
  let own := start - binders.size
  for i in [:cv.numParams + cv.numFields] do
    let .forallE n dom rest bi := ty | none
    if i >= start then
      let some term := premises[i - start]? | none
      guard (bi == .default && relationTerm env term dom vars)
    else if i >= own then
      let some v := binders[i - own]? | none
      guard (n == v.name && bi == v.info && !vars.contains n &&
        (v.type.getArgs.isEmpty || relationTerm env v.type[1] dom vars))
    else if i >= sourceParams then
      guard (bi == .implicit && mentions src[4] n)
    ty := rest
    vars := n :: vars
  guard (t.isOfKind `Lean.Parser.Term.app && t[0].isIdent && t[0].getId.isSuffixOf iv.name &&
    ty.isAppOfArity iv.name (iv.numParams + iv.numIndices))
  let args := t[1].getArgs
  let exp := ty.getAppArgs
  for i in [:cv.numParams] do
    guard (exp[i]? == some (.bvar (cv.numParams + cv.numFields - i - 1)))
  let mut j := 0
  let mut sig := iv.type
  for a in exp do
    let .forallE _ _ rest bi := sig | none
    if bi == .default then
      let some term := args[j]? | none
      guard (relationTerm env term a vars)
      j := j + 1
    sig := rest
  guard (j == args.size)

/-- A source group determines the exact ordered family and constructors.
Reject unsupported syntax before attempting generation. Check all generated
members against the original module and reject any ownership ambiguity. -/
private def relationGroup (env : Environment) (s : Scope) (decls : Array Syntax)
    (localNames : NameMap ConstantInfo) : Option Declaration := do
  guard (s.vars.isEmpty && !decls.isEmpty)
  let names := decls.map fun decl => s.ns ++ decl[1][1][0].getId
  let some first := names[0]? | none
  let some (.inductInfo root) := localNames.find? first | none
  let mut types := #[]
  for decl in decls, n in names do
    let stx := decl[1]
    guard (decl.isOfKind `Lean.Parser.Command.declaration && plainModifiers decl[0] &&
      stx.isOfKind `Lean.Parser.Command.inductive && stx[1][0].isIdent &&
      stx[5].getArgs.isEmpty && stx[6][0].getArgs.isEmpty && stx[7].getArgs.isEmpty)
    let some (.inductInfo iv) := localNames.find? n | none
    guard (iv.name == n && !isPrivateName n && iv.all == names.toList &&
      iv.levelParams == root.levelParams && iv.numParams == root.numParams &&
      iv.ctors.length == stx[4].getNumArgs && !iv.ctors.isEmpty)
    let sourceParams ← relationHeader env stx iv
    let mut ctors := #[]
    for src in stx[4].getArgs, name in iv.ctors, i in [:iv.ctors.length] do
      let some (.ctorInfo cv) := localNames.find? name | none
      guard (cv.cidx == i)
      relationConstructor env src iv cv sourceParams
      ctors := ctors.push { name, type := cv.type : Constructor }
    types := types.push { name := n, type := iv.type, ctors := ctors.toList : InductiveType }
  return .inductDecl root.levelParams root.numParams types.toList false

/-- Start with the original imports, never with the module under review.
The kernel regenerates the mutual family, constructors and recursors. Lean's
built-in generators then rebuild the eliminators, recursive below families
and course-of-values rules. No project initializer or source command runs.
Every emitted constant must exactly match the checked module table. -/
private def relationMembers (env : Environment) (mn : Name) (md : ModuleData)
    (localNames : NameMap ConstantInfo) (steps : Array Declaration)
    (load? : Option (Array Import → IO Environment)) : IO (Option (Array Name)) := do
  try
    let some owner := env.getModuleIdx? mn | return none
    -- Slice backwards from the source families, then replay forwards. A
    -- later definition cannot supply an earlier constructor. A standalone
    -- abbreviation is outside the supported command grammar.
    let mut needed : NameSet := {}
    let mut predicates : NameSet := {}
    for step in steps.reverse do
      if let .defnDecl d := step then
        unless needed.contains d.name do
          if d.hints.isAbbrev then return none
          continue
        predicates := predicates.insert d.name
      needed ← step.foldExprM (fun acc e => pure (acc ++ e.getUsedConstantsAsSet)) needed
    let imports ← match load? with
      | some load => load md.imports
      | none => importModules md.imports {}
    let regenerate : MetaM Unit := do
      for group in steps do
        if let .defnDecl d := group then
          if predicates.contains d.name then Lean.addDecl group
          continue
        let .inductDecl _ _ types _ := group | failure
        let first :: _ := types | failure
        Lean.addDecl group
        for t in types do
          Lean.mkCasesOn t.name
          Lean.mkRecOn t.name
        Meta.IndPredBelow.mkBelow first.name
    let (_, state) ← regenerate.run'.toIO {fileName := mn.toString, fileMap := default}
      {env := imports.setMainModule mn}
    let fresh := state.env.constants.foldStage2 (fun acc _ ci => acc.push ci) (#[] : Array ConstantInfo)
    -- getNames omits the kernel's nested recursors. Compare *every*
    -- declaration added to the fresh environment, including their rules
    -- and the extra motives generated by IndPredBelow.
    let mut names := #[]
    let mut replayed : NameSet := {}
    for ci in fresh do
      if imports.contains ci.name then continue
      unless !ci.isUnsafe && !ci.isPartial && env.getModuleIdxFor? ci.name == some owner &&
          env.find? ci.name == some ci && localNames.find? ci.name == some ci do return none
      replayed := replayed.insert ci.name
      if predicates.contains ci.name then continue
      if ci matches .defnInfo _ then
        unless relationHelper env ci do return none
      names := names.push ci.name
    for step in steps do
      if let .defnDecl d := step then
        if !predicates.contains d.name then continue
      unless step.getNames.all replayed.contains do return none
    return some names
  catch _ =>
    return none

/-- The members expected from Lean's generators for one nonrecursive
data structure. Each entry must be regenerated and compared in full. -/
private def dataGenerated (n ctor : Name) : Array Name :=
  #[n, ctor, mkRecName n, mkCasesOnName n, mkRecOnName n, mkCtorIdxName n,
    n ++ `noConfusionType, n ++ `noConfusion, ctor ++ `noConfusion,
    (n ++ `_sizeOf).appendIndexAfter 1, n ++ `_sizeOf_inst,
    Meta.mkSizeOfSpecLemmaName ctor, Meta.mkInjectiveTheoremNameFor ctor,
    Meta.mkInjectiveEqTheoremNameFor ctor]

/-- Classify auxiliaries only after command coverage has checked them
against the independent regeneration below. Projections are source fields
and must carry their own executable evidence. -/
def dataRecordHelper (env : Environment) (ci : ConstantInfo) : Bool := Id.run do
  let .defnInfo d := ci | return false
  unless d.safety == .safe && (rangeOf env ci).isNone && env.find? d.name == some ci &&
      !env.isProjectionFn d.name do return false
  let parent := d.name.getPrefix
  let flat := d.name == mkFlatCtorOfStructCtorName parent
  let n := if flat || (env.find? parent matches some (.ctorInfo _)) then parent.getPrefix else parent
  let some owner := env.getModuleIdxFor? n | return false
  let some (.inductInfo iv) := env.find? n | return false
  let [ctor] := iv.ctors | return false
  let some (.ctorInfo cv) := env.find? ctor | return false
  unless iv.type.getForallBody.isType && !iv.isUnsafe && !iv.isRec && iv.numIndices == 0 &&
      iv.all == [n] && (getStructureInfo? env n).isSome && cv.induct == n && !cv.isUnsafe &&
      env.getModuleIdxFor? ctor == some owner && env.getModuleIdxFor? d.name == some owner do
    return false
  if flat then
    let arity := cv.numParams + cv.numFields
    return parent == ctor && d.hints.isAbbrev && d.levelParams == cv.levelParams &&
      d.type == cv.type && lambdaMatches d.type d.value arity (recordApp cv.toConstantVal arity)
  unless (dataGenerated n ctor).contains d.name do return false
  if d.name == mkCasesOnName n || d.name == mkRecOnName n then
    return isAuxRecursor env d.name
  if d.name == n ++ `noConfusion || d.name == ctor ++ `noConfusion then
    return isNoConfusion env d.name
  return true

private def dataSort (stx : Syntax) : Bool :=
  stx.isOfKind `Lean.Parser.Term.type && stx[1].getArgs.isEmpty

/-- Match source type applications without running an elaborator on
untrusted syntax. Resolve parameter references by de Bruijn index. Only
exact names of constants from the trusted toolchain can be regenerated.
A field may refer to a Type parameter, never to an earlier field. -/
private def dataDomain (parser env : Environment) (params : Array Name) (offset : Nat)
    (fuel : Nat) (src : Syntax) (domain : Lean.Expr) : Bool := Id.run do
  let fuel + 1 := fuel | return false
  let stx := Parser.Term.dropParens src
  let app := stx.isOfKind `Lean.Parser.Term.app
  let head := if app then stx[0] else stx
  unless head.isIdent do return false
  let name := head.getId
  if let some idx := params.reverse.idxOf? name then
    return !app && domain == mkBVar (offset + idx)
  let .const n levels := domain.getAppFn | return false
  let some ci := parser.find? n | return false
  unless n == name && levels.all (· == .zero) && env.find? n == some ci do return false
  let args := if app then stx[1].getArgs else #[]
  let actual := domain.getAppArgs
  unless args.size == actual.size do return false
  for child in args, arg in actual do
    unless dataDomain parser env params offset fuel child arg do return false
  return true

/-- Only plain names of these built-in classes. Never pass source terms,
attributes or project-defined handlers to a command elaborator. -/
private def dataDerivations (clause : Syntax) : Option (Array Name) := do
  guard (clause.isOfKind `Lean.Parser.Command.optDeriving)
  if clause[0].getArgs.isEmpty then return #[]
  let mut classes := #[]
  for item in clause[0][1].getSepArgs do
    guard (item.isOfKind `Lean.Parser.Command.derivingClass && item[0].getArgs.isEmpty &&
      item[1].isIdent)
    let cls := item[1].getId
    guard ([``Inhabited, ``BEq, ``DecidableEq, ``Repr].contains cls && !classes.contains cls)
    classes := classes.push cls
  guard (!classes.isEmpty)
  return classes

/-- Check a flat, first-order structure against its own source syntax,
kernel telescope, projection registry and actual projection bodies. -/
private def dataLayout (parser env : Environment) (mn : Name) (localNames : NameMap ConstantInfo)
    (s : Scope) (decl : Syntax) : Option (InductiveVal × ConstructorVal × Array Name) := do
  let stx := decl[1]
  guard (s.vars.isEmpty && plainModifiers decl[0] && stx[0].isOfKind `Lean.Parser.Command.structureTk &&
    stx[1][0].isIdent && stx[1][1].getArgs.isEmpty && stx[3].getArgs.isEmpty &&
    (stx[2][1].getArgs.isEmpty || dataSort stx[2][1][0][1]))
  let params ← addBinders {} stx[2][0]
  let fields ← recordFields stx
  let n := s.ns ++ stx[1][0].getId
  let mut ctor := n ++ `mk
  if !stx[4][1].getArgs.isEmpty then
    let c := stx[4][1][0]
    guard (plainModifiers c[0] && c[1].isIdent && c[1].getId.isAtomic && c[2].getArgs.isEmpty)
    ctor := n ++ c[1].getId
  let owner ← env.getModuleIdx? mn
  let member := fun (name : Name) => do
    let ci ← localNames.find? name
    guard (ci.name == name && env.getModuleIdxFor? name == some owner && env.find? name == some ci &&
      !ci.isUnsafe && !ci.isPartial && !parser.contains name)
    return ci
  let .inductInfo iv ← member n | none
  let .ctorInfo cv ← member ctor | none
  let info ← getStructureInfo? env n
  guard (info.structName == n && info.parentInfo.isEmpty && info.fieldNames == fields.map (·.name) &&
    info.fieldInfo.size == fields.size && iv.ctors == [ctor] && iv.all == [n] &&
    !iv.isRec && !iv.isReflexive && iv.numIndices == 0 && iv.numNested == 0 &&
    iv.levelParams.isEmpty && iv.numParams == params.vars.size && cv.induct == n &&
    cv.cidx == 0 && cv.numFields == fields.size && cv.numParams == iv.numParams && cv.levelParams.isEmpty)
  let mut ty := iv.type
  let mut body := cv.type
  for p in params.vars do
    let .forallE x a more bi := ty | none
    let .forallE y b rest ci := body | none
    guard (dataSort p.type[1] && x == p.name && x == y && bi == p.info && ci == .implicit &&
      a == mkSort .one && a == b)
    ty := more
    body := rest
  guard (ty == mkSort .one)
  let generated := dataGenerated n ctor
  for name in generated do
    let ci ← member name
    if ci matches .defnInfo _ then guard (dataRecordHelper env ci)
  let flat := mkFlatCtorOfStructCtorName ctor
  guard (dataRecordHelper env (← member flat))
  let mut names := generated.push flat
  let self := recordApp iv.toConstantVal iv.numParams
  let parameters := params.vars.map (·.name)
  for f in fields, i in [:fields.size] do
    let .forallE x domain rest bi := body | none
    guard (x == f.name && bi == f.info && !parameters.contains x && f.type[0].getArgs.isEmpty &&
      dataDomain parser env parameters i (domain.approxDepth.toNat + 1) f.type[1][0][1] domain)
    let p := n ++ x
    let fi ← info.fieldInfo.find? (·.fieldName == x)
    let pi ← env.getProjectionFnInfo? p
    let .defnInfo d ← member p | none
    guard (fi.binderInfo == bi && fi.subobject?.isNone && fi.projFn == p && info.getProjFn? i == some p &&
      pi.ctorName == ctor && pi.i == i && pi.numParams == iv.numParams && !pi.fromClass &&
      d.levelParams.isEmpty && d.safety == .safe &&
      lambdaMatches d.type d.value (iv.numParams + 1) (.proj n i (.bvar 0)))
    let mut proj := d.type
    for v in params.vars do
      let .forallE y dom tail binder := proj | none
      guard (y == v.name && dom == mkSort .one && binder == .implicit)
      proj := tail
    guard (proj == mkForall `self .default self ((domain.lowerLooseBVars i i).liftLooseBVars 0 1))
    names := names.push p
    body := rest
  guard (body == self.liftLooseBVars 0 fields.size)
  return (iv, cv, names)

/-- Install only the checked record in the toolchain environment. Lean's
deriving handlers use registered projections, field order and the flat
constructor. Compilation here registers the inductive's representation
for Lean's code generator. No generated function is run. -/
private def prepareDeriving (iv : InductiveVal) (fields : Array Name)
    (flat : DefinitionVal) : MetaM Unit := do
  let n := iv.name
  compileDecls #[n]
  Meta.mkProjections n (fields.map fun x => {ref := .missing, projName := n ++ x}) false
  modifyEnv fun env => registerStructure env {structName := n, fields := fields.map fun x =>
    {fieldName := x, projFn := n ++ x, subobject? := none, binderInfo := .default}}
  addDecl (.defnDecl flat)

/-- Anchor the declaration and its selected identifier to the same source
positions as the compiler. In particular an instance synthesized from a
different command is not a witness for this deriving clause. -/
private def sourceAnchor (env : Environment) (map : FileMap) (ci : ConstantInfo)
    (decl id : Syntax) : Bool := Id.run do
  let some ranges := rangeOf env ci | return false
  let some span := decl.getRange? | return false
  let some sel := id.getRange? | return false
  return ranges.range.pos == map.toPosition span.start &&
    ranges.range.endPos == map.toPosition span.stop &&
    ranges.selectionRange.pos == map.toPosition sel.start &&
    ranges.selectionRange.endPos == map.toPosition sel.stop

/-- The read-only project environment is used for comparison only. Generate
instances in the Lean-only environment, synchronously, from class names and
the validated record. Compare *all* new constants, including matchers and
proofs. Only definitions are returned in the second array for classification
as derived bodies, independently of executable evidence. -/
private def derivedMembers (base env : Environment) (mn ns n : Name)
    (localNames : NameMap ConstantInfo) (classes : Array Name) (clause : Syntax) (map : FileMap) :
    IO (Option (Array Name × Array Name)) := do
  let some owner := env.getModuleIdx? mn | return none
  let generate : Elab.Command.CommandElabM Unit := do
    Elab.Command.withScope (fun sc => {sc with currNamespace := ns}) do
      for cls in classes do
        Elab.applyDerivingHandlers cls #[n]
  let opts := ({} : Options).setBool `Elab.async false
  let ctx : Elab.Command.Context :=
    {fileName := mn.toString, fileMap := default, snap? := none, cancelTk? := none}
  let .ok (_, state) ← EIO.toIO' <| (generate ctx).run (Elab.Command.mkState base {} opts)
    | return none
  if state.messages.hasErrors then return none
  let fresh := state.env.constants.foldStage2 (fun acc _ ci => acc.push ci) (#[] : Array ConstantInfo)
  let mut names := #[]
  let mut defs := #[]
  let mut instances : NameSet := {}
  for ci in fresh do
    if base.contains ci.name then continue
    unless !ci.isUnsafe && !ci.isPartial && env.getModuleIdxFor? ci.name == some owner &&
        env.find? ci.name == some ci && localNames.find? (privateToUserName ci.name) == some ci do
      return none
    match ci with
    | .defnInfo d =>
      defs := defs.push d.name
      let target := d.type.getForallBody
      if let .app (.const cls _) arg := target then
        if arg.isAppOf n && classes.contains cls then
          let some item := clause[0][1].getSepArgs.find? (·[1].getId == cls) | return none
          unless !instances.contains cls && sourceAnchor env map ci item item[1] do return none
          instances := instances.insert cls
    | .thmInfo _ => pure ()
    | _ => return none
    names := names.push ci.name
  unless classes.all instances.contains do return none
  return some (names, defs)

/-- Regenerate every auxiliary, including the SizeOf instance, injectivity
proofs and no-confusion principles. The kernel checks the inductive from its
validated signature in a fresh copy of the Lean-only parser environment.
No project initializers or commands are executed, and no existing generated
declaration can be reused. This checks compiler origin, not execution. -/
private def dataRecord (parser env : Environment) (mn : Name) (localNames : NameMap ConstantInfo)
    (s : Scope) (decl : Syntax) (map : FileMap) : IO (Option (Array Name × Array Name)) := do
  let some classes := dataDerivations decl[1][5] | return none
  let some (iv, cv, names) := dataLayout parser env mn localNames s decl | return none
  unless classes.isEmpty || sourceAnchor env map (.inductInfo iv) decl decl[1][1][0] do return none
  let some info := getStructureInfo? env iv.name | return none
  let some (.defnInfo flat) := localNames.find? (mkFlatCtorOfStructCtorName cv.name) | return none
  try
    let gen : MetaM Unit := do
      let ctor : Constructor := {name := cv.name, type := cv.type}
      addDecl (.inductDecl [] iv.numParams [{name := iv.name, type := iv.type, ctors := [ctor]}] false)
      mkCasesOn iv.name
      mkRecOn iv.name
      mkCtorIdx iv.name
      mkNoConfusion iv.name
      Meta.mkSizeOfInstances iv.name
      Meta.mkInjectiveTheorems iv.name
      unless classes.isEmpty do prepareDeriving iv info.fieldNames flat
    let (_, state) ← gen.run'.toIO {fileName := mn.toString, fileMap := default}
      {env := parser.setMainModule mn}
    for name in dataGenerated iv.name cv.name do
      let some expected := state.env.find? name | return none
      unless localNames.find? name == some expected do return none
    if classes.isEmpty then return some (names, #[])
    let some (members, defs) ← derivedMembers state.env env mn s.ns iv.name localNames classes decl[1][5] map
      | return none
    return some (names ++ members, defs)
  catch _ =>
    return none

/-- A mixed module can contain unrelated declarations outside command
coverage. Preserve only individually regenerated deriving groups, never
command coverage for the module. No unsupported command is elaborated.
Skip sections with variables or modifiers and reject ambiguous bindings. -/
def derivedRecordDefinitions (parser : Environment) (mn : Name) (md : ModuleData)
    (src : String) (env : Environment) : IO NameSet := do
  unless src.contains "deriving" && md.constants.any (· matches .inductInfo _) do return {}
  let hdr ← Lean.parseImports' src mn.toString
  unless hdr.imports == md.imports && hdr.isModule == md.isModule do return {}
  let ctx := Parser.mkInputContext src mn.toString
  let (_, state, msgs) ← Parser.parseHeader ctx
  unless msgs.toList.isEmpty do return {}
  let mut localNames : NameMap ConstantInfo := {}
  for ci in md.constants do
    let n := privateToUserName ci.name
    if localNames.contains n then return {}
    localNames := localNames.insert n ci
  let mut scopes : List (Scope × Bool) := [({}, true)]
  let mut found : NameSet := {}
  let mut next := state
  repeat
    let (cmd, st, errs) := Parser.parseCommand ctx {env := parser, options := {}} next {}
    unless errs.toList.isEmpty do return {}
    next := st
    let k := cmd.getKind
    if k == `Lean.Parser.Command.eoi then break
    let some (scope, active) := scopes.head? | return {}
    if k == `Lean.Parser.Command.namespace || k == `Lean.Parser.Command.section then
      let ns := k == `Lean.Parser.Command.namespace
      let supported := active && (ns || cmd[0].getArgs.all (·.getArgs.isEmpty))
      let labels := if ns then cmd[1].getId.components else
        if cmd[2].getArgs.isEmpty then [.anonymous] else cmd[2][0].getId.components
      let mut inner := scope
      for label in labels do
        inner := {inner with label, ns := if ns then inner.ns ++ label else inner.ns}
        scopes := (inner, supported) :: scopes
    else if k == `Lean.Parser.Command.end then
      let labels := if cmd[1].getArgs.isEmpty then [.anonymous] else cmd[1].getId.components.reverse
      for label in labels do
        let (inner, _) :: rest := scopes | return {}
        unless inner.label == label && !rest.isEmpty do return {}
        scopes := rest
    else if k == `Lean.Parser.Command.variable then
      scopes := (scope, false) :: scopes.drop 1
    else if active && k == `Lean.Parser.Command.declaration &&
        cmd[1].isOfKind `Lean.Parser.Command.structure && !cmd[1][5][0].getArgs.isEmpty then
      if let some (_, defs) ← dataRecord parser env mn localNames scope cmd ctx.fileMap then
        for n in defs do
          if found.contains n then return {}
          found := found.insert n
  return found

/-- Recover the matcher table from the data-only imports. Lean's equation
and splitter tables themselves are ephemeral. Set the module *after* the
table is ready so realizations capture it and use the original private scope. -/
private def equationBase (base : Environment) (mn : Name) : Environment := Id.run do
  let mut env := base
  for i in [:base.header.moduleData.size] do
    for entry in Meta.Match.Extension.extension.getModuleEntries base i do
      env := Meta.Match.Extension.addMatcherInfo env entry.name entry.info
  return env.setMainModule mn

private def equationOwner? (ci : ConstantInfo) : Option Name := do
  let .thmInfo t := ci | none
  let body := t.type.getForallBody
  guard (body.isAppOfArity ``Eq 3)
  let lhs ← body.getAppArgs[1]?
  lhs.getAppFn.constName?

/-- Sparse eliminators use a fresh counter that depends on the elaboration
context. Match only private children referenced by this splitter, one-to-one,
comparing their entire definitions modulo their own names. The splitter
itself must then agree after just this substitution. -/
private def matchedAuxiliaries (base regen : Environment) (md : ModuleData)
    (actual expected : Lean.Expr) : Option (Lean.Expr × NameSet) := do
  let used := actual.getUsedConstantsAsSet
  let mut names : NameMap Name := {}
  let mut members : NameSet := {}
  for dep in expected.getUsedConstantsAsSet do
    if base.contains dep then continue
    -- A generated equation can also use a theorem emitted by the very
    -- same regeneration (e.g. the default branch of a sparse match).
    -- These keep their names and must agree including the proof term.
    if let some (.thmInfo t) := regen.find? dep then
      guard (used.contains dep && md.constants.contains (.thmInfo t))
      continue
    guard (isPrivateName dep && isSparseCasesOn regen dep)
    let some (.defnInfo d) := regen.find? dep | none
    guard (d.all == [d.name] && d.safety == .safe)
    let #[child] := md.constants.filterMap (fun ci => do
      let .defnInfo c := ci | none
      guard (isPrivateName c.name && used.contains c.name && !members.contains c.name &&
        !base.contains c.name && { d with name := c.name, all := [c.name] } == c)
      return c.name) | none
    names := names.insert dep child
    members := members.insert child
  let value := expected.replace fun e => do
    let .const n us := e | none
    return mkConst (← names.find? n) us
  return (value,members)

private def splitterMembers (base regen : Environment) (md : ModuleData)
    (actual expected : DefinitionVal) : Option NameSet := do
  guard (isPrivateName actual.name && actual.safety == .safe)
  let (value,members) ← matchedAuxiliaries base regen md actual.value expected.value
  guard ({ expected with value } == actual)
  return members.insert actual.name

/-- Ask Lean to regenerate equations in a fresh copy of exactly the imports.
Never ask a module containing the candidates: Lean can reuse already-present
equations without generating them. The LHS only suggests an owner. Evidence
comes from comparing the resulting declarations, including proof terms.
Only the builtin generators run, with no project extension initializers. -/
def importedEquations (load : Array Import → IO Environment) (mn : Name) (md : ModuleData)
    (extras : Array ConstantInfo) : IO NameSet := do
  if extras.isEmpty then return {}
  try
    let base := equationBase (← load md.imports) mn
    let mut owners : NameSet := {}
    for ci in extras do
      if let some owner := equationOwner? ci then owners := owners.insert owner
    -- A splitter can be unused even when all its equations are reachable.
    for ci in md.constants do
      if let some owner := equationOwner? ci then
        if Meta.isMatcherCore base owner then owners := owners.insert owner
    let regenerate : MetaM Unit := do
      for owner in owners do
        unless base.isSafeDefinition owner do continue
        if Meta.isMatcherCore base owner then
          discard <| Meta.Match.getEquationsFor owner
        else
          discard <| Meta.getEqnsFor? owner
          discard <| Meta.getUnfoldEqnFor? owner (nonRec := true)
    let (_, state) ← regenerate.run'.toIO {fileName := mn.toString, fileMap := default} {env := base}
    let mut found : NameSet := {}
    for ci in extras do
      if base.contains ci.name then continue
      let some expected := state.env.find? ci.name | continue
      match ci, expected with
      | .thmInfo t, .thmInfo e =>
        if t == e then found := found.insert t.name
        else if isPrivateName t.name then
          if let some (value,_) := matchedAuxiliaries base state.env md t.value e.value then
            if { e with value } == t then found := found.insert t.name
      | .defnInfo d, .defnInfo e =>
        if let some members := splitterMembers base state.env md d e then
          found := found ++ members
      | _, _ => continue
    return found
  catch _ =>
    return {}

/-- Recursive theorem elaboration can leave unused *proof-valued* matchers.
Require a registered, range-free matcher of a local source theorem. A
polymorphic eliminator must instead be reachable from the checked proof. -/
private def proofMatcher (env : Environment) (ci : ConstantInfo) : IO Bool := do
  let .defnInfo d := ci | return false
  unless d.safety == .safe && !isPrivateName d.name && (rangeOf env ci).isNone &&
      NoemaShell.Ingest.registeredMatcher env ci.name do return false
  let some (.thmInfo th) := env.find? d.name.getPrefix | return false
  unless env.getModuleIdxFor? th.name == env.getModuleIdxFor? ci.name &&
      (rangeOf env (.thmInfo th)).isSome do return false
  try
    let (ok,_) ← (Meta.isProp d.type).run'.toIO {fileName := "",fileMap := default} {env}
    return ok
  catch _ => return false

/-- A public helper must be part of a theorem's actual dependency closure.
Compiler matcher metadata or a proof-typed recursion functional is required
in addition to an empty declaration range. Do not accept a name pattern alone. -/
private def embeddedProofs (env : Environment) (md : ModuleData) : IO NameSet := do
  unless md.constants.any (fun ci => ci matches .inductInfo _ ) do return {}
  let mut candidates : NameMap ConstantInfo := {}
  let mut queue := #[]
  for ci in md.constants do
    if ci matches .thmInfo _ then queue := queue.push ci
    let .defnInfo d := ci | continue
    if d.type.getForallBody.isProp && (rangeOf env ci).isSome then queue := queue.push ci
    unless d.safety == .safe && (rangeOf env ci).isNone && !isPrivateName ci.name do continue
    if NoemaShell.Ingest.registeredMatcher env ci.name then
      candidates := candidates.insert ci.name ci
    else if d.name == d.name.getPrefix ++ `_f then
      let some (.thmInfo th) := env.find? d.name.getPrefix | continue
      unless th.value.getUsedConstantsAsSet.contains d.name &&
          env.getModuleIdxFor? th.name == env.getModuleIdxFor? d.name do continue
      try
        let (ok,_) ← (Meta.isProp d.type).run'.toIO {fileName := "",fileMap := default} {env}
        if ok then candidates := candidates.insert ci.name ci
      catch _ => continue
  let mut used : NameSet := {}
  for i in [:md.constants.size] do
    let some ci := queue[i]? | break
    for dep in ci.getUsedConstantsAsSet do
      if let some child := candidates.find? dep then
        queue := queue.push child
        candidates := candidates.erase dep
        used := used.insert dep
  return used

/-- A source theorem may use private auxiliaries such as a lifted proof.
Everything outside that closure must be independently regenerated. Kernel
replay and executable coverage are still required by the receipt. -/
private def accountedFor (env : Environment) (mn : Name) (md : ModuleData) (named : NameSet)
    (load? : Option (Array Import → IO Environment)) : IO Bool := do
  let mut pending := #[]
  let embedded ← embeddedProofs env md
  let mut extras : NameMap ConstantInfo := {}
  for ci in md.constants do
    if named.contains (privateToUserName ci.name) || embedded.contains ci.name || (← proofMatcher env ci) then
      pending := pending.push ci
    else
      unless (ci matches .thmInfo _ | .defnInfo { safety := .safe, .. }) &&
          (rangeOf env ci).isNone do return false
      extras := extras.insert ci.name ci
  for i in [:md.constants.size] do
    let some ci := pending[i]? | break
    if extras.isEmpty then return true
    for dep in ci.getUsedConstantsAsSet do
      if let some helper := extras.find? dep then
        -- A lifted proof may be referenced by the theorem's recursion
        -- functional, rather than directly by its body. Require the
        -- functional's checked reachability and the same source owner.
        let direct := dep.getPrefix == ci.name && (ci matches .thmInfo _)
        let throughFunctional := embedded.contains ci.name &&
          ci.name == dep.getPrefix ++ `_f && named.contains dep.getPrefix &&
          env.find? ci.name == some ci && env.find? dep == some helper &&
          (env.find? dep.getPrefix matches some (.thmInfo _))
        unless isPrivateName dep || (helper matches .thmInfo _) && (direct || throughFunctional) do continue
        extras := extras.erase dep
        pending := pending.push helper
  if extras.isEmpty then return true
  let some load := load? | return false
  let unbound := extras.toList.toArray.map Prod.snd
  let generated ← importedEquations load mn md unbound
  return unbound.all (generated.contains ·.name)

/-- Empty declaration tables alone do not imply import-only files. In
particular a command such as #eval can run with no exported constants. -/
def commands (parser : Environment) (mn : Name) (md : ModuleData) (src : String)
    (env : Environment := parser) (load? : Option (Array Import → IO Environment) := none)
    (derived? : Option (IO.Ref NameSet) := none) : IO (Bool × Bool × String) := do
  let hdr ← Lean.parseImports' src mn.toString
  unless hdr.imports == md.imports && hdr.isModule == md.isModule do return (false,false,"import-header")
  let ctx := Parser.mkInputContext src mn.toString
  let (_, state, msgs) ← Parser.parseHeader ctx
  if !msgs.toList.isEmpty then return (false,false,"parse-header")
  let mut localNames : NameMap ConstantInfo := {}
  for ci in md.constants do
    let n := privateToUserName ci.name
    if localNames.contains n then return (false,false,"ambiguous-declaration")
    localNames := localNames.insert n ci
  let mut named : NameSet := {}
  let mut relations : Array Declaration := #[]
  let mut theoremOnly := true
  let mut next := state
  let mut scopes : List Scope := [{}]
  let mut hasVariables := false
  repeat
    let (cmd, st, errs) := Parser.parseCommand ctx {env := parser, options := {}} next {}
    unless errs.toList.isEmpty do return (false,false,"parse-command")
    next := st
    let k := cmd.getKind
    if k == `Lean.Parser.Command.eoi then break
    let some scope := scopes.head? | return (false,false,"missing-scope")
    if (cmd.find? (·.isOfKind `Lean.includeStr)).isSome then return (false,false,"external-read")
    if (cmd.find? (·.isOfKind `Lean.Parser.Tactic.runTac)).isSome then return (false,false,"run-tactic")
    if k == `Lean.Parser.Command.namespace || k == `Lean.Parser.Command.section then
      let ns := k == `Lean.Parser.Command.namespace
      if !ns && cmd[0].getArgs.any (!·.getArgs.isEmpty) then return (false,false,"section-modifier")
      let labels := if ns then cmd[1].getId.components else
        if cmd[2].getArgs.isEmpty then [.anonymous] else cmd[2][0].getId.components
      let mut inner := scope
      for label in labels do
        inner := {inner with label, ns := if ns then inner.ns ++ label else inner.ns}
        scopes := inner :: scopes
    else if k == `Lean.Parser.Command.end then
      let labels := if cmd[1].getArgs.isEmpty then [.anonymous] else cmd[1][0].getId.components.reverse
      for label in labels do
        let inner :: rest := scopes | return (false,false,"end-scope")
        unless inner.label == label && !rest.isEmpty do return (false,false,"end-scope")
        scopes := rest
    else if [`Lean.Parser.Command.moduleDoc, `Lean.Parser.Command.open].contains k then
      continue
    else if !md.constants.isEmpty && k == `Lean.Parser.Command.universe then
      continue
    else if !md.constants.isEmpty && k == `Lean.Parser.Command.variable then
      let some updated := variables scope cmd | return (false,false,"section-variable")
      scopes := updated :: scopes.drop 1
      hasVariables := true
    else if k == `Lean.Parser.Command.include || k == `Lean.Parser.Command.omit then
      let some updated := inclusion scope cmd | return (false,false,"section-inclusion")
      scopes := updated :: scopes.drop 1
    else
      let mut current := scope
      let mut body := cmd
      while body.isOfKind `Lean.Parser.Command.in do
        let some updated := inclusion current body[0] | return (false,false,"local-command")
        current := updated
        body := body[2]
      let decls := if body.isOfKind `Lean.Parser.Command.mutual then body[1].getArgs else #[body]
      if decls.isEmpty then return (false,false,k.toString)
      if decls.any (fun d => d.isOfKind `Lean.Parser.Command.declaration &&
          d[1].isOfKind `Lean.Parser.Command.inductive) then
        let some group := relationGroup env current decls localNames | return (false,false,"indexed-relation")
        relations := relations.push group
        continue
      for decl in decls do
        if decl.isOfKind `Lean.Parser.Command.declaration && decl[1].isOfKind `Lean.Parser.Command.structure &&
            decl[1][2][1][0][1].isOfKind `Lean.Parser.Term.prop then
          let some members := proofRecord env mn localNames current decl | return (false,false,"proof-record")
          for n in members do
            if named.contains n then return (false,false,"declaration-binding")
            named := named.insert n
          continue
        if decl.isOfKind `Lean.Parser.Command.declaration && decl[1].isOfKind `Lean.Parser.Command.structure then
          let some (members,derived) ← dataRecord parser env mn localNames current decl ctx.fileMap
            | return (false,false,"data-record")
          if let some ref := derived? then ref.modify fun s => derived.foldl (·.insert ·) s
          for member in members do
            let n := privateToUserName member
            if named.contains n then return (false,false,"declaration-binding")
            named := named.insert n
          theoremOnly := false
          continue
        let some (n,tag) := commandName current.ns decl | return (false,false,commandReason decl)
        let some ci := localNames.find? n | return (false,false,"declaration-binding")
        unless kind ci == tag && !named.contains n do return (false,false,"declaration-binding")
        unless bindersMatch current decl ci do return (false,false,"section-binders")
        if let .defnInfo d := ci then
          let pred := if decls.size == 1 then relationPredicate env decl d else none
          if let some p := pred then relations := relations.push p
          else if decl[1].isOfKind `Lean.Parser.Command.abbrev then
            return (false,false,"relation-abbreviation")
        theoremOnly := theoremOnly && tag == 2 &&
          (decl.find? (fun s => s.isOfKind `Lean.Parser.Term.whereDecls)).isNone
        named := named.insert n
  if relations.any (fun step => match step with
      | .defnDecl d => d.hints.isAbbrev
      | _ => true) then
    let some members ← relationMembers env mn md localNames relations load? |
      return (false,false,"relation-family")
    for n in members do
      if named.contains n then return (false,false,"declaration-binding")
      named := named.insert n
  let withPredicates := md.constants.any fun ci =>
    ci matches .defnInfo _ && ci.type.getForallBody.isProp
  if hasVariables || withPredicates || md.constants.any (· matches .inductInfo _) then
    unless ← accountedFor env mn md named load? do return (false,false,"unbound-generated-declaration")
  let covered := named.isEmpty == md.constants.isEmpty
  return (covered, theoremOnly && !named.isEmpty, if covered then "" else "declaration-count")

/-- Match equation generation can introduce private matchers, sparse
eliminators and abbreviations of an existing matcher in a theorem module.
Read the compiler's actual extension entries, not name suffixes. With
data-only imports the matcher extension's assembled map is unavailable. -/
private def proofHelper (env : Environment) (d : DefinitionVal) : Bool := Id.run do
  unless d.safety == .safe && isPrivateName d.name && (rangeOf env (.defnInfo d)).isNone do
    return false
  let registered := fun (n : Name) => Id.run do
    let some owner := env.getModuleIdxFor? n | return false
    return (Lean.Meta.Match.Extension.extension.getModuleEntries env owner).any (·.name == n)
  if isSparseCasesOn env d.name || registered d.name then return true
  let .const target us := d.value | return false
  let some (.defnInfo original) := env.find? target | return false
  return d.hints.isAbbrev && registered target && original.safety == .safe &&
    d.levelParams == original.levelParams && us == d.levelParams.map Level.param &&
    d.type == original.type

/-- Replay a module against precisely its imports. The kernel rejects
unresolved or ill-typed dependencies. No module declaration may already be
present in that environment, even as a duplicate theorem. -/
private def replayIn (md : ModuleData) (base : ImportPool.Scope) : IO ImportPool.Scope := do
  unless base.env.header.imports == md.imports && !base.env.header.isModule do
    throw (IO.userError "kernel replay requires the exact private imports")
  let mut decls : Std.HashMap Name ConstantInfo := {}
  for ci in md.constants do
    if ci.isUnsafe || ci.isPartial then continue
    if decls.contains ci.name || (base.env.find? ci.name).isSome then
      throw (IO.userError s!"duplicate declaration before kernel replay: {ci.name}")
    decls := decls.insert ci.name ci
  base.replay decls

/-- Archive the selected definitions and theorems as a shared term DAG.
Other declarations remain named references, including unselected local
declarations. Starting from empty tables avoids a global recursor map. -/
private def exportProofs (env : Environment) (defs : Array ConstantInfo) : IO DataVal := do
  let localNames := defs.foldl (fun (s : NameSet) ci => s.insert ci.name) {}
  let mut external : NameHashSet := {}
  let mut recursors : NameMap NameSet := {}
  for n in [``Nat,``Char.ofNat,``String.ofList] do external := external.insert n
  for ci in defs do
    -- Replay skips unsafe and partial definitions. Check the actual record
    -- that dumpConstant will look up, including theorem binder annotations
    -- and names that ordinary expression equality can ignore.
    let some actual := env.find? ci.name (skipRealize := true) |
      throw (IO.userError s!"missing kernel declaration: {ci.name}")
    unless !ci.isUnsafe && !ci.isPartial && actual == ci do
      throw (IO.userError s!"kernel declaration differs: {ci.name}")
    if let .thmInfo t := ci then
      let .thmInfo u := actual | throw (IO.userError s!"missing kernel theorem: {ci.name}")
      unless t.type.equal u.type && t.value.equal u.value do
        throw (IO.userError s!"kernel theorem differs: {ci.name}")
    if let .recInfo rv := ci then
      for n in rv.all do
        recursors := recursors.insert n ((recursors.getD n {}).insert ci.name)
    for n in references ci do
      unless localNames.contains n do external := external.insert n
  let initial : LeanExport.State := {
    visitedNames := ({} : Std.HashMap Name Nat).insert .anonymous 0
    visitedLevels := ({} : Std.HashMap Level Nat).insert .zero 0
    visitedExprs := {}
    noMDataExprs := {}
    visitedConstants := external
    recursorMap := recursors
    exportMData := true }
  IO.FS.withTempFile fun h path => do
    let out := IO.FS.Stream.ofHandle h
    let write : LeanExport.M Unit := do
      LeanExport.dumpMetadata
      for ci in defs do LeanExport.dumpConstant ci.name
    let (_, state) ← IO.withStdout out <| (ReaderT.run write {env}).run initial
    -- Each inductive in a group maps to the entire kernel recursor set,
    -- including recursors for nested occurrences. Check exported identities
    -- via the writer's own name table, independently of the group size.
    let mut expected : Std.HashMap Nat (List Nat) := {}
    for (n, rs) in recursors do
      let some i := state.visitedNames[n]? | throw (IO.userError "unexported family")
      let some ids := rs.toList.mapM (fun r => state.visitedNames[r]?) |
        throw (IO.userError "unexported recursor")
      expected := expected.insert i ids
    out.flush
    IO.FS.withFile path .read fun input => do
      let mut count := 0
      let mut proofs := 0
      let mut bodies := 0
      let mut families := 0
      let mut members := 0
      repeat
        let line ← input.getLine
        if line.isEmpty then break
        let row ← IO.ofExcept (Noema.Json.parse line)
        if let some thm := row.get? "thm" then
          unless (thm.get? "type").isSome && (thm.get? "value").isSome do
            throw (IO.userError "missing theorem statement or proof term")
          proofs := proofs + 1
        if let some body := row.get? "def" then
          unless (body.get? "type").isSome && (body.get? "value").isSome do
            throw (IO.userError "missing definition type or body")
          bodies := bodies + 1
        if let some block := row.get? "inductive" then
          let some (.arr tys) := block.get? "types" | throw (IO.userError "missing family")
          let some (.arr ctors) := block.get? "ctors" | throw (IO.userError "missing constructors")
          let some (.arr recs) := block.get? "recs" | throw (IO.userError "missing recursors")
          let nameId := fun (e : Noema.Json.J) => (e.get? "name").bind Noema.Json.J.getNat?
          let some ids := recs.mapM nameId | throw (IO.userError "unnamed recursor")
          unless !tys.isEmpty && tys.all (fun ty => ((nameId ty).bind (expected[·]?)) == some ids) &&
              (tys ++ ctors ++ recs).all (fun x => (x.get? "type").isSome && (x.get? "name").isSome) &&
              recs.all (fun r => (r.get? "rules").isSome) do throw (IO.userError "missing family terms")
          families := families + tys.length
          members := members + tys.length + ctors.length + recs.length
        count := count + 1
      unless proofs == (defs.filter (fun ci => ci matches .thmInfo _)).size &&
          families == recursors.size && proofs + bodies + members == defs.size do
        throw (IO.userError "incomplete kernel term export")
      return .con termsTy 0 [natD count, bytesD (← IO.FS.readBinFile path)]

private def agreement (verified : Array DataVal) : IO (Std.HashMap String DataVal) := do
  let mut byName := {}
  for row in verified do
    let (table,objects) ← IO.ofExcept (Finite.program row)
    let .con _ _ [.lit (.str name),_,_,_] := table | throw (IO.userError "missing checked name")
    let call := (Finite.tableKey table, Finite.tableObject table)
    let members := (call :: objects).toArray.map fun (key,obj) =>
      DataVal.con memberTy 0 [strD key,strD (NoemaShell.Repo.contentHex obj)]
    byName := Std.HashMap.insert byName name (SourceSeq.pack members)
  return byName

/-- Inspect the exact kernel codomain. A predicate defines a proposition,
not a decision procedure for it. Never reduce an arbitrary return type or
classify a function merely because it has proof arguments. -/
private def predicateType : Lean.Expr → Bool
  | .forallE _ _ b _ => predicateType b
  | .sort .zero => true
  | _ => false

/-- Reject an unsupported field layout before selecting a full family
receipt. The ordinary partial receipt still preserves individual evidence. -/
private def fieldPrograms (env : Environment) (digest : String) (verified : Array DataVal) :
    Option Unit := do
  for row in verified do
    let (table,objects) ← (Finite.program row).toOption
    let .con _ _ [.lit (.str name),.lit (.str id),_,_] := table | none
    let some p := env.getProjectionFnInfo? name.toName | continue
    let some (.ctorInfo cv) := env.find? p.ctorName | none
    guard (p.i < cv.numFields && p.numParams == cv.numParams)
    if p.numParams > 0 then
      let proj ← (Finite.readProjection (Snapshot.ofList objects) table).toOption
      guard (proj.params == cv.numParams && proj.ctor == cv.name.toString &&
        proj.names[p.i]? == some name && id == "lean.eval." ++ digest ++ "." ++ name)
      continue
    let mut types := #[]
    let mut ty := cv.type
    for _ in [:cv.numFields] do
      let .forallE _ (.const n []) b _ := ty | none
      types := types.push n
      ty := b
    let f : Field := ⟨cv.induct,cv.name,p.i,types.toList,0,[]⟩
    (checkField (Snapshot.ofList objects) digest name id table f).toOption

/-- Require the entire family to be replayable. A data record is eligible
only with structural evidence for every field and executable evidence for
every ordinary source definition. Derived operations can also carry
independent executable evidence. -/
private def familyModule (env : Environment) (mn : Name) (defs : Array ConstantInfo)
    (helpers embedded proofMatchers : NameSet) (links : Std.HashMap String DataVal) (extended : Bool)
    (assumptions : NameMap (Array Name))
    (derived : NameSet := {}) :
    Option (NameMap Nat) := do
  let owner ← env.getModuleIdx? mn
  let mut tags := {}
  let mut relevant := false
  let mut hasData := false
  let dataFamily := fun (n : Name) => Id.run do
    let some (.inductInfo iv) := env.find? n | return false
    return !predicateType iv.type
  for ci in defs do
    let tag ← match ci with
      | .thmInfo _ => some 0
      | .defnInfo d => do
        guard (d.safety == .safe)
        if helpers.contains d.name || proofRecordHelper env ci || relationHelper env ci then pure 2
        else if extended && proofMatchers.contains ci.name then pure 13
        else if extended && embedded.contains ci.name then pure 12
        else if extended && derived.contains d.name then pure 14
        else if extended && dataRecordHelper env ci then pure 9
        else if predicateType d.type then
          relevant := true
          pure 1
        else
          guard (extended && links.contains d.name.toString)
          if env.isProjectionFn d.name then
            guard (dataFamily d.name.getPrefix)
            pure 10
          else pure 11
      | .inductInfo i => do
        guard (!isPrivateName i.name && !i.ctors.isEmpty)
        relevant := true
        if i.numIndices > 0 then
          guard (extended && predicateType i.type)
          pure 3
        else
          guard (i.numNested == 0 && i.ctors.length == 1 && i.all == [i.name] &&
            (getStructureInfo? env i.name).isSome)
          if predicateType i.type then pure 3
          else
            guard (extended && i.numParams <= 32 && i.levelParams.isEmpty && i.type.getForallBody == mkSort .one)
            let some (.ctorInfo cv) := env.find? i.ctors.head! | none
            let mut ty := cv.type.getForallBodyMaxDepth cv.numParams
            for j in [:cv.numFields] do
              let .forallE f a b _ := ty | none
              guard (links.contains (i.name ++ f).toString)
              match a with
              | .const n [] => guard (cv.numParams == 0 || Finite.projectionCarriers.contains n.toString)
              | .bvar k => guard (j <= k && k < j + cv.numParams)
              | _ => none
              ty := b
            hasData := true
            pure 6
      | .ctorInfo c => some (if dataFamily c.induct then 7 else 4)
      | .recInfo r => some (if dataFamily r.name.getPrefix then 8 else 5)
      | _ => none
    guard (tag == 14 || (tag == 10 || tag == 11) == links.contains ci.name.toString)
    guard (!ci.isUnsafe && !ci.isPartial && env.find? ci.name == some ci &&
      env.getModuleIdxFor? ci.name == some owner &&
      (assumptions.find? ci.name).any (·.all allowed.contains))
    tags := NameMap.insert tags ci.name tag
  guard (relevant && (hasData || links.isEmpty))
  return tags

/-- Require a direct constructor with a named, independently translated
method. Compare the projection as a function in the kernel. Both constants
must have survived source ownership, axiom auditing and fresh replay. -/
private def beqObservation (env : Environment) (digest : String) (selected : NameSet)
    (verified : Array DataVal) (ci : ConstantInfo) : Option Observation := do
  let .defnInfo d := ci | none
  let .app (.const ``BEq [.zero]) carrier@(.const r []) := d.type | none
  let .app (.app (.const ``BEq.mk [.zero]) arg) method@(.const m []) := d.value | none
  guard (arg == carrier && d.levelParams.isEmpty && selected.contains m &&
    (rangeOf env ci).isSome && [d.name,r,m].all (fun n => n.toString.toName == n))
  let some actual@(.defnInfo f) := env.find? m | none
  let .forallE _ a (.forallE _ b (.const ``Bool []) .default) .default := f.type | none
  guard ((rangeOf env actual).isSome && f.levelParams.isEmpty && a == carrier && b == carrier)
  let row ← verified.find? fun row => match row with
    | .con "Program" 0 [.con _ 0 [.lit (.str name),_,_,_],_] => name == m.toString
    | _ => false
  let (table,objects) ← (Finite.program row).toOption
  let o := Observation.mk d.name.toString r.toString m.toString (Finite.tableKey table) none
  guard (o.program (Snapshot.ofList objects) digest table)
  let projected := mkApp2 (mkConst ``BEq.beq [.zero]) carrier (mkConst d.name)
  let .ok ty := Lean.Kernel.check env {} projected | none
  guard (Lean.Kernel.isDefEqGuarded env {} ty f.type &&
    Lean.Kernel.isDefEqGuarded env {} projected method)
  return o

/-- Only definitions regenerated from the validated deriving clause are
eligible. Follow the dictionary value to the real dependent method, check
its argument order, and kernel-check the exact Boolean observation. -/
private def decisionObservation (env : Environment) (digest : String) (selected derived : NameSet)
    (ci : ConstantInfo) : Option Observation := do
  let .defnInfo d := ci | none
  let .app (.const ``DecidableEq [.succ .zero]) carrier@(.const r []) := d.type | none
  let method@(.const m []) := d.value | none
  let some (.defnInfo f) := env.find? m | none
  let some (.inductInfo iv) := env.find? r | none
  let [ctor] := iv.ctors | none
  let some (.ctorInfo cv) := env.find? ctor | none
  guard (derived.contains d.name && derived.contains m && selected.contains m &&
    (rangeOf env ci).isSome && d.levelParams.isEmpty && f.levelParams.isEmpty &&
    [d.name,r,m,ctor].all (fun n => n.toString.toName == n) &&
    iv.numParams == 0 && iv.numIndices == 0 && iv.levelParams.isEmpty &&
    cv.induct == r && cv.numParams == 0 && cv.numFields ≤ Structural.maxLayoutFields)
  let eq := mkApp3 (mkConst ``Eq [.one]) carrier (.bvar 1) (.bvar 0)
  let bind := mkForall .anonymous .default carrier
  guard (f.type == bind (bind (mkApp (mkConst ``Decidable) eq)))
  let observe := fun (source : Lean.Expr) =>
    let lam := mkLambda .anonymous .default carrier
    lam (lam (mkApp2 (mkConst ``Decidable.decide) eq (mkApp2 source (.bvar 1) (.bvar 0))))
  let actual := observe (mkConst d.name)
  let .ok observedTy := Lean.Kernel.check env {} actual | none
  guard (Lean.Kernel.isDefEqGuarded env {} observedTy (bind (bind (mkConst ``Bool))) &&
    Lean.Kernel.isDefEqGuarded env {} actual (observe method))
  let matcher ← f.value.getLambdaBody.getAppFn.constName?
  guard (derived.contains matcher && selected.contains matcher && matcher != d.name && matcher != m)
  let mut fields := #[]
  let mut ty := cv.type
  for _ in [:cv.numFields] do
    let .forallE _ (.const n []) next .default := ty | none
    guard (n.toString.toName == n)
    fields := fields.push n.toString
    ty := next
  let name := Decision.entry m.toString
  guard (ty == carrier && !env.contains name.toName)
  let shape := Decision.Shape.mk ctor.toString fields.toList
  discard <| shape.program digest r.toString m.toString
  return ⟨d.name.toString,r.toString,m.toString,"lean.eval." ++ digest ++ "." ++ name,some shape⟩

def certifyScoped (load : Array Import → IO ImportPool.Scope)
    (env : Environment) (mn : Name) (md : ModuleData) (text : String)
    (m : DataVal) (verified : Array DataVal) (covered theoremOnly : Bool)
    (derived : NameSet := {}) : IO (Option DataVal) := do
  let src := text.crlfToLf
  if md.constants.isEmpty && !covered then return none
  let links ← agreement verified
  let defs := md.constants.qsort fun a b => Name.quickLt a.name b.name
  let mut helpers : NameSet := {}
  let extended := defs.any fun ci => match ci with
    | .inductInfo i => i.numIndices > 0 || !predicateType i.type
    | _ => false
  if covered && links.isEmpty then
    let mut unknown := #[]
    for ci in defs do
      let .defnInfo d := ci | continue
      if proofHelper env d then helpers := helpers.insert d.name
      else if (theoremOnly || extended) && isPrivateName d.name && d.safety == .safe && (rangeOf env ci).isNone then
        unknown := unknown.push ci
    if !unknown.isEmpty then
      helpers := helpers ++ (← importedEquations (fun imports => do return (← load imports).env) mn md unknown)
  let embedded ← if covered && extended then embeddedProofs env md else pure {}
  let mut proofMatchers : NameSet := {}
  if covered && extended then
    for ci in defs do
      if ← proofMatcher env ci then proofMatchers := proofMatchers.insert ci.name
  -- The catalog union can select a different proof of an imported theorem
  -- even when it resolves every local name correctly. Audit and export
  -- from the same kernel replay against this module's exact imports.
  let checked ← if defs.isEmpty then pure (ImportPool.Scope.unindexed env) else replayIn md (← load md.imports)
  let assumptions ← IO.ofExcept <| auditScope checked <| defs.filterMap fun ci =>
    if ci.isUnsafe || ci.isPartial then none else some ci.name
  let logical := if covered && (links.isEmpty ||
      (extended && (fieldPrograms env (Hash.sha256HexBA src.toUTF8) verified).isSome)) then
      familyModule env mn defs helpers embedded proofMatchers links extended assumptions derived else none
  let hasHelpers := covered && theoremOnly && links.isEmpty &&
    defs.any (· matches .defnInfo _) && defs.all (fun ci => match ci with
      | .thmInfo _ => true
      | .defnInfo d => helpers.contains d.name
      | _ => false)
  -- A source function only covers compiler-generated matchers that are
  -- actually used by its kernel term. An ordinary private definition,
  -- unrelated generated command or unverified function blocks completion.
  let hasMatchers := covered && !links.isEmpty && defs.all (fun ci => match ci with
      | .thmInfo _ => true
      | .defnInfo d => links.contains d.name.toString ||
          (d.safety == .safe && (rangeOf env ci).isNone &&
            NoemaShell.Ingest.registeredMatcher env d.name)
      | _ => false) && coveredMatchers m links.keys
  let hasDerived := defs.any fun ci => derived.contains ci.name &&
    (assumptions.find? ci.name).any (·.all allowed.contains)
  let mut proofs := #[]
  let mut selected := #[]
  let mut terms := DataVal.con termsTy 0 [natD 0, bytesD ByteArray.empty]
  if !defs.isEmpty then
    let some owner := env.getModuleIdx? mn | return none
    for ci in defs do
      let tag ← if let some tags := logical then
          let some tag := tags.find? ci.name | return none
          pure tag
        else match ci with
        | .thmInfo _ => pure 0
        | .defnInfo d =>
          unless d.safety == .safe do continue
          if derived.contains ci.name then pure 14
          else
            unless hasHelpers || hasMatchers || links.contains ci.name.toString || (rangeOf env ci).isSome do continue
            pure 1
        | _ => continue
      unless env.find? ci.name == some ci && env.getModuleIdxFor? ci.name == some owner do continue
      let some axioms := assumptions.find? ci.name | continue
      unless axioms.all allowed.contains do continue
      let deps := SourceSeq.pack ((axioms.qsort Name.lt).map (fun n => strD n.toString))
      let members := if tag == 1 || tag == 10 || tag == 11 || tag == 14 then links.getD ci.name.toString (SourceSeq.pack #[]) else SourceSeq.pack #[]
      let rowTy := if hasDerived then derivedDeclTy else if logical.isNone then proofTy else if extended then familyDeclTy else logicDeclTy
      proofs := proofs.push (.con rowTy tag [strD ci.name.toString, strD (toString ci.type), deps, members])
      selected := selected.push ci
    if selected.isEmpty then return none
    terms ← exportProofs checked.env selected
  let imports := SourceSeq.pack (md.imports.map Header.importD)
  let schema := if hasDerived then (if logical.isSome then derivedFamilyTy else derivedTy)
    else if selected.size != defs.size then moduleTy
    else if logical.isSome && extended then familyTy else if logical.isSome then logicTy else if hasHelpers then proofOnlyTy else if hasMatchers then matchedTy else moduleTy
  let digest := Hash.sha256HexBA src.toUTF8
  let receipt := DataVal.con schema 0 [strD mn.toString, strD Lean.versionString,
    strD digest, .lit (.bool md.isModule), imports,
    SourceSeq.pack proofs, terms, strD (Hash.sha256HexBA (Fast.encodeDataBA m)), .lit (.bool covered)]
  let names := selected.foldl (fun (s : NameSet) ci => s.insert ci.name) {}
  let observations := selected.filterMap fun ci =>
    beqObservation env digest names verified ci <|> decisionObservation env digest names derived ci
  return some (withObservations receipt observations)

def certify (load : Array Import → IO Environment) (env : Environment) (mn : Name) (md : ModuleData) (text : String)
    (m : DataVal) (verified : Array DataVal) (covered theoremOnly : Bool)
    (derived : NameSet := {}) : IO (Option DataVal) :=
  certifyScoped (fun imports => do return .unindexed (← load imports)) env mn md text m verified covered theoremOnly derived

end LeanElab.Proof
