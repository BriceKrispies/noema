import LeanElab.Index
import LeanElab.Source
import NoemaShell.Audit

/-! Replay the deliberately illegal audit fixture in an isolated compiler process.
Only the reviewed fixture may be compiled. Build the reconstructed source again
before auditing so an older object file cannot provide the expected violations. -/
namespace LeanElab.Negative
open Lean Noema Noema.Layer1 NoemaShell

def mod := `NoemaAuditFixture.Bad
def path := "NoemaAuditFixture/Bad.lean"
def digest := "ae456cc03fd002e028f034e396d7fde5b8baaecfe7d3a5a55252302009f16002"
def sources := linked_source_inputs% NoemaShell.Audit "../../.."
def checker := Hash.sha256HexBA (String.intercalate "\n" (sources.map fun (p,h) => p ++ " " ++ h)).toUTF8
def subjects := [("usesSorry","sorry"),("customAxiom","axiom"),("usesCustomAxiom","axiom"),
  ("unsafeDef","unsafe"),("partialDef","partial"),("ioDef","io"),("panicky","panic"),
  ("spawnDef","concurrency"),("badDialect","dialect")]
def syntaxKey := "lean.source.syntax:" ++ digest
def evidenceKey := "lean.audit.evidence:" ++ digest
def findingId := "lean.audit.Finding"
def receiptId := "lean.audit.Expected"

def finding (subject rule detail : String) : DataVal :=
  .con findingId 0 [strD subject, strD rule, strD detail]

def findingsOf (report : Lean.Json) : Except String (Array DataVal) := do
  unless (← report.getObjValAs? String "root") == mod.toString do throw "wrong audit root"
  let rows ← (← report.getObjVal? "violations").getArr?
  let mut results := #[]
  for row in rows do
    if (← row.getObjValAs? String "module") == mod.toString then
      results := results.push (finding (← row.getObjValAs? String "constant")
        (← row.getObjValAs? String "rule") (← row.getObjValAs? String "detail"))
  return results

def checkFindings (results : List DataVal) : Except String Unit := do
  for (short,rule) in subjects do
    let name := "Noema.AuditFixture." ++ short
    unless results.any (fun v => match v with
      | .con _ 0 [.lit (.str n),.lit (.str r),.lit (.str detail)] =>
        n == name && r == rule && !detail.isEmpty &&
          (short != "usesSorry" || detail == "depends on axiom sorryAx") &&
          (short != "usesCustomAxiom" || detail == "depends on axiom Noema.AuditFixture.customAxiom")
      | _ => false) do throw s!"missing expected audit finding {rule} for {name}"

private def writer : SourceWriter := fun snap _ sha => do
  guard (sha == digest)
  let obj ← snap.get? evidenceKey
  return do
    let .value receipt := obj | throw "invalid audit evidence"
    let .con _ 0 [.lit (.str check),.lit (.str version),.lit (.str moduleHash),items] := receipt.val
      | throw "malformed audit evidence"
    unless check == checker && version == Lean.versionString do throw "audit checker changed"
    let some indexed := snap.get? ("lean.elab.module:" ++ mod.toString) | throw "missing indexed declarations"
    unless (Hash.contentIdOfBA indexed).hex == moduleHash do throw "indexed fixture changed"
    let some rows := SourceSeq.unpack items | throw "malformed audit findings"
    checkFindings rows
    let some (.value v) := snap.get? syntaxKey | throw "missing fixture syntax"
    let some bytes := Source.write v | throw "invalid fixture syntax"
    unless Hash.sha256HexBA bytes == sha do throw "fixture syntax changed"
    return bytes

def plugin : NoemaShell.Plugin where
  name := "lean-expected-audit"
  elaborators := [{
    name := "lean-expected-audit"
    claims := (· == path), writer
    inputs := sources.map (fun (p,h) => (p,fun b => (String.fromUTF8? b).any fun s => Hash.sha256HexBA s.crlfToLf.toUTF8 == h))
    read := fun _ _ bytes => IO.FS.withTempFile fun h p => do
      unless Hash.sha256HexBA bytes == digest do return .error "expected-failure fixture changed"
      h.write bytes
      h.flush
      let out ← exporterOutput #["--check-audit-fixture",p.toString]
      if out.exitCode != 0 then return .error out.stderr
      return do
        let .arr rows ← Noema.Json.parse out.stdout | throw "missing audit fixture objects"
        let objects ← rows.mapM fun r => do
          let .arr [.str id,v] := r | throw "malformed audit object"
          return (id, ← Api.decObject v)
        return {objects,level := .meaning,reason := "Reconstructed Lean fixture reproduced eight audit rules across nine declarations"}}]

end LeanElab.Negative
