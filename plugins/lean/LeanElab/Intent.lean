import LeanElab.Proposal
import Noema.Api.Candidate

/-! Layer-three edits only. The original compiler records describe the parent.
No writer, proof or executable agreement is asserted for the candidate. -/
namespace LeanElab.Intent
open Noema Noema.Ingest NoemaShell
open Noema.Json (J)

private def kernel (path mn : String) : Bool :=
  let p := "/" ++ path.toLower
  let m := "." ++ mn.toLower ++ "."
  p.contains "/noema/core/" || p.endsWith "/noema/graph/object.lean" ||
    m.contains ".noema.core." || m.endsWith ".noema.graph.object."

/-- A content-derived program key must not also designate another file in
this root, even if two files share the same normalized source hash. -/
private def uniqueOwner (snap : Snapshot) (i : Api.Candidate.Intent) (path : String) :
    Except String Unit := do
  let some r := (snap.get? i.root).bind RootRec.ofObject | throw "unknown ingest root"
  unless snap.get? (headId r.repo r.path) == some (headValue i.root) do
    throw "stale ingest root"
  let mut found := false
  for id in r.steps do
    let some step := (snap.get? id).bind StepRec.ofObject | throw "missing ingest step"
    for (k,h) in step.outputs do
      unless k == i.target do continue
      unless !found && step.name == "elaborator:lean-compiler-syntax" && step.path == path &&
          h == i.targetContent do throw "ambiguous or stale target identity"
      found := true
  unless found do throw "target outside root"

/-- Both the original compiler's Nat signature and the stored kernel tree
must match. Int alone cannot distinguish a Nat from an Int after lowering. -/
private def construct (snap : Snapshot) (i : Api.Candidate.Intent) (d : DefDecl) :
    Except String (Expr × J) := do
  let r := i.rule
  Api.Candidate.fields r ["kind","path","name","sourceSha256","impactSha256","from","to"]
  unless Repo.param? r "kind" == some "replaceNatAddend" do throw "unsupported typed rule"
  let some path := Repo.param? r "path" | throw "missing path"
  let some name := Repo.param? r "name" | throw "missing declaration name"
  let some sha := Repo.param? r "sourceSha256" | throw "missing source identity"
  let some old := (r.get? "from").bind J.getNat? | throw "expected a natural addend"
  let some new := (r.get? "to").bind J.getNat? | throw "expected a natural addend"
  if kernel path name then throw "kernel edits require separate owner approval"
  uniqueOwner snap i path
  let (mn,decl,row,impact) ← Proposal.checkedTarget snap i.root path name sha
  if kernel path mn then throw "kernel edits require separate owner approval"
  unless Repo.param? r "impactSha256" == some impact do throw "stale impact identity"
  unless Repo.param? row "id" == some i.target && Repo.param? row "agreement" == some "kernelDefEq" &&
      Repo.param? row "returns" == some "Nat" && (row.get? "domains" matches some (.arr [.str "Nat"])) do
    throw "expected the selected checked Nat to Nat definition"
  let ⟨0,.arrow .int [] .int,.fn .int [] .int (.prim .intAdd [.var 0,.lit (.int n)])⟩ := d
    | throw "expected a direct addition of the argument and a literal"
  unless n == Int.ofNat old do throw "stale addend"
  return (.fn .int [] .int (.prim .intAdd [.var 0,.lit (.int new)]),
    .obj [("module",.str mn),("declaration",decl),("impactSha256",.str impact)])

def rule : Api.Candidate.Rule where
  name := "lean.stageEdit"
  summary := "Preview or stage a typed edit on a fresh candidate/ branch. Requires mode, base, snapshot, root, rootContent, target, targetContent, branch, intent, authorizedChanges=[target] and rule {kind:replaceNatAddend,path,name,sourceSha256,impactSha256,from,to}. Never promotes."
  construct

end LeanElab.Intent
