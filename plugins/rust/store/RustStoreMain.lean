import NoemaShell.Shell
import RustSyntax.Bundle
import RustStore.Model
/-!
# `noema-rust-store`: Rust source in the Noema store (WG-6419)

Every request goes through the JSON-RPC API of a Noema server over a store database (`--db`).

```
noema-rust-store commit --db DB --bundle FILE.rsyb --kinds KINDS.md [--batch N] [--skip K] [--limit N] [--message M]
noema-rust-store print  --db DB --base DIR [--out DIR]
noema-rust-store query  --db DB impls TRAIT | kind NAME
```

* `commit`: commits the grammar's kind table (`rust.kinds`), the four syntax types and one value object per
  file of the bundle (`rust.file:<path>`), one `txn.commit` per batch of files.  Before sending, each file's
  value is read back to a tree and its RSYN encoding must equal the exporter's blob.  Reports, per run, how
  many objects already existed at the same content id (an unchanged file is the same object), the database's
  object rows and its size.
* `print`: reads every `rust.file:*` object through `object.get`, prints it back and compares the bytes with
  `<base>/<path>`; `--out` also writes the printed files.
* `query`: answers from the stored trees, without the exporter or the source files.
-/
open Noema Noema.Json Noema.Api NoemaShell RustSyntax RustStore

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

structure Cfg where
  db : String := ""
  bundle : String := ""
  kinds : String := ""
  base : String := ""
  out : String := ""
  batch : Nat := 50
  skip : Nat := 0
  limit : Nat := 1000000000
  message : String := "WG-6419: Rust syntax trees as value objects"
  rest : List String := []

def parseArgs : List String → Cfg → Cfg
  | "--db" :: v :: r, c => parseArgs r { c with db := v }
  | "--bundle" :: v :: r, c => parseArgs r { c with bundle := v }
  | "--kinds" :: v :: r, c => parseArgs r { c with kinds := v }
  | "--base" :: v :: r, c => parseArgs r { c with base := v }
  | "--out" :: v :: r, c => parseArgs r { c with out := v }
  | "--batch" :: v :: r, c => parseArgs r { c with batch := v.toNat?.getD c.batch }
  | "--skip" :: v :: r, c => parseArgs r { c with skip := v.toNat?.getD c.skip }
  | "--limit" :: v :: r, c => parseArgs r { c with limit := v.toNat?.getD c.limit }
  | "--message" :: v :: r, c => parseArgs r { c with message := v }
  | x :: r, c => parseArgs r { c with rest := c.rest ++ [x] }
  | [], c => c

/-- The kind names of `rsyn-export kinds`, by code: the text between the first and the last backtick of
every table row. -/
def parseKinds (text : String) : Except String (List String) := do
  let mut names : Array String := #[]
  for line in text.splitOn "\n" do
    let l := line.trimAscii.toString
    if l.startsWith "| " then
      let fields := (l.splitOn "|").map (·.trimAscii.toString)
      match fields[1]?.bind String.toNat? with
      | none => pure ()
      | some code =>
        let parts := l.splitOn "`"
        if parts.length < 3 then throw s!"kinds row without a name: {l}"
        let name := String.intercalate "`" ((parts.drop 1).take (parts.length - 2))
        if code != names.size then throw s!"kinds table out of order at {code}"
        names := names.push name
  return names.toList

/-- `xs` in consecutive chunks of `n` (the last may be shorter). -/
def chunks (n : Nat) (xs : List α) : List (List α) :=
  go (xs.length + 1) xs
where
  go : Nat → List α → List (List α)
    | 0, _ => []
    | _, [] => []
    | f + 1, ys => ys.take (max n 1) :: go f (ys.drop (max n 1))

/-- One request through the API; the response's `result`, or the error text. -/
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

/-! ## commit -/

