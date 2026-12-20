import CheckTermTraversal
import Noema.Api.Codec
import Noema.Ingest.Refusals
import NoemaShell.Ingest

/-! WG-7179. Traverse the bodies the Lean frontend actually returns for
reference discovery, signature collection and string ordering. Include all
function dependencies from that same ingestion, once per distinct input.
The producer has no access to candidate edits or measurement results. -/
namespace TraversalWorkload
open Noema Noema.Ingest

private def roots : List Lean.Name :=
  [``IngestTerm.refs, ``IngestTy.refs, ``IngestDecl.refs, ``Sig.ofDecls,
   ``Noema.Ty.refs, ``Noema.Lib.strCmp]

-- A second sample includes every public, safe definition in the loaded
-- core and library modules and the frontend IR. Choose by owner, never
-- by term shape or a measured gain.
private def moduleRoots (env : Lean.Environment) : Array Lean.Name := Id.run do
  let mut names := #[]
  for mn in env.header.moduleNames, md in env.header.moduleData do
    unless mn == `Noema.Ingest.IR || (`Noema.Core).isPrefixOf mn || (`Noema.Lib).isPrefixOf mn do
      continue
    for ci in md.constants do
      let .defnInfo d := ci | continue
      if d.safety == .safe && !d.name.isInternal && !Lean.isPrivateName d.name then
        names := names.push d.name
  return names.qsort Lean.Name.quickLt

private def strings (xs : List String) : Json.J := .arr (xs.map Json.J.str)

private def blockerJson (b : Refusals.Blocker) : Json.J :=
  .obj [("capability", .str b.capability), ("count", .num b.roots.length),
    ("roots", strings b.roots), ("causes", .arr (b.causes.map fun c =>
      .obj [("name", .str c.refusal.name), ("head", .str c.refusal.head),
        ("reason", .str c.refusal.reason), ("roots", strings c.roots)]))]

set_option maxHeartbeats 20000000 in
run_meta do
  let env ← Lean.getEnv
  let selected := if (← IO.getEnv "NOEMA_TRAVERSAL_MODULES") == some "1" then
    (moduleRoots env).toList else roots
  let requested := selected.map NoemaShell.Ingest.irName
  let raw ← NoemaShell.Ingest.extractUnclosed selected
  let ir := raw.close
  let accepted := Std.HashSet.ofList (ir.decls.map (·.name))
  let acceptedRoots := requested.filter accepted.contains
  let blockers := Refusals.rank raw requested
  -- Classification is diagnostic. Check it against the independent closure
  -- result before reporting any coverage or running the measured workload.
  let blocked := Std.HashSet.ofList (blockers.flatMap (·.roots))
  for root in requested do
    if accepted.contains root == blocked.contains root then
      throwError "refusal analysis disagrees with closure on {root}"
  let mut seen : Std.HashSet String := {}
  let mut names : Array Json.J := #[]
  let mut calls : Array Json.J := #[]
  for decl in ir.decls do
    let .func name _ _ _ body := decl | continue
    let input := Api.encValue (TermTraversal.encode body)
    let key := input.render
    if seen.contains key then continue
    seen := seen.insert key
    names := names.push (.str name)
    calls := calls.push (.arr [.str (TermTraversal.target (.term body)), .arr [input]])
  let refusals := ir.unsupported.map fun u => Json.J.str u.name
  IO.println (Json.J.obj [("roots", strings requested), ("acceptedRoots", strings acceptedRoots),
    ("blockers", .arr (blockers.map blockerJson)),
    ("names", .arr names.toList), ("calls", .arr calls.toList),
    ("refusals", .arr refusals)]).render

end TraversalWorkload
