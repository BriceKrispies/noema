import LeanElab.Closure
import LeanElab.Finite
import LeanElab.Proof

/-! Join trusted, checked build records to the files of a specific Git tree.
Every local transitive import is a traced input. The build index is installed
beside the exporter, never discovered in the repository being ingested. -/
namespace LeanElab.Catalog
open Noema Noema.Layer1 NoemaShell Noema.Ingest
open Noema.Json (J)

structure Entry where
  name : String
  path : String
  digest : String
  dependencies : List String
  payload : ByteArray

structure Index where
  config : String
  entries : Std.HashMap String Entry := {}
  paths : Std.HashMap String String := {}

private def decode (pin : String) (data : ByteArray) : Except String Index := do
  let some (.con "Catalog" 0 [.lit (.str version),.lit (.str config),rows]) := Fast.decodeDataBA data
    | throw "invalid build index"
  unless version == pin do throw "wrong compiler version in build index"
  let some rows := SourceSeq.unpack rows | throw "invalid build table"
  let mut idx : Index := {config}
  for row in rows do
    let .con "Entry" 0 [.lit (.str name),.lit (.str path),.lit (.str digest),deps,.lit (.bytes payload)] := row
      | throw "invalid module record"
    let some imports := SourceSeq.unpack deps | throw "invalid project imports"
    let dependencies ← imports.mapM fun dep => do
      let .lit (.str s) := dep | throw "invalid project dependency"
      unless idx.entries.contains s do throw s!"unresolved project dependency {s}"
      return s
    if idx.paths.contains path || idx.entries.contains name then throw s!"ambiguous compiler input {path}"
    idx := ⟨config,idx.entries.insert name ⟨name,path,digest,dependencies,payload⟩,idx.paths.insert path name⟩
  return idx

def loader (pin : String) (file : System.FilePath) : IO (IO (Except String Index)) := do
  let cache ← IO.mkRef none
  return do
    if let some result ← cache.get then return result
    let result ← try pure (decode pin (← IO.FS.readBinFile file))
                 catch _ => pure (.error "no installed build index")
    cache.set (some result)
    return result

private def checkInputs (inputs : SourceInputs) (idx : Index) (path : String) : IO (Except String Entry) := do
  let some name := idx.paths[path]? | return .error "outside indexed build"
  let some root := idx.entries[name]? | return .error "missing compiler input"
  unless (← inputs.textDigest "lakefile.lean") == some idx.config do
    return .error "compiler input differs from Git: lakefile.lean"
  let mut queue := #[root]
  let mut visited : Std.HashSet String := {name}
  for i in [:idx.entries.size] do
    let some e := queue[i]? | break
    unless (← inputs.textDigest e.path) == some e.digest do
      return .error s!"compiler input differs from Git: {e.path}"
    for s in e.dependencies do
      unless visited.contains s do
        let some dep := idx.entries[s]? | return .error s!"missing import {s}"
        visited := visited.insert s
        queue := queue.push dep
  return .ok root

private def key (v : DataVal) := "lean.resolved:" ++ Hash.sha256HexBA (Fast.encodeDataBA v)
private def linkedTy := "lean.graph.SourceModule"

