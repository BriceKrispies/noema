import LeanElab.Grammar
import Noema.Persist.HexFast
import Lean

/-! Replay a compiler step from canonical object encodings and physical Git
bytes. The worker receives no paths to open and evaluates no source text. -/
open Noema
open Lean (toJson fromJson?)

run_cmd do
  let n := ``LeanElab.Grammar.replayExact_sound
  let .thmInfo _ ← Lean.getConstInfo n | throwError "expected theorem {n}"
  for a in ← Lean.collectAxioms n do
    unless [``propext, ``Quot.sound, ``Classical.choice].contains a do
      throwError "unapproved axiom {a} in {n}"

private structure Request where
  path : String
  source : String
  objects : List (String × String)
  outputs : List String
  compiler : String
  deriving Lean.FromJson

private def replay (r : Request) : Option Bool := do
  let source ← Persist.unhexBA r.source
  let rows ← r.objects.mapM fun (k, raw) => do
    return (k, ← Persist.unhexBA raw)
  return LeanElab.Grammar.replayExact r.path r.compiler source rows r.outputs

def main : IO Unit := do
  let input ← IO.getStdin
  let output ← IO.getStdout
  repeat
    let line ← input.getLine
    if line.isEmpty then break
    let r : Request ← IO.ofExcept (Lean.Json.parse line >>= fromJson?)
    output.putStrLn (toJson (r.path, (replay r).getD false)).compress
    output.flush
