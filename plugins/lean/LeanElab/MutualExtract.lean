import LeanElab.MutualGroup
import NoemaShell.Ingest
import Noema.Core.Check

/-!
WG-7202. Keep the compiler observation, frontend closure and translated
snapshot together. This checks the shape of the extracted program. It makes
no claim about evaluation or agreement with the source equations.
-/
namespace LeanElab.MutualGroup
open Lean Noema Noema.Ingest
open NoemaShell.Ingest (ingest irName)

private def checkMembers (pre : String) (rows : List Member) (ds : List IngestDecl)
    (snap : Snapshot) : Except String Unit := do
  let sg := Sig.ofDecls ds
  for row in rows do
    let name := irName row.original.name
    let id := objId pre name
    let some d := ds.find? (·.name == name) | throw s!"missing mutual declaration {name}"
    let .func .. := d | throw s!"expected a function at {name}"
    let some (.defn fn) := snap.get? id | throw s!"missing mutual definition {id}"
    unless decide ((d.toObject pre sg).toOption = some (id, .defn fn)) do
      throw s!"changed lowering for {name}"
    -- The frontend expands matchers into constructor order. Compare the
    -- multiplicity at each destination independently of alternative order.
    let source := row.calls.map (irName ·.2)
    let refs := d.refs
    let stored := fn.body.refs
    for target in rows do
      let dest := irName target.original.name
      unless source.count dest == refs.count dest && source.count dest == stored.count (objId pre dest) do
        throw s!"changed recursive references from {name} to {dest}"

/-- Extract the whole live dependency closure from one original. A failed
observation, unsupported dependency or incomplete group fails the request. -/
def extract (root : Name) (pre : String) : MetaM (List (ObjId × SemObject)) := do
  let rows ← match observe (← getEnv) root with
    | .ok rows => pure rows
    | .error why => throwError "mutual observation for {root}: {why}"
  let ir ← ingest [root]
  if let u :: _ := ir.unsupported then
    throwError "mutual ingestion for {root}: {u.name} ({u.head}): {u.reason}"
  if let .error why := replay (← getEnv) root rows then
    throwError "mutual replay for {root}: {why}"
  -- translate and Snapshot.ofList both replace duplicate keys. Check the
  -- incoming IDs first, including any overlap with linked runtime helpers.
  let ids := ir.decls.map fun d => objId pre d.name
  unless decide ids.Nodup do throwError "duplicate declaration in closure of {root}"
  let objects ← match translate pre ir.decls with
    | .ok objects => pure objects
    | .error (diag :: _) => throwError "mutual translation of {diag.decl}: {diag.msg}"
    | .error [] => throwError "mutual translation failed for {root}"
  let entries := objects.filter fun (id, _) => ids.contains id
  unless entries.length == ids.length && objects.length == ids.length + (StrBytes.link entries).length &&
      decide (objects.map Prod.fst).Nodup do throwError "missing or colliding object in closure of {root}"
  let snap := Snapshot.ofList objects
  if let .error issues := Check.checkSnapshot snap then
    throwError "ill-typed mutual closure for {root}: {reprStr issues.head?}"
  if let issue :: _ := Check.wfSnapshot snap then
    throwError "malformed mutual closure for {root}: {reprStr issue}"
  if let .error why := checkMembers pre rows ir.decls snap then
    throwError "mutual extraction for {root}: {why}"
  return objects

end LeanElab.MutualGroup
