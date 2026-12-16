import DataFormats.Document
import DataFormats.Expectation
import NoemaShell.Repo

namespace DataFormats.Repository
open Noema NoemaShell Document
open Noema.Json (J)

private def query (snap : Snapshot) (p : J) : Except String J := do
  let some tag := Repo.param? p "format" | throw "format is required"
  let some sha := Repo.param? p "sha256" | throw "sha256 is required"
  let .arr path := (p.get? "path").getD (.arr []) | throw "expected path array"
  if tag == "expectation" then
    let (_,decl) ← Expectation.replay snap sha
    let .obj fields ← (match decl with
      | .tree v => Document.query v path
      | .diagnostic msg => do
        unless path.isEmpty do throw "a diagnostic has no child values"
        return .obj [("kind",.str "diagnostic"),("value",.str msg)]) | throw "invalid expectation result"
    return .obj (("id",.str (Expectation.key sha)) :: ("evidence",.str "declaration") :: fields)
  let some f := Format.all.find? (·.name == tag) | throw "unknown data format"
  let (_,value) ← replay f snap sha
  let .obj result ← Document.query value path | throw "expected data result"
  return .obj (("id",.str (key f sha)) :: result)

private def matchGit (snap : Snapshot) (p : J) : Except String J := do
  let some tag := Repo.param? p "format" | throw "format is required"
  let some f := [Format.gitignore,.gitattributes].find? (·.name == tag) | throw "expected gitignore or gitattributes"
  let some sha := Repo.param? p "sha256" | throw "sha256 is required"
  let some path := Repo.param? p "file" | throw "file is required"
  let (b,_) ← replay f snap sha
  GitRules.query (f == .gitattributes) b path

private def checkDigest (snap : Snapshot) (p : J) : Except String J := do
  let some sha := Repo.param? p "sha256" | throw "sha256 is required"
  let .num index := (p.get? "index").getD (.num 0) | throw "expected entry index"
  let some hex := Repo.param? p "hex" | throw "hex is required"
  let some bytes := Persist.unhex hex | throw "expected lower-case hexadecimal bytes"
  let (_,value) ← replay .sha256 snap sha
  let entry ← Document.query value [.num index,.str "sha256"]
  let some digest := Repo.param? entry "value" | throw "invalid digest entry"
  let actual := Hash.sha256Hex bytes
  return .obj [("expected",.str digest),("actual",.str actual),("matches",.bool (actual == digest))]

def plugin : Plugin where
  name := "data"
  methods := fun _ => [("data.read",
    "Read a checked data value by format (json, jsonl, tsv, yaml, toml, text, sha256, gitignore, gitattributes, assignments, manifest, expectation), sha256 and optional path array. Expectations report declarations only.",
    fun sv p => pure do
      let some snap := Repo.headSnapshot sv | Repo.errOf Api.eNotFound "no snapshot"
      (query snap p).mapError (fun why => (Api.eRejected,why,.null))),
    ("data.gitMatch","Evaluate a single gitignore or gitattributes file by format, sha256 and a relative file path. Case-sensitive, no global or inherited rules.",
    fun sv p => pure do
      let some snap := Repo.headSnapshot sv | Repo.errOf Api.eNotFound "no snapshot"
      (matchGit snap p).mapError (fun why => (Api.eRejected,why,.null))),
    ("data.checkDigest","Check supplied hex bytes against an entry in a SHA-256 declaration by sha256 and zero-based index. File names are never opened.",
    fun sv p => pure do
      let some snap := Repo.headSnapshot sv | Repo.errOf Api.eNotFound "no snapshot"
      (checkDigest snap p).mapError (fun why => (Api.eRejected,why,.null)))]
  elaborators := [{
    name := "data"
    -- The separate oracle plugin owns expectations, including the failure
    -- case. Generic text must never supersede its required comparison.
    claims := fun path => (Format.ofPath path).isSome
    read := fun inputs path b => do
      let some f := Format.ofPath path | return .error "unknown data format"
      if f == .manifest then
        let lockPath := (path.dropEnd ((path.splitOn "/").getLastD "").length).toString ++ "Cargo.lock"
        let lock ← inputs.bytes lockPath
        return do
          let decl ← objects f b
          match lock.bind (RegistryManifest.compare b lockPath) with
          | .ok (receipt,count) => return {
              objects := receipt :: decl
              level := .meaning
              reason := s!"All {count} registry identities and checksums agree with {lockPath}. Package contents were not inspected."}
          | .error why => return {
              objects := decl
              level := .semantics
              reason := s!"Registry declarations without verified agreement with {lockPath}. {why}"}
      if f == .gitignore || f == .gitattributes then
        let dir := (path.dropEnd ((path.splitOn "/").getLastD "").length).toString
        let paths := (← inputs.list dir).map (fun p => (p.drop dir.length).toString)
        return do
          GitRules.verify (f == .gitattributes) b paths
          return {
            objects := ← objects f b
            level := .meaning
            reason := s!"Independent interpreters agree on this rule file for {paths.size} in-scope files and pattern boundaries. Case-sensitive, no inherited rules or filters."}
      if f == .text && path.startsWith Oracle.root then
        return do
          match Expectation.objects b with
          | .ok decl => return {
              objects := decl
              level := .semantics
              reason := "Canonical typed expectation declaration. Agreement requires its decoder comparison."}
          | .error why => return {
              objects := ← objects f b
              level := .syntax
              reason := "Expectation text only. " ++ why}
      return do
        return {
          objects := ← objects f b
          level := .meaning
          reason := if f == .sha256 then
            "Independent decoders agree on SHA-256 entries and labels. The referenced contents have not been verified."
          else if f == .assignments then
            "Independent decoders agree on ordered numeric settings and exact decimal values. Renderer behavior is outside this check."
          else s!"{f.name} data value checked by the kernel, exact writer and independent decoder. Domain-specific interpretation is separate."}
    writer := fun snap path sha => do
      let f ← Format.ofPath path
      if f == .text && path.startsWith Oracle.root && (snap.get? (Expectation.key sha)).isSome then
        return Prod.fst <$> Expectation.replay snap sha
      return Prod.fst <$> replay f snap sha }]

end DataFormats.Repository
