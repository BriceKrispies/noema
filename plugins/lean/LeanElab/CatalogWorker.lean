import LeanElab.ImportPool
import LeanElab.SharedExport
import LeanElab.ClosureWorker
import LeanElab.FiniteWorker
import LeanElab.ProofWorker
import Lake.Build.Trace

/-! The exporter runs only in the trusted build. Check both sides of each
Lake trace, then signpost project imports for verification against Git. -/
namespace LeanElab.Catalog
open Lean Noema Noema.Layer1
open System (FilePath)

-- Lake records both input_file and input_dir as a path and a hash. Check
-- that hash here, then pin the exact bytes and directory membership for Git.
-- Never follow links or open the absolute path named by a relocated trace.
private def extraFiles (root : FilePath) (rel digest : String) : IO (Array DataVal) := do
  let mut here := root
  for part in rel.splitOn "/" do
    if part.isEmpty || part == "." || part == ".." || part.contains ':' then
      throw (IO.userError "invalid input path")
    here := here / part
    if (← here.symlinkMetadata).type == .symlink then throw (IO.userError "linked input")
  let dir ← here.isDir
  let mut todo := [here]
  let mut files := #[]
  while !todo.isEmpty do
    let p :: rest := todo | break
    todo := rest
    match (← p.symlinkMetadata).type with
    | .dir => todo := (← p.readDir).toList.map (·.path) ++ todo
    | .file => files := files.push p
    | _ => throw (IO.userError "unsupported input type")
  let mut rows := #[]
  let mut names := #[]
  let mut binary := Lake.Hash.nil
  let mut text := some Lake.Hash.nil
  for p in files.qsort (toString · < toString ·) do
    let bytes ← IO.FS.readBinFile p
    let name := String.intercalate "/" (p.components.drop root.components.length)
    let combine := fun h x => if dir then Lake.Hash.mix h x else x
    binary := combine binary (Lake.Hash.ofByteArray bytes)
    -- The trace omits the input's text flag. Do not normalize CRLF to
    -- rescue a mismatched hash on a possibly byte-sensitive input.
    text := text.bind fun h => (String.fromUTF8? bytes).map (fun t => combine h (Lake.Hash.ofString t))
    names := names.push name
    rows := rows.push (.con "Input" 0 [strD name,strD (Hash.sha256HexBA bytes)])
  unless binary.hex == digest || text.any (·.hex == digest) do
    throw (IO.userError "stale or filtered input")
  if dir then
    rows := rows.push (.con "Walk" 0 [strD (rel ++ "/"),SourceSeq.pack ((names.qsort (· < ·)).map strD)])
  return rows

