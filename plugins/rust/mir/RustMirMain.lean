import NoemaShell.Shell
import RustMir.Store
/-!
# `noema-rust-mir`: Rust MIR in the Noema store (WG-6440)

```
noema-rust-mir check  FILE.nmrx...
noema-rust-mir commit --db DB [--batch N] [--reuse-check] [--message M] FILE.nmrx...
noema-rust-mir verify --db DB --blobs DIR
noema-rust-mir query  --db DB callers NAME | stdtop N
```

* `check`: decodes every blob (`RustMir.decode`), re-encodes it (`RustMir.encode`) and requires the bytes to be
  identical to the file.  A refusal prints the byte offset and the construct.  No store.
* `commit`: through the JSON-RPC API of a Noema server over the store database `--db`: first the type
  declarations, then per crate one `rust.mir.crate:<crate>` value (the tables) and one `rust.mir.bodies:...` value per
  module, `--batch` objects (default 5000, across crates) per `txn.commit`.  With `--reuse-check` it first hashes the head
  revision's objects and reports how many of the objects it sends are already there at the same content id.
* `verify`: reads every crate back from the head revision (tables and bodies), rebuilds it, encodes it and
  compares the bytes with `DIR/<crate>.<type>.nmrx`; also reads one object per kind through `object.get`.
* `query`: answers from the stored bodies: `callers NAME` (every body that calls the item whose unique path or
  readable path is NAME, with call-site counts), `stdtop N` (the N std items called from most bodies).

Everything that decides what is stored is pure (`RustMir.Store`); this file only moves bytes.
-/
open Noema Noema.Json Noema.Api NoemaShell

namespace RustMirMain

/-! ## Check -/

structure Counts where
  bodies : Nat := 0
  promoted : Nat := 0
  callees : Nat := 0
  instances : Nat := 0
  statements : Nat := 0
  terminators : Nat := 0
  locals : Nat := 0
  types : Nat := 0
  defs : Nat := 0
  strings : Nat := 0

def Counts.add (a b : Counts) : Counts :=
  { bodies := a.bodies + b.bodies, promoted := a.promoted + b.promoted, callees := a.callees + b.callees, instances := a.instances + b.instances, statements := a.statements + b.statements,
    terminators := a.terminators + b.terminators, locals := a.locals + b.locals, types := a.types + b.types,
    defs := a.defs + b.defs, strings := a.strings + b.strings }

def countsOf (c : RustMir.Crate) : Counts :=
  { bodies := c.bodies.length, promoted := c.promoted.length, callees := c.callees.length, instances := c.instances.length,
    statements := c.bodies.foldl (fun n b => b.blocks.foldl (fun n k => n + k.stmts.length) n) 0,
    terminators := c.bodies.foldl (fun n b => n + b.blocks.length) 0,
    locals := c.bodies.foldl (fun n b => n + b.locals.length) 0,
    types := c.types.length, defs := c.defs.length, strings := c.strings.length }

def renderErr (e : RustMir.Err) : String :=
  s!"offset {e.pos}: {e.what}" ++ (if e.path.isEmpty then "" else s!" (item indices, innermost first: {e.path})")

/-- The first offset where two byte arrays differ. -/
def firstDiff (a b : ByteArray) : Nat :=
  (List.range (min a.size b.size)).find? (fun i => a[i]? != b[i]?) |>.getD (min a.size b.size)

def checkOne (path : String) : IO (Option Counts × Nat × Nat × Nat) := do
  let raw ← IO.FS.readBinFile path
  let t0 ← IO.monoMsNow
  match RustMir.decode raw with
  | .error e =>
    IO.println s!"{path}: REFUSED at {renderErr e}"
    return (none, raw.size, 0, 0)
  | .ok c =>
    let t1 ← IO.monoMsNow
    let out := RustMir.encode c
    let t2 ← IO.monoMsNow
    let k := countsOf c
    if out == raw then
      IO.println s!"{path}: identical ({raw.size} bytes; {k.bodies} bodies, {k.promoted} promoted, {k.callees} callees, {k.instances} instances, {k.statements} statements, {k.terminators} terminators, {k.types} types, {k.defs} defs, {k.strings} strings; decode {t1 - t0} ms, encode {t2 - t1} ms)"
      return (some k, raw.size, t1 - t0, t2 - t1)
    else
      IO.println s!"{path}: MISMATCH (sizes {raw.size} / {out.size}, first difference at byte {firstDiff raw out})"
      return (none, raw.size, t1 - t0, t2 - t1)

