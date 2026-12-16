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
  extras : DataVal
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
    let .con "Entry" 0 [.lit (.str name),.lit (.str path),.lit (.str digest),deps,extras,.lit (.bytes payload)] := row
      | throw "invalid module record"
    let some imports := SourceSeq.unpack deps | throw "invalid project imports"
    let dependencies ← imports.mapM fun dep => do
      let .lit (.str s) := dep | throw "invalid project dependency"
      unless idx.entries.contains s do throw s!"unresolved project dependency {s}"
      return s
    if idx.paths.contains path || idx.entries.contains name then throw s!"ambiguous compiler input {path}"
    idx := ⟨config,idx.entries.insert name ⟨name,path,digest,dependencies,extras,payload⟩,idx.paths.insert path name⟩
  return idx

private def checkExtras (inputs : SourceInputs) (e : Entry) : IO (Except String Unit) := do
  let some rows := SourceSeq.unpack e.extras | return .error "invalid extra inputs"
  for row in rows do
    match row with
    | .con "Input" 0 [.lit (.str path),.lit (.str digest)] =>
      let .ok bytes ← inputs.bytes path | return .error s!"missing compiler input: {path}"
      unless Hash.sha256HexBA bytes == digest do
        return .error s!"compiler input differs from Git: {path}"
    | .con "Walk" 0 [.lit (.str pre),names] =>
      let paths := (← inputs.list pre).qsort (· < ·)
      unless SourceSeq.pack (paths.map strD) == names do
        return .error s!"compiler directory differs from Git: {pre}"
    | _ => return .error s!"unverified Lake inputs for {e.name}"
  return .ok ()

abbrev Loader := SourceInputs → IO (Except String Index)

def loader (pin : String) (file : System.FilePath) : IO Loader := do
  let cache ← IO.mkRef none
  return fun inputs => do
    let some digest := inputs.toolDigest file | return .error "unregistered compiler index"
    if digest == "absent" then return .error "no installed build index"
    if let some (old,result) ← cache.get then
      if old == digest then return result
    let data ← IO.FS.readBinFile file
    unless Hash.sha256HexBA data == digest do throw (IO.userError "compiler index changed during ingest")
    let result := decode pin data
    cache.set (some (digest,result))
    return result

def checkInputs (inputs : SourceInputs) (idx : Index) (path : String) : IO (Except String Entry) := do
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
    if let .error why ← checkExtras inputs e then return .error why
    for s in e.dependencies do
      unless visited.contains s do
        let some dep := idx.entries[s]? | return .error s!"missing import {s}"
        visited := visited.insert s
        queue := queue.push dep
  return .ok root

private def key (v : DataVal) := "lean.resolved:" ++ Hash.sha256HexBA (Fast.encodeDataBA v)
private def linkedTy := "lean.graph.SourceModule"

def enrich (inputs : SourceInputs) (load : Loader) (path sha : String)
    (syntaxResult : SourceElaboration) : IO SourceElaboration := do
  let fallback := fun (msg : String) => {syntaxResult with reason := syntaxResult.reason ++ ". " ++ msg}
  let .ok idx ← load inputs | return fallback "No compatible compiler index"
  let result ← checkInputs inputs idx path
  let .ok e := result | return fallback (match result with | .error msg => msg | _ => "missing module")
  let some (.con "Module" 0 [m,proofs,scalars]) := Fast.decodeDataBA e.payload
    | return fallback "invalid compiled declarations"
  let .con ty 0 [.lit (.str mn),_,_] := m | return fallback "invalid module"
  unless ty == Closure.modTy && mn == e.name do return fallback "wrong compiled module"
  let .ok checked := Finite.unpack scalars | return fallback "failed executable readback"
  let calls := checked.filterMap fun (k,_) => if k.startsWith "lean.calls:" then some k else none
  let count := calls.length
  let val := DataVal.con linkedTy 0 [strD path,strD sha,strD Lean.versionString,m]
  let schema := SemObject.type ⟨0,[⟨"SourceModule",[.str,.str,.str,.adt Closure.modTy []]⟩]⟩
  let objects := syntaxResult.objects ++ Closure.types ++
    [(linkedTy,schema),(key val,.value ⟨.adt linkedTy [],val⟩)] ++ checked
  let result : SourceElaboration := {
    objects, level := .semantics,
    reason := s!"{mn}: resolved imports, bindings and references matched to Git. {count} executable definitions verified. No whole-module behavioral agreement"}
  match SourceSeq.unpack proofs with
  | some [] => return if calls.isEmpty then result else fallback "missing kernel evidence"
  | some [v] =>
    if let .error msg := Proof.checkPrograms (some v) calls then return fallback msg
    match Proof.enrich path sha e.digest m v result with
    | .ok r => return r
    | .error msg => return fallback msg
  | _ => return fallback "invalid proof table"

