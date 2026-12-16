import RustStd.SourceProgram
import LeanElab.Catalog

/-! Package-level elaboration for the model language. Read every sibling and
the optional census table through traced Git inputs. Neither the package's
source code nor a target-supplied loader is ever executed. -/
namespace NoemaDist.Models
open Noema NoemaShell Noema.Ingest RustStd.Source
open Noema.Json (J)

private def claims (p : String) := p.endsWith ".nm"
private def pin := "leanprover/lean4:v" ++ Lean.versionString
private abbrev Files := Array (String × ByteArray)
private abbrev Cache := IO.Ref (Option (String × Option (String × ByteArray) × Files × Except String Package))

private def writer : SourceWriter := fun snap path sha => do
  guard (claims path)
  let entry ← snap.get? (key sha)
  return do
    let .value v := entry | throw "missing model syntax"
    let (b,_) ← write v
    unless Hash.sha256HexBA b == sha do throw "model writer output differs from the Git blob"
    return b

private def inputsFor (inputs : SourceInputs) (dir : String) : IO (Except String Files) := do
  let paths := (← inputs.list dir).filter fun p => claims p && !((p.drop dir.length).contains '/')
  let mut files := #[]
  for p in paths.qsort (· < ·) do
    match ← inputs.bytes p with
    | .ok b => files := files.push (p,b)
    | .error msg => return .error msg
  return .ok files

private def packageFor (load : LeanElab.Catalog.Loader) (cache : Cache)
    (inputs : SourceInputs) (path : String) : IO (Except String Package) := do
  let parts := (path.splitOn "/").dropLast
  let dir := if parts.isEmpty then "" else "/".intercalate parts ++ "/"
  let .ok catalog ← load inputs | return .error "model compiler build index unavailable"
  let some loader := catalog.entries["RustStd.Load"]? | return .error "missing model loader build record"
  let suffix := loader.name.replace "." "/" ++ ".lean"
  unless loader.path.endsWith suffix do return .error "invalid model loader path"
  let nativeRoot := (loader.path.dropEnd suffix.length).toString
  -- A loader shipped with the package must agree with our trusted build.
  -- The installed module path, not the presence of a target file, determines
  -- the native source root. Removing it cannot turn this check off.
  if dir.startsWith nativeRoot || (← inputs.textDigest loader.path).isSome then
    let .ok b ← inputs.bytes "lean-toolchain" | return .error "missing loader toolchain pin"
    unless (String.fromUTF8? b).any (fun s => s.trimAscii == pin.toSlice) do
      return .error "model loader toolchain pin changed"
    if let .error msg ← LeanElab.Catalog.checkInputs inputs catalog loader.path then return .error msg
  let result ← inputsFor inputs dir
  let .ok files := result | return result.bind fun _ => .error "invalid model inputs"
  unless files.any (fun (q,_) => q == path) do return .error "missing regular model input"
  -- RustTranslate.loadStd defines DIR/models with DIR/census/ids.tsv.
  -- RustStdMain --models also allows a standalone directory without --ids.
  let mut table := none
  if parts.getLast? == some "models" then
    let tablePath := "/".intercalate (parts.dropLast ++ ["census","ids.tsv"])
    match ← inputs.bytes tablePath with
    | .ok data => table := some (tablePath,data)
    | .error msg => return .error msg
  let compiler := pin ++ "/" ++ loader.digest
  if let some (old,ids,sources,cached) ← cache.get then
    if old == compiler && ids == table && sources == files then return cached
  let pkg := compile compiler table files
  cache.set (some (compiler,table,files,pkg))
  return pkg

private def query (snap : Snapshot) (p : J) : Except String J := do
  let some rid := Repo.param? p "root" | throw "ingest root id is required"
  let some path := Repo.param? p "path" | throw "repository-relative model path is required"
  let some r := (snap.get? rid).bind RootRec.ofObject | throw "unknown ingest root"
  unless rid.startsWith "ingest.root:" do throw "expected ingest root"
  for sid in r.steps do
    let some s := (snap.get? sid).bind StepRec.ofObject | throw "missing ingest step"
    unless s.path == path && s.name == "elaborator:rust-model" do continue
    unless sid == s.id do throw "stale model step identity"
    let mut package := none
    let mut source := none
    for (id,h) in s.outputs do
      let some o := snap.get? id | throw s!"missing model object {id}"
      unless Repo.contentHex o == h do throw s!"stale model object {id}"
      if id.startsWith "model.package:" then
        unless programKey o == id do throw "invalid model package identity"
        package := some o
      if id.startsWith "model.sx:" then
        let sha := (id.drop "model.sx:".length).toString
        let some checked := writer snap path sha | throw "missing model writer"
        discard checked
        source := some sha
    let some o := package | throw s!"no checked model package for {path}: {s.reason}"
    let some sha := source | throw "missing model source"
    return ← describe o path sha (Repo.param? p "id")
  throw "no model step for this path"

def plugin : IO Plugin := do
  let some bin := (← IO.appPath).parent | throw (IO.userError "missing distribution directory")
  let file := bin / "lean.catalog"
  let load ← LeanElab.Catalog.loader pin file
  let cache : Cache ← IO.mkRef none
  return {
    name := "rust-models"
    ingestTools := [⟨file,claims⟩]
    methods := fun _ => [("model.program",
      "Read a checked model package by ingest root id and repository-relative path. Optional id selects a declaration.",
      fun sv p => pure do
        let some snap := Repo.headSnapshot sv | Repo.errOf Api.eNotFound "no snapshot"
        (query snap p).mapError (fun msg => (Api.eRejected,msg,.null)))]
    elaborators := [{
      name := "rust-model"
      claims
      writer
      read := fun inputs path b => do
        let model := read b
        if let .error msg := model then return .error msg
        let pkg ← packageFor load cache inputs path
        return do
          let src ← model
          let objects := types ++ [(key (Hash.sha256HexBA b),SemObject.value src)]
          match pkg with
          | .error msg => return {objects,level := .syntax,reason := msg}
          | .ok pack =>
            let some (decls,refused) := pack.counts[path]? | throw "missing checked model member"
            if decls+refused == 0 then return {objects,level := .syntax,reason := "no model declarations"}
            return {
              objects := objects ++ programTypes ++ [(pack.id,pack.obj)]
              level := if decls > 0 then .meaning else .semantics
              reason := s!"{decls} model forms and {refused} named refusals in a checked package of {pack.types} types and {pack.defs} definitions. Rust runtime agreement is separate."}}]}

end NoemaDist.Models
