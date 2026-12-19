import CheckTermTraversal
import Noema.Api.Codec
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

set_option maxHeartbeats 2500000 in
run_meta do
  let ir ← NoemaShell.Ingest.ingest roots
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
  IO.println (Json.J.obj [("names", .arr names.toList), ("calls", .arr calls.toList),
    ("refusals", .arr refusals)]).render

end TraversalWorkload
