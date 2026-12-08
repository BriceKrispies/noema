import NoemaShell.Shell
import RustMir.Blob
import Noema.Layer1.Bundle
import Noema.Layer1.Ingest
import RustGraph.Items
import RustGraph.Index
import RustGraph.Link
import RustGraph.Layer2
import RustGraph.Query
import Noema.Query.Link
/-!
# `noema-rust-graph` (WG-6446)

```
noema-rust-graph check  FILE.nmrx...
noema-rust-graph build  --db DB --bundle FILE.nsyb --kinds KINDS.tsv [--repo NAME] [--commit REV] [--batch N] FILE.nmrx...
noema-rust-graph verify --db DB --blobs DIR [--deep]
noema-rust-graph conform --db DB
noema-rust-graph print  --db DB --base DIR [--repo NAME] [--out DIR]
noema-rust-graph stats  --db DB
noema-rust-graph query  --db DB (callers|callees|users|impls|fields|ctors|vtable|link|synlink|synimpls) NAME
noema-rust-graph diff   --db DB --other DB2
```
See `docs/design/rust-graph.md`.  Everything that decides what is stored is pure (`RustGraph.*`); this file moves bytes.
-/
open Noema Noema.Json Noema.Api NoemaShell RustGraph

namespace RustGraphMain

def firstDiff (a b : ByteArray) : Nat :=
  (List.range (min a.size b.size)).find? (fun i => a[i]? != b[i]?) |>.getD (min a.size b.size)

def req (id : Nat) (method : String) (params : J) : String :=
  (J.obj [("jsonrpc", .str "2.0"), ("id", .num id), ("method", .str method), ("params", params)]).render

def resultOf (resp : String) : J :=
  match parse resp with
  | .ok j => (j.get? "result").getD j
  | .error _ => .null

def errorOf (resp : String) : Option String :=
  match parse resp with
  | .ok j => (j.get? "error").map (·.render)
  | .error e => some s!"unparsed response: {e}"

def cut (s : String) (n : Nat) : String := String.ofList (s.toList.take n)

