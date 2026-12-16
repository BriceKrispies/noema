import Noema.Lang.Gate
import Noema.Lib.Stdlib
import NoemaShell.Repo
import Noema.Layer1.SourceSeq
import Noema.Layer1.Model

/-! Keep an incomplete native program separate from a closed executable.
An external store is never synthesized. Record the exact interface, open
dependencies, authored gate links and local diagnostics that can be recovered
without it. A gate on a free symbol is never certified as passing. -/
namespace NlSource.Analysis
open Noema Noema.Lang Noema.Layer1
open Noema.Json (J)

private def rowId := "nl.analysis.Fact"
private def reportId := "nl.analysis.Report"
def key (sha : String) := "nl.analysis:" ++ sha

private def variants : List (String × List String) :=
  [("Signature",["definition","parameters","type"]), ("External",["id"]),
   ("SpecReference",["token","id"]), ("Link",["subject","relation","target"]),
   ("Gate",["definition","test","acceptance","claim","status"]),
   ("Problem",["diagnostic"]), ("ReachableHole",["root","definition","reason"]),
   ("Decision",["claim","status"]), ("Refusal",["reason"])]

def types : List (ObjId × SemObject) :=
  [(rowId, .type ⟨0,variants.map fun (k,fs) => ⟨k,List.replicate fs.length .str⟩⟩),
   (reportId, .type ⟨0,[⟨"Report",[.str,.str,.str,.bool,SourceSeq.ty (.adt rowId []),
      SourceSeq.ty .bytes]⟩]⟩)]

structure Report where
  facts : Array (Nat × List String) := #[]
  objects : Array (ObjId × SemObject) := #[]
  reason : String := ""
  complete : Bool := false

def Report.value (r : Report) (sha : String) : SemObject :=
  let rows := r.facts.map fun (k,fields) => DataVal.con rowId k (fields.map strD)
  let objects := r.objects.map fun (id,obj) =>
    bytesD (Fast.encodeDataBA (.con "Object" 0 [strD id,bytesD (Fast.encObjectBA obj)]))
  .value ⟨.adt reportId [],.con reportId 0 [strD sha,strD (Hash.snapshotId Noema.Stdlib.snapshot).hex,
    strD r.reason,.lit (.bool r.complete),SourceSeq.pack rows,SourceSeq.pack objects]⟩

def Report.json (r : Report) : J :=
  let facts := r.facts.toList.map fun (k,fields) =>
    let (kind,names) := variants.getD k ("",[])
    J.obj (("kind",J.str kind) :: (names.zip (fields.map J.str)))
  .obj [("complete",.bool r.complete),("reason",.str r.reason),("facts",.arr facts),
    ("objects",.arr (r.objects.toList.map fun (id,obj) => .arr [.str id,Api.encObject obj]))]

private partial def specTokens : Term → List String
  | .app _ "$s" [.str _ tok] => [tok]
  | .app _ _ xs | .list _ xs => xs.flatMap specTokens
  | _ => []

