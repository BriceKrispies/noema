import Lean
import LeanExport.Basic
import LeanElab.Header
import LeanElab.Index
import NoemaShell.Shell
import Noema.Layer1.SourceSeq
import Noema.Layer1.Model

/-! The compiler side of the Lean declaration index (WG-7048): everything that needs a Lean `Environment` or the kernel
exporter. It is linked only into the exporter executable `noema-lean-index`, never into `noema`; the plugin in
`LeanElab.Index` launches that executable. -/
namespace LeanElab
open Lean Noema Noema.Layer1 NoemaShell

private def rangeId := "lean.elab.Range"
private def bodyId := "lean.elab.BodyHash"
private def declId := "lean.elab.Declaration"
private def modId := "lean.elab.Module"
private def termId := "lean.elab.ExportValue"
private def fieldId := "lean.elab.ExportField"

private abbrev seqTy := SourceSeq.ty
private abbrev seqD := SourceSeq.pack

private def types : List (ObjId × SemObject) :=
  let refs := seqTy .str
  let fields := [Ty.str, .str, .adt bodyId [], .bool, refs, refs, .adt rangeId []]
  [SourceSeq.object,
   (rangeId, .type ⟨0, [⟨"Unavailable", []⟩, ⟨"Range", [.int, .int, .int, .int]⟩]⟩),
   (bodyId, .type ⟨0, [⟨"Absent", []⟩, ⟨"Hash", [.int]⟩]⟩),
   (declId, .type ⟨0, kinds.map fun k => ⟨k, fields⟩⟩),
   (termId, .type ⟨0, [⟨"Null", []⟩, ⟨"Bool", [.bool]⟩, ⟨"Int", [.int]⟩, ⟨"String", [.str]⟩,
     ⟨"Array", [seqTy (.adt termId [])]⟩, ⟨"Object", [seqTy (.adt fieldId [])]⟩]⟩),
   (fieldId, .type ⟨0, [⟨"Field", [.str, .adt termId []]⟩]⟩),
   (modId, .type ⟨0, [⟨"Module", [.str, .str, seqTy (.adt declId []), seqTy (.adt termId [])]⟩]⟩),
   (Header.importId, Header.importType), (Header.layoutId, Header.layoutType),
   (Header.headerId, .type ⟨0, [⟨"Header", [.bool, seqTy (.adt Header.importId []), .adt Header.layoutId []]⟩]⟩)]

def kind : ConstantInfo → Nat
  | .axiomInfo _ => 0 | .defnInfo _ => 1 | .thmInfo _ => 2 | .opaqueInfo _ => 3
  | .quotInfo _ => 4 | .inductInfo _ => 5 | .ctorInfo _ => 6 | .recInfo _ => 7

def namesD (ns : NameSet) : DataVal :=
  seqD ((ns.toList.toArray.qsort Name.quickLt).map fun n => strD n.toString)

def rangeOf (env : Environment) (ci : ConstantInfo) : Option DeclarationRanges :=
  declRangeExt.find? (level := .exported) env ci.name <|>
    declRangeExt.find? (level := .server) env ci.name

def references (ci : ConstantInfo) : NameSet :=
  match ci with
  | .recInfo r => r.rules.foldl (fun s rule => s ++ rule.rhs.getUsedConstantsAsSet) ci.getUsedConstantsAsSet
  | _ => ci.getUsedConstantsAsSet

private def declD (env : Environment) (ci : ConstantInfo) : DataVal := Id.run do
  let ranges := rangeOf env ci
  let range := match ranges with
    | none => DataVal.con rangeId 0 []
    | some r => .con rangeId 1 [natD r.range.pos.line, natD r.range.pos.column,
        natD r.range.endPos.line, natD r.range.endPos.column]
  -- A recursor's reduction rules have bodies even though ConstantInfo.value? is none.
  let refs := references ci
  let body := match ci.value? (allowOpaque := true) with
    | none => DataVal.con bodyId 0 []
    | some term => .con bodyId 1 [natD term.hash.toNat]
  return .con declId (kind ci) [strD ci.name.toString, strD (toString ci.type), body,
    .lit (.bool ci.isUnsafe), namesD ci.type.getUsedConstantsAsSet, namesD refs, range]

