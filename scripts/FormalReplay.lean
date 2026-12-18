import NoemaDist.DataProof
import NlSource.ProgramProof
import SyntaxLang.Repository
import Noema.Persist.HexFast
import Lean

/-! Replay only authenticated outputs of the named reader. The request is data,
never Lean source. Reconstruct the local snapshot from canonical object bytes.
The execution probe is separate from the proof check and never grants credit. -/

open Noema
open Lean (Json toJson fromJson?)

run_cmd do
  for n in [``NoemaDist.DataProof.check_sound, ``NlSource.ProgramProof.check_sound,
      ``Noema.GuardedInt.stored_call_eq, ``Noema.Canon.decodeObject_encObject] do
    let .thmInfo _ ← Lean.getConstInfo n | throwError "expected theorem {n}"
    for a in ← Lean.collectAxioms n do
      unless [``propext, ``Quot.sound, ``Classical.choice].contains a do
        throwError "unapproved axiom {a} in {n}"

private structure Request where
  path : String
  plugin : String
  source : String
  objects : List (String × String)
  outputs : List String
  exclusions : List String
  compiler : String
  tree : String
  inputs : List Int
  deriving Lean.FromJson

private def readObject (p : String × String) : Option (ObjId × SemObject) := do
  let bytes ← Persist.unhex p.2
  let obj ← Canon.decodeObject bytes
  guard (Canon.encObject obj == bytes)
  return (p.1, obj)

private def observe (s : Snapshot) (sha id : String) (inputs : List Int) : Option Json := do
  let some (.value v) := s.get? ("nl.program:" ++ sha) | none
  let rows ← (NlSource.objectsOf v).toOption
  let program := (Snapshot.ofList rows).toProgram
  let results ← inputs.mapM fun n => do
    match (run program 1024 (Ingest.callConfig id [.lit (.int n)])).1 with
    | .value (.lit (.str text)) => some (toJson ["value", text])
    | .failed msg => some (toJson ["failed", msg])
    | _ => none
  return toJson results

private def replay (r : Request) : Option Json := do
  guard (r.compiler == Lean.versionString)
  let bytes ← Persist.unhexBA r.source
  let objects ← r.objects.mapM readObject
  let snap := Snapshot.ofList objects
  guard (objects.length == snap.size)
  if r.plugin == "elaborator:noema-program" then
    let sha := Hash.sha256HexBA bytes
    let (id,lo,hi,below,above) ← NlSource.ProgramProof.check snap r.path bytes r.outputs
    let tree ← Persist.unhexBA r.tree
    let expected := SyntaxLang.Repository.objects "operator-terms" bytes tree
    guard (expected.all fun (k,v) => snap.get? k == some v)
    let some (.ok printed) := SyntaxLang.Repository.writer snap r.path sha | none
    guard (printed == bytes)
    let calls ← observe snap sha id r.inputs
    return Json.arr #[.str id, toJson lo, toJson hi, .str below, .str above, calls]
  guard (r.tree.isEmpty && r.inputs.isEmpty &&
    NoemaDist.DataProof.check snap r.path r.plugin bytes r.outputs r.exclusions)
  return .str r.plugin

def main : IO Unit := do
  let input ← IO.getStdin
  repeat
    let line ← input.getLine
    if line.isEmpty then break
    let r : Request ← IO.ofExcept (Lean.Json.parse line >>= fromJson?)
    IO.println (Json.arr #[.str r.path, (replay r).getD .null]).compress