/-- Resolve module-relative names and decode declared types using the
language's actual binder and signature readers. Even the constructor
order of a missing algebraic type must remain unknown. -/
private def interface (src : String) : Except String (Report × List String) := do
  let clauses ← (parseSurface src).mapError Err.render
  let mut env : Env := {}
  let mut facts := #[]
  let mut needed := []
  let mut declared := []
  let mut specs : Std.HashSet String := {}
  for c in clauses do
    for tok in specTokens c do
      unless specs.contains tok do
        facts := facts.push (2,[tok,specNoteId tok])
        specs := specs.insert tok
        needed := specNoteId tok :: needed
    match c with
    | .app _ "$module" [.atom _ home] => env := {env with home}
    | .app _ "$def" [d] =>
      let some (head,sig) := d.op2? "::" | throw "invalid signature"
      let (id,ps) ← (headOf env head).mapError Err.render
      if declared.contains id then throw s!"duplicate definition {id}"
      declared := id :: declared
      let ty : Ty ← (decodeAs env ps sig).mapError Err.render
      needed := ty.refs ++ needed
      facts := facts.push (0,[id,toString ps.length,(Api.encTy ty).render])
    | .app _ "$type" [d] =>
      let some (head,rhs) := d.op2? "::" | throw "invalid type declaration"
      let (id,ty,_) ← (elabType {env} head rhs).mapError Err.render
      declared := id :: declared
      needed := (SemObject.type ty).deps ++ needed
    | .app _ "$note" [d] =>
      let some (target,schema) := d.op2? "::" | throw "invalid link note"
      let id ← (noteTarget env target).mapError Err.render
      let (kind,ids,_) ← (noteSchema env schema).mapError Err.render
      for other in ids do facts := facts.push (3,[id,kind,other])
    | _ => pure ()
  let missing := needed.filter fun dep =>
    !declared.contains dep && (Noema.Stdlib.snapshot.get? dep).isNone
  return (⟨facts,#[],"",false⟩,missing)

/-- Decide only literal propositions. No user definition, foreign function,
host capability, script, or user-supplied proof checker can run here. -/
private def decision (s : Snapshot) (id : String) (e : EvidenceDecl) : Option String := do
  let some (.prop p) := s.get? e.prop | none
  let .holds (.lit (.bool _)) := p.stmt | none
  let .decide _ := e.evidence | none
  let (status,_) := Optimize.checkEvidenceCert s.toProgram p.stmt e.evidence
  let t : Txn := {
    branch := Store.mainBranch,base := 0,author := "native-ingest",role := "agent",
    ops := [.put e.prop (.prop p),.put id (.evidence e)], requiredProps := [e.prop]}
  let pv := Txn.preview Api.verifier Snapshot.empty t
  match Txn.firstFailure (Txn.gates Api.defaultPolicy [] t Snapshot.empty pv) with
  | some (.disproven keys) =>
    guard (status == .disproven && keys.contains e.prop)
  | none => guard (status == .proven)
  | _ => none
  return status.name

private def external (r : Report) (deps : List String) : Report :=
  let missing := (deps.toArray.qsort (· < ·)).toList.eraseDups
  {r with facts := r.facts ++ (missing.map (fun dep => (1,[dep]))).toArray}

def analyse (bytes : ByteArray) : Except String Report := do
  let some src := String.fromUTF8? bytes | throw "expected UTF-8"
  let lib := Noema.Stdlib.snapshot
  let (initial,needs) ← interface src
  let mut report := initial
  let strict := elabFile {store := some lib} src
  if let .error err := strict then
    report := {report with facts := report.facts.push (5,[err.render])}
  -- A store-free reading can expose authored claims and gate relationships.
  -- It never discharges a dependency or changes a failed strict reading.
  let localProg : Except Lang.Err Lang.Prog := match strict with | .ok p => .ok p | .error _ => elabFile {} src
  let .ok p := localProg | do
    let .error err := localProg | throw "unexpected elaboration result"
    unless !needs.isEmpty && report.facts.any (·.1 == 0) &&
        (err.msg.startsWith "lang.unknown_type:" || err.msg.contains "cannot be resolved") do
      throw err.render
    return external {report with
      facts := report.facts.push (5,[err.render]),
      reason := s!"Open native signatures and authored links. Missing type declarations: {err.render}"} needs
  let mut snap := lib
  let mut defs := []
  let mut basic := true
  for (id,obj) in p.objs do
    if (snap.get? id).isSome then throw s!"duplicate or shadowed native object {id}"
    match obj with
    | .defn _ => defs := id :: defs
    | .type _ | .value _ | .note .. => pure ()
    | .prop _ | .evidence _ => basic := false
    | _ => throw s!"{id}: needs a project transaction"
    snap := ⟨snap.map.insert id obj⟩
  if defs.isEmpty then throw "no native definitions"
  let missing := needs ++ (p.objs.toList.flatMap fun (_,obj) =>
    obj.deps.filter fun dep => (snap.get? dep).isNone)
  let errors := Check.checkEntries snap.toProgram p.objs.toList
  let mut facts := report.facts
  for (id,err) in errors do facts := facts.push (5,[s!"{id}: {reprStr err}"])
  if missing.isEmpty && !errors.isEmpty then throw "native kernel rejected definition"
  let gates := requiredPropsOf snap defs
  let audit ← auditStore snap
  let actual := (gates.rows.map fun r => (r.def_,r.ac,r.status)).eraseDups
  let audited := audit.rows.filter (fun (d,_,_) => defs.contains d)
  let unchecked := audit.unverified.filter (fun (d,_) => defs.contains d)
  unless actual.all audited.contains && audited.all actual.contains &&
      gates.unverified.all unchecked.contains && unchecked.all gates.unverified.contains do
    throw "native gate audit disagrees with required properties"
  for row in gates.rows do
    facts := facts.push (4,[row.def_,row.test,row.ac,row.claim,row.status])
  for reason in gates.problems do facts := facts.push (5,[reason])
  for (id,obj) in p.objs do
    if let .evidence ev := obj then
      if let some result := decision snap id ev then facts := facts.push (7,[ev.prop,result])
  let mut blocked := false
  for root in defs do
    for (id,msgs) in reachableHoles snap [root] do
      for msg in msgs do
        if msg.startsWith "hole:" || msg.startsWith "refused:" then
          facts := facts.push (6,[root,id,msg])
          blocked := true
  let closed := strict.isOk && missing.isEmpty && errors.isEmpty
  let complete := closed && basic && blocked && gates.required.isEmpty && gates.problems.isEmpty
  let reason := if complete then "Kernel-checked native definitions. Emission refused by reachable holes or refusals"
    else if !closed then "Open native program. Unresolved external requirements prevent a closed gate result"
    else "Native declarations and gate audit recorded. Project transaction still required"
  if complete then facts := facts.push (8,[reason])
  return external {facts,objects := p.objs,reason,complete} missing

end NlSource.Analysis
