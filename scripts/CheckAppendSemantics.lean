import Noema.Ingest.AppendSemantics
import NoemaShell.Ingest

/-!
WG-7203. Check that the compiled Lean frontend and lowering still produce
the generic declaration used in the machine proof. This exercises extraction
as metaprogram code, separately from the kernel-checked evaluation theorems.
-/
open Noema Noema.Ingest Noema.Ingest.RecursiveCalls

run_meta do
  let ir ← NoemaShell.Ingest.ingest [``List.append]
  for u in ir.unsupported do
    throwError "append extraction refused {u.name} at {u.head}: {u.reason}"
  for pre in ["fixture", "nested.program"] do
    let .ok entries := translate pre ir.decls
      | throwError "append translation failed for {pre}"
    let p := (Snapshot.ofList entries).toProgram
    let t := objId pre "List"
    let entry := objId pre "List.append"
    unless p.type? t = some (listDefinition t) do
      throwError "unexpected list layout at {t}"
    unless p.def? entry = some (appendDefinition t entry) do
      throwError "unexpected polymorphic append declaration at {entry}"

#print axioms Noema.Ingest.RecursiveCalls.append_apply
#print axioms Noema.Ingest.RecursiveCalls.ev_list_append
#print axioms Noema.Ingest.RecursiveCalls.append_run
