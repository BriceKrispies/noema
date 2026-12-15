import LeanExport.Basic
import LeanElab.Export
import LeanElab.Checked
import NoemaShell.Ingest

/-! The compiler side of the checked Lean sources (WG-7048): linked into the exporter `noema-lean-index` only. -/
namespace LeanElab.Checked
open Lean Noema Noema.Layer1 NoemaShell

private def lower (c : Contract) (env : Environment) : IO (List (ObjId × SemObject)) := do
  let roots := c.roots
  let ctx : Core.Context := {fileName := c.path, fileMap := FileMap.ofString ""}
  let (found, _) ← ((NoemaShell.Ingest.ingest roots).run').toIO ctx {env}
  let tree := found.pruneTo (roots.map NoemaShell.Ingest.irName)
  if let u :: _ := tree.unsupported then throw (IO.userError s!"{u.name}: {u.head}: {u.reason}")
  match Noema.Ingest.translate "lean" tree.decls with
  | .error ds => throw (IO.userError ("kernel translation: " ++ String.intercalate ", " (ds.map fun d => d.decl ++ ": " ++ d.msg)))
  | .ok objs => return objs

private def kernelCheck (c : Contract) (env : Environment) (data : ModuleData) : IO Unit := do
  for n in c.functions do
    let some (.defnInfo dv) := env.find? n | throw (IO.userError s!"missing executable definition {n}")
    unless dv.safety == .safe do throw (IO.userError s!"unsafe executable {n}")
  let ctx : Core.Context := { fileName := c.path, fileMap := FileMap.ofString "" }
  for ci in data.constants do
    if let .thmInfo _ := ci then
      let (axioms,_) ← (collectAxioms ci.name : CoreM (Array Name)).toIO ctx {env}
      for ax in axioms do
        unless [``propext,``Classical.choice,``Quot.sound].contains ax do
          throw (IO.userError s!"{ci.name}: proof depends on {ax}")

/-- The worker imports the locally built package. The target contributes only
Git blob data. It cannot supply plugins, initializers, tactics or commands to execute. -/
def worker (moduleName : String) (source : System.FilePath) : IO UInt32 := do
  let some c := contracts.find? (fun c => c.module.toString == moduleName) | throw (IO.userError "unknown module")
  let bytes ← IO.FS.readBinFile source
  let some text := String.fromUTF8? bytes | throw (IO.userError "invalid Lean UTF-8")
  unless Hash.sha256HexBA text.crlfToLf.toUTF8 == c.digest do
    throw (IO.userError "Git source differs from the source of the linked Lean oracle")
  let some lib := (← IO.appPath).parent.bind (·.parent) | throw (IO.userError "missing distribution directory")
  initSearchPath (← findSysroot) [lib / "lib" / "lean"]
  unsafe enableInitializersExecution
  let env ← importModules #[{module := `Lean}, {module := c.module}] {} (loadExts := true)
  let some data := (env.getModuleIdx? c.module).bind (fun idx => env.header.moduleData[idx.toNat]?)
    | throw (IO.userError "missing compiled module")
  let file ← Source.read env c.module text c.covered
  let some output := Source.write file | throw (IO.userError "invalid syntax model")
  unless output == bytes do
    let pos := (List.range (min bytes.size output.size)).find? (fun i => bytes[i]! != output[i]!)
    throw (IO.userError s!"syntax writer differs from Git blob at byte {pos.getD (min bytes.size output.size)} (Git {bytes.size}, writer {output.size})")
  let some written := String.fromUTF8? output | throw (IO.userError "invalid writer encoding")
  unless (← Source.read env c.module written c.covered) == file do throw (IO.userError "written source changed syntax model")
  let sha := Hash.sha256HexBA bytes
  kernelCheck c env data
  let indexed ← moduleObjects env c.module data
  let defs ← lower c env
  let snap := Snapshot.ofList defs
  if let .error _ := Check.checkSnapshot snap then throw (IO.userError "kernel rejected translated definitions")
  let checks ← IO.ofExcept (c.agreement snap)
  let objects := indexed ++ defs ++ Source.types ++ evidenceTypes ++ [(syntaxKey sha, SemObject.value file)]
  let members := objects.toArray.map fun (id,o) =>
    DataVal.con linkId 0 [strD id,strD (Hash.contentIdOfBA o).hex]
  let receipt := SemObject.value ⟨.adt receiptId [], .con receiptId 0
    [strD moduleName,strD Lean.versionString,natD checks,SourceSeq.pack members]⟩
  let all := objects ++ [(receiptKey sha, receipt)]
  let rows := all.map fun (id,o) => Noema.Json.J.arr [.str id,Api.encObject o]
  IO.println (Noema.Json.J.obj [("objects",.arr rows),("calls",.num checks)]).render
  return 0


end LeanElab.Checked
