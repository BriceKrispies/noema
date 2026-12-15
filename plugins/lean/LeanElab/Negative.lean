import LeanElab.Index
import LeanElab.Source
import NoemaShell.Audit

/-! Replay the deliberately illegal audit fixture in an isolated compiler process.
Only the reviewed fixture may be compiled. Build the reconstructed source again
before auditing so an older object file cannot provide the expected violations. -/
namespace LeanElab.Negative
open Lean Noema Noema.Layer1 NoemaShell

private def mod := `NoemaAuditFixture.Bad
private def path := "NoemaAuditFixture/Bad.lean"
private def digest := "ae456cc03fd002e028f034e396d7fde5b8baaecfe7d3a5a55252302009f16002"
private def sources := linked_source_inputs% NoemaShell.Audit "../../.."
private def checker := Hash.sha256HexBA (String.intercalate "\n" (sources.map fun (p,h) => p ++ " " ++ h)).toUTF8
private def subjects := [("usesSorry","sorry"),("customAxiom","axiom"),("usesCustomAxiom","axiom"),
  ("unsafeDef","unsafe"),("partialDef","partial"),("ioDef","io"),("panicky","panic"),
  ("spawnDef","concurrency"),("badDialect","dialect")]
private def syntaxKey := "lean.source.syntax:" ++ digest
private def evidenceKey := "lean.audit.evidence:" ++ digest
private def findingId := "lean.audit.Finding"
private def receiptId := "lean.audit.Expected"

private def finding (subject rule detail : String) : DataVal :=
  .con findingId 0 [strD subject, strD rule, strD detail]

private def findingsOf (report : Lean.Json) : Except String (Array DataVal) := do
  unless (← report.getObjValAs? String "root") == mod.toString do throw "wrong audit root"
  let rows ← (← report.getObjVal? "violations").getArr?
  let mut results := #[]
  for row in rows do
    if (← row.getObjValAs? String "module") == mod.toString then
      results := results.push (finding (← row.getObjValAs? String "constant")
        (← row.getObjValAs? String "rule") (← row.getObjValAs? String "detail"))
  return results

private def checkFindings (results : List DataVal) : Except String Unit := do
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

def worker (input : System.FilePath) : IO UInt32 := IO.FS.withTempDir fun dir => do
  let bytes ← IO.FS.readBinFile input
  unless Hash.sha256HexBA bytes == digest do throw (IO.userError "expected-failure fixture changed")
  let some text := String.fromUTF8? bytes | throw (IO.userError "invalid fixture encoding")
  let exe ← IO.appPath
  let some lib := exe.parent.bind (·.parent) | throw (IO.userError "missing package build directory")
  let libs := lib / "lib" / "lean"
  let sysroot ← findSysroot
  let compiler := (sysroot / "bin" / "lean").addExtension System.FilePath.exeExtension
  let compile := fun (root : System.FilePath) (src : ByteArray) => do
    IO.FS.createDirAll (root / "NoemaAuditFixture")
    let file := root / path
    IO.FS.writeBinFile file src
    let out ← IO.Process.output {
      cmd := compiler.toString, cwd := root, env := #[("LEAN_PATH",some libs.toString)]
      args := #["-o",(file.withExtension "olean").toString,path]}
    unless out.exitCode == 0 do throw (IO.userError (out.stderr ++ out.stdout))
  compile dir bytes
  initSearchPath sysroot [dir,libs]
  unsafe enableInitializersExecution
  let env ← importModules #[{module := `Lean},{module := mod}] {} (loadExts := true)
  let some data := (env.getModuleIdx? mod).bind (fun i => env.header.moduleData[i.toNat]?)
    | throw (IO.userError "fixture is missing from the compiled environment")
  let model ← Source.read env mod text fun c => subjects.any (fun p => c.name.toString == "Noema.AuditFixture." ++ p.1)
  let some rebuilt := Source.write model | throw (IO.userError "invalid fixture syntax")
  unless rebuilt == bytes do throw (IO.userError "audit fixture writer differs from Git")
  let regenerated := dir / "regenerated"
  compile regenerated rebuilt
  IO.FS.writeFile (dir / "cutover-list") ""
  let audit ← IO.Process.output {
    cmd := exe.toString, cwd := dir
    env := #[("LEAN_PATH",some (System.SearchPath.toString [regenerated,libs]))]
    args := #["--audit-reconstructed-fixture"]}
  unless audit.exitCode == 0 do throw (IO.userError ("fixture audit failed: " ++ audit.stderr))
  let results ← IO.ofExcept ((Lean.Json.parse audit.stdout).bind findingsOf)
  IO.ofExcept (checkFindings results.toList)
  let objects ← moduleObjects env mod data
  let some index := objects.lookup ("lean.elab.module:" ++ mod.toString) | throw (IO.userError "missing index")
  let receipt := SemObject.value ⟨.adt receiptId [], .con receiptId 0
    [strD checker,strD Lean.versionString,strD (Hash.contentIdOfBA index).hex,SourceSeq.pack results]⟩
  let all := objects ++ Source.types ++ [(syntaxKey,.value model),
    (findingId,.type ⟨0,[⟨"Finding",[.str,.str,.str]⟩]⟩),
    (receiptId,.type ⟨0,[⟨"Checked",[.str,.str,.str,SourceSeq.ty (.adt findingId [])]⟩]⟩),
    (evidenceKey,receipt)]
  IO.println (Noema.Json.J.arr (all.map fun (id,o) => .arr [.str id,Api.encObject o])).render
  return 0

def audit : IO UInt32 := NoemaShell.Audit.run ["--root",mod.toString,"--manifest-dir","empty-manifest",
  "--cutover-list","cutover-list","--expect-violations","sorry,axiom,unsafe,partial,io,panic,concurrency,dialect"]

def plugin : NoemaShell.Plugin where
  name := "lean-expected-audit"
  elaborators := [{
    claims := (· == path), writer
    inputs := sources.map (fun (p,h) => (p,fun b => (String.fromUTF8? b).any fun s => Hash.sha256HexBA s.crlfToLf.toUTF8 == h))
    read := fun _ _ bytes => IO.FS.withTempFile fun h p => do
      unless Hash.sha256HexBA bytes == digest do return .error "expected-failure fixture changed"
      h.write bytes
      h.flush
      let out ← IO.Process.output {cmd := (← IO.appPath).toString, args := #["--check-audit-fixture",p.toString]}
      if out.exitCode != 0 then return .error out.stderr
      return do
        let .arr rows ← Noema.Json.parse out.stdout | throw "missing audit fixture objects"
        let objects ← rows.mapM fun r => do
          let .arr [.str id,v] := r | throw "malformed audit object"
          return (id, ← Api.decObject v)
        return {objects,level := .meaning,reason := "Reconstructed Lean fixture reproduced eight audit rules across nine declarations"}}]

end LeanElab.Negative
