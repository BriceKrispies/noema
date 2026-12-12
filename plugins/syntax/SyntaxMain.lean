import NoemaShell.Shell
import SyntaxLang.All
import SyntaxLang.Seed
/-!
# `noema-syntax`: layer-1 source files in the Noema store (WG-6475)

Every request goes through the JSON-RPC API of a Noema server over a store database (`--db`).  The exporter
(`plugins/syntax/exporter`, `nsyn-export`) runs separately, under the sandbox; this tool takes what it wrote.

```
noema-syntax commit  --db DB --repo NAME --commit REV --base DIR --files LSFILES --bundle B.nsyb
                     --refusals R.tsv --kinds DIR [--since OLDREV] [--batch N] [--message M]
noema-syntax print   --db DB --repo NAME --base DIR [--out DIR]
noema-syntax seed-export  --db DB --repo NAME --out FILE [--commit REV]
noema-syntax seed-compile --in FILE --out DIR
noema-syntax census  --db DB --repo NAME [--list]
noema-syntax query   --db DB (files|items) [--grammar G] [--kind K] [--limit N]
noema-syntax plugins [--exporter DESCRIBE.jsonl]
```

* `commit`: for every file of `LSFILES` (the NUL-separated output of `git ls-files -s -z`, run in the repository
  at `REV`), reads its bytes from `BASE`, takes its tree from the bundle when a plugin claims it and the
  exporter trusted it, and stores a `syn.File` (or the exact bytes as a `syn.Raw` with the named reason),
  the ingest's source object (repository, commit, path, mode, git blob id, SHA-256, bytes) and the commit's census.  Nothing is dropped.
  With `--since OLDREV` (a commit whose census the store holds) the commit is incremental: a file whose source
  object (mode, path and the blob of its bytes) is unchanged keeps its census entry, so the bundle need only hold
  the changed files, and a changed file the bundle does not hold is an error;
  the layer-1 and source objects of deleted files, and of the previous form of changed ones, are removed, as are
  the census of OLDREV and the region objects no file reaches any more.  `BASE` must be a clean checkout of REV;
  a file whose index blob is unchanged is not read.
  `--kinds DIR` holds `GRAMMAR.tsv`, the output of `nsyn-export kinds --grammar GRAMMAR`.
* `print`: reads the census, then every file back from the store, prints it and compares with `BASE`; the
  SHA-256 of the stored source must match the bytes too.
* `seed-export`: derives the native seed syntax (`SyntaxLang.Seed`, WG-6663) from the stored census:
  one self-contained text file from which `seed-compile` rebuilds the repository byte for byte,
  with no store and no originals.
* `seed-compile`: compiles a seed file into a directory (absent or empty), refusing the whole seed
  unless every printed file hashes to its recorded SHA-256.
* `census`: the levels and reasons of the stored census; `--list` also names every file that is not syntax.
* `query`: lists files or items of the head revision, across every language.
-/
open Noema Noema.Json Noema.Api NoemaShell Noema.Layer1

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
  repo : String := ""
  commit : String := ""
  since : String := ""
  base : String := ""
  files : String := ""
  bundle : String := ""
  refusals : String := ""
  kinds : String := ""
  out : String := ""
  exporter : String := ""
  infile : String := ""
  grammar : String := ""
  kind : String := ""
  batch : Nat := 50
  limit : Nat := 1000000000
  list : Bool := false
  message : String := "WG-6475: layer-1 source files"
  rest : List String := []

def parseArgs : List String → Cfg → Cfg
  | "--db" :: v :: r, c => parseArgs r { c with db := v }
  | "--repo" :: v :: r, c => parseArgs r { c with repo := v }
  | "--commit" :: v :: r, c => parseArgs r { c with commit := v }
  | "--base" :: v :: r, c => parseArgs r { c with base := v }
  | "--since" :: v :: r, c => parseArgs r { c with since := v }
  | "--files" :: v :: r, c => parseArgs r { c with files := v }
  | "--bundle" :: v :: r, c => parseArgs r { c with bundle := v }
  | "--refusals" :: v :: r, c => parseArgs r { c with refusals := v }
  | "--kinds" :: v :: r, c => parseArgs r { c with kinds := v }
  | "--out" :: v :: r, c => parseArgs r { c with out := v }
  | "--exporter" :: v :: r, c => parseArgs r { c with exporter := v }
  | "--in" :: v :: r, c => parseArgs r { c with infile := v }
  | "--grammar" :: v :: r, c => parseArgs r { c with grammar := v }
  | "--kind" :: v :: r, c => parseArgs r { c with kind := v }
  | "--batch" :: v :: r, c => parseArgs r { c with batch := v.toNat?.getD c.batch }
  | "--limit" :: v :: r, c => parseArgs r { c with limit := v.toNat?.getD c.limit }
  | "--message" :: v :: r, c => parseArgs r { c with message := v }
  | "--list" :: r, c => parseArgs r { c with list := true }
  | x :: r, c => parseArgs r { c with rest := c.rest ++ [x] }
  | [], c => c

