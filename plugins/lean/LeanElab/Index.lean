import Lean
import LeanExport.Basic
import LeanElab.Header
import NoemaShell.Shell
import Noema.Layer1.SourceSeq
import Noema.Layer1.Model

/-! Declaration index for a compiled Lean module. The module is replaced in one
transaction, so declarations removed between builds disappear with their edges.
The kernel export holds full terms; these records serve declaration queries. -/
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

private def kinds := ["axiom", "definition", "theorem", "opaque", "quotient", "inductive", "constructor", "recursor"]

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

private def kind : ConstantInfo → Nat
  | .axiomInfo _ => 0 | .defnInfo _ => 1 | .thmInfo _ => 2 | .opaqueInfo _ => 3
  | .quotInfo _ => 4 | .inductInfo _ => 5 | .ctorInfo _ => 6 | .recInfo _ => 7

private def namesD (ns : NameSet) : DataVal :=
  seqD ((ns.toList.toArray.qsort Name.quickLt).map fun n => strD n.toString)

private def declD (env : Environment) (ci : ConstantInfo) : DataVal := Id.run do
  let ranges := declRangeExt.find? (level := .exported) env ci.name <|>
    declRangeExt.find? (level := .server) env ci.name
  let range := match ranges with
    | none => DataVal.con rangeId 0 []
    | some r => .con rangeId 1 [natD r.range.pos.line, natD r.range.pos.column,
        natD r.range.endPos.line, natD r.range.endPos.column]
  -- A recursor's reduction rules have bodies even though ConstantInfo.value? is none.
  let refs := match ci with
    | .recInfo r => r.rules.foldl (fun s rule => s ++ rule.rhs.getUsedConstantsAsSet) ci.getUsedConstantsAsSet
    | _ => ci.getUsedConstantsAsSet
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

private def items (v : DataVal) := (SourceSeq.unpack v).getD []

private def stringItems (d : DataVal) : List String := (items d).filterMap fun
  | .lit (.str s) => some s
  | _ => none

private partial def readExport : DataVal → Option Noema.Json.J
  | .con _ 0 [] => some .null
  | .con _ 1 [.lit (.bool b)] => some (.bool b)
  | .con _ 2 [.lit (.int i)] => some (.num i)
  | .con _ 3 [.lit (.str s)] => some (.str s)
  | .con _ 4 [xs] => return .arr (← (items xs).mapM readExport)
  | .con _ 5 [fs] => do
    let fields ← (items fs).mapM fun f => do
      let .con _ 0 [.lit (.str key), val] := f | none
      return (key, ← readExport val)
    return .obj fields
  | _ => none

private def row (mod : String) (d : DataVal) (p : Noema.Json.J) : Option Noema.Json.J := do
  let .con _ k [.lit (.str name), .lit (.str ty), body, .lit (.bool uns), ts, ds, range] := d | none
  let typeRefs := stringItems ts
  let refs := stringItems ds
  if let some n := Repo.param? p "name" then guard (name == n)
  if let some n := Repo.param? p "typeUses" then guard (typeRefs.contains n)
  if let some n := Repo.param? p "uses" then guard (refs.contains n)
  let span := match range with
    | .con _ 1 [.lit (.int a), .lit (.int b), .lit (.int c), .lit (.int e)] =>
      Noema.Json.J.arr [.num a, .num b, .num c, .num e]
    | _ => .null
  let hash := match body with
    | .con _ 1 [.lit (.int n)] => Noema.Json.J.str (toString n)
    | _ => .null
  return .obj [("module", .str mod), ("name", .str name), ("kind", .str (← kinds[k]?)),
    ("type", .str ty), ("bodyHash", hash), ("unsafe", .bool uns), ("range", span),
    ("typeUses", .arr (typeRefs.map .str)), ("uses", .arr (refs.map .str))]

private def indexedDecls (sv : Api.Server) (moduleName : Option String) : Array (String × DataVal) := Id.run do
  let mut declsFound := #[]
  let snap := (Repo.headSnapshot sv).getD Snapshot.empty
  for (id, obj) in snap.entries do
    if !id.startsWith "lean.elab.module:" then continue
    let .value v := obj | continue
    let .con _ 0 [.lit (.str mod), _, decls, _] := v.val | continue
    if let some m := moduleName then
      if m != mod then continue
    for d in items decls do declsFound := declsFound.push (mod, d)
  return declsFound

private def query (sv : Api.Server) (p : Noema.Json.J) : Noema.Json.J := Id.run do
  let mut rows := #[]
  for (mod, d) in indexedDecls sv (Repo.param? p "module") do
    if let some r := row mod d p then rows := rows.push r
  return .arr rows.toList

