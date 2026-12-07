import NoemaShell.Shell
open Noema Noema.Txn NoemaShell

/-!
# Commit cost against store size (WG-6473)

Builds a store of objects shaped like the Rust semantic graph (value objects that depend on one declared type,
plus a few definitions that call the previous one) by committing batches through the real pipeline
(`Txn.commit`), and times every batch.  The measured quantity is the cost of one batch of the same size as the
store grows: flat when a commit is proportional to the batch.

`noema-profile-store [--sizes 10000,100000,200000] [--batch 1500] [--every N]`
-/

def pad (i : Nat) : String :=
  let s := toString i
  String.ofList (List.replicate (9 - s.length) '0') ++ s

def valId (i : Nat) : ObjId := "bench.g/v" ++ pad i
def defId (i : Nat) : ObjId := "bench.g/d" ++ pad i
def tyId : ObjId := "bench.g/T"

def tyObj : SemObject :=
  .type { arity := 0, ctors := [{ name := "Item", fields := [.str] }] }

/-- Object `i` of the generated store: mostly values of `bench.g/T`, every twentieth a definition calling the
previous definition. -/
def objOf (i : Nat) : ObjId × SemObject :=
  if i % 20 == 19 then
    let body : Expr :=
      if i == 19 then .fn .int [] .int (.var 0)
      else .fn .int [] .int (.prim .intAdd [.app (.ref (defId (i - 20)) []) (.var 0), .lit (.int i)])
    (defId i, .defn { params := 0, ty := .arrow .int [] .int, body })
  else
    (valId i, .value { ty := .adt tyId [], val := .con tyId 0 [.lit (.str s!"object {i}")] })

def batchOps (start n : Nat) : List Op :=
  (List.range n).map fun j => let (id, o) := objOf (start + j); .put id o

def txnOf (base : RevId) (ops : List Op) : Txn :=
  { branch := Store.mainBranch, base, ops, author := "bench", role := "agent" }

def parseSizes (s : String) : List Nat := (s.splitOn ",").filterMap String.toNat?

/-- Time opening a database: the schema check, the rows, the validation, then one query of the head. -/
def openProfile (path : String) : IO UInt32 := do
  let t0 ← IO.monoMsNow
  let db ← orFail (Store.openStore path)
  let t1 ← IO.monoMsNow
  IO.println s!"openStore: {t1 - t0} ms"
  let rows ← orFail (Store.withTx db "BEGIN" (Store.readRows db))
  let t2 ← IO.monoMsNow
  IO.println s!"readRows: {t2 - t1} ms (objects {rows.objects.length}, revisions {rows.revisions.length}, entries {rows.entries.length})"
  let tU ← IO.monoMsNow
  let bas := rows.objects.filterMap fun r => (Persist.unhexBA r.bytes).map fun b => (r, b)
  let tU2 ← IO.monoMsNow
  IO.println s!"  unhexBA: {tU2 - tU} ms ({bas.length})"
  let ds := bas.filterMap fun (r, b) => (Fast.decodeCanonicalBA b).map fun o => (r, b, o)
  let tU3 ← IO.monoMsNow
  IO.println s!"  decodeCanonicalBA: {tU3 - tU2} ms ({ds.length})"
  let hs := ds.filter fun (r, b, o) => Hash.sha256HexBA b == r.contentId && o.kind == r.kind
  let tU4 ← IO.monoMsNow
  IO.println s!"  sha256+kind: {tU4 - tU3} ms ({hs.length})"
  let tM ← IO.monoMsNow
  match Persist.mapME Persist.decObjRowE rows.objects with
  | .error _ => IO.eprintln "mapME failed"
  | .ok m =>
    let tM2 ← IO.monoMsNow
    IO.println s!"  mapME decObjRowE: {tM2 - tM} ms ({m.length})"
    match Persist.dupCheck m with
    | .ok _ => let tM3 ← IO.monoMsNow; IO.println s!"  dupCheck: {tM3 - tM2} ms"
    | .error _ => IO.eprintln "dup failed"
  let tO ← IO.monoMsNow
  match Persist.decodeObjects rows.objects with
  | .error e => IO.eprintln s!"decodeObjects failed: {repr e}"
  | .ok objs =>
    let tO2 ← IO.monoMsNow
    IO.println s!"  decodeObjects: {tO2 - tO} ms ({objs.length})"
  match Persist.decodeStore rows with
  | .error e => IO.eprintln s!"decode failed: {repr e}"; return 1
  | .ok s =>
    let t3 ← IO.monoMsNow
    IO.println s!"decodeStore: {t3 - t2} ms"
    let some h := s.head Store.mainBranch | return 1
    let some rv := s.getRev h | return 1
    let found := (rv.snapshot.get? (valId 0)).isSome
    let t4 ← IO.monoMsNow
    IO.println s!"query: {t4 - t3} ms (found {found}, head {rv.snapshot.size} objects, {s.revs.length} revisions)"
    IO.println s!"open plus query: {t4 - t0} ms"
    return 0

