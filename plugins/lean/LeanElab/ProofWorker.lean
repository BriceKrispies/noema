import Lean.Replay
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

/-- A declaration command must bind an actual local theorem. Reject attributes
and wrappers: their effects are not established by kernel theorem replay. -/
private def theoremName (scope : Name) (cmd : Syntax) : Option Name := do
  guard (cmd.isOfKind `Lean.Parser.Command.declaration)
  guard (cmd[1].isOfKind `Lean.Parser.Command.theorem)
  guard (cmd[0][1].getArgs.isEmpty)
  let short := cmd[1][1][0].getId
  guard (!short.isAnonymous)
  return scope ++ short

/-- Empty declaration tables alone do not imply import-only files. In
particular a command such as #eval can run with no exported constants. -/
private def commands (parser : Environment) (mn : Name) (md : ModuleData) (src : String) : IO Bool := do
  let hdr ← Lean.parseImports' src mn.toString
  unless hdr.imports == md.imports && hdr.isModule == md.isModule do return false
  let ctx := Parser.mkInputContext src mn.toString
  let (_, state, msgs) ← Parser.parseHeader ctx
  if !msgs.toList.isEmpty then return false
  let localNames := md.constants.foldl
    (fun (ns : NameSet) ci => ns.insert (privateToUserName ci.name)) {}
  let mut named : NameSet := {}
  let mut next := state
  let mut scopes : List Name := [.anonymous]
  repeat
    let (cmd, st, errs) := Parser.parseCommand ctx {env := parser, options := {}} next {}
    unless errs.toList.isEmpty do return false
    next := st
    let k := cmd.getKind
    if k == `Lean.Parser.Command.eoi then break
    let scope := scopes.headD .anonymous
    if k == `Lean.Parser.Command.namespace then
      scopes := (scope ++ cmd[1].getId) :: scopes
    else if k == `Lean.Parser.Command.section then
      scopes := scope :: scopes
    else if k == `Lean.Parser.Command.end then
      scopes := scopes.drop 1
    else if [`Lean.Parser.Command.moduleDoc, `Lean.Parser.Command.open].contains k then
      continue
    else if !md.constants.isEmpty && [`Lean.Parser.Command.variable, `Lean.Parser.Command.universe].contains k then
      continue
    else
      let decls := if k == `Lean.Parser.Command.mutual then cmd[1].getArgs else #[cmd]
      if decls.isEmpty then return false
      for decl in decls do
        let some n := theoremName scope decl | return false
        unless localNames.contains n && !named.contains n do return false
        named := named.insert n
  return named.isEmpty == md.constants.isEmpty

/-- Replay a closed table against precisely its imports. The kernel rejects
unresolved or ill-typed dependencies. No module declaration may already be
present in that environment, even as a duplicate theorem. -/
private def replayIn (md : ModuleData) (base : Environment) : IO Unit := do
  let mut decls : Std.HashMap Name ConstantInfo := {}
  for ci in md.constants do
    if decls.contains ci.name || (base.find? ci.name).isSome then
      throw (IO.userError s!"duplicate declaration before kernel replay: {ci.name}")
    decls := decls.insert ci.name ci
  let checked ← base.toKernelEnv.replay decls
  for ci in md.constants do
    let some (.thmInfo actual) := checked.find? ci.name | throw (IO.userError s!"missing theorem {ci.name}")
    let .thmInfo expected := ci | throw (IO.userError "non-theorem in kernel replay")
    unless actual == expected do throw (IO.userError s!"kernel theorem differs: {ci.name}")

/-- The intermediate kernel environment is used solely inside replayIn.
Only Unit leaves the callback, so its entire import mapping can be released
before replaying another module. No environment extensions are loaded. -/
private def replay (md : ModuleData) : IO Unit :=
  unsafe withImportModules md.imports {} (replayIn md)

/-- A theorem-only module has no inductives, so the exporter's global
recursor map is unnecessary. Stop exactly at the declarations used from
imports, including the implicit dependencies of literal expressions. The
per-module tables grow from empty, avoiding the whole-library allocation. -/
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
      repeat
        let line ← input.getLine
        if line.isEmpty then break
        let row ← IO.ofExcept (Noema.Json.parse line)
        if let some thm := row.get? "thm" then
          unless (thm.get? "type").isSome && (thm.get? "value").isSome do
            throw (IO.userError "missing theorem statement or proof term")
          proofs := proofs + 1
        count := count + 1
      unless proofs == defs.size do throw (IO.userError "incomplete proof term export")
      return .con termsTy 0 [natD count, bytesD (← IO.FS.readBinFile path)]

def certify (parser env : Environment) (mn : Name) (md : ModuleData) (text : String) :
    IO (Option DataVal) := do
  unless md.constants.all (fun ci => ci matches .thmInfo _) do return none
  let src := text.crlfToLf
  unless ← commands parser mn md src do return none
  let indexed := (env.getModuleIdx? mn).isSome
  let env ← if !indexed && !md.constants.isEmpty then importModules #[{module := mn}] {} else pure env
  let defs := md.constants.qsort fun a b => Name.quickLt a.name b.name
  let mut proofs := #[]
  let mut terms := DataVal.con termsTy 0 [natD 0, bytesD ByteArray.empty]
  if !defs.isEmpty then
    let ctx : Core.Context := {fileName := mn.toString, fileMap := FileMap.ofString src}
    for ci in defs do
      let some (.thmInfo current) := env.find? ci.name | return none
      let .thmInfo compiled := ci | return none
      unless current == compiled && env.getModuleIdxFor? ci.name == env.getModuleIdx? mn do return none
      let (axioms, _) ← (collectAxioms ci.name : CoreM (Array Name)).toIO ctx {env}
      unless axioms.all allowed.contains do return none
      let deps := SourceSeq.pack ((axioms.qsort Name.lt).map (fun n => strD n.toString))
      proofs := proofs.push (.con proofTy 0 [strD ci.name.toString, strD (toString ci.type), deps])
    replay md
    terms ← exportProofs env defs
  let imports := SourceSeq.pack (md.imports.map Header.importD)
  let m := DataVal.con Closure.modTy 0 [strD mn.toString,
    SourceSeq.pack (md.imports.map (fun i => strD i.module.toString)),
    SourceSeq.pack (defs.map (Closure.declaration env · indexed))]
  return some (.con moduleTy 0 [strD mn.toString, strD Lean.versionString,
    strD (Hash.sha256HexBA src.toUTF8), .lit (.bool md.isModule), imports,
    SourceSeq.pack proofs, terms, strD (Hash.sha256HexBA (Fast.encodeDataBA m))])

end LeanElab.Proof
