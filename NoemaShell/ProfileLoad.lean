import NoemaShell.Shell
open Noema Noema.Persist Noema.Canon Noema.Hash NoemaShell

def timeIt {α : Type} (name : String) (f : Unit → IO α) : IO α := do
  let t0 ← IO.monoMsNow
  let r ← f ()
  let t1 ← IO.monoMsNow
  IO.println s!"{name}: {t1 - t0} ms"
  pure r

def main (args : List String) : IO UInt32 := do
  let db ← Sqlite.openDb args[0]!
  let rows ← timeIt "readRows" fun _ => do
    match ← (Store.withTx db "BEGIN" (Store.readRows db)).run with
    | .ok r => pure r
    | .error e => throw (IO.userError e.describe)
  IO.println s!"objects {rows.objects.length} revisions {rows.revisions.length} entries {rows.entries.length}"
  let cands ← timeIt "unhexCandidate" fun _ => do
    let mut out := #[]
    for r in rows.objects do
      match unhexCandidate r.bytes with
      | some b => out := out.push b
      | none => pure ()
    pure out
  let _ ← timeIt "hexStrBA (verify)" fun _ => do
    let mut n := 0
    for b in cands do n := n + (hexStrBA b).length
    pure n
  let _ ← timeIt "decDataValAt (no type)" fun _ => do
    let mut n := 0
    for b in cands do
      -- value objects start with tag 14 and a type; try offsets 2..40 until it decodes
      let mut ok := false
      for off in [1:40] do
        if !ok then
          match Fast.decDataValAt b off with
          | some (_, e) => if e == b.size then ok := true; n := n + 1
          | none => pure ()
    pure n
  let objs ← timeIt "decValueCandidate" fun _ => do
    let mut out := #[]
    for b in cands do
      match Fast.decValueCandidate b with
      | some o => out := out.push (o, b)
      | none => pure ()
    pure out
  IO.println s!"decoded {objs.size} of {cands.size}"
  let mut nodes := 0
  let mut bytes := 0
  for (o, b) in objs do
    bytes := bytes + b.size
    match o with
    | .value d => nodes := nodes + d.val.size
    | _ => pure ()
  IO.println s!"nodes {nodes} bytes {bytes}"
  let tbs ← timeIt "DataVal.table" fun _ => do
    let mut out := #[]
    for (o, _) in objs do
      match o with
      | .value d => out := out.push (Fast.collectF d.val [])
      | _ => pure ()
    pure out
  IO.println s!"tables {tbs.size}, max {tbs.foldl (fun m t => max m t.length) 0}, total {tbs.foldl (fun m t => m + t.length) 0}"
  let _ ← timeIt "encDBA only (given table)" fun _ => do
    let mut n := 0
    let mut k := 0
    for (o, _) in objs do
      match o with
      | .value d =>
        n := n + (Fast.encDBA tbs[k]! d.val ByteArray.empty).size
        k := k + 1
      | _ => pure ()
    pure n
  let encs ← timeIt "encObjectBA" fun _ => do
    let mut out := #[]
    for (o, _) in objs do out := out.push (Fast.encObjectBA o)
    pure out
  let _ ← timeIt "compare" fun _ => do
    let mut n := 0
    for i in [0:objs.size] do
      if encs[i]! == objs[i]!.2 then n := n + 1
    pure n
  let _ ← timeIt "sha256HexBA" fun _ => do
    let mut n := 0
    for e in encs do n := n + (sha256HexBA e).length
    pure n
  let _ ← timeIt "decObjRowEFast all" fun _ => do
    let mut n := 0
    for r in rows.objects do
      match decObjRowEFast r with
      | .ok _ => n := n + 1
      | .error _ => pure ()
    pure n
  let _ ← timeIt "decodeStore (whole)" fun _ => do
    match decodeStore rows with
    | .ok s => pure s.revs.length
    | .error e => throw (IO.userError (repr e).pretty)
  pure 0