def run (sizes : List Nat) (batch : Nat) (stages : Bool) (dbPath : Option String := none) : IO UInt32 := do
  let top := sizes.foldl max 0
  let mut s := Api.genesisStore
  let db? ← match dbPath with
    | some p => do
      let db ← orFail (Store.openStore p)
      orFail (Store.appendCommit db Store.initial Api.genesisStore)
      pure (some db)
    | none => pure none
  let t0 ← IO.monoMsNow
  let c0 ← IO.monoMsNow
  match Txn.commit Api.verifier Api.defaultPolicy s (txnOf 1 [.put tyId tyObj]) with
  | .ok (s', _) =>
    if let some db := db? then orFail (Store.appendCommit db s s')
    s := s'
  | .error _ => IO.eprintln "type commit rejected"; return 1
  let c1 ← IO.monoMsNow
  IO.println s!"type object committed in {c1 - c0} ms"
  let mut n := 0
  let mut next := sizes
  let mut batchNo := 0
  while n < top do
    let k := min batch (top - n)
    let ops := batchOps n k
    let some h := s.head Store.mainBranch | return 1
    let a ← IO.monoMsNow
    match Txn.commit Api.verifier Api.defaultPolicy s (txnOf h ops) with
    | .ok (s', _) =>
      let b ← IO.monoMsNow
      if let some db := db? then
        orFail (Store.appendCommit db s s')
        let c ← IO.monoMsNow
        IO.println s!"  persisted in {c - b} ms"
      s := s'
      n := n + k
      batchNo := batchNo + 1
      let some r := s.getRev (s.revs.length - 1) | return 1
      IO.println s!"batch {batchNo}: {k} puts on a store of {n - k} objects: {b - a} ms (head {r.snapshot.entries.length} objects)"
      match next with
      | m :: rest => if n ≥ m then next := rest
      | [] => pure ()
    | .error e => IO.eprintln s!"batch rejected: {repr e}"; return 1
  let t1 ← IO.monoMsNow
  IO.println s!"built {n} objects in {batchNo} batches, {t1 - t0} ms"
  if stages then
    let some h := s.head Store.mainBranch | return 1
    let some rv := s.getRev h | return 1
    let base := rv.snapshot
    let ops := batchOps n batch
    let t := txnOf h ops
    let timeIO {α : Type} (name : String) (f : Unit → α) (size : α → Nat) : IO α := do
      let a ← IO.monoMsNow
      let r ← IO.lazyPure f
      let k := size r
      let b ← IO.monoMsNow
      IO.println s!"  {name}: {b - a} ms ({k})"
      pure r
    IO.println s!"stages of one {ops.length}-put commit on {base.entries.length} objects"
    let r ← timeIO "applyOps" (fun _ => applyOps base ops) (fun r => r.size)
    let _ ← timeIO "opProblems" (fun _ => Txn.opProblems base ops) (·.length)
    let _ ← timeIO "refProblems" (fun _ => Txn.refProblems r) (·.length)
    let _ ← timeIO "typeProblems" (fun _ => Txn.typeProblems r) (·.length)
    let _ ← timeIO "problems" (fun _ => Txn.problems base t) (·.length)
    let an ← timeIO "analyse" (fun _ => Txn.analyse base r t) (fun a => a.classes.length + a.affectedNew.length)
    let obs ← timeIO "obligations" (fun _ => Txn.obligations base r t an) (·.length)
    let _ ← timeIO "verify" (fun _ => Txn.verify Api.verifier r t obs) (·.length)
    let _ ← timeIO "toProgram" (fun _ => r.toProgram) (fun _ => 1)
    let _ ← timeIO "diff" (fun _ => diff base r) (fun d => d.added.length)
    let kn := Known.ofParent s.revs [h]
    let cs ← timeIO "reuseCids" (fun _ => reuseCids kn r.entries) (·.length)
    let _ ← timeIO "snapshotIdOfCids" (fun _ => Hash.snapshotIdOfCids (r.entries.map Prod.fst) cs) (fun c => c.hex.length)
    let _ ← timeIO "newRev" (fun _ => s.newRev [h] r "bench" "m" 0 []) (fun r => r.snapId.hex.length)
    let _ ← timeIO "preview" (fun _ => Txn.preview Api.verifier base t) (fun p => p.result.size)
    let _ ← timeIO "commit" (fun _ => Txn.commit Api.verifier Api.defaultPolicy s t) (fun x => match x with | .ok (s', _) => s'.revs.length | .error _ => 0)
  return 0

def main (args : List String) : IO UInt32 := do
  let mut sizes := [10000, 100000, 200000]
  let mut batch := 1500
  let mut stages := false
  let mut dbPath : Option String := none
  let mut openPath : Option String := none
  let mut rest := args
  while !rest.isEmpty do
    match rest with
    | "--sizes" :: v :: r => sizes := parseSizes v; rest := r
    | "--batch" :: v :: r => batch := v.toNat?.getD batch; rest := r
    | "--stages" :: r => stages := true; rest := r
    | "--db" :: v :: r => dbPath := some v; rest := r
    | "--open" :: v :: r => openPath := some v; rest := r
    | _ :: r => rest := r
    | [] => pure ()
  match openPath with
  | some p => openProfile p
  | none => run sizes batch stages dbPath