def commit (c : Cfg) : IO UInt32 := do
  let bundleRaw ← IO.FS.readBinFile c.bundle
  let entries ← match decodeBundle bundleRaw with
    | .ok es => pure es
    | .error m => do IO.eprintln s!"bundle: {m}"; return 1
  let kindNames ← match parseKinds (← IO.FS.readFile c.kinds) with
    | .ok ns => pure ns
    | .error m => do IO.eprintln s!"kinds: {m}"; return 1
  -- the store
  let (db, sv0) ← openServer c.db
  let hooks := dbHooks db
  let (rows0, bytes0) ← storeCounts db
  let head := sv0.api.store.head Store.mainBranch
  let existing (id : ObjId) : Option String := do
    let r ← head
    let rv ← sv0.api.store.getRev r
    let o ← rv.snapshot.get? id
    some (Hash.contentIdOf o).hex
  let kindsObj : ObjId × SemObject := (kindsId, .value ⟨namesTy, namesD kindNames⟩)
  let schema := typeObjects ++ [kindsObj]
  let mut st := sv0
  let mut n := 1
  let mut reused := 0
  let mut sent := 0
  let mut sentBytes := 0
  let mut srcBytes := 0
  let mut modelMs := 0
  let mut commitMs := 0
  -- the first transaction: types and the kind table; then one transaction per batch of files.  A batch's
  -- value objects are made from the exporter's blobs (each read back to its blob), sent and dropped.
  let batches : List (List Entry) := chunks c.batch ((entries.toList.drop c.skip).take c.limit)
  let mut pending : List (List (ObjId × SemObject)) := [schema]
  for b in batches do
    let m0 ← IO.monoMsNow
    let mut objs : Array (ObjId × SemObject) := #[]
    for e in b do
      match decode e.blob with
      | .error m => do IO.eprintln s!"{e.path}: decode: {m}"; return 1
      | .ok t =>
        if t.kindCount != kindNames.length then do IO.eprintln s!"{e.path}: kind count {t.kindCount} differs from the table"; return 1
        match treeToData t with
        | none => do IO.eprintln s!"{e.path}: not a single tree"; return 1
        | some d =>
          match dataToTree d with
          | some t' => if encode t' != e.blob then do IO.eprintln s!"{e.path}: model does not read back to the blob"; return 1
          | none => do IO.eprintln s!"{e.path}: model does not read back"; return 1
          srcBytes := srcBytes + t.sourceLen
          objs := objs.push (fileId e.path, .value ⟨fileTy, d⟩)
    let m1 ← IO.monoMsNow
    modelMs := modelMs + (m1 - m0)
    pending := pending ++ [objs.toList]
    for grp in pending do
      let ops := grp.map fun (id, o) => J.obj [("put", .arr [.str id, encObject o])]
      for (id, o) in grp do
        if existing id == some (Hash.contentIdOf o).hex then reused := reused + 1
      sent := sent + grp.length
      let params := J.obj [("message", .str c.message), ("ops", .arr ops)]
      sentBytes := sentBytes + (req n "txn.commit" params).utf8ByteSize
      let k0 ← IO.monoMsNow
      let (st', r) ← call hooks st n "txn.commit" params
      let k1 ← IO.monoMsNow
      commitMs := commitMs + (k1 - k0)
      IO.eprintln s!"  txn {n}: {grp.length} objects, {(req n "txn.commit" params).utf8ByteSize} bytes, {k1 - k0} ms, model so far {modelMs} ms"
      n := n + 1
      match r with
      | .error e => do IO.eprintln s!"commit failed: {e}"; Sqlite.close db; return 1
      | .ok _ => st := st'
    pending := []
  let (rows1, bytes1) ← storeCounts db
  let dbSize ← fileSize c.db
  IO.println s!"model: {entries.size} files, {srcBytes} source bytes, {modelMs} ms (RSYN blob to value object and back, blobs compared)"
  IO.println s!"commit: {n - 1} transactions, {sent} objects ({sentBytes} bytes of requests), {commitMs} ms (txn.commit including persistence)"
  IO.println s!"reuse: {reused} of {sent} objects were already in the head revision at the same content id"
  IO.println s!"store: object rows {rows0} -> {rows1} (+{rows1 - rows0}), object bytes {bytes0} -> {bytes1}, database file {dbSize} bytes"
  Sqlite.close db
  return 0

/-! ## reading the store -/

def fileIds (h : Rpc.Hooks) (st : Server) : IO (Except String (List String)) := do
  let mut ids : Array String := #[]
  let mut off := 0
  let mut s := st
  repeat
    let (s', r) ← call h s 1 "object.list" (.obj [("prefix", .str "rust.file:"), ("offset", .num off), ("limit", .num 200)])
    s := s'
    match r with
    | .error e => return .error e
    | .ok j =>
      let page := match j.get? "objects" with | some (.arr xs) => xs | _ => []
      for o in page do
        if let some (.str id) := o.get? "id" then ids := ids.push id
      off := off + page.length
      let more := match (j.get? "page").bind (·.get? "more") with | some (.bool b) => b | _ => false
      if page.isEmpty || !more then break
  return .ok ids.toList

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

def stripPrefix (id : String) : String := (id.drop "rust.file:".length).toString

/-! ## print -/

def printBack (c : Cfg) : IO UInt32 := do
  let (db, sv) ← openServer c.db
  let h := dbHooks db
  let t0 ← IO.monoMsNow
  let ids ← match ← fileIds h sv with
    | .ok xs => pure xs
    | .error e => do IO.eprintln e; return 1
  let mut fetchMs := 0
  let mut printMs := 0
  let mut files := 0
  let mut bytes := 0
  let mut bad : Array String := #[]
  for id in ids do
    let a ← IO.monoMsNow
    let v ← fetchValue h sv id
    let b ← IO.monoMsNow
    match v with
    | .error e => bad := bad.push e
    | .ok d =>
      match dataToTree d with
      | none => bad := bad.push s!"{id}: value is not a syntax tree"
      | some t =>
        let out := print t
        let z ← IO.monoMsNow
        printMs := printMs + (z - b)
        let path := stripPrefix id
        let src ← try (some <$> IO.FS.readBinFile (c.base ++ "/" ++ path)) catch _ => pure none
        match src with
        | none => bad := bad.push s!"{path}: cannot read the original"
        | some s =>
          if s != out then bad := bad.push s!"{path}: printed bytes differ ({out.size} vs {s.size})"
          else
            files := files + 1
            bytes := bytes + s.size
        unless c.out.isEmpty do
          let dest : System.FilePath := c.out ++ "/" ++ path
          if let some p := dest.parent then IO.FS.createDirAll p
          IO.FS.writeBinFile dest out
    fetchMs := fetchMs + (b - a)
  let t1 ← IO.monoMsNow
  IO.println s!"print: {ids.length} file objects in the store, {files} identical to the originals ({bytes} bytes), mismatches {bad.size}"
  IO.println s!"time: total {t1 - t0} ms (object.get and decode {fetchMs} ms, tree to bytes {printMs} ms)"
  for m in bad do IO.println s!"  {m}"
  Sqlite.close db
  return if bad.isEmpty && !ids.isEmpty then 0 else 1

/-! ## query -/

def kindTable (h : Rpc.Hooks) (st : Server) : IO (Except String (Array String)) := do
  match ← fetchValue h st kindsId with
  | .error e => return .error e
  | .ok d => match namesOf (d.size + 1) d [] with
    | some ns => return .ok ns.toArray
    | none => return .error "rust.kinds is not a name table"

/-- The file objects of the head revision, with their trees as stored (no parsing, no JSON). -/
def headFiles (sv : Server) : Except String (Array String × List (String × DataVal)) := do
  let some r := sv.api.store.head Store.mainBranch | throw "no head revision"
  let some rv := sv.api.store.getRev r | throw "no head revision"
  let names ← match rv.snapshot.get? kindsId with
    | some (.value vd) => match namesOf (vd.val.size + 1) vd.val [] with
      | some ns => pure ns.toArray
      | none => throw "rust.kinds is not a name table"
    | _ => throw "no rust.kinds object in the head revision"
  let files := rv.snapshot.entries.filterMap fun (id, o) =>
    match o with
    | .value vd => if id.startsWith "rust.file:" then some (stripPrefix id, vd.val) else none
    | _ => none
  return (names, files)

/-- The query methods of the plugin, answered from the stored trees of the head revision. -/
def queryMethods : List (String × String × (Server → J → IO (Except (Int × String × J) J))) :=
  [("rust.impls", "Every `impl <Trait> for <Type>` in the head revision's Rust files: {trait}.",
    fun sv j => do
      let some (.str trait) := j.get? "trait" | return .error (-32602, "trait must be a string", .null)
      match headFiles sv with
      | .error e => return .error (-32603, e, .null)
      | .ok (names, files) =>
        let nameOf (k : Nat) : String := names[k]?.getD ""
        let hits := files.filterMap fun (p, d) =>
          match implsOf nameOf trait d with
          | [] => none
          | hs => some (p, hs)
        let rows := hits.flatMap fun (p, hs) => hs.map fun h =>
          J.obj [("file", .str p), ("offset", .num h.offset), ("trait", .str h.trait), ("type", .str h.selfTy)]
        return .ok (J.obj [("trait", .str trait), ("count", .num rows.length), ("files", .num hits.length),
          ("scanned", .num files.length), ("impls", .arr rows)])),
   ("rust.kind", "Files holding nodes of a grammar kind, with counts: {kind}.",
    fun sv j => do
      let some (.str kname) := j.get? "kind" | return .error (-32602, "kind must be a string", .null)
      match headFiles sv with
      | .error e => return .error (-32603, e, .null)
      | .ok (names, files) =>
        let codes := (List.range names.size).filter fun k => names[k]? == some kname
        if codes.isEmpty then return .error (-32602, s!"no node kind named {kname}", .null)
        let rows := files.filterMap fun (p, d) =>
          let n := codes.foldl (fun a k => a + countKind k d) 0
          if n > 0 then some (n, p) else none
        let sorted := rows.toArray.qsort (fun a b => a.1 > b.1 || (a.1 == b.1 && a.2 < b.2))
        return .ok (J.obj [("kind", .str kname), ("nodes", .num (rows.foldl (fun a r => a + r.1) 0)),
          ("files", .num rows.length), ("scanned", .num files.length),
          ("byFile", .arr (sorted.toList.map fun (n, p) => J.obj [("file", .str p), ("count", .num n)]))]))]

def query (c : Cfg) : IO UInt32 := do
  let t0 ← IO.monoMsNow
  let (db, sv) ← openServer c.db
  let h : Rpc.Hooks := { dbHooks db with shell := queryMethods }
  let t1 ← IO.monoMsNow
  let (method, params) ← match c.rest with
    | ["impls", trait] => pure ("rust.impls", J.obj [("trait", .str trait)])
    | ["kind", kname] => pure ("rust.kind", J.obj [("kind", .str kname)])
    | _ => do IO.eprintln "usage: query impls TRAIT | query kind NAME"; return 2
  let (_, r) ← call h sv 1 method params
  let t2 ← IO.monoMsNow
  Sqlite.close db
  match r with
  | .error e => do IO.eprintln e; return 1
  | .ok j =>
    let arr (k : String) : List J := match j.get? k with | some (.arr xs) => xs | _ => []
    let s (x : J) (k : String) : String := match x.get? k with | some (.str v) => v | some (.num n) => toString n | _ => "?"
    for x in arr "impls" do IO.println s!"{s x "file"}@{s x "offset"}: impl {s x "trait"} for {s x "type"}"
    for x in arr "byFile" do IO.println s!"{s x "count"}	{s x "file"}"
    let what := if method == "rust.impls" then s!"{s j "count"} impls" else s!"{s j "nodes"} nodes"
    IO.println s!"{method}: {what} in {s j "files"} of {s j "scanned"} files"
    IO.println s!"time: open and load the store {t1 - t0} ms, query {t2 - t1} ms"
    return 0

def main (args : List String) : IO UInt32 := NoemaShell.Telemetry.withSwitch args fun args =>
  match args with
  | "commit" :: r => commit (parseArgs r {})
  | "print" :: r => printBack (parseArgs r {})
  | "query" :: r => query (parseArgs r {})
  | _ => do IO.eprintln "usage: noema-rust-store commit|print|query (see RustStoreMain.lean)"; return 2
