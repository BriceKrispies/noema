import DataFormats.Document
import NoemaShell.Repo

namespace DataFormats.Repository
open Noema NoemaShell Document
open Noema.Json (J)

private def query (snap : Snapshot) (p : J) : Except String J := do
  let some tag := Repo.param? p "format" | throw "format is required"
  let some f := [Format.json,.jsonl,.tsv,.text,.yaml].find? (·.name == tag) | throw "unknown data format"
  let some sha := Repo.param? p "sha256" | throw "sha256 is required"
  let .arr path := (p.get? "path").getD (.arr []) | throw "expected path array"
  let (_,value) ← replay f snap sha
  let .obj result ← Document.query value path | throw "expected data result"
  return .obj (("id",.str (key f sha)) :: result)

def plugin : Plugin where
  name := "data"
  methods := fun _ => [("data.read",
    "Read a checked data value by format (json, jsonl, tsv, yaml or text), sha256 and optional path array of keys or zero-based indices.",
    fun sv p => pure do
      let some snap := Repo.headSnapshot sv | Repo.errOf Api.eNotFound "no snapshot"
      (query snap p).mapError (fun why => (Api.eRejected,why,.null)))]
  elaborators := [{
    name := "data"
    -- The separate oracle plugin owns expectations, including the failure
    -- case. Generic text must never supersede its required comparison.
    claims := fun path => (Format.ofPath path).isSome
    read := fun _ path b => pure do
      let some f := Format.ofPath path | throw "unknown data format"
      if f == .text && path.startsWith Oracle.root then
        return {
          objects := ← objects f b
          level := .syntax
          reason := "Reconstructed expectation text. Agreement requires its decoder comparison"}
      return {
        objects := ← objects f b
        level := .meaning
        reason := s!"{f.name} data value checked by the kernel, exact writer and independent decoder. Domain-specific interpretation is separate."}
    writer := fun snap path sha => do
      let f ← Format.ofPath path
      return Prod.fst <$> replay f snap sha }]

end DataFormats.Repository
