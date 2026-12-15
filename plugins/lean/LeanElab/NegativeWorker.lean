import LeanExport.Basic
import LeanElab.Export
import LeanElab.Negative
import NoemaShell.Audit

/-! The compiler side of the audit fixture check (WG-7048): linked into the exporter `noema-lean-index` only. -/
namespace LeanElab.Negative
open Lean Noema Noema.Layer1 NoemaShell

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


end LeanElab.Negative