/-- Reverse reachability includes paths through ordinary definitions and terminates on recursive groups. -/
private def affectedTheorems (sv : Api.Server) (name : String) : Noema.Json.J := Id.run do
  let mut users : Std.HashMap String (Array String) := {}
  let mut theorems : Std.HashSet String := {}
  let decls := indexedDecls sv none
  for (_, d) in decls do
    let .con _ k [.lit (.str n), _, _, _, _, refs, _] := d | continue
    if k == 2 then theorems := theorems.insert n
    for dep in stringItems refs do users := users.insert dep ((users.getD dep #[]).push n)
  let mut queue := #[name]
  let mut seen : Std.HashSet String := {name}
  let mut result := #[]
  -- At most one dequeue per indexed declaration, plus the root if it is external.
  for i in [:decls.size + 1] do
    let some dep := queue[i]? | break
    if theorems.contains dep then result := result.push dep
    for n in users.getD dep #[] do
      unless seen.contains n do
        seen := seen.insert n
        queue := queue.push n
  return .arr ((result.qsort (· < ·)).toList.map .str)

private def writeHeader (v : DataVal) : Except String (String × String) := do
  let .con _ 0 [.lit (.bool isMod), entries, facts] := v | throw "invalid Lean header"
  let .con _ 1 [.lit (.str digest), .lit (.bool crlf), .lit (.bool eol)] := facts
    | throw "import-only writer has no verified layout for this file"
  let some imps := (items entries).mapM Header.readImport | throw "invalid stored import"
  let src := Header.render isMod imps crlf eol
  unless Noema.Hash.sha256HexBA src.toUTF8 == digest do throw "rendered header differs from indexed source"
  return (digest, src)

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

def plugin : NoemaShell.Plugin where
  name := "lean-elab"
  claimers := [{name := "lean-elab", claims := fun path _ => path.endsWith ".lean"}]
  writers := [fun snap path sha => do
    guard (path.endsWith ".lean")
    let obj ← snap.get? ("lean.elab.source:" ++ sha)
    return do
      let .value v := obj | throw "invalid Lean header object"
      let (digest, src) ← writeHeader v.val
      unless digest == sha do throw "Lean header belongs to a different source"
      return src.toUTF8]
  methods := fun _ => [("lean.ingestModule",
    "Index a compiled Lean module. Params: module, optional sourceSha256 of the Git blob to verify an import-only writer.",
    fun _ p => do
      let some raw := Repo.param? p "module" | return Repo.errOf Api.eParams "module is required"
      if (Syntax.decodeNameLit ("`" ++ raw)).isNone then return Repo.errOf Api.eParams "invalid module name"
      Repo.ioErr do
        let exe ← IO.appPath
        let args := #["--export-lean-module", raw] ++ (Repo.param? p "sourceSha256").toList.toArray
        let worker ← IO.Process.output {cmd := exe.toString, args}
        unless worker.exitCode == 0 do
          throw (IO.userError s!"{raw}: Lean compiler worker exited {worker.exitCode}: {worker.stderr.trimAscii}")
        match Noema.Json.parse worker.stdout with
        | .ok reply => return reply
        | .error e => throw (IO.userError s!"{raw}: invalid compiler transaction: {e}")),
    ("lean.writeHeader", "Reconstruct a verified import-only Lean source file from the stored compiler imports and newline facts. Params: module.",
    fun sv p => pure <| do
      let some mod := Repo.param? p "module" | Repo.errOf Api.eParams "module is required"
      let some (.value v) := (Repo.headSnapshot sv).bind (·.get? ("lean.elab.header:" ++ mod))
        | Repo.errOf Api.eNotFound s!"no header indexed for {mod}"
      let (digest, src) ← (writeHeader v.val).mapError fun e => (Api.eRejected, s!"{mod}: {e}", .null)
      return .obj [("source", .str src), ("sha256", .str digest)]),
    ("lean.declarations",
    "Read compiled Lean declarations from the store. Filter by module, name, uses, or typeUses. Ranges use Lean's one-based lines and zero-based codepoint columns.",
    fun sv p => pure (.ok (query sv p))),
    ("lean.affectedTheorems", "The indexed theorems transitively depending on a declaration, including itself if it is a theorem. Params: name.",
    fun sv p => pure <| do
      let some n := Repo.param? p "name" | Repo.errOf Api.eParams "name is required"
      return affectedTheorems sv n),
    ("lean.kernelRecords", "Return the pinned Lean compiler export records of one indexed module. Params: module.",
    fun sv p => pure <| do
      let some mod := Repo.param? p "module" | Repo.errOf Api.eParams "module is required"
      let some (.value v) := (Repo.headSnapshot sv).bind (·.get? ("lean.elab.module:" ++ mod))
        | Repo.errOf Api.eNotFound s!"module not indexed: {mod}"
      let .con _ 0 [_, _, _, terms] := v.val | Repo.errOf Api.eRejected "invalid Lean module"
      let some records := (items terms).mapM readExport | Repo.errOf Api.eRejected "invalid Lean export record"
      return .arr records)]

end LeanElab