def check (files : List String) : IO UInt32 := do
  let mut total : Counts := {}
  let mut ok := 0
  let mut bytes := 0
  let mut decMs := 0
  let mut encMs := 0
  for f in files do
    let (r, n, d, e) ← checkOne f
    bytes := bytes + n
    decMs := decMs + d
    encMs := encMs + e
    if let some k := r then
      ok := ok + 1
      total := total.add k
  IO.println s!"blobs {files.length}: identical {ok}, not identical {files.length - ok}"
  IO.println s!"total {bytes} bytes, {total.bodies} bodies, {total.promoted} promoted, {total.callees} callees, {total.instances} instances, {total.statements} statements, {total.terminators} terminators, {total.locals} locals, {total.types} types, {total.defs} defs, {total.strings} strings"
  IO.println s!"time: decode {decMs} ms, encode {encMs} ms"
  return if ok == files.length then 0 else 1

/-! ## The API -/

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
  blobs : String := ""
  batch : Nat := 5000
  reuseCheck : Bool := false
  message : String := "WG-6440: Rust MIR as value objects"
  rest : List String := []

def parseArgs : List String → Cfg → Cfg
  | "--db" :: v :: r, c => parseArgs r { c with db := v }
  | "--blobs" :: v :: r, c => parseArgs r { c with blobs := v }
  | "--batch" :: v :: r, c => parseArgs r { c with batch := v.toNat?.getD c.batch }
  | "--reuse-check" :: r, c => parseArgs r { c with reuseCheck := true }
  | "--message" :: v :: r, c => parseArgs r { c with message := v }
  | x :: r, c => parseArgs r { c with rest := c.rest ++ [x] }
  | [], c => c

def chunks (n : Nat) (xs : List α) : List (List α) :=
  go (xs.length + 1) xs
where
  go : Nat → List α → List (List α)
    | 0, _ => []
    | _, [] => []
    | f + 1, ys => ys.take (max n 1) :: go f (ys.drop (max n 1))

/-! ## Commit -/

