import LeanElab.Regenerate

/-! A pending invalidation is a note, never evidence. Both methods are
read-only. Only the normal branch and transaction API can store the note,
and replay derives its entire content again before reporting it. -/
namespace LeanElab.RebindLedger
open Noema Noema.Ingest NoemaShell
open Noema.Json (J)

private def field (j : J) (k : String) : Except String String := do
  let some v := Repo.param? j k | throw s!"missing ledger {k}"
  return v

private def pin (snap : Snapshot) (key : String) : Except String J := do
  let some obj := snap.get? key | throw s!"missing ledger object {key}"
  return .obj [("id",.str key),("content",.str (Repo.contentHex obj))]

private def revision (r : Revision) : J :=
  .obj [("rev",.num r.id),("snapshot",.str r.snapId.hex)]

/-- Resolve the source step, checked member, call table and entry separately
on each side. The preceding rebind has checked the tables and their links in
the step-local snapshots. No particular input or execution is certified. -/
private def side (r : Revision) (root which : String) (rows : List J) : Except String J := do
  let snap := r.snapshot
  let some info := (snap.get? root).bind RootRec.ofObject | throw "missing ledger root"
  let mut entries : Std.HashMap (String × String) (String × String × String) := {}
  for sid in info.steps do
    let some step := (snap.get? sid).bind StepRec.ofObject | throw "missing ledger step"
    unless step.name == "elaborator:lean-compiler-syntax" do continue
    let proofs := step.outputs.filter (·.1.startsWith "lean.proof.checked:")
    for (key,_) in step.outputs do
      unless key.startsWith "lean.calls:" do continue
      let [(proof,_)] := proofs | throw "missing or ambiguous ledger receipt"
      let some (.value ⟨_,.con _ 0 [_,.lit (.str entry),_,_]⟩) := snap.get? key
        | throw "invalid ledger call table"
      let slot := (step.path,entry)
      if entries.contains slot then throw "ambiguous ledger entry"
      entries := entries.insert slot (sid,proof,key)
  let mut applications := #[]
  for row in rows do
    let some d := row.get? which | throw "missing ledger obligation"
    let some program := d.get? "storedProgram" | throw "missing ledger program status"
    if let .null := program then continue
    let entry ← field program "id"
    let path ← field d "path"
    let some (sid,proof,table) := entries[(path,entry)]? | throw "missing ledger entry"
    let obj ← pin snap entry
    unless (← field d "checkedMember") == proof && (← field obj "content") == (← field program "content") do
      throw "stale ledger program or receipt"
    applications := applications.push (J.obj [("module",.str (← field d "module")),
      ("name",.str (← field d "name")),("step",← pin snap sid),("proof",← pin snap proof),
      ("table",← pin snap table),("entry",obj)])
  return .obj [("revision",revision r),("root",← pin snap root),("applications",.arr applications.toList)]

private structure Ledger where
  base : Revision
  key : String
  branch : String
  obj : SemObject
  relation : J

private def deriveLedger (s : Store) (p : J) : Except String Ledger := do
  let relation ← Regenerate.rebind s p
  let some pid := (p.get? "proposal").bind J.getNat? | throw "missing ledger proposal"
  let some rev := (p.get? "rev").bind J.getNat? | throw "missing staged revision"
  let some staged := s.getRev rev | throw "missing ledger draft"
  let some head := (s.head Store.mainBranch).bind s.getRev | throw "missing ledger candidate"
  let [parent] := head.parents | throw "ambiguous ledger parent"
  let some old := s.getRev parent | throw "missing ledger parent"
  let some pending := relation.get? "invalidation" | throw "missing invalidation"
  let some (.arr rows) := pending.get? "obligations" | throw "missing obligations"
  unless Repo.param? pending "state" == some "pending" &&
      (relation.get? "promotionAuthorized" matches some (.bool false)) do throw "invalid ledger authority"
  let root ← field relation "after"
  let record := J.obj [("schema",.str "lean.pendingInvalidation.v1"),("proposal",.num pid),
    ("staged",revision staged),("before",← side old (← field relation "before") "before" rows),
    ("after",← side head root "after" rows),("relation",relation)]
  let obj := SemObject.note root record.render
  let digest := Repo.contentHex obj
  let key := "lean.invalidation:" ++ digest
  unless (head.snapshot.get? key).isNone do throw "ledger already present in candidate"
  return ⟨head,key,"invalidation/" ++ digest,obj,relation⟩

private def prepare (s : Store) (p : J) : Except String J := do
  let l ← deriveLedger s p
  unless (s.head l.branch).isNone do throw "ledger branch already exists"
  return .obj [("branch",.str l.branch),("base",.num l.base.id),
    ("ops",.arr [.obj [("put",.arr [.str l.key,Api.encObject l.obj])]])]

private def replay (s : Store) (p : J) : Except String J := do
  Api.Candidate.fields p ["proposal","rev","after","ledgerRev"]
  let some rid := (p.get? "ledgerRev").bind J.getNat? | throw "missing ledger revision"
  let some stored := s.getRev rid | throw "unknown ledger revision"
  let .obj xs := p | throw "expected ledger parameters"
  let l ← deriveLedger s (.obj (xs.filter (·.1 != "ledgerRev")))
  unless s.head l.branch == some rid && stored.parents == [l.base.id] do
    throw "stale ledger branch or parent"
  unless diffIdx l.base.snapshot stored.snapshot == ⟨[l.key],[],[]⟩ &&
      stored.snapshot.get? l.key == some l.obj do throw "pending ledger differs from replay"
  return .obj [("relation",l.relation),("ledger",.obj [("state",.str "pending"),
    ("promotionAuthorized",.bool false),("branch",.str l.branch),("rev",.num rid),
    ("snapshot",.str stored.snapId.hex),("base",.num l.base.id),("id",.str l.key),
    ("content",.str (Repo.contentHex l.obj))])]

private def method (name doc : String) (run : Store → J → Except String J) : Rpc.StoreRead :=
  (name,doc,fun sv p => (run sv.api.store p).mapError fun msg => (Api.eRejected,msg,.null))

def methods : List Rpc.StoreRead := [
  method "lean.prepareInvalidation" "Derive a pending ledger transaction for proposal, rev and after. Write only on a new branch." prepare,
  method "lean.replayInvalidation" "Recompute and check a pending ledger for proposal, rev, after and ledgerRev. Grants no authority." replay]

end LeanElab.RebindLedger
