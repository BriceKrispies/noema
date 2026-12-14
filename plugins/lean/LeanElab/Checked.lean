import LeanElab.Index
import LeanElab.Source
import LeanElab.Str
import LeanElab.StrBytes
import NoemaShell.Ingest

namespace LeanElab.Checked
open Lean Noema Noema.Layer1 NoemaShell

private structure Contract where
  module : Name
  digest : String
  functions : List Name
  types : List Name
  agreement : Snapshot → Except String Nat

private def Contract.path (c : Contract) := c.module.toString.replace "." "/" ++ ".lean"
private def Contract.roots (c : Contract) := c.functions ++ c.types
private def contracts : List Contract :=
  [⟨`Noema.Lib.StrBytes, linked_source_sha% "../../../Noema/Lib/StrBytes.lean",
     [``Lib.strByteLen,``Lib.strByteAt,``Lib.strSlice,``Lib.strOfBytes,``Lib.bytesZeros,``Lib.bytesLen,``Lib.bytesSet],
     [], StrBytes.agreement⟩,
   ⟨`Noema.Lib.Str, linked_source_sha% "../../../Noema/Lib/Str.lean",
     [``Lib.strLt,``Lib.strCmp], [``Lib.Cmp], Str.agreement⟩]
private def receiptId := "lean.checked.Evidence"
private def linkId := "lean.checked.ObjectLink"
private def syntaxKey (sha : String) := "lean.source.syntax:" ++ sha
private def receiptKey (sha : String) := "lean.checked.source:" ++ sha
private def Contract.covered (c : Contract) : ConstantInfo → Bool
  | .thmInfo _ => true
  | .defnInfo d => c.functions.contains d.name
  | .inductInfo d => c.types.contains d.name
  | _ => false

private def evidenceTypes : List (ObjId × SemObject) :=
  [(linkId, .type ⟨0,[⟨"Object", [.str,.str]⟩]⟩),
   (receiptId, .type ⟨0,[⟨"Agreement", [.str,.str,.int,SourceSeq.ty (.adt linkId [])]⟩]⟩)]

/-- Validate the association between this source model, its checked declarations,
and the executable definitions on every read, including after a store edit. -/
def writer : SourceWriter := fun snap _ sha => do
  let receipt ← snap.get? (receiptKey sha)
  return do
    let .value v := receipt | throw "invalid Lean agreement evidence"
    let .con _ 0 [.lit (.str mod),.lit (.str version),.lit (.int calls),links] := v.val
      | throw "malformed Lean agreement evidence"
    let some c := contracts.find? (fun c => c.module.toString == mod) | throw "unknown module in agreement evidence"
    unless version == Lean.versionString && calls > 0 do
      throw "unrecognized Lean agreement evidence"
    let some members := SourceSeq.unpack links | throw "invalid verified objects"
    let mut linked : Std.HashSet String := {}
    for member in members do
      let .con _ 0 [.lit (.str id), .lit (.str hash)] := member | throw "invalid object link"
      let some obj := snap.get? id | throw s!"missing verified object {id}"
      unless (Hash.contentIdOfBA obj).hex == hash do throw s!"verified object changed: {id}"
      linked := linked.insert id
    for id in [syntaxKey sha, "lean.elab.module:" ++ mod] ++ c.roots.map (fun n => "lean." ++ n.toString) do
      unless linked.contains id do throw s!"missing agreement link for {id}"
    let some (.value file) := snap.get? (syntaxKey sha) | throw "missing Lean syntax model"
    let some bytes := Source.write file | throw "Lean writer could not reconstruct source"
    unless Hash.sha256HexBA bytes == sha do throw "reconstructed Lean source digest differs"
    let some src := String.fromUTF8? bytes | throw "invalid Lean source encoding"
    unless Hash.sha256HexBA src.crlfToLf.toUTF8 == c.digest do throw "Lean oracle source changed"
    unless (← c.agreement snap) == calls.toNat do
      throw "stored definitions failed behavioral replay"
    return bytes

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

private def read (c : Contract) (_ : String) (bytes : ByteArray) : IO (Except String SourceElaboration) :=
  IO.FS.withTempFile fun h path => do
    h.write bytes
    h.flush
    let exe ← IO.appPath
    let r ← IO.Process.output {cmd := exe.toString, args := #["--check-lean-source",c.module.toString,path.toString]}
    if r.exitCode != 0 then return .error s!"{c.module}: {r.stderr.trimAscii} {r.stdout.trimAscii}"
    return do
      let j ← Noema.Json.parse r.stdout
      let some (.arr rows) := j.get? "objects" | throw "compiler response missing objects"
      let some (.num calls) := j.get? "calls" | throw "compiler response missing agreement count"
      let objects ← rows.mapM fun row => do
        let .arr [.str id,v] := row | throw "malformed compiler object"
        return (id, ← Api.decObject v)
      return {objects, level := .meaning, reason := s!"{c.module}: exact Lean syntax, checked kernel declarations and {calls} behavioral comparisons"}

def plugin : NoemaShell.Plugin where
  name := "lean-checked-source"
  elaborators := contracts.map fun c => {claims := (· == c.path), read := read c, writer, inputs :=
    [("Noema/Core/Num.lean", matchesText (linked_source_sha% "../../../Noema/Core/Num.lean")),
     ("Noema/Core/StrBytes.lean", matchesText (linked_source_sha% "../../../Noema/Core/StrBytes.lean")),
     ("Noema/Core/Syntax.lean", matchesText (linked_source_sha% "../../../Noema/Core/Syntax.lean")),
     ("lean-toolchain", matchesText (linked_source_sha% "../../../lean-toolchain"))]}
where
  matchesText (digest : String) (b : ByteArray) : Bool :=
    (String.fromUTF8? b).any (fun s => Hash.sha256HexBA s.crlfToLf.toUTF8 == digest)

end LeanElab.Checked