def chunks (n : Nat) (xs : List α) : List (List α) :=
  go (xs.length + 1) xs
where
  go : Nat → List α → List (List α)
    | 0, _ => []
    | _, [] => []
    | f + 1, ys => ys.take (max n 1) :: go f (ys.drop (max n 1))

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

/-- The rows of `git ls-files -s -z`: `<mode> <blob> <stage>\t<path>`, NUL separated. -/
def parseLsFiles (raw : ByteArray) : Except String (List (String × String × String)) := do
  let text ← match String.fromUTF8? raw with
    | some t => pure t
    | none => throw "the file list is not UTF-8"
  let mut rows : Array (String × String × String) := #[]
  for ent in text.splitOn "\x00" do
    if ent.isEmpty then continue
    match ent.splitOn "\t" with
    | hdr :: pathParts =>
      let path := "\t".intercalate pathParts
      match hdr.splitOn " " with
      | mode :: blob :: _ => rows := rows.push (mode, blob, path)
      | [_] => throw s!"bad row {ent}"
      | [] => throw s!"bad row {ent}"
    | [] => throw s!"bad row {ent}"
  return rows.toList

/-- `grammar.tsv` rows `code TAB named TAB name`: the number of kinds. -/
def kindCountOf (text : String) : Nat := (kindTableOfTsv text).length

def kindNames (text : String) : List String := kindTableOfTsv text

def head? (sv : Server) : Option Snapshot := do
  let r ← sv.api.store.head Store.mainBranch
  let rv ← sv.api.store.getRev r
  some rv.snapshot

/-! ## commit -/

/-- `txn.commit` parameters for an ingest: the objects it writes or removes are authorized changes, since a new
commit of the source changes layer 1 by intent (an object whose content is unchanged needs no authority). -/
def txnParams (message : String) (ops : List J) (ids : List ObjId) : J :=
  J.obj [("message", .str message), ("ops", .arr ops), ("authorizedChanges", .arr (ids.map .str))]

/-- The region-child object ids a stored tree value names (`regionD` nodes), in order. -/
partial def regionRefs : DataVal → Array ObjId → Array ObjId
  | .lit _, acc => acc
  | .con t k args, acc =>
    let acc := if t == tNode && k == 5 then
        match args[1]? with
        | some (Noema.DataVal.lit (Noema.Lit.str s)) => acc.push s
        | _ => acc
      else acc
    args.foldl (fun a d => regionRefs d a) acc

/-- The region objects reachable from the given values through region nodes, nested regions included. -/
def reachRegions (snap : Snapshot) (roots : List DataVal) : Std.HashSet ObjId := Id.run do
  let mut seen : Std.HashSet ObjId := {}
  let mut work : Array ObjId := roots.foldl (fun a d => regionRefs d a) #[]
  let mut fuel := snap.entries.length + work.size + 1
  while fuel > 0 && !work.isEmpty do
    fuel := fuel - 1
    let id := work.back!
    work := work.pop
    if seen.contains id then continue
    seen := seen.insert id
    if let some (.value vd) := snap.get? id then work := regionRefs vd.val work
  return seen

