import RustTranslate.Export
import RustTranslate.Corpus

/-! Run trusted, typed integer calls against the canonical snapshot used for emission.
The reference machine has no access to the original MIR or library stand-ins. -/
open Noema

def main (args : List String) : IO Unit := do
  let [file, plan] := args | throw (IO.userError "expected snapshot and call plan")
  let bytes ← IO.FS.readBinFile file
  let some s := Canon.decodeSnapshot bytes.data.toList | throw (IO.userError "invalid snapshot")
  unless Canon.encSnapshot s == bytes.data.toList do throw (IO.userError "noncanonical snapshot")
  IO.ofExcept (RustTranslate.Export.check s)
  let p := s.toProgram
  let rows ← IO.ofExcept (Lean.Json.parse (← IO.FS.readFile plan))
  let calls : List (String × List (String × String)) ← IO.ofExcept (Lean.fromJson? rows)
  for (id, inputs) in calls do
    let some d := p.def? id | throw (IO.userError s!"unknown definition {id}")
    let some vals := inputs.mapM (fun (t, x) => RustTranslate.parseLit t x)
      | throw (IO.userError s!"invalid argument of {id}")
    let expr := match d.ty, vals with
      | .arrow .., _ => RustTranslate.callExpr id vals
      | _, [] => Expr.ref id []
      | _, _ => RustTranslate.callExpr id vals
    let _ ← IO.ofExcept ((Check.infer p [] [] expr).mapError (fun e => reprStr e))
    let (.value (.lit l), _) := run p 100000 (.start expr)
      | throw (IO.userError s!"no scalar result for {id}")
    IO.println (RustTranslate.litStr l)