def enrich (inputs : SourceInputs) (load : IO (Except String Index)) (path sha : String)
    (syntaxResult : SourceElaboration) : IO SourceElaboration := do
  let fallback := fun (msg : String) => {syntaxResult with reason := syntaxResult.reason ++ ". " ++ msg}
  let .ok idx ← load | return fallback "No compatible compiler index"
  let result ← checkInputs inputs idx path
  let .ok e := result | return fallback (match result with | .error msg => msg | _ => "missing module")
  let some (.con "Module" 0 [m,proofs,scalars]) := Fast.decodeDataBA e.payload
    | return fallback "invalid compiled declarations"
  let .con ty 0 [.lit (.str mn),_,_] := m | return fallback "invalid module"
  unless ty == Closure.modTy && mn == e.name do return fallback "wrong compiled module"
  let .ok checked := Finite.unpack scalars | return fallback "failed executable readback"
  let count := (checked.filter (fun (k,_) => k.startsWith "lean.calls:")).length
  let val := DataVal.con linkedTy 0 [strD path,strD sha,strD Lean.versionString,m]
  let schema := SemObject.type ⟨0,[⟨"SourceModule",[.str,.str,.str,.adt Closure.modTy []]⟩]⟩
  let objects := syntaxResult.objects ++ Closure.types ++
    [(linkedTy,schema),(key val,.value ⟨.adt linkedTy [],val⟩)] ++ checked
  let result : SourceElaboration := {
    objects, level := .semantics,
    reason := s!"{mn}: resolved imports, bindings and references matched to Git. {count} finite definitions verified. No whole-module behavioral agreement"}
  match SourceSeq.unpack proofs with
  | some [] => return result
  | some [v] =>
    match Proof.enrich path sha e.digest m v result with
    | .ok r => return r
    | .error msg => return fallback msg
  | _ => return fallback "invalid proof table"

private def query (snap : Snapshot) (p : J) : Except String J := do
  let some id := Repo.param? p "root" | throw "ingest root id is required"
  let some r := (snap.get? id).bind RootRec.ofObject | throw "unknown ingest root"
  unless id.startsWith "ingest.root:" do throw "expected an ingest root"
  let path := Repo.param? p "path"
  let mut modules := #[]
  let mut sources := #[]
  let mut proofs := #[]
  let mut definitions := #[]
  for sid in r.steps do
    let some s := (snap.get? sid).bind StepRec.ofObject | throw "missing ingest step"
    unless path.all (· == s.path) && s.name == "elaborator:lean-compiler-syntax" do continue
    unless s.id == sid do throw "invalid compiler step identity"
    let localSnap := Snapshot.ofList (s.outputs.filterMap fun (k,_) => do
      let o ← snap.get? k
      match o with
      | .defn _ | .type _ => some (k,o)
      | _ => none)
    for (k,h) in s.outputs do
      let some obj := snap.get? k | throw s!"missing compiler output {k}"
      unless Repo.contentHex obj == h do throw s!"stale compiler output {k}"
      if k.startsWith "lean.calls:" then
        let .value ⟨_,v⟩ := obj | throw "invalid scalar check"
        let row ← Finite.replay localSnap v
        if (Repo.param? p "name").all (fun n => Repo.param? row "name" == some n) then
          definitions := definitions.push row
      if k.startsWith "lean.proof.checked:" then
        let .value ⟨_,v⟩ := obj | throw "invalid proof check"
        proofs := proofs.push (← Proof.describe v p)
      unless k.startsWith "lean.resolved:" do continue
      let .value ⟨_,v⟩ := obj | throw "invalid compiler output"
      let .con _ 0 [.lit (.str file),.lit (.str sha),.lit (.str version),m] := v
        | throw "invalid compiler link"
      let .con _ 0 [.lit (.str mn),_,_] := m | throw "missing module name"
      unless file == s.path && version == Lean.versionString && key v == k do throw "compiler link mismatch"
      sources := sources.push (J.obj [("path",.str file),("sha256",.str sha),("module",.str mn)])
      modules := modules.push m
  if modules.isEmpty then throw "no verified compiler records for this selection"
  let graph := DataVal.con Closure.graphTy 0 [strD Lean.versionString,SourceSeq.pack #[],SourceSeq.pack modules]
  let .obj fields ← Closure.describe graph p | throw "invalid compiler graph"
  return .obj ([("sources",.arr sources.toList),("proofs",.arr proofs.toList),
    ("checkedDefinitions",.arr definitions.toList)] ++ fields)

def methods : List ShellMethod := [("lean.sourceDeclarations",
  "Query compiler evidence by ingest root id. Optional path, module, name, uses, typeUses, impact, inventory.",
  fun sv p => pure do
    let some snap := Repo.headSnapshot sv | Repo.errOf Api.eNotFound "no snapshot"
    (query snap p).mapError (fun msg => (Api.eRejected,msg,.null)))]

end LeanElab.Catalog
