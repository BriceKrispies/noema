import NoemaShell.Shell
open Noema Noema.Persist Noema.Canon Noema.Hash NoemaShell

def timeIt {α : Type} (name : String) (f : Unit → IO α) : IO α := do
  let t0 ← IO.monoMsNow
  let r ← f ()
  let t1 ← IO.monoMsNow
  IO.println s!"{name}: {t1 - t0} ms"
  pure r

/-- Time the stages of a commit of `k` new objects (copies of existing ones under new ids) on the head. -/
def main (args : List String) : IO UInt32 := do
  let db ← Sqlite.openDb args[0]!
  let k := (args[1]!).toNat!
  let s ← timeIt "load" fun _ => do
    match ← (Store.loadStore db).run with
    | .ok s => pure s
    | .error e => throw (IO.userError e.describe)
  let some rv := s.getRev (s.revs.length - 1) | return 1
  let base := rv.snapshot
  IO.println s!"revisions {s.revs.length}, head entries {base.entries.length}"
  let src := base.entries.take k
  let ops : List Op := src.map fun (id, o) => .put (id ++ "~new") o
  let t : Txn := { branch := "main", base := rv.id, ops := ops, author := "a", role := "r" }
  let r ← timeIt "applyOps" fun _ => do pure (applyOps base ops)
  let _ ← timeIt "force applyOps" fun _ => pure r.entries.length
  let _ ← timeIt "WF decide" fun _ => pure (decide r.WF)
  let _ ← timeIt "opProblems" fun _ => pure (Txn.opProblems base ops).length
  let _ ← timeIt "refProblems" fun _ => pure (Txn.refProblems r).length
  let _ ← timeIt "typeProblems (checkSnapshot)" fun _ => pure (Txn.typeProblems r).length
  let _ ← timeIt "classes" fun _ => pure (t.touched.map fun id => (id, Txn.classify (base.get? id) (r.get? id))).length
  let _ ← timeIt "hostOps result" fun _ => pure (Txn.hostOpsOf r).length
  let _ ← timeIt "hostOps base" fun _ => pure (Txn.hostOpsOf base).length
  let _ ← timeIt "affected old" fun _ => pure (base.affected (ops.map Op.target)).length
  let _ ← timeIt "affected new" fun _ => pure (r.affected (ops.map Op.target)).length
  let cls ← timeIt "cls" fun _ => do pure (t.touched.map fun id => (id, Txn.classify (base.get? id) (r.get? id)))
  let changed ← timeIt "changed" fun _ => do pure ((cls.filter fun c => c.2 != .structural).map (·.1))
  IO.println s!"touched {t.touched.length} cls {cls.length} changed {changed.length}"
  let _ ← timeIt "affOld(changed)" fun _ => do pure (base.affected changed).length
  let _ ← timeIt "affNew(changed)" fun _ => do pure (r.affected changed).length
  let _ ← timeIt "newHost" fun _ => do pure ((Txn.hostOpsOf r).filter fun op => !(Txn.hostOpsOf base).contains op).length
  let _ ← timeIt "analyse (first)" fun _ => do pure (Txn.analyse base r t).classes.length
  let _ ← timeIt "analyse affectedOld only" fun _ => do pure (Txn.analyse base r t).affectedOld.length
  let _ ← timeIt "analyse affectedNew only" fun _ => do pure (Txn.analyse base r t).affectedNew.length
  let _ ← timeIt "analyse newHostOps only" fun _ => do pure (Txn.analyse base r t).newHostOps.length
  let an ← timeIt "analyse" fun _ => do pure (Txn.analyse base r t)
  let _ ← timeIt "force analysis" fun _ => pure (an.classes.length + an.affectedOld.length + an.affectedNew.length)
  let obs ← timeIt "obligations" fun _ => pure (Txn.obligations base r t an)
  let _ ← timeIt "force obligations" fun _ => pure obs.length
  let _ ← timeIt "diff" fun _ => pure ((diff base r).added.length + (diff base r).changed.length)
  let kn := Known.ofParent s.revs [rv.id]
  let cs ← timeIt "reuseCids" fun _ => do pure (reuseCids kn r.entries)
  let _ ← timeIt "cids force" fun _ => do pure (cs.map fun c => c.hex.length).length
  let _ ← timeIt "snapshotIdOfCids" fun _ => do pure (Hash.snapshotIdOfCids (r.entries.map Prod.fst) cs).hex.length
  let _ ← timeIt "new objects: encObjectBA" fun _ => do pure (ops.foldl (fun n op => match op with | .put _ o => n + (Fast.encObjectBA o).size | _ => n) 0)
  let _ ← timeIt "newRev" fun _ => do
    let rv' := s.newRev [rv.id] r "a" "m" 1 []
    pure rv'.cids.length
  let (s', _) := s.commitRev "main" [rv.id] r "a" "m" 1 []
  let d ← timeIt "rowsForCommit (objects)" fun _ => do pure (rowsForCommit s s').objects.length
  let d2 ← timeIt "rowsForCommit (entries)" fun _ => do pure (rowsForCommit s s').entries.length
  IO.println s!"object rows {d}, entry rows {d2}"
  let _ ← timeIt "appendCommit" fun _ => do
    match ← (Store.appendCommit db s s').run with
    | .ok _ => pure 0
    | .error e => throw (IO.userError e.describe)
  pure 0