def call (h : Rpc.Hooks) (st : Server) (id : Nat) (method : String) (params : J) : IO (Server × Except String J) := do
  let (st', resp) ← Rpc.step h st (req id method params)
  match errorOf resp with
  | some e => return (st', .error s!"{method}: {cut e 600}")
  | none => return (st', .ok (resultOf resp))

def storeCounts (db : Sqlite.Db) : IO (Nat × Nat) := do
  let q (s : String) : IO Nat := do
    let rows ← orFail (Store.sql db s)
    pure ((rows[0]?.bind (·[0]?)).bind (·.bind String.toNat?) |>.getD 0)
  return (← q "SELECT COUNT(*) FROM objects", ← q "SELECT COALESCE(SUM(LENGTH(bytes)), 0) FROM objects")

def fileSize (p : String) : IO Nat := do
  try pure (← System.FilePath.metadata p).byteSize.toNat catch _ => pure 0

structure Cfg where
  db : String := ""
  other : String := ""
  blobs : String := ""
  bundle : String := ""
  kinds : String := ""
  repo : String := "nyn-compiler"
  commit : String := ""
  base : String := ""
  out : String := ""
  batch : Nat := 1500
  deep : Bool := false
  dry : Bool := false
  listing : String := ""
  message : String := "WG-6446: Rust semantic graph"
  rest : List String := []

def parseArgs : List String → Cfg → Cfg
  | "--db" :: v :: r, c => parseArgs r { c with db := v }
  | "--other" :: v :: r, c => parseArgs r { c with other := v }
  | "--blobs" :: v :: r, c => parseArgs r { c with blobs := v }
  | "--bundle" :: v :: r, c => parseArgs r { c with bundle := v }
  | "--kinds" :: v :: r, c => parseArgs r { c with kinds := v }
  | "--repo" :: v :: r, c => parseArgs r { c with repo := v }
  | "--commit" :: v :: r, c => parseArgs r { c with commit := v }
  | "--base" :: v :: r, c => parseArgs r { c with base := v }
  | "--out" :: v :: r, c => parseArgs r { c with out := v }
  | "--batch" :: v :: r, c => parseArgs r { c with batch := v.toNat?.getD c.batch }
  | "--deep" :: r, c => parseArgs r { c with deep := true }
  | "--dry" :: r, c => parseArgs r { c with dry := true }
  | "--listing" :: v :: r, c => parseArgs r { c with listing := v }
  | "--message" :: v :: r, c => parseArgs r { c with message := v }
  | x :: r, c => parseArgs r { c with rest := c.rest ++ [x] }
  | [], c => c

/-! ## check: the blobs through items and back, no store -/

def tableSizes (c : RustMir.Crate) : List (String × Nat) :=
  [("strings", c.strings.length), ("spans", c.spans.length), ("defs", c.defs.length), ("types", c.types.length),
   ("consts", c.consts.length), ("allocs", c.allocs.length), ("bodies", c.bodies.length), ("adts", c.adts.length),
   ("impls", c.impls.length), ("traits", c.traits.length), ("aliases", c.aliases.length), ("foreign", c.foreign.length)]

def headerOf (c : RustMir.Crate) : Header :=
  ⟨c.strings.getD c.crateName ByteArray.empty, c.strings.getD c.crateType ByteArray.empty,
    c.strings.getD c.edition ByteArray.empty, c.overflowChecks⟩

def checkOne (path : String) : IO Bool := do
  let raw ← IO.FS.readBinFile path
  let c ← match RustMir.decode raw with
    | .ok c => pure c
    | .error e => do IO.println s!"{path}: REFUSED {e.what}"; return false
  let t0 ← IO.monoMsNow
  let (items, mem, infos) := crateItems c
  let itemMap : Std.HashMap String DataVal := items.foldl (fun m i => if i.kind == 7 then m else m.insert i.key i.toD) {}
  let calleeMap : Std.HashMap String DataVal := items.foldl (fun m i => if i.kind == 7 then m.insert i.key i.toD else m) {}
  let locMap : Std.HashMap String LocSpan := items.foldl (fun m i => match i.loc with | some l => m.insert i.key l | none => m) {}
  let infoMap : Std.HashMap String Info := infos.foldl (fun m (k, i) => m.insert k i) {}
  let t1 ← IO.monoMsNow
  match rebuild (headerOf c) mem (itemMap[·]?) (calleeMap[·]?) (locMap[·]?) (infoMap[·]?) with
  | .error e => IO.println s!"{path}: rebuild failed: {e}"; return false
  | .ok out =>
    let t2 ← IO.monoMsNow
    if out == raw then
      IO.println s!"{path}: identical ({raw.size} bytes, {items.size} items; localize {t1 - t0} ms, rebuild {t2 - t1} ms)"
      return true
    else
      IO.println s!"{path}: DIFFERENT (sizes {raw.size} / {out.size}, first difference at byte {firstDiff raw out})"
      match RustMir.decode out with
      | .ok c2 =>
        for ((n, a), (_, b)) in (tableSizes c).zip (tableSizes c2) do
          if a != b then IO.println s!"  {n}: {a} in the blob, {b} rebuilt"
      | .error e => IO.println s!"  rebuilt blob does not decode: {e.what}"
      return false

def check (files : List String) : IO UInt32 := do
  let mut ok := 0
  for f in files do
    if ← checkOne f then ok := ok + 1
  IO.println s!"crates {files.length}: identical {ok}"
  return if ok == files.length then 0 else 1

def conflicts (files : List String) : IO UInt32 := do
  let mut seen : Std.HashMap String (Info × String) := {}
  let mut shown := 0
  let mut diffs : Std.HashMap String Nat := {}
  for f in files do
    let raw ← IO.FS.readBinFile f
    match RustMir.decode raw with
    | .error _ => pure ()
    | .ok c =>
      let (_, _, infos) := crateItems c
      let me := RustMir.utf8 (c.strings.getD c.crateName ByteArray.empty)
      for (k, i) in infos do
        match seen[k]? with
        | none => seen := seen.insert k (i, me)
        | some (j, other) =>
          let mut d : List String := []
          if i.kind != j.kind then d := "kind" :: d
          if i.cls != j.cls then d := "cls" :: d
          if i.crate != j.crate then d := "crate" :: d
          if i.display != j.display then d := "display" :: d
          if i.foreign != j.foreign then d := "foreign" :: d
          unless d.isEmpty do
            diffs := diffs.insert (toString d) (diffs.getD (toString d) 0 + 1)
            if shown < 6 then
              shown := shown + 1
              IO.println s!"{k}: {d} between {other} and {me}: cls {j.cls}/{i.cls}, foreign {j.foreign}/{i.foreign}, display {RustMir.utf8 j.display} / {RustMir.utf8 i.display}"
  IO.println s!"differences: {diffs.toList}"
  return 0

/-! ## The store -/

/-- The head revision's objects in id order. -/
def headEntries (sv : Server) : Except String (Array (String × SemObject)) := do
  let some r := sv.api.store.head Store.mainBranch | throw "no head revision"
  let some rv := sv.api.store.getRev r | throw "no head revision"
  return rv.snapshot.entries.toArray

/-- Binary search by id (the entries are in strictly increasing order). -/
def findIn (es : Array (String × SemObject)) (id : String) : Option SemObject :=
  go 0 es.size 64
where
  go (lo hi fuel : Nat) : Option SemObject :=
    match fuel with
    | 0 => none
    | f + 1 =>
      if lo ≥ hi then none else
      let mid := (lo + hi) / 2
      match es[mid]? with
      | none => none
      | some (k, o) => if k == id then some o else if k < id then go (mid + 1) hi f else go lo mid f

def valOf : SemObject → Option DataVal
  | .value vd => some vd.val
  | _ => none

def locOf (d : DataVal) : Option LocSpan :=
  match d with
  | .con _ 0 [f, ll, cl, lh, ch, _, _] => do some ⟨← RustMir.bytesOf f, ← RustMir.nOf ll, ← RustMir.nOf cl, ← RustMir.nOf lh, ← RustMir.nOf ch⟩
  | _ => none

def infoOfItem : DataVal → Option Info
  | .con _ _ (i :: _) => Info.ofD i
  | _ => none

def viewOf (d : DataVal) : Option (String × ByteArray × Bool) :=
  match d with
  | .con _ 0 [k, dp, f] => do some (← strOf k, ← RustMir.bytesOf dp, ← RustMir.bOf f)
  | _ => none

def crateOf (d : DataVal) : Option (Header × Members × Std.HashMap String (ByteArray × Bool)) :=
  match d with
  | .con _ 0 [n, t, e, o, b, a, i, tr, al, fo, pr, ce, ins, ap, vw] => do
    let strs (x : DataVal) : Option (Array String) := (RustMir.lstOf strOf x).map List.toArray
    some (⟨← RustMir.bytesOf n, ← RustMir.bytesOf t, ← RustMir.bytesOf e, ← RustMir.bOf o⟩,
      ⟨← strs b, ← strs a, ← strs i, ← strs tr, ← strs al, ← strs fo, ← strs pr, ← strs ce, ← strs ins, ← strs ap⟩,
      (← RustMir.lstOf viewOf vw).foldl (fun m (k, dp, f) => m.insert k (dp, f)) {})
  | _ => none

/-! ## An instrumented copy of `Store.appendCommit` (the same steps, each timed) -/

structure Prof where
  names : Array String := #["extends-check", "begin+counts+branch-rows", "delta (rowsForCommit)", "objects (select+insert)",
    "revision row", "entry edits (diff of the whole snapshot)", "meta+commit"]
  ms : Array Nat := Array.replicate 7 0
  pure_ : Nat := 0
  persistTotal : Nat := 0
  samples : Array String := #[]

open Noema.Persist NoemaShell.Store in
def timedAppend (db : Sqlite.Db) (ref : IO.Ref Prof) (s s' : Server) : IO (Option String) := do
  let a := s.api.store
  let b := s'.api.store
  let t : IO.Ref Nat ← IO.mkRef (← IO.monoMsNow)
  let tick (i : Nat) : IO Unit := do
    let now ← IO.monoMsNow
    let before ← t.get
    t.set now
    ref.modify fun p => { p with ms := p.ms.modify i (· + (now - before)) }
  let r ← ((do
    let n := a.revs.length
    if b.revs.length < n || (b.revs.take n).map revRow != a.revs.map revRow then
      throw (StoreError.notAppend "the new store does not extend the base store")
    tick 0
    withTx db "BEGIN IMMEDIATE" do
      let cnt ← cellNat ((← sql db "SELECT COUNT(*) FROM revisions")[0]?.getD #[]) 0
      if cnt != n then throw (StoreError.conflict "revision count")
      let clock ← readMeta db "clock"
      if clock != a.clock then throw (StoreError.conflict "clock")
      if (← readBranchRows db) != branchRowsFrom 0 a.branches then throw (StoreError.conflict "branches")
      tick 1
      let d := rowsForCommit a b
      let _ := d.objects.length + d.revisions.length + d.entries.length
      tick 2
      for o in d.objects do
        let ex ← sql db "SELECT bytes FROM objects WHERE content_id = ?" #[some o.contentId]
        match ex[0]? with
        | none => insertObj db o
        | some row => if (← cellStr row 0) != o.bytes then throw (StoreError.persist (.hashCollision o.contentId))
      tick 3
      for r in d.revisions do insertRev db r
      tick 4
      for r in b.revs.drop n do
        let base := match r.parents.head? with
          | some p => if p < r.id then (b.getRev p).map pairsOfRev |>.getD [] else []
          | none => []
        insertEdits db r.id base (pairsOfRev r)
      tick 5
      if let some bs := d.branches then
        let _ ← sql db "DELETE FROM branches"
        for x in bs do insertBranch db x
      setMeta db "clock" d.clock
      setMeta db "next_proposal" d.nextProposal) : M Unit).run
  tick 6
  match r with
  | .ok _ => return none
  | .error e => return some (repr e).pretty

/-! ## The pure stages of one `txn.commit`, timed (what the server does before it persists) -/

open Noema Noema.Txn in
def stageTimes (sv : Server) (p : J) : IO String := do
  let outRef ← IO.mkRef (#[] : Array String)
  let time (name : String) (f : Unit → Nat) : IO Unit := do
    let t0 ← IO.monoMsNow
    let n ← IO.lazyPure f
    let t1 ← IO.monoMsNow
    outRef.modify (·.push s!"{name} {t1 - t0} ms (result size {n})")
  let t0 ← IO.monoMsNow
  let dec ← IO.lazyPure fun _ => Noema.Api.decTxn sv.api p
  let t1 ← IO.monoMsNow
  match dec with
  | .error _ => return "decTxn failed"
  | .ok t =>
    match sv.api.store.getRev t.base with
    | none => return "no base revision"
    | some br =>
      let base := br.snapshot
      outRef.modify (·.push s!"decode the request into a transaction: {t1 - t0} ms ({t.ops.length} ops, base snapshot {base.entries.length} objects)")
      let r := applyOps base t.ops
      time "applyOps (sorted-list insert of every op)" fun _ => (applyOps base t.ops).entries.length
      time "opProblems" fun _ => (opProblems base t.ops).length
      time "result.WF" fun _ => if r.WF then 1 else 0
      time "refProblems (whole result)" fun _ => (refProblems r).length
      time "typeProblems (whole result)" fun _ => (typeProblems r).length
      time "analyse" fun _ => (analyse base r t).classes.length
      let an := analyse base r t
      time "obligations" fun _ => (obligations base r t an).length
      time "diff base result" fun _ => (Noema.diff base r).added.length
      time "protectedSet" fun _ => (protectedSet base t).length
      time "primRefusals" fun _ => (primRefusals sv.api.policy r t).length
      return String.intercalate "; " (← outRef.get).toList

/-! ## build -/

structure Counters where
  sent : Nat := 0
  txns : Nat := 0
  ms : Nat := 0
  bytes : Nat := 0

def pushTo' {β : Type} (m : Std.HashMap String (Array β)) (k : String) (v : β) : Std.HashMap String (Array β) :=
  m.insert k ((m.getD k #[]).push v)

def build (c : Cfg) (files : List String) : IO UInt32 := do
  let tStart ← IO.monoMsNow
  let (db, sv0) ← openServer c.db
  let profRef ← IO.mkRef ({} : Prof)
  let hooks : Rpc.Hooks := { dbHooks db with persist := fun a b => do
    let t0 ← IO.monoMsNow
    let r ← timedAppend db profRef a b
    let t1 ← IO.monoMsNow
    profRef.modify fun p => { p with persistTotal := p.persistTotal + (t1 - t0) }
    return r }
  let (rows0, bytes0) ← storeCounts db
  let tOpen ← IO.monoMsNow
  let stRef ← IO.mkRef sv0
  let cnt ← IO.mkRef ({} : Counters)
  let listRef ← IO.mkRef (#[] : Array String)
  let commit (objs : Array (ObjId × SemObject)) : IO Unit := do
    unless c.listing.isEmpty do
      listRef.modify fun l => objs.foldl (fun l (id, o) => l.push s!"{id}	{(Hash.contentIdOf o).hex}") l
    if c.dry then return
    let mut i := 0
    while i < objs.size do
      let grp := (objs.extract i (i + c.batch)).toList
      i := i + c.batch
      let ops := grp.map fun (id, o) => J.obj [("put", .arr [.str id, encObject o])]
      let params := J.obj [("message", .str c.message), ("ops", .arr ops)]
      let n := (← cnt.get).txns + 1
      let bytes := (req n "txn.commit" params).utf8ByteSize
      let p0 := (← profRef.get).persistTotal
      if n % 15 == 1 then
        let sv ← stRef.get
        let line ← stageTimes sv params
        profRef.modify fun p => { p with samples := p.samples.push s!"stages at txn {n}: {line}" }
      let k0 ← IO.monoMsNow
      let (st', r) ← call hooks (← stRef.get) n "txn.commit" params
      let k1 ← IO.monoMsNow
      let p1 := (← profRef.get).persistTotal
      let sentSoFar := (← cnt.get).sent
      if n % 10 == 1 then
        profRef.modify fun p => { p with samples := p.samples.push s!"txn {n}: {sentSoFar} objects already committed, this txn {grp.length} objects: total {k1 - k0} ms, persist {p1 - p0} ms, in-memory commit {k1 - k0 - (p1 - p0)} ms" }
      match r with
      | .error e => do IO.eprintln s!"commit failed: {e}"; Sqlite.close db; IO.Process.exit 1
      | .ok _ =>
        stRef.set st'
        cnt.modify fun k => { k with sent := k.sent + grp.length, txns := n, ms := k.ms + (k1 - k0), bytes := k.bytes + bytes }
  commit (allTypeObjectsFull.toArray)
  -- the syntax
  let kinds : Array String := (Layer1.kindTableOfTsv (← IO.FS.readFile c.kinds)).toArray
  let bundleRaw ← IO.FS.readBinFile c.bundle
  let entries ← match Layer1.decodeBundle bundleRaw with
    | .ok es => pure es
    | .error m => do IO.eprintln s!"bundle: {m}"; return 1
  let tSyn0 ← IO.monoMsNow
  let mut synPos : Std.HashMap String (Array SynPos) := {}
  let mut synKinds : Std.HashMap String Nat := {}
  let mut implIdx : Std.HashMap String (Array (String × String × String)) := {}
  let mut synItems := 0
  let mut srcBytes := 0
  let mut pending : Array (ObjId × SemObject) := #[(Layer1.kindsId grammar, .value ⟨Layer1.namesTy, Layer1.namesD kinds.toList⟩)]
  for e in entries do
    let t ← match Layer1.decode e.blob with
      | .ok t => pure t
      | .error m => do IO.eprintln s!"{e.path}: {m}"; return 1
    match splitFile kinds c.repo e.path (Layer1.sourceIdOfBytes c.repo "100644" e.path (Layer1.print t)) t with
    | none => do IO.eprintln s!"{e.path}: cannot be cut into items"; return 1
    | some f =>
      -- the file printed back through its items must be the file
      let fetch : Std.HashMap String DataVal := f.items.foldl (fun m i => m.insert (Layer1.itemId c.repo i.key) i.value) {}
      match Layer1.printFile (fetch[·]?) f.value with
      | .ok out =>
        if out != Layer1.print t then do IO.eprintln s!"{e.path}: printing the cut file differs from the file"; return 1
      | .error m => do IO.eprintln s!"{e.path}: {m}"; return 1
      srcBytes := srcBytes + t.length
      let sid := Layer1.sourceIdOfBytes c.repo "100644" e.path (Layer1.print t)
      pending := pending.push (sid, Layer1.sourceObject c.repo c.commit "100644" e.path (Layer1.print t))
      pending := pending.push (Layer1.fileId c.repo e.path, .value ⟨.adt Layer1.tFile [], f.value⟩)
      let mut ps : Array SynPos := #[]
      for it in f.items do
        pending := pending.push (Layer1.itemId c.repo it.key, .value ⟨.adt Layer1.tItem [], it.value⟩)
        ps := ps.push ⟨it.key, it.kind, it.sl, it.sc, it.el, it.ec, it.xl, it.xc⟩
        synKinds := synKinds.insert it.kind (synKinds.getD it.kind 0 + 1)
        synItems := synItems + 1
        if let some (b, tr, ty) := it.implOf then implIdx := pushTo' implIdx b (it.key, tr, ty)
      synPos := synPos.insert e.path ps
    if pending.size ≥ c.batch * 2 then
      commit pending
      pending := #[]
  commit pending
  pending := #[]
  let tSyn1 ← IO.monoMsNow
  -- the owner crate's view of every item, which a stub or another crate's view is measured against
  let mut canon : Std.HashMap String Info := {}
  for f in files do
    match RustMir.decode (← IO.FS.readBinFile f) with
    | .ok crate0 =>
      let (items0, _, _) := crateItems crate0
      for it in items0 do
        if it.kind ≤ 4 then canon := canon.insert it.key it.info
    | .error _ => pure ()
  -- the MIR
  let mut rev : Rev := {}
  let mut infoMap : Std.HashMap String Info := {}
  let mut itemKeys : Std.HashSet String := {}
  let mut calleeSeen : Std.HashMap String String := {}
  let mut calleeDiffer : Array String := #[]
  let mut conflicts : Array String := #[]
  let mut dupItems : Array String := #[]
  let mut linkRev : Std.HashMap String (Array (String × Nat)) := {}
  let mut ownerLink : Std.HashMap String (LocSpan × Option (String × Nat)) := {}
  let mut kindCount : Std.HashMap String Nat := {}
  let mut cov : Std.HashMap (String × Nat) Nat := {}
  let mut nItems := 0
  let mut nLocs := 0
  let mut mirBytes := 0
  for f in files do
    let raw ← IO.FS.readBinFile f
    mirBytes := mirBytes + raw.size
    let crate ← match RustMir.decode raw with
      | .ok c => pure c
      | .error e => do IO.eprintln s!"{f}: refused at {e.what}"; return 1
    let (items, mem, infos) := crateItems crate
    let hdr := headerOf crate
    for it in items do
      if it.kind == 7 then
        let h := (Hash.contentIdOf (.value ⟨gT "Item", it.toD⟩)).hex
        match calleeSeen[it.key]? with
        | none =>
          calleeSeen := calleeSeen.insert it.key h
          pending := pending.push (it.id, .value ⟨gT "Item", it.toD⟩)
        | some h0 => if h0 != h then calleeDiffer := calleeDiffer.push it.key
      else
      if itemKeys.contains it.key then dupItems := dupItems.push it.key
      itemKeys := itemKeys.insert it.key
      pending := pending.push (it.id, .value ⟨gT "Item", it.toD⟩)
      rev := rev.add it.key it.edges
      nItems := nItems + 1
      let kn := match it.kind with | 0 => (if it.info.kind == 30 then "closure" else "fn") | 1 => "adt" | 2 => "impl" | 3 => "trait" | 6 => "promoted" | 8 => "instance" | 9 => "adtproj" | _ => "alias"
      kindCount := kindCount.insert kn (kindCount.getD kn 0 + 1)
      let l2kind := if kn == "closure" then "fn" else kn
      match it.loc with
      | none =>
        -- a promoted constant sits in its owner's body: it links where the owner does (as contained)
        let owner := (it.key.splitOn "::{promoted#").headD it.key
        match (if it.kind == 6 then ownerLink[owner]? else none) with
        | some (ol, osyn) => pending := pending.push (L2.linkOf c.repo l2kind it.key (some ol) (osyn.map fun (k, _) => (k, 3))).object
        | none => pending := pending.push (L2.linkOf c.repo l2kind it.key none none).object
      | some l =>
        let file := utf8Of l.file
        let lk := link (synPos.getD file #[]) l (it.info.kind == 30)
        let (synKey, how) := match lk with | some (k, h) => (some k, h) | none => (none, 0)
        if let some k := synKey then linkRev := pushTo' linkRev k (it.key, how)
        cov := cov.insert (kn, how) (cov.getD (kn, how) 0 + 1)
        nLocs := nLocs + 1
        pending := pending.push (locId it.key, .value ⟨gT "Loc", gcon "Loc" 0
          [bytesD l.file, RustMir.nD l.lineLo, RustMir.nD l.colLo, RustMir.nD l.lineHi, RustMir.nD l.colHi,
           RustMir.optD' (synKey.map strD), RustMir.nD how]⟩)
        pending := pending.push (L2.linkOf c.repo l2kind it.key (some l) (synKey.map fun k => (k, how))).object
        if it.kind == 0 then ownerLink := ownerLink.insert it.key (l, synKey.map fun k => (k, how))
    let mut view : Array DataVal := #[]
    for (k, i) in infos do
      let base : Info := match canon[k]? with | some c => c | none => { i with display := ByteArray.empty, foreign := false }
      if i.kind != base.kind || i.cls != base.cls || i.crate != base.crate then conflicts := conflicts.push k
      if i.display != base.display || i.foreign != base.foreign then
        view := view.push (gcon "View" 0 [strD k, bytesD i.display, RustMir.bD i.foreign])
      unless infoMap.contains k do infoMap := infoMap.insert k { i with display := ByteArray.empty, foreign := false }
    pending := pending.push (crateId (RustMir.utf8 hdr.name), .value ⟨gT "Crate", gcon "Crate" 0
      [bytesD hdr.name, bytesD hdr.type, bytesD hdr.edition, RustMir.bD hdr.overflow, lstS mem.bodies.toList,
       lstS mem.adts.toList, lstS mem.impls.toList, lstS mem.traits.toList, lstS mem.aliases.toList,
       lstS mem.foreign.toList, lstS mem.promoted.toList, lstS mem.callees.toList, lstS mem.instances.toList, lstS mem.adtProjs.toList, RustMir.lstD view.toList]⟩)
    IO.eprintln s!"  {f}: {items.size} items"
    commit pending
    pending := #[]
  let tMir ← IO.monoMsNow
  IO.eprintln s!"items done at {tMir - tStart} ms; stubs and indexes next"
  -- defs that are not items: stubs; then the indexes
  let mut stubs := 0
  for (k, i) in infoMap.toList do
    unless itemKeys.contains k do
      pending := pending.push (itemId k, .value ⟨gT "Item", stubD i⟩)
      stubs := stubs + 1
  commit pending
  pending := #[]
  IO.eprintln s!"stubs done: {stubs}"
  let revObjs := rev.objects
  IO.eprintln s!"in objects built: {revObjs.size}"
  commit revObjs
  for (k, ls) in linkRev.toList do
    let sorted := ls.qsort (fun a b => a.1 < b.1)
    pending := pending.push (synLinkId k, .value ⟨gT "SLink", gcon "SLink" 0
      [RustMir.lstD (sorted.toList.map fun (m, h) => RustMir.pairD' (strD m) (RustMir.nD h))]⟩)
  for (b, xs) in implIdx.toList do
    let sorted := xs.qsort (fun a b => a.1 < b.1)
    pending := pending.push (synImplsId b, .value ⟨lstT (pairT strT (pairT strT strT)), RustMir.lstD
      (sorted.toList.map fun (k, tr, ty) => RustMir.pairD' (strD k) (RustMir.pairD' (strD tr) (strD ty)))⟩)
  commit pending
  let tEnd ← IO.monoMsNow
  unless c.listing.isEmpty do
    IO.FS.writeFile c.listing (String.intercalate "
" ((← listRef.get).qsort (· < ·)).toList ++ "
")
  let (rows1, bytes1) ← storeCounts db
  let dbSize ← fileSize c.db
  let k ← cnt.get
  IO.println s!"open the store: {tOpen - tStart} ms"
  IO.println s!"syntax: {entries.size} files, {srcBytes} source bytes, {synItems} syntax item objects, {tSyn1 - tSyn0} ms (cut, printed back and committed)"
  for (kn, n) in synKinds.toList.toArray.qsort (fun a b => a.2 > b.2) do IO.println s!"  syntax items of kind {kn}: {n}"
  IO.println s!"mir: {files.length} crates, {mirBytes} blob bytes, {nItems} items ({kindCount.toList}), {nLocs} locations, {stubs} stubs, {revObjs.size} in-objects, {tMir - tSyn1} ms"
  IO.println s!"callee records: {calleeSeen.size} distinct defs; defs whose record differs between crates: {calleeDiffer.size}"
  for k in calleeDiffer.toList.take 8 do IO.println s!"  callee differs: {k}"
  IO.println s!"duplicate item keys: {dupItems.size}; def records that differ between crates (kind, class, crate, readable path): {conflicts.size}"
  for k in conflicts.toList.take 5 do IO.println s!"  conflict: {k}"
  IO.println s!"links (kind, how): {cov.toList.toArray.qsort (fun a b => a.1.1 < b.1.1 || (a.1.1 == b.1.1 && a.1.2 < b.1.2))}"
  IO.println s!"commit: {k.txns} transactions, {k.sent} objects, {k.bytes} bytes of requests, {k.ms} ms in txn.commit; total {tEnd - tStart} ms"
  let pf ← profRef.get
  IO.println s!"txn.commit breakdown (ms summed over {k.txns} transactions; persist total {pf.persistTotal}, in-memory commit {k.ms - pf.persistTotal}):"
  for (nm, v) in pf.names.zip pf.ms do IO.println s!"  {nm}: {v}"
  for sm in pf.samples do IO.println s!"  {sm}"
  IO.println s!"store: object rows {rows0} -> {rows1} (+{rows1 - rows0}), object bytes {bytes0} -> {bytes1}, database file {dbSize} bytes"
  Sqlite.close db
  return 0
where
  utf8Of (b : ByteArray) : String := RustMir.utf8 b
  allTypeObjectsFull : List (ObjId × SemObject) :=
    allTypeObjects ++ syntaxTypeObjects ++ Noema.Layer2.typeObjects


/-! ## Opening without replaying the whole store

`openServer` loads and re-validates every object of every revision, which takes minutes on a store of this size
(the cost is the store's, not the graph's: `noema --db DB integrity` is that check).  The graph tools read the head
revision's `(object id, content id)` list from the revision edits and fetch objects one by one by content id; each
fetched object is still checked against its content id and kind (`decObjRowEFast`). -/

abbrev Ids := Array (String × String)

def lightIds (db : Sqlite.Db) : IO Ids := do
  let revs ← orFail (Store.sql db "SELECT id, parents FROM revisions ORDER BY id")
  let n := revs.size
  let per ← orFail (Store.readEdits db n)
  let branches ← orFail (Store.sql db "SELECT name, rev FROM branches")
  let head := (branches.findSome? fun r =>
    if r[0]? == some (some "main") then (r[1]?.bind id).bind String.toNat? else none).getD (n - 1)
  let mut cur : List (String × String) := []
  for i in [0:head + 1] do
    let parents := ((revs[i]?.bind (·[1]?)).bind id).getD ""
    if i > 0 && Store.firstParentOf parents != some (i - 1) then throw (IO.userError s!"revision {i} does not extend revision {i - 1}")
    match Noema.Persist.applyEdits (per[i]?.getD #[]).toList (if i == 0 then [] else cur) with
    | some ps => cur := ps
    | none => throw (IO.userError s!"revision {i}: the edits do not apply")
  return cur.toArray

def fetchObj (db : Sqlite.Db) (cid : String) : IO (Option SemObject) := do
  let rows ← orFail (Store.sql db "SELECT kind, bytes FROM objects WHERE content_id = ?" #[some cid])
  match rows[0]? with
  | none => return none
  | some r =>
    let kind := (r[0]?.bind id).getD ""
    let bytes := (r[1]?.bind id).getD ""
    match Noema.Persist.decObjRowEFast ⟨cid, kind, bytes⟩ with
    | .ok (_, o) => return some o
    | .error _ => return none

def openAll (path : String) : IO (Sqlite.Db × Array (String × SemObject)) := do
  let db ← orFail (Store.openStore path)
  let ids ← lightIds db
  let mut out : Array (String × SemObject) := Array.mkEmpty ids.size
  for (i, cid) in ids do
    match ← fetchObj db cid with
    | some o => out := out.push (i, o)
    | none => throw (IO.userError s!"object {i} ({cid}) is missing or does not check")
  return (db, out)

def findId (ids : Ids) (id : String) : Option String :=
  go 0 ids.size 64
where
  go (lo hi fuel : Nat) : Option String :=
    match fuel with
    | 0 => none
    | f + 1 =>
      if lo ≥ hi then none else
      let mid := (lo + hi) / 2
      match ids[mid]? with
      | none => none
      | some (k, c) => if k == id then some c else if k < id then go (mid + 1) hi f else go lo mid f

/-! ## verify: the stored graph gives the blobs back -/

def entryOf (es : Array (String × SemObject)) (id : String) : Option DataVal := (findIn es id).bind valOf

def verify (c : Cfg) : IO UInt32 := do
  let t0 ← IO.monoMsNow
  let (db, es) ← openAll c.db
  let t1 ← IO.monoMsNow
  let t2 ← IO.monoMsNow
  let crates := es.filter fun (id, _) => id.startsWith "rust.g.crate:"
  let item (k : String) : Option DataVal := entryOf es (itemId k)
  let loc (k : String) : Option LocSpan := (entryOf es (locId k)).bind locOf
  let infoOf (k : String) : Option Info := (item k).bind infoOfItem
  let mut ok := 0
  let mut bad : Array String := #[]
  let mut bytes := 0
  for (id, o) in crates do
    match (valOf o).bind crateOf with
    | none => bad := bad.push s!"{id}: not a crate object"
    | some (h, m, vw) =>
      let name := RustMir.utf8 h.name
      let infoHere (k : String) : Option Info :=
        match vw[k]?, infoOf k with
        | some (dp, f), some i => some { i with display := dp, foreign := f }
        | _, i => i
      match rebuild h m item (fun k => entryOf es (calleeId k)) loc infoHere with
      | .error e => bad := bad.push s!"{name}: {e}"
      | .ok out =>
        let raw ← try (some <$> IO.FS.readBinFile (c.blobs ++ "/" ++ name ++ ".lib.nmrx")) catch _ => pure none
        match raw with
        | none => bad := bad.push s!"{name}: cannot read the blob"
        | some r =>
          if out == r then
            ok := ok + 1
            bytes := bytes + r.size
          else bad := bad.push s!"{name}: re-encoded bytes differ (sizes {out.size} / {r.size}, first difference at {firstDiff r out})"
  let t3 ← IO.monoMsNow
  IO.println s!"verify: {crates.size} crates in the store, {ok} re-encode to the exporter's bytes ({bytes} bytes), mismatches {bad.size}"
  for m in bad do IO.println s!"  {m}"
  IO.println s!"time: open and load {t1 - t0} ms, id index {t2 - t1} ms, rebuild and compare {t3 - t2} ms"
  let mut code : UInt32 := if bad.isEmpty && !crates.isEmpty then 0 else 1
  if c.deep then
    -- the edges and the in-objects follow from the items
    let mut edgeBad := 0
    let mut nFn := 0
    let mut rev : Rev := {}
    for (id, o) in es do
      if id.startsWith "rust.g.item:" then
        match valOf o with
        | some (.con _ k [_, tb, r, e]) =>
          if k ≠ 5 then
            nFn := nFn + 1
            let key := (id.drop "rust.g.item:".length).toString
            match tabsOf tb, Edges.ofD e with
            | some tabs, some stored =>
              let st : LState := { tabs := tabs.map fun ents => { ents } }
              let kindOf (s : String) : Nat :=
                match (infoOf s) with | some i => i.kind | none => 0
              let again := edgesOf k (ownKey k key) kindOf r st
              if again.toD == e then pure () else edgeBad := edgeBad + 1
              rev := rev.add key stored
            | _, _ => edgeBad := edgeBad + 1
        | _ => pure ()
    let t4 ← IO.monoMsNow
    let mut inBad := 0
    let mut inN := 0
    for (id, o) in es do
      if id.startsWith "rust.g.in:" then
        inN := inN + 1
        let key := (id.drop "rust.g.in:".length).toString
        match valOf o with
        | some d => if d == inValue rev key then pure () else inBad := inBad + 1
        | none => inBad := inBad + 1
    IO.println s!"deep: {nFn} items, edges that differ from the ones derived from the record: {edgeBad}; in-objects {inN} (derived {rev.targets.size}), differing {inBad}; {t4 - t3} ms + {(← IO.monoMsNow) - t4} ms"
    if edgeBad != 0 || inBad != 0 || inN != rev.targets.size then code := 1
  Sqlite.close db
  return code

/-! ## print: the syntax objects give the files back -/

def printBack (c : Cfg) : IO UInt32 := do
  let t0 ← IO.monoMsNow
  let (db, es) ← openAll c.db
  let t1 ← IO.monoMsNow
  let filePrefix := Layer1.fileId c.repo ""
  let itemPrefix := Layer1.itemId c.repo ""
  let files := es.filter fun (id, _) => id.startsWith filePrefix
  let items : Std.HashMap String DataVal := es.foldl (fun m (id, o) =>
    if id.startsWith itemPrefix then
      match valOf o with | some d => m.insert id d | none => m
    else m) {}
  let t2 ← IO.monoMsNow
  let mut same := 0
  let mut bytes := 0
  let mut bad : Array String := #[]
  for (id, o) in files do
    let path := (id.drop filePrefix.length).toString
    match valOf o with
    | some d =>
      match Layer1.printFile (items[·]?) d with
      | .error e => bad := bad.push s!"{path}: {e}"
      | .ok out =>
        let src ← try (some <$> IO.FS.readBinFile (c.base ++ "/" ++ path)) catch _ => pure none
        match src with
        | none => bad := bad.push s!"{path}: cannot read the original"
        | some s =>
          if s == out then
            same := same + 1
            bytes := bytes + s.size
          else bad := bad.push s!"{path}: printed bytes differ ({out.size} vs {s.size}, first difference at {firstDiff s out})"
        unless c.out.isEmpty do
          let dest : System.FilePath := c.out ++ "/" ++ path
          if let some p := dest.parent then IO.FS.createDirAll p
          IO.FS.writeBinFile dest out
    | none => bad := bad.push s!"{path}: not a file object"
  let t3 ← IO.monoMsNow
  IO.println s!"print: {files.size} file objects ({items.size} item objects), {same} identical to the originals ({bytes} bytes), mismatches {bad.size}"
  for m in bad do IO.println s!"  {m}"
  IO.println s!"time: open and load {t1 - t0} ms, collect {t2 - t1} ms, print and compare {t3 - t2} ms"
  Sqlite.close db
  return if bad.isEmpty && !files.isEmpty then 0 else 1

/-! ## stats -/

/-! ## conform: every construct follows the layer-2 contract -/

/-- Every item of the dialect has its `l2.link` object, whose layer-1 nodes exist; an `l2.up`, when present, names
rules of the dialect and definitions that exist.  Prints the contract's coverage. -/
def conform (c : Cfg) : IO UInt32 := do
  let (db, es) ← openAll c.db
  let fetch (id : String) : Option DataVal := entryOf es id
  let mut problems : Array String := #[]
  let mut cov : Noema.Layer2.Coverage := {}
  let mut byKind : Std.HashMap String Nat := {}
  for (id, o) in es do
    if id.startsWith "rust.g.item:" then
      match valOf o with
      | none => pure ()
      | some v =>
        let ps := Noema.Layer2.conformsOne L2.dialect fetch id v
        problems := problems ++ ps.toArray
        cov := cov.add L2.dialect fetch id v
        match L2.dialect.construct? id v with
        | some (k, _) => byKind := byKind.insert k.name (byKind.getD k.name 0 + 1)
        | none => pure ()
  IO.println s!"conform: dialect {L2.dialect.name}: {cov.constructs} constructs {byKind.toList.toArray.qsort (fun a b => a.1 < b.1)}, linked to a layer-1 node {cov.linked}, unlinked with a reason {cov.unlinked}, translated {cov.translated}, refused {cov.refused}, problems {problems.size}"
  for p in problems.toList.take 20 do IO.println s!"  {p}"
  IO.println s!"conform: contract check of the dialect declaration: {Noema.Layer2.checkAll [L2.dialect]}"
  Sqlite.close db
  return if problems.isEmpty && cov.constructs > 0 then 0 else 1

def stats (c : Cfg) : IO UInt32 := do
  let (db, es) ← openAll c.db
  let mut counts : Std.HashMap String Nat := {}
  for (id, o) in es do
    let cls :=
      if id.startsWith "rust.g.item:" then
        match valOf o with
        | some (.con _ k _) =>
          match k with
          | 0 => "item: body" | 1 => "item: adt" | 2 => "item: impl" | 3 => "item: trait" | 4 => "item: alias" | 6 => "item: promoted body" | 8 => "item: instance body" | 9 => "item: ADT projection record"
          | _ => "item: stub (a def without a record)"
        | _ => "item: ?"
      else if id.startsWith "rust.g.callee:" then "callee record"
      else if id.startsWith "syn.item:" then "syntax item"
      else if id.startsWith "syn.file:" then "syntax file"
      else if id.startsWith "rust.g.synmir:" then "syntax to mir link"
      else if id.startsWith "rust.g.synimpls:" then "impls by trait name"
      else if id.startsWith "rust.g.loc:" then "location"
      else if id.startsWith "rust.g.in:" then "in (arriving edges)"
      else if id.startsWith "rust.g.crate:" then "crate"
      else "other (types, kinds)"
    counts := counts.insert cls (counts.getD cls 0 + 1)
  let mut bodyKinds : Std.HashMap Nat Nat := {}
  let mut ec : Array Nat := Array.replicate 9 0
  let mut esites := 0
  let mut traitNames : Array String := #[]
  for (id, o) in es do
    if id.startsWith "rust.g.synimpls:" then traitNames := traitNames.push (id.drop "rust.g.synimpls:".length).toString
    else if id.startsWith "rust.g.item:" then
      match valOf o with
      | some (.con _ k [_, _, _, e]) =>
        if k ≠ 5 then
          if let some ed := Edges.ofD e then
            ec := #[(ec.getD 0 0) + ed.calls.size, (ec.getD 1 0) + ed.types.size, (ec.getD 2 0) + ed.refs.size, (ec.getD 3 0) + ed.fields.size, (ec.getD 4 0) + ed.ctors.size, (ec.getD 5 0) + ed.traits.size, (ec.getD 6 0) + ed.selfTys.size, (ec.getD 7 0) + ed.implItems.size, (ec.getD 8 0) + ed.traitItems.size]
            esites := esites + ed.calls.foldl (fun a c => a + c.2.2.2) 0
      | _ => pure ()
      match valOf o with
      | some (.con _ 0 [i, _, _, _]) =>
        if let some inf := Info.ofD i then bodyKinds := bodyKinds.insert inf.kind (bodyKinds.getD inf.kind 0 + 1)
      | _ => pure ()
  IO.println s!"bodies by def kind code: {bodyKinds.toList.toArray.qsort (fun a b => a.1 < b.1)}"
  IO.println s!"edges stored in items: calls {ec.getD 0 0} (sites {esites}), types {ec.getD 1 0}, refs {ec.getD 2 0}, fields {ec.getD 3 0}, ctors {ec.getD 4 0}, traits {ec.getD 5 0}, selfTys {ec.getD 6 0}, implItems {ec.getD 7 0}, traitItems {ec.getD 8 0}"
  IO.println s!"trait names with impls: {traitNames}"
  let rows := counts.toList.toArray.qsort (fun a b => a.1 < b.1)
  for (k, n) in rows do IO.println s!"{n}\t{k}"
  IO.println s!"{es.size}\tobjects in the head revision"
  Sqlite.close db
  return 0

/-! ## query -/

def crateName (k : String) : String := ((k.splitOn "::").headD k)

def query (c : Cfg) : IO UInt32 := do
  let t0 ← IO.monoMsNow
  let db ← orFail (Store.openStore c.db)
  let ids ← lightIds db
  let t1 ← IO.monoMsNow
  let (cmd, name) ← match c.rest with
    | [cmd, name] => pure (cmd, name)
    | _ => do IO.eprintln "usage: query (callers|callees|users|impls|fields|ctors|vtable|link|synlink|synimpls) NAME"; return 2
  let get (id : String) : IO (Option DataVal) := do
    match findId ids id with
    | none => return none
    | some cid => return (← fetchObj db cid).bind valOf
  -- a name is a unique path; a readable path is resolved by looking at the defs' records (a scan, reported)
  let mut keys : Array String := #[name]
  let mut scanned := 0
  if (findId ids (itemId name)).isNone && (findId ids (inId name)).isNone && !["synlink", "synimpls", "link"].contains cmd then
    keys := #[]
    for (id, cid) in ids do
      if id.startsWith "rust.g.item:" then
        scanned := scanned + 1
        match (← fetchObj db cid).bind valOf >>= infoOfItem with
        | some i => if RustMir.utf8 i.display == name then keys := keys.push (id.drop "rust.g.item:".length).toString
        | none => pure ()
  let t2 ← IO.monoMsNow
  let inOf (k : String) : IO (Option Edges) := return (← get (inId k)).bind InView.ofD
  let itemEdges (k : String) : IO (Option Edges) := do
    match ← get (itemId k) with
    | some (.con _ kk [_, _, _, e]) => return if kk ≠ 5 then Edges.ofD e else none
    | _ => return none
  let tq0 ← IO.monoMsNow
  let mut out : Array String := #[]
  let mut head := ""
  match cmd with
  | "callers" =>
    let mut per : Std.HashMap String Nat := {}
    for k in keys do
      if let some e ← inOf k then
        for r in e.calls do per := per.insert r.1 (per.getD r.1 0 + r.2.2.2)
    let sorted := per.toList.toArray.qsort (fun a b => crateName a.1 < crateName b.1 || (crateName a.1 == crateName b.1 && a.1 < b.1))
    for (k, n) in sorted do out := out.push s!"{crateName k}\t{k}\t{n} call sites"
    head := s!"callers of {name}: {sorted.size} bodies, {sorted.foldl (fun a r => a + r.2) 0} call sites"
  | "callees" =>
    for k in keys do
      if let some e ← itemEdges k then
        for r in e.calls do out := out.push s!"{r.1}\tres {r.2.1}\tslot {r.2.2.1}\t{r.2.2.2} sites"
    head := s!"callees of {name}: {out.size} distinct (callee, resolution, slot)"
  | "users" =>
    for k in keys do
      if let some e ← inOf k then
        for u in e.types do out := out.push s!"type\t{u}"
        for u in e.refs do out := out.push s!"ref\t{u}"
    head := s!"users of {name}: {out.size}"
  | "impls" =>
    for k in keys do
      if let some e ← inOf k then
        for u in e.traits do out := out.push s!"implements\t{u}"
        for u in e.selfTys do out := out.push s!"for\t{u}"
    head := s!"impls of {name}: {out.size}"
  | "fields" =>
    for k in keys do
      if let some e ← inOf k then
        for r in e.fields do out := out.push s!"{r.1}\tvariant {r.2.1}\tfield {r.2.2.1}\t{r.2.2.2} accesses"
    head := s!"field accesses of {name}: {out.size}"
  | "ctors" =>
    for k in keys do
      if let some e ← inOf k then
        for r in e.ctors do out := out.push s!"{r.1}\tvariant {r.2.1}\t{r.2.2} constructions"
    head := s!"constructions of {name}: {out.size}"
  | "vtable" =>
    for k in keys do
      if let some e ← inOf k then
        for r in e.implItems do out := out.push s!"{r.1}\t{r.2}"
    head := s!"impl items implementing the trait item {name}: {out.size}"
  | "nolink" =>
    let lim := name.toNat?.getD 20
    let mut byFile : Std.HashMap String Nat := {}
    for (id, cid) in ids do
      if id.startsWith "rust.g.loc:" then
        match (← fetchObj db cid).bind valOf with
        | some (.con _ 0 [f, ll, cl, lh, ch, _, how]) =>
          if RustMir.nOf how == some 0 then
            let fs := (RustMir.bytesOf f).map RustMir.utf8 |>.getD "?"
            byFile := byFile.insert fs (byFile.getD fs 0 + 1)
            if out.size < lim then out := out.push s!"{id}	{fs}:{repr ll}:{repr cl}-{repr lh}:{repr ch}"
        | _ => pure ()
    for (f, n) in byFile.toList.toArray.qsort (fun a b => a.2 > b.2) |>.toList.take 15 do out := out.push s!"files: {n}	{f}"
    head := s!"bodies with no syntax item: {byFile.toList.foldl (fun a p => a + p.2) 0}"
  | "link" =>
    match ← get (locId name) with
    | some (.con _ 0 [_, ll, cl, _, _, syn, how]) => out := out.push s!"line {repr ll} col {repr cl}\tsyntax {repr syn}\thow {repr how}"
    | _ => pure ()
    head := s!"link of {name}"
  | "synlink" =>
    match ← get (synLinkId name) with
    | some (.con _ 0 [l]) =>
      for p in (RustMir.lstOf (RustMir.pairOf strOf RustMir.nOf) l).getD [] do out := out.push s!"{p.1}\thow {p.2}"
    | _ => pure ()
    head := s!"mir items of the syntax item {name}: {out.size}"
  | "synimpls" =>
    match ← get (synImplsId name) with
    | some l =>
      for p in (RustMir.lstOf (RustMir.pairOf strOf (RustMir.pairOf strOf strOf)) l).getD [] do
        out := out.push s!"{p.1}\t{p.2.1}\t{p.2.2}"
    | none => pure ()
    head := s!"impls of the trait named {name}: {out.size}"
  | _ => do IO.eprintln "unknown query"; Sqlite.close db; return 2
  let tq1 ← IO.monoMsNow
  for l in out do IO.println l
  IO.println head
  IO.println s!"time: open the database and read the head's {ids.size} object ids {t1 - t0} ms, name resolution {t2 - t1} ms{if scanned > 0 then s!" (scanned {scanned} defs for a readable name)" else ""}, query {tq1 - tq0} ms"
  Sqlite.close db
  return 0

/-! ## profile: the pure commit pipeline on a snapshot of N objects -/

open Noema Noema.Txn in
def profileCommit (c : Cfg) : IO UInt32 := do
  let (db, es) ← openAll c.db
  Sqlite.close db
  let sizes := [20000, 60000, 120000, es.size]
  for n in sizes do
    let entries := es.toList.take n
    let snap : Snapshot := Snapshot.ofList entries
    let vals := (entries.filter fun e => match e.2 with | .value _ => true | _ => false).take 1500
    let ops : List Op := (vals.zipIdx.map fun (e, i) => Op.put s!"rust.g.zz:{i}" e.2)
    let s0 := Api.genesisStore
    let (s1, r1) := s0.commitRev Store.mainBranch [1] snap "bench" "snapshot" 0 []
    let t : Txn := { branch := Store.mainBranch, base := r1, ops, author := "bench", role := "agent" }
    let timeIO {α : Type} (f : Unit → α) (size : α → Nat) : IO (Nat × Nat) := do
      let t0 ← IO.monoMsNow
      let r ← IO.lazyPure f
      let n := size r
      let t1 ← IO.monoMsNow
      return (t1 - t0, n)
    let (tApply, _) ← timeIO (fun _ => applyOps snap ops) (·.entries.length)
    let r := applyOps snap ops
    let (tPrev, _) ← timeIO (fun _ => preview Api.verifier snap t) (fun pv => pv.problems.length + pv.verified.length + pv.analysis.classes.length + pv.result.entries.length)
    let (tProb, _) ← timeIO (fun _ => problems snap t) (·.length)
    let (tAn, _) ← timeIO (fun _ => analyse snap r t) (·.classes.length)
    let an := analyse snap r t
    let (tObl, _) ← timeIO (fun _ => obligations snap r t an) (·.length)
    let (tDiff, _) ← timeIO (fun _ => diff snap r) (·.added.length)
    let (tRev, _) ← timeIO (fun _ => s1.newRev [r1] r "bench" "m" 0 []) (·.cids.length)
    let (tAll, ok) ← timeIO (fun _ => Txn.commit Api.verifier Api.defaultPolicy s1 t) (fun x => match x with | .ok (s', _) => s'.revs.length | .error _ => 0)
    IO.println s!"snapshot {n} objects, {ops.length} puts: whole Txn.commit {tAll} ms (ok={ok}); applyOps {tApply} ms; preview {tPrev} ms (problems {tProb} ms, analyse {tAn} ms, obligations {tObl} ms, diff {tDiff} ms); newRev (content ids of the result) {tRev} ms"
  return 0


/-! ## diff: which objects differ between two stores -/

def diff (c : Cfg) : IO UInt32 := do
  let (dbA, a) ← openAll c.db
  let (dbB, b) ← openAll c.other
  let mut i := 0
  let mut j := 0
  let mut same := 0
  let mut changed : Array String := #[]
  let mut onlyA : Array String := #[]
  let mut onlyB : Array String := #[]
  for _ in [0:a.size + b.size + 2] do
    match a[i]?, b[j]? with
    | some (ka, oa), some (kb, ob) =>
      if ka == kb then
        if oa == ob then same := same + 1 else changed := changed.push ka
        i := i + 1
        j := j + 1
      else if ka < kb then
        onlyA := onlyA.push ka
        i := i + 1
      else
        onlyB := onlyB.push kb
        j := j + 1
    | some (ka, _), none =>
      onlyA := onlyA.push ka
      i := i + 1
    | none, some (kb, _) =>
      onlyB := onlyB.push kb
      j := j + 1
    | none, none => pure ()
  IO.println s!"objects: {a.size} before, {b.size} after; identical {same}, changed {changed.size}, only before {onlyA.size}, only after {onlyB.size}"
  for k in changed do
    match findIn a k, findIn b k with
    | some o, some o' => IO.println s!"changed\t{k}\t{(Hash.contentIdOf o).hex.take 12} -> {(Hash.contentIdOf o').hex.take 12}"
    | _, _ => pure ()
  for k in onlyA do IO.println s!"removed\t{k}"
  for k in onlyB do IO.println s!"added\t{k}"
  Sqlite.close dbA
  Sqlite.close dbB
  return 0

/-! ## facts: what the cross-language queries read (WG-6596) -/

/-- Facts of the Rust graph for `noema-query commit-facts` (`Noema.Query.Facts`): one `calls` edge per call between two
bodies of the graph (its site is the caller's span; the edge says how many call sites the body has), an unknown `calls`
for a virtual call (with the implementations the graph holds as the candidates), an `effect` for a call into a library
with an effect class, and the `provides` edges of the routes the layer-1 trees register.  `--repo` is the layer-1
repository of whole files (`quarry`). -/
def factsCmd (c : Cfg) : IO UInt32 := do
  let (db, es) ← openAll c.db
  let keyOf (id : String) : String := (id.drop "rust.g.item:".length).toString
  let isFn (v : DataVal) : Bool := match v with | .con _ k _ => k == 0 || k == 6 | _ => false
  -- the implementations of each trait method, from the impls' item lists
  let mut impls : Std.HashMap String (List String) := {}
  for (id, o) in es do
    if id.startsWith "rust.g.item:" then
      match valOf o with
      | some (.con _ 2 [_, _, _, e]) =>
        match Edges.ofD e with
        | some ed => for (i, t) in ed.implItems do
            match t with
            | some tk => impls := impls.insert tk ((impls.getD tk []) ++ [i])
            | none => pure ()
        | none => pure ()
      | _ => pure ()
  let mut out : Array String := #[]
  let mut fnKeys : Array String := #[]
  for (id, o) in es do
    if id.startsWith "rust.g.item:" then
      match valOf o with
      | some v =>
        if isFn v then
          let key := keyOf id
          fnKeys := fnKeys.push key
          match v, (entryOf es (locId key)).bind locOf with
          | .con _ _ [_, _, _, e], some loc =>
            let path := (String.fromUTF8? loc.file).getD ""
            let site := s!"{loc.lineLo}:{loc.colLo}-{loc.lineHi}:{loc.colHi}"
            match Edges.ofD e with
            | some ed =>
              -- a closure or coroutine of this body (an `async fn` is a function returning its coroutine): the body runs it
              for r in ed.refs do
                if r.startsWith (key ++ "::{closure#") then
                  out := out.push ("	".intercalate ["edge", "calls", s!"rust-mir:{key}", s!"rust-mir:{r}", "rustc-mir (closure or coroutine of the body)", path, site])
              for (callee, res, _, n) in ed.calls do
                let isFnCallee := match entryOf es (itemId callee) with | some cv => isFn cv | none => false
                let line (kind rel dst how : String) : String :=
                  "	".intercalate [kind, rel, s!"rust-mir:{key}", dst, how, path, site]
                if res == 2 then
                  let cands := (impls.getD callee []).map (fun i => "rust-mir:" ++ i)
                  out := out.push ("	".intercalate ["unknown", "calls", s!"rust-mir:{key}", ";".intercalate cands,
                    Noema.Query.escape s!"virtual call of {callee}, resolved at run time through the vtable ({n} sites; candidates: the {cands.length} implementations the graph holds)", path, site])
                if isFnCallee then
                  out := out.push (line "edge" "calls" s!"rust-mir:{callee}" s!"rustc-mir ({n} call sites in the body)")
                else
                  match Query.effectOf callee with
                  | some eff => out := out.push (line "edge" "effect" s!"effect:{eff}:{callee}" s!"rustc-mir ({n} call sites in the body)")
                  | none => pure ()
            | none => pure ()
          | _, _ => pure ()
      | none => pure ()
  -- routes, from the layer-1 trees of the repository
  let kinds : Array String := ((entryOf es (Noema.Layer1.kindsId "rust")).bind fun d => Noema.Layer1.namesOf (d.size + 1) d []).getD [] |>.toArray
  for (id, o) in es do
    if id.startsWith ("syn.file:" ++ c.repo ++ ":") && id.endsWith ".rs" then
      let path := (id.drop ("syn.file:" ++ c.repo ++ ":").length).toString
      match (valOf o).bind Noema.Layer1.dataToTree with
      | none => pure ()
      | some t =>
        let stem := ((path.splitOn "/").getLast?.getD path).dropEnd 3 |>.toString
        for r in Query.routes (Noema.Query.treeTokens kinds t) do
          let site := s!"{r.tok.sl}:{r.tok.sc}-{r.tok.el}:{r.tok.ec}"
          let endpoint := "http:" ++ r.verb ++ " " ++ Noema.Query.normRoute r.path
          let suffix := if r.handler.length == 1 then "::" ++ stem ++ "::" ++ ("::".intercalate r.handler) else "::" ++ ("::".intercalate r.handler)
          let cands := fnKeys.toList.filter fun (k : String) => !r.handler.isEmpty && k.endsWith suffix
          match cands with
          | [k] => out := out.push ("	".intercalate ["edge", "provides", s!"rust-mir:{k}", endpoint, "axum-route-literal", path, site])
          | _ => out := out.push ("	".intercalate ["unknown", "provides", "@enclosing", endpoint,
              Noema.Query.escape s!"route {r.verb} {r.path}: handler {if r.handler.isEmpty then "is a closure" else "::".intercalate r.handler ++ " matches " ++ toString cands.length ++ " bodies"}", path, site])
  for l in out do IO.println l
  Sqlite.close db
  return 0

end RustGraphMain

def main (args : List String) : IO UInt32 := NoemaShell.Telemetry.withSwitch args fun args =>
  match args with
  | "check" :: files@(_ :: _) => RustGraphMain.check files
  | "conflicts" :: files@(_ :: _) => RustGraphMain.conflicts files
  | "build" :: r =>
    let c := RustGraphMain.parseArgs r {}
    RustGraphMain.build c c.rest
  | "verify" :: r => RustGraphMain.verify (RustGraphMain.parseArgs r {})
  | "conform" :: r => RustGraphMain.conform (RustGraphMain.parseArgs r {})
  | "print" :: r => RustGraphMain.printBack (RustGraphMain.parseArgs r {})
  | "profile" :: r => RustGraphMain.profileCommit (RustGraphMain.parseArgs r {})
  | "stats" :: r => RustGraphMain.stats (RustGraphMain.parseArgs r {})
  | "query" :: r => RustGraphMain.query (RustGraphMain.parseArgs r {})
  | "diff" :: r => RustGraphMain.diff (RustGraphMain.parseArgs r {})
  | "facts" :: r => RustGraphMain.factsCmd (RustGraphMain.parseArgs r {})
  | _ => do IO.eprintln "usage: noema-rust-graph check|build|verify|conform|print|stats|query|diff"; return 2
