import Noema.Api.Codec
import LeanElab.QuoteProgram

/-! Reify a persisted program without treating any object data as Lean source. -/
private def readRows (key : String) : Lean.Elab.Term.TermElabM Lean.Expr := do
  let some path ← IO.getEnv key | throwError "missing readback {key}"
  let .ok (.arr rows) := Noema.Json.parse (← IO.FS.readFile path)
    | throwError "invalid readback"
  let mut es := #[]
  for row in rows do
    let .arr [.str key, raw] := row | throwError "invalid entry"
    let .ok obj := Noema.Api.decObject raw | throwError "invalid object"
    es := es.push (key, obj)
  unless decide (es.toList.map Prod.fst).Nodup do throwError "duplicate object key"
  LeanElab.quoteProgram es.toList

elab "readback%" : term => readRows "NOEMA_MUTUAL_ROWS"
elab "originalReadback%" : term => readRows "NOEMA_ORIGINAL_ROWS"
