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
    if cmd[1].isOfKind `Lean.Parser.Command.definition && cmd[1][4].getArgs.isEmpty then some 1 else none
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
private def variables (s : Scope) (cmd : Syntax) : Option Scope := do
  guard cmd[0].getArgs.isEmpty
  let mut vars := s.vars
  for b in cmd[2].getArgs do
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
private def splitterMembers (base regen : Environment) (md : ModuleData)
    (actual expected : DefinitionVal) : Option NameSet := do
  guard (isPrivateName actual.name && actual.safety == .safe)
  let used := actual.value.getUsedConstantsAsSet
  let mut names : NameMap Name := {}
  let mut members : NameSet := {}
  for dep in expected.value.getUsedConstantsAsSet do
    if base.contains dep then continue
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
  let value := expected.value.replace fun e => do
    let .const n us := e | none
    return mkConst (← names.find? n) us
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
      | .thmInfo t, .thmInfo e => if t == e then found := found.insert t.name
      | .defnInfo d, .defnInfo e =>
        if let some members := splitterMembers base state.env md d e then
          found := found ++ members
      | _, _ => continue
    return found
  catch _ =>
    return {}

/-- A source theorem may use private auxiliaries such as a lifted proof.
Everything outside that closure must be independently regenerated. Kernel
replay and executable coverage are still required by the receipt. -/
private def accountedFor (env : Environment) (mn : Name) (md : ModuleData) (named : NameSet)
    (load? : Option (Array Import → IO Environment)) : IO Bool := do
  let mut pending := #[]
  let mut extras : NameMap ConstantInfo := {}
  for ci in md.constants do
    if named.contains (privateToUserName ci.name) then pending := pending.push ci
    else
      unless (ci matches .thmInfo _ | .defnInfo { safety := .safe, .. }) &&
          (rangeOf env ci).isNone do return false
      extras := extras.insert ci.name ci
  for i in [:md.constants.size] do
    let some ci := pending[i]? | break
    if extras.isEmpty then return true
    for dep in ci.getUsedConstantsAsSet do
      if !isPrivateName dep then continue
      if let some helper := extras.find? dep then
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
    (env : Environment := parser) (load? : Option (Array Import → IO Environment) := none) :
    IO (Bool × Bool × String) := do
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
      for decl in decls do
        let some (n,tag) := commandName current.ns decl | return (false,false,commandReason decl)
        let some ci := localNames.find? n | return (false,false,"declaration-binding")
        unless kind ci == tag && !named.contains n do return (false,false,"declaration-binding")
        unless bindersMatch current decl ci do return (false,false,"section-binders")
        theoremOnly := theoremOnly && tag == 2 &&
          (decl.find? (fun s => s.isOfKind `Lean.Parser.Term.whereDecls)).isNone
        named := named.insert n
  if hasVariables then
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
private def replayIn (md : ModuleData) (selected : Array ConstantInfo) (base : Environment) : IO Unit := do
  let mut decls : Std.HashMap Name ConstantInfo := {}
  for ci in md.constants do
    if ci.isUnsafe || ci.isPartial then continue
    if decls.contains ci.name || (base.find? ci.name).isSome then
      throw (IO.userError s!"duplicate declaration before kernel replay: {ci.name}")
    decls := decls.insert ci.name ci
  let checked ← base.toKernelEnv.replay decls
  for ci in selected do
    -- Replay explicitly skips unsafe and partial definitions. Only retain a
    -- declaration after checking the exact body and type in the fresh kernel.
    unless !ci.isUnsafe && !ci.isPartial && checked.find? ci.name == some ci do
      throw (IO.userError s!"kernel declaration differs: {ci.name}")

/-- Archive the selected definitions and theorems as a shared term DAG.
Other declarations remain named references, including unselected local
declarations. Starting from empty tables avoids a global recursor map. -/
private def exportProofs (env : Environment) (defs : Array ConstantInfo) : IO DataVal := do
  let localNames := defs.foldl (fun (s : NameSet) ci => s.insert ci.name) {}
  let mut external : NameHashSet := {}
  for n in [``Nat,``Char.ofNat,``String.ofList] do external := external.insert n
  for ci in defs do
    for n in ci.getUsedConstantsAsSet do
      unless localNames.contains n do external := external.insert n
  let initial : LeanExport.State := {
    visitedNames := ({} : Std.HashMap Name Nat).insert .anonymous 0
    visitedLevels := ({} : Std.HashMap Level Nat).insert .zero 0
    visitedExprs := {}
    noMDataExprs := {}
    visitedConstants := external
    exportMData := true }
  IO.FS.withTempFile fun h path => do
    let out := IO.FS.Stream.ofHandle h
    let write : LeanExport.M Unit := do
      LeanExport.dumpMetadata
      for ci in defs do LeanExport.dumpConstant ci.name
    IO.withStdout out <| (ReaderT.run write {env}).run' initial
    out.flush
    IO.FS.withFile path .read fun input => do
      let mut count := 0
      let mut proofs := 0
      let mut bodies := 0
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
        count := count + 1
      unless proofs == (defs.filter (fun ci => ci matches .thmInfo _)).size &&
          proofs + bodies == defs.size do throw (IO.userError "incomplete kernel term export")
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

def certify (load : Array Import → IO Environment) (env : Environment) (mn : Name) (md : ModuleData) (text : String)
    (m : DataVal) (verified : Array DataVal) (covered theoremOnly : Bool) : IO (Option DataVal) := do
  let src := text.crlfToLf
  if md.constants.isEmpty && !covered then return none
  let links ← agreement verified
  let defs := md.constants.qsort fun a b => Name.quickLt a.name b.name
  let hasHelpers := covered && theoremOnly && links.isEmpty &&
    defs.any (· matches .defnInfo _) && defs.all (fun ci => match ci with
      | .thmInfo _ => true
      | .defnInfo d => proofHelper env d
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
  let mut proofs := #[]
  let mut selected := #[]
  let mut terms := DataVal.con termsTy 0 [natD 0, bytesD ByteArray.empty]
  if !defs.isEmpty then
    let some owner := env.getModuleIdx? mn | return none
    for ci in defs do
      let tag ← match ci with
        | .thmInfo _ => pure 0
        | .defnInfo d =>
          unless d.safety == .safe do continue
          unless hasHelpers || hasMatchers || links.contains ci.name.toString || (rangeOf env ci).isSome do continue
          pure 1
        | _ => continue
      unless env.find? ci.name == some ci && env.getModuleIdxFor? ci.name == some owner do continue
      let axioms := axiomDependencies env ci.name
      unless axioms.all allowed.contains do continue
      let deps := SourceSeq.pack ((axioms.qsort Name.lt).map (fun n => strD n.toString))
      let members := if tag == 1 then links.getD ci.name.toString (SourceSeq.pack #[]) else SourceSeq.pack #[]
      proofs := proofs.push (.con proofTy tag [strD ci.name.toString, strD (toString ci.type), deps, members])
      selected := selected.push ci
    if selected.isEmpty then return none
    replayIn md selected (← load md.imports)
    terms ← exportProofs env selected
  let imports := SourceSeq.pack (md.imports.map Header.importD)
  let schema := if selected.size != defs.size then moduleTy else
    if hasHelpers then proofOnlyTy else if hasMatchers then matchedTy else moduleTy
  return some (.con schema 0 [strD mn.toString, strD Lean.versionString,
    strD (Hash.sha256HexBA src.toUTF8), .lit (.bool md.isModule), imports,
    SourceSeq.pack proofs, terms, strD (Hash.sha256HexBA (Fast.encodeDataBA m)), .lit (.bool covered)])

end LeanElab.Proof
