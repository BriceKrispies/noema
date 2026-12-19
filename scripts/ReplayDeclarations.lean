import LeanElab.DefinitionStore

/-! WG-7179. Driver for replay-lean-declarations.py. Only the caller's
trusted imports become Lean source. All request and object data are files. -/
open Lean LeanElab.DefinitionStore

private def inputFile (s : String) : MetaM System.FilePath := do
  let some dir ← IO.getEnv "NOEMA_REPLAY_DIRECTORY" | throwError "missing replay directory"
  return System.FilePath.mk dir / s

private def readData (α : Type) [FromJson α] (s : String) : MetaM α := do
  let raw ← IO.FS.readFile (← inputFile s)
  IO.ofExcept (Json.parse raw >>= fromJson?)

private def publish (name : String) (j : Json) : MetaM Unit := do
  IO.FS.writeFile (← inputFile name) j.compress

set_option maxHeartbeats 0 in
run_meta do
  let some action ← IO.getEnv "NOEMA_REPLAY_ACTION" | throwError "missing replay action"
  let env ← getEnv
  if action == "inventory" then
    let imports ← env.header.moduleNames.mapM fun n => do
      return (n.toString, (← findOLean n).toString)
    publish "imports.json" (toJson imports)
    let schemaRows := Noema.Json.J.arr (schema.map fun (id, o) => .arr [.str id, Noema.Api.encObject o])
    IO.FS.writeFile (← inputFile "schema.json") schemaRows.render
    let roots ← readData (Array String) "roots.json"
    let names ← IO.ofExcept (resolve env roots)
    let ir ← NoemaShell.Ingest.extractUnclosed (roots.toList.map fun n => names[n]!)
    let accepted := Std.HashSet.ofList (ir.close.decls.map (·.name))
    let blockers := Noema.Ingest.Refusals.rank ir roots.toList
    let blocked := Std.HashSet.ofList (blockers.flatMap (·.roots))
    for n in roots do
      if accepted.contains n == blocked.contains n then throwError "inconsistent closure for {n}"
    publish "extraction.json" (Json.mkObj [
      ("roots", toJson roots), ("acceptedRoots", toJson (roots.filter accepted.contains)),
      ("blockers", Json.arr (blockers.toArray.map fun b => Json.mkObj [
        ("capability", toJson b.capability), ("roots", toJson b.roots),
        ("causes", Json.arr (b.causes.toArray.map fun c => Json.mkObj [
          ("name", toJson c.refusal.name), ("head", toJson c.refusal.head),
          ("reason", toJson c.refusal.reason), ("roots", toJson c.roots)]))]))])
  else
    let pairs ← readData (Array (String × Array String)) "requests.json"
    let names ← IO.ofExcept (resolve env (pairs.flatMap fun (n, cs) => cs.push n))
    let reqs := pairs.map fun (n, cs) => Request.mk names[n]! (cs.map (names[·]!))
    let some pin ← IO.getEnv "NOEMA_REPLAY_PIN" | throwError "missing environment binding"
    if action == "capture" then
      publish "export.json" (toJson (← capture reqs pin))
    else if action == "replay" then
      let rows ← readData (Array (String × String)) "readback.json"
      publish "checks.json" (toJson (← replay reqs pin rows))
    else throwError "unknown replay action"
