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

private def source (root file : FilePath) (mn : Name) : IO (String × String × String × DataVal) := do
  let trace ← IO.ofExcept (Lean.Json.parse (← IO.FS.readFile (file.withExtension "trace")))
  let outputs ← IO.ofExcept (trace.getObjVal? "outputs")
  let os ← IO.ofExcept ((← IO.ofExcept (outputs.getObjVal? "o")).getArr?)
  let expected := (Lake.Hash.ofByteArray (← IO.FS.readBinFile file)).hex ++ ".olean"
  unless os[0]? == some (.str expected) do throw (IO.userError s!"{mn}: stale compiled output")
  let inputs ← IO.ofExcept ((← IO.ofExcept (trace.getObjVal? "inputs")).getArr?)
  let suffix := mn.toString.replace "." "/" ++ ".lean"
  for input in inputs do
    let .arr #[.str raw,.str digest] := input | continue
    let path := raw.replace "\\" "/"
    unless path == suffix || path.endsWith ("/" ++ suffix) do continue
    -- A relocated Lake cache can name another checkout. Only read files
    -- under this package, never the original absolute path.
    let mut rel := ""
    for part in (path.splitOn "/").reverse do
      if part.isEmpty || part == ".." || part == "." || part.contains ':' then break
      rel := if rel.isEmpty then part else part ++ "/" ++ rel
      unless rel == suffix || rel.endsWith ("/" ++ suffix) do continue
      let f := root / rel
      unless ← f.pathExists do continue
      let txt ← IO.FS.readFile f
      if (Lake.Hash.ofText txt).hex == digest then
        return (rel, Hash.sha256HexBA txt.crlfToLf.toUTF8,txt,
          ← extras root (path.dropEnd rel.length).toString inputs)
  throw (IO.userError s!"{mn}: missing or stale source in build trace")

def worker (dest root lib sysroot : FilePath) (args : List String) : IO UInt32 := do
  let roots := args.takeWhile (· != "--modules")
  let extra := args.drop (roots.length + 1)
  let builtin := sysroot / "lib" / "lean"
  searchPathRef.set [lib, builtin]
  let imports ← roots.toArray.mapM fun s => do
    let some n := Syntax.decodeNameLit ("`" ++ s) | throw (IO.userError "invalid module name")
    return ({module := n} : Import)
  let parser ← Proof.parserEnvironment builtin
  let env ← importModules imports {}
  let project := (← IO.FS.realPath lib).components
  let mut ordered := #[]
  let mut seen : NameSet := {}
  for mn in env.header.moduleNames, md in env.header.moduleData do
    seen := seen.insert mn
    let file ← IO.FS.realPath (← findOLean mn)
    if project.isPrefixOf file.components then ordered := ordered.push (mn,md,file)
  -- Executable roots may each declare main. Never merge their environments.
  -- Visit imports before consumers, including private support modules.
  let mut pending := extra.map String.toName
  let mut additional : NameMap (ModuleData × FilePath) := {}
  while !pending.isEmpty do
    let mn :: rest := pending | break
    pending := rest
    if seen.contains mn then continue
    if let some (md,file) := additional.find? mn then
      seen := seen.insert mn
      ordered := ordered.push (mn,md,file)
      continue
    let file ← IO.FS.realPath (← findOLean mn)
    unless project.isPrefixOf file.components do
      seen := seen.insert mn
      continue
    let (md,_) ← readModuleData file
    additional := additional.insert mn (md,file)
    pending := md.imports.toList.map (·.module) ++ mn :: pending
  let mut mods := #[]
  let mut proofs := 0
  let mut scalars := 0
  let mut localNames : NameSet := {}
  let verbose := (← IO.getEnv "NOEMA_CATALOG_TRACE") == some "1"
  for (mn,md,file) in ordered do
    let (path,sha,txt,other) ← source root file mn
    localNames := localNames.insert mn
    let defs := md.constants.qsort fun a b => Name.quickLt a.name b.name
    let imps := md.imports.map (fun i => strD i.module.toString)
    let deps := md.imports.filterMap fun i =>
      if localNames.contains i.module then some (strD i.module.toString) else none
    let m := DataVal.con Closure.modTy 0 [strD mn.toString,SourceSeq.pack imps,
      SourceSeq.pack (defs.map (Closure.declaration env · (env.getModuleIdx? mn).isSome))]
    let loaded := (env.getModuleIdx? mn).isSome
    let certify : Environment → IO (Nat × Nat × ByteArray) := fun scope => do
      if verbose then IO.eprintln s!"{mn} finite {defs.size}"
      let verified ← Finite.verified scope defs sha
      if verbose then IO.eprintln s!"{mn} proof {verified.size}"
      let receipt ← try Proof.certify parser scope mn md txt m verified catch e =>
        IO.eprintln s!"{mn}: no kernel receipt: {e}"
        pure none
      let payload := DataVal.con "Module" 0 [m,SourceSeq.pack receipt.toArray,SourceSeq.pack verified]
      return (receipt.toList.length, verified.size, Fast.encodeDataBA payload)
    -- Separate executable roots may reuse the same name. Only copied bytes
    -- and counts leave the temporary environment before its mappings close.
    let (count,executed,payload) ← if loaded then certify env
      else unsafe withImportModules #[{module := mn}] {} certify
    proofs := proofs + count
    scalars := scalars + executed
    if verbose then IO.eprintln s!"{mn} export {payload.size}"
    mods := mods.push (.con "Entry" 0 [strD mn.toString, strD path, strD sha,
      SourceSeq.pack deps, other, bytesD payload])
  unless roots.all (fun s => localNames.contains s.toName) do throw (IO.userError "missing project root")
  let pin := (← IO.FS.readFile (root / "lean-toolchain")).trimAscii.toString
  unless pin == "leanprover/lean4:v" ++ Lean.versionString do throw (IO.userError "toolchain pin mismatch")
  let config := Hash.sha256HexBA (← IO.FS.readFile (root / "lakefile.lean")).crlfToLf.toUTF8
  let data := DataVal.con "Catalog" 0 [strD pin,strD config,SourceSeq.pack mods]
  IO.FS.writeBinFile dest (Fast.encodeDataBA data)
  IO.println s!"Verified {mods.size} compiled modules against their Lake traces, {proofs} modules with kernel or import evidence, {scalars} scalar definitions"
  return 0

end LeanElab.Catalog