/-- The objects of one crate: the tables, then one group of bodies per module (in order of first appearance). -/
def crateObjects (c : RustMir.Crate) : Except String (List (ObjId × SemObject) × List (ObjId × SemObject)) := do
  let t := c.tables
  let cname := t.name
  if cname.isEmpty then throw "crate name is not in the strings table"
  let str (i : Nat) : String := RustMir.utf8 (t.strings.getD i ByteArray.empty)
  let tableObj : ObjId × SemObject := (RustMir.crateObjId cname, .value ⟨RustMir.tablesTy, t.toD⟩)
  let promObj : ObjId × SemObject :=
    (RustMir.promotedGroupId cname, .value ⟨RustMir.promotedGroupTy, RustMir.PromotedGroup.toD c.promoted⟩)
  let calleeObj : ObjId × SemObject :=
    (RustMir.calleeGroupId cname, .value ⟨RustMir.calleeGroupTy, RustMir.CalleeGroup.toD c.callees⟩)
  let instObj : ObjId × SemObject :=
    (RustMir.instanceGroupId cname, .value ⟨RustMir.instanceGroupTy, RustMir.InstanceGroup.toD c.instances c.adtProjs⟩)
  let mut order : Array String := #[]
  let mut groups : Std.HashMap String (Array (Nat × RustMir.Body)) := {}
  let mut n := 0
  for b in c.bodies do
    let some d := t.defs[b.def_]? | throw s!"body {n}: def index {b.def_} out of range"
    let m := RustMir.moduleOf (str d.path)
    match groups[m]? with
    | some g => groups := groups.insert m (g.push (n, b))
    | none => order := order.push m; groups := groups.insert m #[(n, b)]
    n := n + 1
  let objs := order.toList.map fun m =>
    (RustMir.bodyGroupId cname m, SemObject.value ⟨RustMir.bodyGroupTy, RustMir.BodyGroup.toD (groups.getD m #[]).toList⟩)
  return ([tableObj, promObj, calleeObj, instObj], objs)

def commit (c : Cfg) (files : List String) : IO UInt32 := do
  let tStart ← IO.monoMsNow
  let (db, sv0) ← openServer c.db
  let hooks := dbHooks db
  let (rows0, bytes0) ← storeCounts db
  let tOpen ← IO.monoMsNow
  -- content ids of the head revision (only for the reuse report)
  let mut existing : Std.HashMap String String := {}
  if c.reuseCheck then
    if let some r := sv0.api.store.head Store.mainBranch then
      if let some rv := sv0.api.store.getRev r then
        for (id, o) in rv.snapshot.entries do
          existing := existing.insert id (Hash.contentIdOf o).hex
  let tHash ← IO.monoMsNow
  let mut st := sv0
  let mut n := 1
  let mut sent := 0
  let mut reused := 0
  let mut sentBytes := 0
  let mut decodeMs := 0
  let mut modelMs := 0
  let mut commitMs := 0
  let mut bodiesN := 0
  let mut srcBytes := 0
  let send (st : Server) (n : Nat) (grp : List (ObjId × SemObject)) : IO (Server × Nat × Nat × Nat) := do
    let ops := grp.map fun (id, o) => J.obj [("put", .arr [.str id, encObject o])]
    let params := J.obj [("message", .str c.message), ("ops", .arr ops)]
    let bytes := (req n "txn.commit" params).utf8ByteSize
    let k0 ← IO.monoMsNow
    let (st', r) ← call hooks st n "txn.commit" params
    let k1 ← IO.monoMsNow
    match r with
    | .error e => do IO.eprintln s!"commit failed: {e}"; Sqlite.close db; IO.Process.exit 1
    | .ok _ => pure (st', bytes, k1 - k0, grp.length)
  -- types
  let (st1, b1, ms1, _) ← send st n RustMir.typeObjects
  st := st1; n := n + 1; sentBytes := sentBytes + b1; commitMs := commitMs + ms1; sent := sent + RustMir.typeObjects.length
  let mut pending : List (ObjId × SemObject) := []
  for f in files do
    let raw ← IO.FS.readBinFile f
    let t0 ← IO.monoMsNow
    let crate ← match RustMir.decode raw with
      | .ok c => pure c
      | .error e => do IO.eprintln s!"{f}: refused at {renderErr e}"; Sqlite.close db; return 1
    let t1 ← IO.monoMsNow
    let (tables, bodies) ← match crateObjects crate with
      | .ok r => pure r
      | .error e => do IO.eprintln s!"{f}: {e}"; Sqlite.close db; return 1
    let t2 ← IO.monoMsNow
    decodeMs := decodeMs + (t1 - t0)
    modelMs := modelMs + (t2 - t1)
    srcBytes := srcBytes + raw.size
    bodiesN := bodiesN + bodies.length
    pending := pending ++ tables ++ bodies
    while pending.length ≥ c.batch do
      let grp := pending.take c.batch
      pending := pending.drop c.batch
      if c.reuseCheck then
        for (id, o) in grp do
          if existing[id]? == some (Hash.contentIdOf o).hex then reused := reused + 1
      let (st', bytes, ms, cnt) ← send st n grp
      IO.eprintln s!"  txn {n}: {cnt} objects, {bytes} bytes, {ms} ms"
      st := st'; n := n + 1; sentBytes := sentBytes + bytes; commitMs := commitMs + ms; sent := sent + cnt
    IO.eprintln s!"  {f}: {bodies.length} bodies; decode {t1 - t0} ms, model {t2 - t1} ms; commit so far {commitMs} ms"
  unless pending.isEmpty do
    if c.reuseCheck then
      for (id, o) in pending do
        if existing[id]? == some (Hash.contentIdOf o).hex then reused := reused + 1
    let (st', bytes, ms, cnt) ← send st n pending
    IO.eprintln s!"  txn {n}: {cnt} objects, {bytes} bytes, {ms} ms"
    st := st'; n := n + 1; sentBytes := sentBytes + bytes; commitMs := commitMs + ms; sent := sent + cnt
  let (rows1, bytes1) ← storeCounts db
  let dbSize ← fileSize c.db
  IO.println s!"open and load the store: {tOpen - tStart} ms (then {tHash - tOpen} ms to hash the head revision for the reuse report)"
  IO.println s!"decode: {files.length} blobs, {srcBytes} bytes, {decodeMs} ms; value objects built: {modelMs} ms"
  IO.println s!"commit: {n - 1} transactions, {sent} objects ({bodiesN} bodies, {sentBytes} bytes of requests), {commitMs} ms (txn.commit including persistence)"
  if c.reuseCheck then IO.println s!"reuse: {reused} of {sent - RustMir.typeObjects.length} crate objects were already in the head revision at the same content id"
  IO.println s!"store: object rows {rows0} -> {rows1} (+{rows1 - rows0}), object bytes {bytes0} -> {bytes1}, database file {dbSize} bytes"
  Sqlite.close db
  return 0

/-! ## Reading the store -/

/-- The value objects of the head revision whose id starts with `pre`. -/
def headValues (sv : Server) (pre : String) : Except String (List (String × DataVal)) := do
  let some r := sv.api.store.head Store.mainBranch | throw "no head revision"
  let some rv := sv.api.store.getRev r | throw "no head revision"
  return rv.snapshot.entries.filterMap fun (id, o) =>
    match o with
    | .value vd => if id.startsWith pre then some (id, vd.val) else none
    | _ => none

/-- Every stored crate: its tables and its bodies in blob order. -/
def storedCrates (sv : Server) : Except String (List (String × RustMir.Tables × List RustMir.Body × List RustMir.PromotedBody × List RustMir.CalleeDef ×
    (List RustMir.InstanceBody × List RustMir.AdtProj))) := do
  let tables ← headValues sv "rust.mir.crate:"
  let groups ← headValues sv "rust.mir.bodies:"
  tables.mapM fun (id, d) => do
    let some t := RustMir.Tables.ofD d | throw s!"{id}: not a tables value"
    let cname := (id.drop "rust.mir.crate:".length).toString
    let pre := "rust.mir.bodies:" ++ cname ++ ":"
    let mine := groups.filter fun (gid, _) => gid.startsWith pre
    let parsed ← mine.mapM fun (gid, gd) => do
      match RustMir.BodyGroup.ofD gd with
      | some bs => pure bs
      | none => throw s!"{gid}: not a body group value"
    let sorted := parsed.flatten.toArray.qsort (fun a b => a.1 < b.1)
    let promId := RustMir.promotedGroupId cname
    let proms ← match (← headValues sv "rust.mir.promoted:").find? (fun (gid, _) => gid == promId) with
      | some (_, pd) => match RustMir.PromotedGroup.ofD pd with
        | some ps => pure ps
        | none => throw s!"{promId}: not a promoted group value"
      | none => throw s!"{promId}: missing"
    let calId := RustMir.calleeGroupId cname
    let cals ← match (← headValues sv "rust.mir.callees:").find? (fun (gid, _) => gid == calId) with
      | some (_, cd) => match RustMir.CalleeGroup.ofD cd with
        | some cs => pure cs
        | none => throw s!"{calId}: not a callee group value"
      | none => throw s!"{calId}: missing"
    let instId := RustMir.instanceGroupId cname
    let insts ← match (← headValues sv "rust.mir.instances:").find? (fun (gid, _) => gid == instId) with
      | some (_, idd) => match RustMir.InstanceGroup.ofD idd with
        | some is => pure is
        | none => throw s!"{instId}: not an instance group value"
      | none => throw s!"{instId}: missing"
    return (cname, t, sorted.toList.map (·.2), proms, cals, insts)

def fetchValue (h : Rpc.Hooks) (st : Server) (id : String) : IO (Except String DataVal) := do
  let (_, r) ← call h st 2 "object.get" (.obj [("id", .str id)])
  match r with
  | .error e => return .error e
  | .ok j =>
    match j.get? "object" with
    | none => return .error s!"{id}: no object"
    | some oj =>
      match decObject oj with
      | .ok (.value d) => return .ok d.val
      | .ok _ => return .error s!"{id}: not a value object"
      | .error e => return .error s!"{id}: {e}"

def verify (c : Cfg) : IO UInt32 := do
  let t0 ← IO.monoMsNow
  let (db, sv) ← openServer c.db
  let h := dbHooks db
  let t1 ← IO.monoMsNow
  let crates ← match storedCrates sv with
    | .ok cs => pure cs
    | .error e => do IO.eprintln e; Sqlite.close db; return 1
  let t2 ← IO.monoMsNow
  let mut ok := 0
  let mut bad : Array String := #[]
  let mut bytes := 0
  for (cname, t, bodies, proms, cals, insts) in crates do
    let out := RustMir.encode (t.toCrate bodies proms cals insts.1 insts.2)
    let file := c.blobs ++ "/" ++ cname ++ ".lib.nmrx"
    let raw ← try (some <$> IO.FS.readBinFile file) catch _ => pure none
    match raw with
    | none => bad := bad.push s!"{cname}: cannot read {file}"
    | some r =>
      if out == r then ok := ok + 1; bytes := bytes + r.size
      else bad := bad.push s!"{cname}: re-encoded bytes differ from {file} (sizes {out.size} / {r.size}, first difference at {firstDiff r out})"
  let t3 ← IO.monoMsNow
  -- one object of each kind through the API
  let mut apiBad : Array String := #[]
  let mut apiOk := 0
  if let some (cname, _, _, _, _, _) := crates.head? then
    match ← fetchValue h sv (RustMir.crateObjId cname) with
    | .ok d => if (RustMir.Tables.ofD d).isSome then apiOk := apiOk + 1 else apiBad := apiBad.push "object.get tables: not a tables value"
    | .error e => apiBad := apiBad.push e
    match (headValues sv ("rust.mir.bodies:" ++ cname ++ ":")) with
    | .ok ((gid, _) :: _) =>
      match ← fetchValue h sv gid with
      | .ok d => if (RustMir.BodyGroup.ofD d).isSome then apiOk := apiOk + 1 else apiBad := apiBad.push "object.get group: not a body group value"
      | .error e => apiBad := apiBad.push e
    | _ => apiBad := apiBad.push "no body group objects"
  let t4 ← IO.monoMsNow
  IO.println s!"verify: {crates.length} crates in the store, {ok} re-encode to identical bytes ({bytes} bytes), mismatches {bad.size}"
  for m in bad do IO.println s!"  {m}"
  IO.println s!"object.get spot checks: {apiOk} read back as the model's values, failures {apiBad.size}"
  for m in apiBad do IO.println s!"  {m}"
  IO.println s!"time: open and load {t1 - t0} ms, read crates out of the snapshot {t2 - t1} ms, rebuild + encode + compare {t3 - t2} ms, object.get {t4 - t3} ms"
  Sqlite.close db
  return if bad.isEmpty && apiBad.isEmpty && !crates.isEmpty then 0 else 1

/-! ## Queries -/

open RustMir in
/-- The def a call terminator's resolution names, if it names one. -/
def targetOf : Resolution → Option Nat
  | .item d _ | .virtual_ d _ _ | .generic d _ | .intrinsic d _ | .shim _ d _ => some d
  | _ => none

open RustMir in
/-- Every call (and tail call) of a body: callee def and how many sites reach it. -/
def callsOf (b : Body) : List Nat :=
  b.blocks.filterMap fun k =>
    match k.term.kind with
    | .call _ _ _ _ _ _ r => targetOf r
    | .tailCall _ _ r => targetOf r
    | _ => none

structure CallerHit where
  crate : String
  caller : String
  sites : Nat

def callers (sv : Server) (name : String) : Except String (List CallerHit × Nat) := do
  let crates ← storedCrates sv
  let mut hits : Array CallerHit := #[]
  let mut scanned := 0
  for (cname, t, bodies, _, _) in crates do
    let str (i : Nat) : String := RustMir.utf8 (t.strings.getD i ByteArray.empty)
    let wanted : Std.HashSet Nat := (List.range t.defs.length).foldl
      (fun s i => match t.defs[i]? with
        | some d => if str d.path == name || str d.display == name then s.insert i else s
        | none => s) {}
    scanned := scanned + bodies.length
    if wanted.isEmpty then continue
    for b in bodies do
      let n := (callsOf b).filter wanted.contains |>.length
      if n > 0 then
        let callerPath := match t.defs[b.def_]? with | some d => str d.path | none => s!"def {b.def_}"
        hits := hits.push ⟨cname, callerPath, n⟩
  return (hits.toList, scanned)

structure StdHit where
  display : String
  cls : Nat
  bodies : Nat
  sites : Nat

def stdTop (sv : Server) : Except String (List StdHit × Nat) := do
  let crates ← storedCrates sv
  let mut acc : Std.HashMap String StdHit := {}
  let mut scanned := 0
  for (_, t, bodies, _, _) in crates do
    let str (i : Nat) : String := RustMir.utf8 (t.strings.getD i ByteArray.empty)
    scanned := scanned + bodies.length
    for b in bodies do
      let mut mine : Std.HashMap Nat Nat := {}
      for d in callsOf b do
        match t.defs[d]? with
        | some r => if r.cls.val == 2 || r.cls.val == 3 then mine := mine.insert d (mine.getD d 0 + 1)
        | none => pure ()
      for (d, k) in mine.toList do
        if let some r := t.defs[d]? then
          let key := str r.display
          let old := acc.getD key ⟨key, r.cls.val, 0, 0⟩
          acc := acc.insert key { old with bodies := old.bodies + 1, sites := old.sites + k }
  return (acc.toList.map (·.2), scanned)

def query (c : Cfg) : IO UInt32 := do
  let t0 ← IO.monoMsNow
  let (db, sv) ← openServer c.db
  let t1 ← IO.monoMsNow
  let code ← match c.rest with
    | ["callers", name] =>
      match callers sv name with
      | .error e => do IO.eprintln e; pure 1
      | .ok (hits, scanned) =>
        let t2 ← IO.monoMsNow
        let sorted := hits.toArray.qsort fun a b => a.crate < b.crate || (a.crate == b.crate && a.caller < b.caller)
        for h in sorted do IO.println s!"{h.crate}\t{h.caller}\t{h.sites} call sites"
        IO.println s!"callers of {name}: {hits.length} bodies, {hits.foldl (fun a h => a + h.sites) 0} call sites, {scanned} bodies scanned"
        IO.println s!"time: open and load the store {t1 - t0} ms, query {t2 - t1} ms"
        pure 0
    | ["stdtop", n] =>
      match stdTop sv with
      | .error e => do IO.eprintln e; pure 1
      | .ok (hits, scanned) =>
        let t2 ← IO.monoMsNow
        let sorted := hits.toArray.qsort fun a b => a.bodies > b.bodies || (a.bodies == b.bodies && a.display < b.display)
        for h in sorted.toList.take (n.toNat?.getD 20) do
          IO.println s!"{h.bodies}\t{h.sites}\tclass {h.cls}\t{h.display}"
        IO.println s!"std items called: {hits.length} distinct, {scanned} bodies scanned"
        IO.println s!"time: open and load the store {t1 - t0} ms, query {t2 - t1} ms"
        pure 0
    | _ => do IO.eprintln "usage: query callers NAME | query stdtop N"; pure 2
  Sqlite.close db
  return code

end RustMirMain

def main (args : List String) : IO UInt32 := NoemaShell.Telemetry.withSwitch args fun args =>
  match args with
  | "check" :: files@(_ :: _) => RustMirMain.check files
  | "commit" :: r =>
    let c := RustMirMain.parseArgs r {}
    RustMirMain.commit c c.rest
  | "verify" :: r => RustMirMain.verify (RustMirMain.parseArgs r {})
  | "query" :: r => RustMirMain.query (RustMirMain.parseArgs r {})
  | _ => do
    IO.eprintln "usage: noema-rust-mir check|commit|verify|query (see RustMirMain.lean)"
    return 2