private def query (snap : Snapshot) (p : J) : Except String J := do
  let some id := Repo.param? p "root" | throw "ingest root id is required"
  let some r := (snap.get? id).bind RootRec.ofObject | throw "unknown ingest root"
  unless id.startsWith "ingest.root:" do throw "expected an ingest root"
  let path := Repo.param? p "path"
  let invocation ← match p.get? "arguments" with
    | none => pure none
    | some (.arr values) =>
      unless path.isSome && (Repo.param? p "name").isSome do throw "a checked call requires path and name"
      pure (some values)
    | _ => throw "arguments must be a JSON array"
  let mut modules := #[]
  let mut sources := #[]
  let mut proofs := #[]
  let mut bodies := #[]
  let mut definitions := #[]
  for sid in r.steps do
    let some s := (snap.get? sid).bind StepRec.ofObject | throw "missing ingest step"
    unless path.all (· == s.path) && s.name == "elaborator:lean-compiler-syntax" do continue
    unless s.id == sid do throw "invalid compiler step identity"
    let mut checks := #[]
    let mut owner := none
    let mut proof := none
    let mut receipt := none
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
        unless k == "lean.calls:" ++ Hash.sha256HexBA (Fast.encodeDataBA v) do throw "invalid scalar key"
        checks := checks.push v
      if k.startsWith "lean.proof.source:" then
        if receipt.isSome then throw "duplicate proof receipt"
        receipt := some k
      if k.startsWith "lean.proof.checked:" then
        let .value ⟨_,v⟩ := obj | throw "invalid proof check"
        if proof.isSome then throw "duplicate proof check"
        proof := some (k,v)
      unless k.startsWith "lean.resolved:" do continue
      let .value ⟨_,v⟩ := obj | throw "invalid compiler output"
      let .con _ 0 [.lit (.str file),.lit (.str sha),.lit (.str version),m] := v
        | throw "invalid compiler link"
      let .con _ 0 [.lit (.str mn),_,_] := m | throw "missing module name"
      unless file == s.path && version == Lean.versionString && key v == k do throw "compiler link mismatch"
      if owner.isSome then throw "duplicate compiler link"
      let rel := if r.path.isEmpty then file else (file.drop (r.path.length + 1)).toString
      let some (.source src) := snap.get? (sourceId r.repo s.mode s.blob rel) | throw "missing compiler source"
      unless src.sha256 == sha do throw "compiler source digest mismatch"
      owner := some (mn,k,sha,src)
      sources := sources.push (J.obj [("path",.str file),("sha256",.str sha),("module",.str mn)])
      modules := modules.push m
    if checks.isEmpty && proof.isNone && receipt.isNone then continue
    let some (mn,link,sha,src) := owner | throw "missing compiler link for checked outputs"
    unless proof.isSome == receipt.isSome do throw "incomplete proof receipt"
    Proof.checkPrograms (proof.map Prod.snd) (checks.toList.map Finite.tableKey)
    if let some (k,v) := proof then
      unless receipt == some (Proof.receiptKey s.path sha) do throw "wrong proof source"
      let stepSnap := Snapshot.ofList (s.outputs.filterMap fun (id,_) => (snap.get? id).map (id,·))
      Proof.verifyStep stepSnap s.path sha link k src.bytes.toByteArray
      if (Repo.param? p "module").all (· == mn) then
        let details ← Proof.describe v p
        let some (.num bodyCount) := details.get? "checkedBodies" | throw "missing checked body count"
        let some (.num proofCount) := details.get? "checked" | throw "missing checked theorem count"
        if bodyCount > 0 then bodies := bodies.push details
        if proofCount > 0 || bodyCount == 0 then
          proofs := proofs.push details
    unless (Repo.param? p "module").all (· == mn) do continue
    if checks.isEmpty then continue
    let some text := String.fromUTF8? src.bytes.toByteArray | throw "invalid scalar source encoding"
    let pre := "lean.eval." ++ Hash.sha256HexBA text.crlfToLf.toUTF8 ++ "."
    if let .error _ := Check.checkSnapshot localSnap then throw "invalid reconstructed scalar program"
    for v in checks do
      let .obj fields ← Finite.replay localSnap v | throw "invalid scalar replay"
      let row := J.obj (("module",.str mn) :: fields)
      unless (Repo.param? row "id").any (·.startsWith pre) do throw "scalar program belongs to another source"
      if (Repo.param? p "name").all (fun n => Repo.param? row "name" == some n) then
        if let some args := invocation then
          let call ← Finite.invoke localSnap v args
          definitions := definitions.push (J.obj (("invocation",call) :: ("module",.str mn) :: fields))
        else definitions := definitions.push row
  if invocation.isSome && definitions.size != 1 then throw "expected one source-bound executable agreement"
  if modules.isEmpty then throw "no verified compiler records for this selection"
  let graph := DataVal.con Closure.graphTy 0 [strD Lean.versionString,SourceSeq.pack #[],SourceSeq.pack modules]
  let .obj fields ← Closure.describe graph p | throw "invalid compiler graph"
  return .obj ([("sources",.arr sources.toList),("proofs",.arr proofs.toList),
    ("kernelBodies",.arr bodies.toList), ("checkedDefinitions",.arr definitions.toList)] ++ fields)

def methods : List ShellMethod := [("lean.sourceDeclarations",
  "Query compiler evidence by ingest root id. Optional path, module, name, uses, typeUses, impact, inventory. Supply path, name and arguments to run one verified definition on first-order data.",
  fun sv p => pure do
    let some snap := Repo.headSnapshot sv | Repo.errOf Api.eNotFound "no snapshot"
    (query snap p).mapError (fun msg => (Api.eRejected,msg,.null)))]

end LeanElab.Catalog