def commit (c : Cfg) : IO UInt32 := do
  if c.repo.isEmpty || c.repo.contains ':' then do IO.eprintln "--repo NAME (no ':') is required"; return 2
  -- telemetry (WG-6711): the inputs, the store open, one `syntax.file` span per file (path, bytes, level), the
  -- classification and region split inside it, one `syntax.batch` stage per commit of a batch, and the census
  let ls ← match ← Telemetry.stage "syntax.files" (do pure (parseLsFiles (← IO.FS.readBinFile c.files))) with
    | .ok r => pure r
    | .error m => do IO.eprintln s!"files: {m}"; return 1
  -- the bundle is read once and indexed; each file's tree is cut from it when that file is reached (no second copy)
  let bundle ← Telemetry.stage "syntax.bundle.read" do
    let b ← if c.bundle.isEmpty then pure ByteArray.empty else IO.FS.readBinFile c.bundle
    Telemetry.attrNat "bytes" (fun _ => b.size)
    pure b
  let index ← if c.bundle.isEmpty then pure #[] else
    match ← Telemetry.stagePure "syntax.bundle.index" (fun _ => indexBundle bundle) with
    | .ok es => pure es
    | .error m => do IO.eprintln s!"bundle: {m}"; return 1
  let blobAt : Std.HashMap String (Nat × Nat) := index.foldl (fun m (p, o, n) => m.insert p (o, n)) {}
  let blobOf (path : String) : Option ByteArray := (blobAt.get? path).map (entryBlob bundle)
  let refusals : Std.HashMap String String ←
    if c.refusals.isEmpty then pure {} else do
      let mut m : Std.HashMap String String := {}
      for line in (← IO.FS.readFile c.refusals).splitOn "\n" do
        match line.splitOn "\t" with
        | path :: _ :: why => m := m.insert path ("\t".intercalate why)
        | _ => pure ()
      pure m
  -- kind tables of the grammars in use
  let mut kindTexts : Std.HashMap String String := {}
  for p in SyntaxLang.plugins do
    let f := c.kinds ++ "/" ++ p.name ++ ".tsv"
    if !c.kinds.isEmpty && (← System.FilePath.pathExists f) then kindTexts := kindTexts.insert p.name (← IO.FS.readFile f)
  let kindCount (g : String) : Option Nat := (kindTexts.get? g).map kindCountOf
  let (db, sv0) ← Telemetry.stage "syntax.store.open" (openServer c.db)
  let hooks := dbHooks db
  let (rows0, bytes0) ← storeCounts db
  let snap := head? sv0
  let existingId (id : ObjId) : Option String := do
    let s ← snap
    let o ← s.get? id
    some (Hash.contentIdOf o).hex
  let has (id : ObjId) : Bool := (snap.bind (·.get? id)).isSome
  -- the census an incremental commit starts from, by path
  let prior : Std.HashMap String CensusEntry ← if c.since.isEmpty then pure {} else
    match snap.bind (·.get? (Ingest.censusId c.repo c.since)) with
    | some (.census d) => pure (d.entries.foldl (fun m e => m.insert e.path e) {})
    | _ => do IO.eprintln s!"--since {c.since}: the store holds no census of {c.repo} at that commit"; Sqlite.close db; return 1
  let mut removals : Array ObjId := #[]
  let mut kept := 0
  -- the layer-1 values a changed or deleted file held before: their regions may become garbage
  let mut oldValues : List DataVal := []
  -- objects are sent as soon as a batch is full, file by file, so the store is written while the ingest runs and
  -- the ingest never holds more than one batch of objects beyond the store itself
  let batch := max c.batch 1
  let mut st := sv0
  let mut n := 1
  let mut reused := 0
  let mut sent := 0
  let mut pending : Array (ObjId × SemObject) := typeObjects.toArray
  let mut census : Array CensusEntry := #[]
  let mut regionsSent : Std.HashSet ObjId := {}
  let mut grammarsUsed : Std.HashMap String Unit := {}
  let mut srcBytes := 0
  for (mode, blob, path) in ls do
    if let some e := prior.get? path then
      if e.source == Ingest.sourceId c.repo mode blob path then
        census := census.push e
        kept := kept + 1
        continue
    let fspan ← Telemetry.enter "syntax.file"
    Telemetry.attr "path" (fun _ => path)
    let bytes ← try IO.FS.readBinFile (c.base ++ "/" ++ path) catch _ => do
      IO.eprintln s!"{path}: cannot read"; Sqlite.close db; return 1
    Telemetry.attrNat "bytes" (fun _ => bytes.size)
    srcBytes := srcBytes + bytes.size
    -- the checkout's bytes may differ from the index blob (line-ending conversion): the bytes decide, as in a full commit
    if let some e := prior.get? path then
      if e.source == sourceIdOfBytes c.repo mode path bytes then
        census := census.push e
        kept := kept + 1
        Telemetry.leave fspan
        continue
    let blob := blobOf path
    if !c.since.isEmpty && blob.isNone && (refusals.get? path).isNone && (claimFirst SyntaxLang.plugins path).isSome then
      IO.eprintln s!"{path}: changed since {c.since} but not in the bundle (bundle every file git reports changed)"
      Sqlite.close db; return 1
    let ex : Export := { blob, refusal := refusals.get? path }
    let cl ← Telemetry.spanPure (fun _ => "syntax.classify") fun _ => classify SyntaxLang.plugins kindCount c.repo mode path bytes ex
    let sid := sourceIdOfBytes c.repo mode path bytes
    -- the kind table of a grammar goes in with the first file that uses it
    if let .parsed g _ := cl.verdict then
      if !grammarsUsed.contains g then
        grammarsUsed := grammarsUsed.insert g ()
        if let some t := kindTexts.get? g then pending := pending.push (kindsId g, SemObject.value ⟨namesTy, namesD (kindNames t)⟩)
    -- the source object is named by repository, mode, blob id and path: one already stored is the same object
    -- (it keeps the commit that first stored it) and is not written again
    if (snap.bind (·.get? sid)).isNone then pending := pending.push (sid, sourceObject c.repo c.commit mode path bytes)
    pending := pending.push (cl.id, .value ⟨cl.ty, cl.value⟩)
    if let some e := prior.get? path then
      if e.source != sid && has e.source then removals := removals.push e.source
      for id in [fileId c.repo path, rawId c.repo path, configId c.repo path] do
        if let some (.value vd) := snap.bind (·.get? id) then oldValues := vd.val :: oldValues
        if id != cl.id && has id then removals := removals.push id
    -- the child trees of the regions of a parsed file (WG-6540): one object each, keyed by their blob's content id
    if let .parsed _ _ := cl.verdict then
      if let some b := blob then
        Telemetry.attrNat "tree_bytes" (fun _ => b.size)
        let regs ← Telemetry.spanPure (fun _ => "syntax.regions") fun _ =>
          match decode b with
          | .ok t => some (regionObjects 64 t)
          | .error _ => none
        if let some r := regs then
          match r with
          | .ok rs =>
            -- one object per region content: a region already sent in this run (another file holds the same text)
            -- is the same object and is not put again
            for (rid, rv) in rs do
              if !regionsSent.contains rid then
                regionsSent := regionsSent.insert rid
                pending := pending.push (rid, .value ⟨.adt tFile [], rv⟩)
          | .error e => do IO.eprintln s!"{path}: regions: {e}"; Sqlite.close db; return 1
    let (lvl, why) := cl.verdict.levelReason
    Telemetry.attr "level" (fun _ => lvl)
    census := census.push { path, source := sid, level := lvl, reason := why }
    Telemetry.leave fspan
    while pending.size ≥ batch do
      let bspan ← Telemetry.enter "syntax.batch"
      Telemetry.memAttrs "mem.begin"
      let grp := (pending.extract 0 batch).toList
      pending := pending.extract batch pending.size
      let reusedHere ← Telemetry.spanPure (fun _ => "syntax.batch.reused") fun _ =>
        grp.foldl (fun a (id, o) => if existingId id == some (Hash.contentIdOf o).hex then a + 1 else a) 0
      reused := reused + reusedHere
      sent := sent + grp.length
      let ops ← Telemetry.spanPure (fun _ => "syntax.batch.encode") fun _ =>
        grp.map fun (id, o) => J.obj [("put", .arr [.str id, encObject o])]
      let reqLine ← Telemetry.spanPure (fun _ => "syntax.batch.render") fun _ =>
        req n "txn.commit" (txnParams c.message ops (grp.map (·.1)))
      Telemetry.attrNat "objects" (fun _ => grp.length)
      Telemetry.attrNat "request_bytes" (fun _ => reqLine.utf8ByteSize)
      Telemetry.attrNat "files_so_far" (fun _ => census.size)
      let (st', resp) ← Rpc.step hooks st reqLine
      let r : Except String J := match errorOf resp with
        | some e => .error s!"txn.commit: {cut e 600}"
        | none => .ok (resultOf resp)
      Telemetry.memAttrs "mem.end"
      Telemetry.leave bspan
      n := n + 1
      match r with
      | .error e => do IO.eprintln s!"commit failed: {e}"; Sqlite.close db; return 1
      | .ok _ => st := st'
  -- an incremental commit removes what the files no longer at REV left behind, and the census it started from
  if !c.since.isEmpty then
    let present : Std.HashSet String := ls.foldl (fun s (_, _, p) => s.insert p) {}
    let gone := (prior.toList.filter fun (p, _) => !present.contains p).map Prod.snd
    for e in gone.toArray.qsort (fun a b => a.path < b.path) do
      for id in [fileId c.repo e.path, rawId c.repo e.path, configId c.repo e.path, e.source] do
        if let some (.value vd) := snap.bind (·.get? id) then oldValues := vd.val :: oldValues
        if has id then removals := removals.push id
    if c.since != c.commit && has (Ingest.censusId c.repo c.since) then
      removals := removals.push (Ingest.censusId c.repo c.since)
    IO.println s!"since {c.since}: {kept} files unchanged, {ls.length - kept} added or changed, {gone.length} deleted"
  -- the census names every file, so it goes last, with whatever is still pending
  pending := pending.push (Ingest.censusId c.repo c.commit, .census { repo := c.repo, commit := c.commit, entries := census.toList })
  let cspan ← Telemetry.enter "syntax.census"
  Telemetry.memAttrs "mem.begin"
  Telemetry.attrNat "files" (fun _ => census.size)
  for grp in chunks batch pending.toList do
    for (id, o) in grp do
      if existingId id == some (Hash.contentIdOf o).hex then reused := reused + 1
    sent := sent + grp.length
    let ops := grp.map fun (id, o) => J.obj [("put", .arr [.str id, encObject o])]
    let (st', r) ← call hooks st n "txn.commit" (txnParams c.message ops (grp.map (·.1)))
    n := n + 1
    match r with
    | .error e => do IO.eprintln s!"commit failed: {e}"; Sqlite.close db; return 1
    | .ok _ => st := st'
  Telemetry.memAttrs "mem.end"
  Telemetry.leave cspan
  -- regions the old forms reached that no stored file reaches now; only then is every file walked
  if !c.since.isEmpty then
    let some snap1 := head? st | do IO.eprintln "no head revision after the commit"; Sqlite.close db; return 1
    let candidates := (reachRegions snap1 oldValues).toList.filter fun id => (snap1.get? id).isSome
    let mut garbage : Array ObjId := #[]
    if !candidates.isEmpty then
      let live := reachRegions snap1 (snap1.entries.filterMap fun (id, o) =>
        if id.startsWith "syn.file:" then match o with | .value vd => some vd.val | _ => none else none)
      garbage := (candidates.filter fun id => !live.contains id).toArray
    let removeIds : Array ObjId := ((removals ++ garbage).foldl (fun (s : Std.HashSet ObjId) i => s.insert i) {}).toArray.qsort (· < ·)
    for grp in chunks batch removeIds.toList do
      let ops := grp.map fun id => J.obj [("remove", .str id)]
      let (st', r) ← call hooks st n "txn.commit" (txnParams c.message ops grp)
      n := n + 1
      match r with
      | .error e => do IO.eprintln s!"remove failed: {e}"; Sqlite.close db; return 1
      | .ok _ => st := st'
    IO.println s!"removed {removeIds.size} objects ({garbage.size} unreachable regions)"
  let (rows1, bytes1) ← storeCounts db
  let dbSize ← fileSize c.db
  IO.println s!"files: {ls.length} ({srcBytes} bytes), objects sent {sent}, reused at the same content id {reused}"
  IO.println s!"store: object rows {rows0} -> {rows1} (+{rows1 - rows0}), object bytes {bytes0} -> {bytes1}, database file {dbSize} bytes"
  Sqlite.close db
  return 0

/-! ## reading the store -/

def valueOf? (snap : Snapshot) (id : ObjId) : Option DataVal :=
  match snap.get? id with
  | some (.value vd) => some vd.val
  | _ => none

/-- The census of `repo` (at `commit` when given; else the only one), as rows
`(path, level, reason, layer-1 object, source object)`.  The layer-1 object of a file is its `syn.File`, its
`syn.Raw` or its `syn.Config`, whichever the store holds. -/
def censusEntries (snap : Snapshot) (repo commit : String) :
    Except String (String × List (String × String × String × String × String)) := do
  let cs := snap.entries.filterMap fun (_, o) => match o with
    | .census d => if d.repo == repo && (commit.isEmpty || d.commit == commit) then some d else none
    | _ => none
  let d ← match cs with
    | [d] => pure d
    | [] => throw s!"no census for {repo}"
    | _ => throw s!"{repo} has several censuses: name one with --commit"
  let rows := d.entries.map fun e =>
    let obj := ([fileId repo e.path, rawId repo e.path, configId repo e.path].find? fun i => (snap.get? i).isSome).getD
      (rawId repo e.path)
    (e.path, e.level, e.reason, obj, e.source)
  return (d.commit, rows)

/-! ## print -/

/-- `print`: open the store lazily (`Store.Lazy`, WG-6616) and print every file of the census from the head of
`main`, reading each object when the print needs it, checked as `decodeStore` checks it and not kept, so memory
follows the file being printed, not the store.  The census is the object `Ingest.censusId repo commit` (with no
`--commit`, the only census object of `repo`). -/
def printBack (c : Cfg) : IO UInt32 := do
  let db ← orFail (Store.openStore c.db)
  let lz ← orFail (Store.openLazy db)
  let some h := lz.head Store.mainBranch | do IO.eprintln "no head revision"; return 1
  let read (id : String) : Store.M (Option SemObject) := lz.get h id (keep := false)
  let valueM (id : String) : Store.M (Option DataVal) := do
    match ← read id with
    | some (.value vd) => pure (some vd.val)
    | _ => pure none
  let pre := Ingest.censusId c.repo c.commit
  let cands ← orFail (lz.withPrefix h pre)
  let mut cs : Array CensusDecl := #[]
  for (id, _) in cands do
    if c.commit.isEmpty || id == pre then
      if let some (.census d) ← orFail (read id) then
        if d.repo == c.repo && (c.commit.isEmpty || d.commit == c.commit) then cs := cs.push d
  let d ← match cs.toList with
    | [d] => pure d
    | [] => do IO.eprintln s!"no census for {c.repo}"; return 1
    | _ => do IO.eprintln s!"{c.repo} has several censuses: name one with --commit"; return 1
  let commit := d.commit
  let mut same := 0
  let mut nsyntax := 0
  let mut bytesOnly := 0
  let mut total := 0
  let mut bad : Array String := #[]
  for e in d.entries do
    let path := e.path
    let level := e.level
    let srcId := e.source
    let mut obj := rawId c.repo path
    for i in [fileId c.repo path, rawId c.repo path, configId c.repo path] do
      if (← orFail (lz.cidOf h i)).isSome then obj := i; break
    let orig ← try (some <$> IO.FS.readBinFile (c.base ++ "/" ++ path)) catch _ => pure none
    let printedM : ExceptT String Store.M ByteArray := do
      match ← ExceptT.lift (valueM obj) with
      | none => throw s!"object {obj} is missing"
      | some dv =>
        match bytesOfObject? dv with
        | some b => pure b
        | none => printFileM valueM dv
    let printed ← orFail printedM.run
    match printed, orig with
    | .error e, _ => bad := bad.push s!"{path}: {e}"
    | .ok _, none => bad := bad.push s!"{path}: cannot read the original"
    | .ok out, some s =>
      -- the stored provenance must name these bytes
      let shaOk := match ← orFail (read srcId) with
        | some (.source src) => src.sha256 == Hash.sha256HexBA s && src.path == path
        | _ => false
      if out != s then bad := bad.push s!"{path}: printed bytes differ ({out.size} vs {s.size})"
      else if !shaOk then bad := bad.push s!"{path}: stored source does not describe these bytes"
      else
        same := same + 1
        total := total + s.size
        if level == "syntax" then nsyntax := nsyntax + 1 else bytesOnly := bytesOnly + 1
        unless c.out.isEmpty do
          let dest : System.FilePath := c.out ++ "/" ++ path
          if let some p := dest.parent then IO.FS.createDirAll p
          IO.FS.writeBinFile dest out
  IO.println s!"print: census of {c.repo} at {commit}: {d.entries.length} files, {same} identical to the originals ({total} bytes; {nsyntax} from syntax trees, {bytesOnly} from exact bytes), mismatches {bad.size}"
  for m in bad do IO.println s!"  {m}"
  Sqlite.close db
  return if bad.isEmpty && !d.entries.isEmpty then 0 else 1

/-! ## seed: derive the native syntax from the store, compile it back blind (WG-6663) -/

def seedExport (c : Cfg) : IO UInt32 := do
  if c.db.isEmpty || c.repo.isEmpty || c.out.isEmpty then do
    IO.eprintln "usage: noema-syntax seed-export --db DB --repo NAME --out FILE [--commit REV]"; return 2
  let (db, sv) ← openServer c.db
  let some snap := head? sv | do IO.eprintln "no head revision"; return 1
  let (commit, rows) ← match censusEntries snap c.repo c.commit with
    | .ok r => pure r
    | .error e => do IO.eprintln e; Sqlite.close db; return 1
  let mut fileClauses : Array String := #[]
  let mut failed : Array String := #[]
  let mut todo : List String := []
  for (path, level, _reason, objId, srcId) in rows do
    match snap.get? srcId, valueOf? snap objId with
    | some (.source src), some dv =>
      if src.path != path then
        failed := failed.push s!"{path}: stored source names '{src.path}'"
      else
        let mut pl : Except String String := .ok ""
        match dv with
        | .con t 0 [.lit (.str k), .lit (.str so), .lit (.bytes b)] =>
          if t == tConfig then
            pl := .ok s!"cfg({SyntaxLang.Seed.escStr k}, {SyntaxLang.Seed.escStr so}, {SyntaxLang.Seed.escStr (SyntaxLang.Seed.hexEncode b)})"
          else if t == tRaw then
            pl := .ok s!"raw({SyntaxLang.Seed.escStr (SyntaxLang.Seed.hexEncode b)})"
          else pl := .error "seed: a value object that is neither syn.Raw nor syn.Config nor syn.File"
        | .con t 0 [_, _, .lit (.bytes b)] =>
          if t == tRaw then
            pl := .ok s!"raw({SyntaxLang.Seed.escStr (SyntaxLang.Seed.hexEncode b)})"
          else pl := .error "seed: a value object that is neither syn.Raw nor syn.Config nor syn.File"
        | _ =>
          match SyntaxLang.Seed.renderFileTerm dv with
          | .ok ft =>
            pl := .ok s!"syn({ft})"
            todo := todo ++ SyntaxLang.Seed.refsOfValue dv
          | .error e => pl := .error e
        match pl with
        | .ok p =>
          fileClauses := fileClauses.push
            s!"file({SyntaxLang.Seed.escStr path}, {SyntaxLang.Seed.escStr src.mode}, {SyntaxLang.Seed.escStr src.sha256}, {SyntaxLang.Seed.escStr level}, {p})."
        | .error e => failed := failed.push s!"{path}: {e}"
    | _, _ => failed := failed.push s!"{path}: source or layer-1 object not stored"
  let mut seen : List String := []
  let mut objectClauses : List String := []
  let mut work := todo
  while !work.isEmpty do
    let id := work.headD ""
    work := work.tailD []
    if !seen.contains id then
      seen := id :: seen
      match valueOf? snap id with
      | some dv =>
        match SyntaxLang.Seed.renderObjectTerm dv with
        | .ok t => objectClauses := s!"object({SyntaxLang.Seed.escStr id}, {t})." :: objectClauses
        | .error e => failed := failed.push s!"{id}: {e}"
        work := work ++ SyntaxLang.Seed.refsOfValue dv
      | none => failed := failed.push s!"{id}: referenced object not stored"
  Sqlite.close db
  if !failed.isEmpty then do
    for m in failed do IO.eprintln s!"seed-export REFUSED {m}"
    return 1
  let header :=
    "% Noema native seed syntax, version 1 (SyntaxLang.Seed, WG-6663).\n" ++
    "% Derived from the layer-1 store; compile with: noema-syntax seed-compile --in <this file> --out <dir>\n" ++
    s!"repository({SyntaxLang.Seed.escStr c.repo}).\n" ++
    s!"commit({SyntaxLang.Seed.escStr commit}).\n"
  let text := header ++ String.intercalate "\n" (objectClauses.reverse ++ fileClauses.toList) ++ "\n"
  IO.FS.writeFile c.out text
  IO.println s!"seed-export: {rows.length} files ({fileClauses.size} clauses), {objectClauses.length} support objects, {text.length} bytes to {c.out}"
  return 0

def seedCompile (c : Cfg) : IO UInt32 := do
  if c.infile.isEmpty || c.out.isEmpty then do
    IO.eprintln "usage: noema-syntax seed-compile --in FILE --out DIR"; return 2
  let text ← try IO.FS.readFile c.infile catch e => do IO.eprintln s!"seed-compile: cannot read {c.infile}: {e}"; return 1
  let seed ← match SyntaxLang.Seed.parse text with
    | .ok s => pure s
    | .error e => do IO.eprintln s!"seed-compile REFUSED {e}"; return 1
  let files ← match SyntaxLang.Seed.compileFiles seed with
    | .ok fs => pure fs
    | .error e => do IO.eprintln s!"seed-compile REFUSED {e}"; return 1
  let dest : System.FilePath := c.out
  if ← dest.pathExists then
    if !(← dest.isDir) || !(← dest.readDir).isEmpty then do
      IO.eprintln s!"seed-compile REFUSED {c.out}: exists and is not an empty directory"; return 1
  let mut total := 0
  for (path, b) in files do
    let full : System.FilePath := dest / path
    if let some p := full.parent then IO.FS.createDirAll p
    IO.FS.writeBinFile full b
    total := total + b.size
  IO.println s!"seed-compile: {files.length} files ({total} bytes) from repository {seed.repo} at {seed.commit} into {c.out}"
  return 0

/-! ## census -/

def bump (k : String) : List (String × Nat) → List (String × Nat)
  | [] => [(k, 1)]
  | (k', n) :: rest => if k == k' then (k', n + 1) :: rest else (k', n) :: bump k rest

def census (c : Cfg) : IO UInt32 := do
  let (db, sv) ← openServer c.db
  let some snap := head? sv | do IO.eprintln "no head revision"; return 1
  let (commit, rows) ← match censusEntries snap c.repo c.commit with
    | .ok r => pure r
    | .error e => do IO.eprintln e; return 1
  let levels := rows.foldl (fun a (_, l, _, _, _) => bump l a) []
  -- group the reasons by their kind: the text before the first ` (`, or the refusal's grammar
  let reasons := rows.foldl (fun a (_, _, r, _, _) => bump r a) []
  IO.println s!"census of {c.repo} at {commit}: {rows.length} files"
  for (l, n) in levels do IO.println s!"  level {l}: {n}"
  for (r, n) in reasons do IO.println s!"  {n}\t{r}"
  if c.list then
    for (p, l, r, _, _) in rows do
      if l != "syntax" then IO.println s!"  {l}\t{p}\t{r}"
  Sqlite.close db
  return 0

/-! ## query -/

def query (c : Cfg) : IO UInt32 := do
  let (db, sv) ← openServer c.db
  let some snap := head? sv | do IO.eprintln "no head revision"; return 1
  let what := c.rest.headD "files"
  let mut shown := 0
  let mut n := 0
  let mut byGrammar : List (String × Nat) := []
  if what == "files" then
    for (id, o) in snap.entries do
      match o with
      | .value vd =>
        match fileRow? id vd.val with
        | some r =>
          if c.grammar.isEmpty || r.grammar == c.grammar then
            n := n + 1
            byGrammar := bump r.grammar byGrammar
            if shown < c.limit then
              shown := shown + 1
              IO.println s!"{r.id}\t{r.grammar}\t{r.length} bytes\t{r.source}"
        | none => pure ()
      | _ => pure ()
    IO.println s!"query files: {n} files{if c.grammar.isEmpty then "" else s!" of grammar {c.grammar}"}; by grammar {byGrammar}"
  else if what == "items" then
    for (id, o) in snap.entries do
      match o with
      | .value vd =>
        match itemRow? id vd.val with
        | some r =>
          if (c.grammar.isEmpty || r.grammar == c.grammar) && (c.kind.isEmpty || r.kind == c.kind) then
            n := n + 1
            byGrammar := bump r.grammar byGrammar
            if shown < c.limit then
              shown := shown + 1
              IO.println s!"{r.id}\t{r.grammar}\t{r.kind}\t{r.name}\t{r.size} bytes"
        | none => pure ()
      | _ => pure ()
    IO.println s!"query items: {n} items; by grammar {byGrammar}"
  else do IO.eprintln "usage: query (files|items) [--grammar G] [--kind K] [--limit N]"; Sqlite.close db; return 2
  Sqlite.close db
  return 0

/-! ## plugins -/

def plugins (c : Cfg) : IO UInt32 := do
  let mut bad := 0
  let exp ← if c.exporter.isEmpty then pure "" else IO.FS.readFile c.exporter
  for p in SyntaxLang.plugins do
    IO.println p.describe
    unless c.exporter.isEmpty do
      let want := "\"plugin\":" ++ jsonStr p.name ++ ",\"pin\":" ++ jsonStr p.pin
      if !(exp.splitOn want).length.beq 2 then
        IO.println s!"  DIFFERS from the exporter: {p.name}"
        bad := bad + 1
  IO.println s!"plugins: {SyntaxLang.plugins.length}, differing from the exporter: {bad}"
  return if bad == 0 then 0 else 1

def main (args : List String) : IO UInt32 := NoemaShell.Telemetry.withSwitch args fun args =>
  match args with
  | "commit" :: r => commit (parseArgs r {})
  | "print" :: r => printBack (parseArgs r {})
  | "seed-export" :: r => seedExport (parseArgs r {})
  | "seed-compile" :: r => seedCompile (parseArgs r {})
  | "census" :: r => census (parseArgs r {})
  | "query" :: r => query (parseArgs r {})
  | "plugins" :: r => plugins (parseArgs r {})
  | _ => do IO.eprintln "usage: noema-syntax commit|print|seed-export|seed-compile|census|query|plugins (see SyntaxMain.lean)"; return 2