/-- The compiler's numbered expression, universe and name tables remain ordered data.
They contain references to imported constants by name; each module owns its own declarations. -/
private partial def exportD : Noema.Json.J → DataVal
  | .null => .con termId 0 []
  | .bool b => .con termId 1 [.lit (.bool b)]
  | .num n => .con termId 2 [.lit (.int n)]
  | .str s => .con termId 3 [strD s]
  | .arr xs => .con termId 4 [seqD (xs.toArray.map exportD)]
  | .obj fs => .con termId 5 [seqD (fs.toArray.map fun (k, v) => .con fieldId 0 [strD k, exportD v])]

private def moduleTerms (env : Environment) (mod : Name) (decls : Array ConstantInfo) : IO DataVal :=
  IO.FS.withTempFile fun h path => do
    let stream := IO.FS.Stream.ofHandle h
    IO.withStdout stream <| LeanExport.M.run env do
      LeanExport.initState env ["--export-unsafe", "--export-mdata"]
      LeanExport.dumpMetadata
      unless decls.isEmpty do
        let own := env.getModuleIdx? mod
        let mut external : NameHashSet := {}
        for (n, _) in env.constants do
          if env.getModuleIdxFor? n != own then external := external.insert n
        modify fun st => { st with visitedConstants := external }
        for ci in decls do LeanExport.dumpConstant ci.name
    stream.flush
    IO.FS.withFile path .read fun input => do
      let mut records := #[]
      repeat
        let line ← input.getLine
        if line.isEmpty then break
        match Noema.Json.parse line with
        | .ok j => records := records.push (exportD j)
        | .error e => throw (IO.userError s!"{mod}: kernel export record {records.size + 1}: {e}")
      return seqD records

def moduleObjects (env : Environment) (mod : Name) (data : ModuleData)
    (sourceLayout : DataVal := .con Header.layoutId 0 []) :
    IO (List (ObjId × SemObject)) := do
  let decls := data.constants.qsort (fun a b => Name.quickLt a.name b.name)
  let terms ← moduleTerms env mod decls
  let value := DataVal.con modId 0 [strD mod.toString, strD Lean.versionString, seqD (decls.map (declD env)), terms]
  let id := "lean.elab.module:" ++ mod.toString
  let headerKey := "lean.elab.header:" ++ mod.toString
  let header := DataVal.con Header.headerId 0 [.lit (.bool data.isModule), seqD (data.imports.map Header.importD),
    sourceLayout]
  let headerObj := SemObject.value ⟨.adt Header.headerId [], header⟩
  let bySource := match sourceLayout with
    | .con _ 1 [.lit (.str sha), _, _] => [("lean.elab.source:" ++ sha, headerObj)]
    | _ => []
  return types ++ [(id, SemObject.value ⟨.adt modId [], value⟩),
    (headerKey, headerObj)] ++ bySource

def transaction (env : Environment) (mod : Name) (data : ModuleData)
    (sourceLayout : DataVal := .con Header.layoutId 0 []) : IO Noema.Json.J := do
  let objs ← moduleObjects env mod data sourceLayout
  let id := "lean.elab.module:" ++ mod.toString
  let headerKey := "lean.elab.header:" ++ mod.toString
  let ops := objs.map fun (id, obj) => Noema.Json.J.obj [("put", .arr [.str id, Api.encObject obj])]
  return .obj [("ops", .arr ops), ("authorizedChanges", .arr [.str id, .str headerKey]), ("message", .str s!"Index Lean module {mod}")]

def commit (db : String) (env : Environment) (mod : Name) (data : ModuleData) : IO UInt32 := do
  let params ← transaction env mod data
  runWith [] (some db) fun h sv => Repo.cliCall h sv "txn.commit" params false

/-- A compiler import owns native mapped regions and extension state. Run it in a
short-lived process so none of that state survives into a subsequent module. -/
def exportModule (raw : String) (digest : Option String) : IO UInt32 := do
  let some mod := Syntax.decodeNameLit ("`" ++ raw) | throw (IO.userError "invalid Lean module name")
  initSearchPath (← findSysroot)
  let env ← importModules #[{module := mod}] {}
  let some data := (env.getModuleIdx? mod).bind (fun i => env.header.moduleData[i.toNat]?)
    | throw (IO.userError s!"missing module: {mod}")
  let layout := Header.layout data digest
  let txn ← transaction env mod data layout
  IO.println (Noema.Json.J.obj [("module", .str raw), ("declarations", .num data.constants.size),
    ("exactHeader", .bool (layout matches .con _ 1 _)), ("_commit", txn)]).render
  return 0


end LeanElab