private def extras (root : FilePath) (origin : String) (inputs : Array Lean.Json) : IO DataVal := do
  try
    let mut rows := #[]
    let mut found := false
    for input in inputs do
      let .arr #[.str "deps",.arr deps] := input | continue
      for dep in deps do
        let .arr #[.str label,value] := dep | throw (IO.userError "invalid dependency")
        unless label.endsWith ":extraDep" do continue
        found := true
        let mut todo := [Lean.Json.arr #[.str label,value]]
        while !todo.isEmpty do
          let item :: rest := todo | break
          todo := rest
          match item with
          | .arr #[.str key,.arr children] =>
            unless key.endsWith ":extraDep" do throw (IO.userError "unsupported target")
            todo := children.toList ++ todo
          | .arr #[.str raw,.str digest] =>
            if raw.startsWith "@" && raw.endsWith ":extraDep" && digest == Lake.Hash.nil.hex then
              continue
            let path := raw.replace "\\" "/"
            unless path.startsWith origin do throw (IO.userError "external input")
            rows := rows ++ (← extraFiles root (path.drop origin.length).toString digest)
          | _ => throw (IO.userError "invalid input trace")
    unless found do throw (IO.userError "missing extra dependencies")
    return SourceSeq.pack rows
  catch _ =>
    -- An opaque build target must not prevent indexing unrelated modules.
    return SourceSeq.pack #[.con "Refused" 0 []]

private def checkPart (file : FilePath) (ext : String) (value : Lean.Json) : IO Unit := do
  let part := file.withExtension ext
  let hash := Lake.Hash.ofByteArray (← IO.FS.readBinFile part)
  unless value == .str (hash.hex ++ "." ++ ext) do
    throw (IO.userError s!"stale compiler output {part}")

private def localText (root : FilePath) (rel : String) : IO (Option String) := do
  let mut file := root
  for part in rel.splitOn "/" do
    if part.isEmpty || part == "." || part == ".." || part.contains ':' then
      throw (IO.userError s!"invalid compiler source {rel}")
    file := file / part
    unless ← file.pathExists do return none
    if (← file.symlinkMetadata).type == .symlink then throw (IO.userError s!"linked source {rel}")
  return some (← IO.FS.readFile file)

private def source (root file : FilePath) (mn : Name) (isModule : Bool) (declared : Option String) :
    IO (String × String × String × DataVal) := do
  let trace ← IO.ofExcept (Lean.Json.parse (← IO.FS.readFile (file.withExtension "trace")))
  unless (← IO.ofExcept (trace.getObjVal? "synthetic")) == .bool false do
    throw (IO.userError s!"{mn}: synthetic build trace")
  let outputs ← IO.ofExcept (trace.getObjVal? "outputs")
  let os ← IO.ofExcept ((← IO.ofExcept (outputs.getObjVal? "o")).getArr?)
  let modular ← IO.ofExcept ((← IO.ofExcept (outputs.getObjVal? "m")).getBool?)
  unless modular == isModule do throw (IO.userError s!"{mn}: module kind differs from compiled data")
  -- The private importer consumes the split module, not just its public part.
  let parts := if modular then #["olean", "olean.server", "olean.private"] else #["olean"]
  unless os.size == parts.size do throw (IO.userError s!"{mn}: incomplete module outputs")
  for ext in parts, value in os do checkPart file ext value
  if modular then
    checkPart file "ir" (← IO.ofExcept (outputs.getObjVal? "r"))
    checkPart file "ir.sig" (← IO.ofExcept (outputs.getObjVal? "rs"))
  let inputs ← IO.ofExcept ((← IO.ofExcept (trace.getObjVal? "inputs")).getArr?)
  let suffix := mn.toString.replace "." "/" ++ ".lean"
  let mut matchesFound := #[]
  for input in inputs do
    let .arr #[.str raw,.str digest] := input | continue
    let path := raw.replace "\\" "/"
    unless path == suffix || path.endsWith ("/" ++ suffix) do continue
    matchesFound := matchesFound.push (path,digest)
  let #[(path,digest)] := matchesFound | throw (IO.userError s!"{mn}: expected one source input")
  -- Lake supplies the authoritative relative path. Standalone workers can
  -- also index a relocated build, but must refuse ambiguous suffixes.
  let base := ((← IO.FS.realPath root).toString.replace "\\" "/") ++ "/"
  -- On Windows realPath and Lake may spell the same drive letter or
  -- checkout directory with different case. Compare the checkout prefix
  -- according to the host, but keep the full Git-relative name exact.
  let inCheckout := if System.Platform.isWindows then path.toLower.startsWith base.toLower
                    else path.startsWith base
  let mut candidates := #[]
  let mut rel := ""
  for part in (path.splitOn "/").reverse do
    if part.isEmpty || part == ".." || part == "." || part.contains ':' then break
    rel := if rel.isEmpty then part else part ++ "/" ++ rel
    unless rel == suffix || rel.endsWith ("/" ++ suffix) do continue
    if inCheckout && (path.drop base.length).toString != rel then continue
    let some txt ← localText root rel | continue
    if (Lake.Hash.ofText txt).hex == digest then candidates := candidates.push (rel,txt)
  let #[(chosen,txt)] := candidates | throw (IO.userError s!"{mn}: missing, ambiguous or stale source in build trace")
  unless declared.all (· == chosen) do
    throw (IO.userError s!"{mn}: missing, ambiguous or stale source in build trace")
  return (chosen, Hash.sha256HexBA txt.crlfToLf.toUTF8,txt, ← extras root (path.dropEnd chosen.length).toString inputs)

/-- A suggested constant is not a translated program. Try only small source
literals and the two base cases, and keep a candidate only when the kernel
accepts equality to the original safe definition. Never run target code. -/
private def witness (audit : Finite.Audit) (d : DefinitionVal) : Option DataVal := do
  let env := audit.env
  guard (d.safety == .safe && d.levelParams.isEmpty &&
    (d.type.isConstOf ``Nat || d.type.isConstOf ``Bool))
  let assumptions ← (audit.axioms d.name).toOption
  guard (assumptions.all Proof.allowed.contains)
  let mut candidates : Array Noema.Lit := #[]
  if d.type.isConstOf ``Bool then candidates := #[.bool false,.bool true]
  else
    candidates := #[.int 0,.int 1]
    let mut work := [d.value]
    for _ in [:256] do
      let h :: tail := work | break
      work := tail
      match h with
      | .app f x => work := x :: f :: work
      | .letE _ _ v b _ => work := b :: v :: work
      | .mdata _ v | .lam _ _ v _ => work := v :: work
      | .lit (.natVal n) =>
        if n < 65536 && !candidates.contains (.int n) then candidates := candidates.push (.int n)
        if candidates.size == 6 then break
      | _ => pure ()
  for l in candidates do
    if DataReflection.checkedClosed env d "" (.lit l) then
      return .con "Literal" 0 [strD d.name.toString,.lit l]
  none

/-- Keep the roles separate. Subtracting type references from the union
would lose constants present in both the statement and its proof. -/
private def dependencyRoles (ci : ConstantInfo) (derived : NameSet) : DataVal :=
  let body := match ci with
    | .recInfo r => r.rules.foldl (fun s rule => s ++ rule.rhs.getUsedConstantsAsSet) ({} : NameSet)
    | _ => ((ci.value? (allowOpaque := true)).map (·.getUsedConstantsAsSet)).getD {}
  let family : NameSet := match ci with
    | .inductInfo d => .ofList d.ctors
    | .ctorInfo d => ({} : NameSet).insert d.name
    | .recInfo d => .ofList d.all
    | _ => {}
  .con "Roles" 0 [strD ci.name.toString,namesD body,namesD family,.lit (.bool (derived.contains ci.name))]

-- Lean can keep the first module index but select a later theorem proof.
-- ConstantInfo equality alone ignores binder names and annotations.
private def sameRecord (scope : Environment) (ci : ConstantInfo) : Bool :=
  (scope.find? ci.name (skipRealize := true)).any fun actual =>
    match ci, actual with
    | .thmInfo t, .thmInfo u =>
      t.name == u.name && t.levelParams == u.levelParams && t.all == u.all &&
        t.type.equal u.type && t.value.equal u.value
    | _, _ => ci == actual

private def owns (scope : Environment) (owner : ModuleIdx) (ci : ConstantInfo) : Bool :=
  scope.getModuleIdxFor? ci.name == some owner && sameRecord scope ci

-- Seed both sides before visiting any importer. A later compatible axiom
-- can leave the earlier theorem and module index unchanged, yet invalidate
-- the union's proof history. A name in a disjoint executable outside the
-- shared roots must never affect the first owner.
private def isolatedOwners (env : Environment) (ordered : Array (Name × ModuleData × FilePath)) :
    NameSet := Id.run do
  let mut isolated : NameSet := {}
  for (mn,md,_) in ordered do
    let some owner := env.getModuleIdx? mn | do
      isolated := isolated.insert mn
      continue
    for ci in md.constants do
      if ci.isUnsafe || ci.isPartial then continue
      let first := env.getModuleIdxFor? ci.name
      if first != some owner then
        isolated := isolated.insert mn
        if let some original := first.bind (fun i => env.header.moduleNames[i.toNat]?) then
          isolated := isolated.insert original
      else if !sameRecord env ci then
        isolated := isolated.insert mn
  return isolated

def worker (dest root lib sysroot : FilePath) (args : List String) : IO UInt32 := do
  let (args,observation) ← SharedExport.parse args
  let roots := args.takeWhile (fun s => s != "--modules" && s != "--sources")
  let mut owners : Std.HashMap String String := {}
  let mut extra := args.drop (roots.length + 1)
  let mapped := args[roots.length]? == some "--sources"
  if mapped then
    let [manifest] := extra | throw (IO.userError "expected one source table")
    let data ← IO.ofExcept (Lean.Json.parse (← IO.FS.readFile manifest))
    let rows : Array (String × String) ← IO.ofExcept (fromJson? data)
    extra := rows.toList.map Prod.fst
    for (name,path) in rows do
      if owners.contains name then throw (IO.userError s!"duplicate module {name}")
      owners := owners.insert name path
  let builtin := sysroot / "lib" / "lean"
  searchPathRef.set [lib, builtin]
  let imports ← roots.toArray.mapM fun s => do
    let some n := Syntax.decodeNameLit ("`" ++ s) | throw (IO.userError "invalid module name")
    return ({module := n} : Import)
  let parser ← Proof.parserEnvironment builtin
  let requested := imports ++ extra.toArray.map fun s => {module := s.toName}
  let pool ← ImportPool.load requested
  let sharedScope ← pool.scopedEnvironment imports
  let env := sharedScope.env
  let project := (← IO.FS.realPath lib).components
  let mut ordered := #[]
  for (mn,md) in pool.modules do
    let file ← IO.FS.realPath (← findOLean mn)
    if project.isPrefixOf file.components then ordered := ordered.push (mn,md,file)
  let mut mods := #[]
  let mut pins := #[]
  let mut proofs := 0
  let mut agreements := 0
  let mut localNames : NameSet := {}
  let mut isolated := isolatedOwners env ordered
  -- Import postorder propagates a collision through every intermediate
  -- module, including empty re-exports, with one visit per import edge.
  for (mn,md) in pool.modules do
    if md.imports.any (fun i => isolated.contains i.module) then isolated := isolated.insert mn
  let mut sharedRoots := #[]
  for (mn,md,_) in ordered do
    if !isolated.contains mn || env.header.imports == #[{module := mn}] then
      sharedRoots := sharedRoots ++ Finite.Audit.roots md.constants
  -- Audit each environment once for finite candidates, their lowered
  -- helpers and literal witnesses. Kernel replay has its own environment.
  let sharedAudit := Finite.Audit.ofScope sharedScope sharedRoots
  let verbose := (← IO.getEnv "NOEMA_CATALOG_TRACE") == some "1"
  for (mn,md,file) in ordered do
    let declared := owners[mn.toString]?
    if mapped && declared.isNone then throw (IO.userError s!"{mn}: missing source mapping")
    let (path,sha,txt,other) ← source root file mn md.isModule declared
    localNames := localNames.insert mn
    let defs := md.constants.qsort fun a b => Name.quickLt a.name b.name
    let imps := md.imports.map (fun i => strD i.module.toString)
    let deps := md.imports.filterMap fun i =>
      if localNames.contains i.module then some (strD i.module.toString) else none
    let shared := !isolated.contains mn
    let certify : Finite.Audit → IO (Nat × Nat × ByteArray) := fun audit => do
      let scope := audit.env
      let some owner := scope.getModuleIdx? mn | throw (IO.userError s!"missing module {mn}")
      let m := DataVal.con Closure.modTy 0 [strD mn.toString,SourceSeq.pack imps,
        SourceSeq.pack (defs.map fun ci => Closure.declaration scope ci
          ((shared && !ci.isUnsafe && !ci.isPartial) || owns scope owner ci))]
      let generated ← IO.mkRef ({} : NameSet)
      -- Regeneration and kernel replay use the same immutable base. Retain
      -- it only while processing this module and never cache a failed load.
      let load ← pool.moduleLoader md.imports
      let (covered,theoremOnly,why) ← try
          Proof.commands parser mn md txt.crlfToLf scope
            (some fun imports => do return (← load imports).env) (some generated)
        catch _ => pure (false,false,"parser-exception")
      -- Bind spanless candidates and their proof rows to the same replay.
      -- A failed command pass can leave a partial set in the accumulator.
      let derived ← if covered then generated.get else if why == "parser-exception" then pure {} else
        try Proof.derivedRecordDefinitions parser mn md txt.crlfToLf scope catch _ => pure {}
      if verbose then IO.eprintln s!"{mn} finite {defs.size}"
      let (verified,failures) ← Finite.diagnoseAudited audit defs sha derived
      if verbose then IO.eprintln s!"{mn} proof {verified.size}"
      let receipt ← try
          if why == "parser-exception" then pure none
          else Proof.certifyScoped load scope mn md txt m verified covered theoremOnly derived
        catch e =>
          IO.eprintln s!"{mn}: no kernel receipt: {e}"
          pure none
      let verified := if receipt.isSome then verified else #[]
      let mut notes := failures
      if !covered then
        notes := notes.push (.con "Blocker" 0 [strD "",strD "command",strD ("command/" ++ why),
          strD s!"First uncovered command or parsing step in {mn}: {why}",strD ""])
      if receipt.isNone then
        notes := notes.push (.con "Blocker" 0 [strD "",strD "kernel",strD "missing-receipt",
          strD "No kernel receipt was produced for this module",strD ""])
      else
        for failure in failures do
          let .con "Blocker" 0 [.lit (.str n),_,_,_,_] := failure | continue
          let some (.defnInfo d) := scope.find? n.toName | continue
          unless d.name.toString == n && scope.getModuleIdxFor? d.name == scope.getModuleIdx? mn do continue
          if let some val := witness audit d then notes := notes.push val
      -- The optional extension belongs to the auxiliary table. Keep the
      -- base graph, kernel receipt and catalog envelope byte-schema stable.
      notes := notes.push (.con "DependencyRoles" 0 [SourceSeq.pack (defs.map (dependencyRoles · derived))])
      let payload := DataVal.con "Module" 1 [m,SourceSeq.pack receipt.toArray,SourceSeq.pack verified,
        SourceSeq.pack notes]
      return (receipt.toList.length, verified.size, Fast.encodeDataBA payload)
    -- Use the same private scope for every finite check, witness and proof.
    -- A single requested root already has that exact environment.
    let (count,executed,payload) ← if shared || env.header.imports == #[{module := mn}] then certify sharedAudit
      else certify (Finite.Audit.ofScope (← pool.scopedEnvironment #[{module := mn}]) (Finite.Audit.roots defs))
    proofs := proofs + count
    agreements := agreements + executed
    if verbose then IO.eprintln s!"{mn} export {payload.size}"
    if observation.isSome then pins := pins.push (mn,SharedExport.modulePin mn md path sha payload)
    mods := mods.push (.con "Entry" 0 [strD mn.toString, strD path, strD sha,
      SourceSeq.pack deps, other, bytesD payload])
  for i in requested do
    unless localNames.contains i.module do
      throw (IO.userError s!"missing project module {i.module}")
  let pin := (← IO.FS.readFile (root / "lean-toolchain")).trimAscii.toString
  unless pin == "leanprover/lean4:v" ++ Lean.versionString do throw (IO.userError "toolchain pin mismatch")
  let config := Hash.sha256HexBA (← IO.FS.readFile (root / "lakefile.lean")).crlfToLf.toUTF8
  let data := DataVal.con "Catalog" 0 [strD pin,strD config,SourceSeq.pack mods]
  let catalog := Fast.encodeDataBA data
  let report ← observation.mapM fun req => do
    return (req.output,← SharedExport.encode pool req pin catalog pins)
  IO.FS.writeBinFile dest catalog
  if let some (output,bytes) := report then
    -- Exclusive creation prevents aliasing the catalog or another input.
    IO.FS.withFile output .writeNew fun h => h.write bytes
  IO.println s!"Verified {mods.size} compiled modules against their Lake traces, {proofs} modules with kernel or import evidence, {agreements} executable agreements"
  return 0

end LeanElab.Catalog
