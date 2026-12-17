import NynSyntax.Census
import NynSyntax.Keys
import NynSyntax.Print
import NynSyntax.Seed
import NynSyntax.Model
import NynStore.Remap
import NynStore.Model
import NynStore.Link
import NynStore.Data
import NynStore.Layer2
import NynStore.Layer3
import NynStore.Layout
import NynStore.Inverse
import NynPlugin.Nmir3Load
import NynPlugin.NmirObjects
import NynPlugin.NMIR
import NoemaShell.Shell
import Std.Data.HashMap
import Std.Data.HashSet
/-!
# `noema-nyn-syntax` (WG-6469)

```
noema-nyn-syntax census --base DIR [--out census.tsv] [--md census.md]
noema-nyn-syntax check  --base DIR
noema-nyn-syntax item   --db DB KEY...   (an item's bytes from the store, opened lazily)
```
-/
open Noema Noema.Json Noema.Api NoemaShell NynSyntax NynStore

def programs : List String :=
  ["tools/nemora_render", "tools/nemora_kernels", "tools/valley_export", "tools/bake_assets",
   "tools/world_index_valley", "tools/bake_textures", "tools/bake_placement", "tools/bake_terrain",
   "tools/bake_aggregates", "tools/bake_impostor"]

/-- Source directories named by WG-6469 that no program of the valley chain compiles. -/
def extraDirs : List String := ["engine/bake_light/src"]

structure Cfg where
  base : String := ""
  db : String := ""
  nmir : String := ""
  name : String := "nemora_render"
  repo : String := "nyn"
  commit : String := ""
  batch : Nat := 25
  message : String := "WG-6469: nyn sources as syntax objects"
  out : String := ""
  md : String := ""
  seed : String := ""
  model : Nat := 0
  canonical : Bool := false
  lr : Nat := 12
  limit : Nat := 255
  data : String := ""
  roots : List String := []
  binLimit : Nat := 16777216
  look : String := ""
  qpath : String := ""
  objId : String := ""
  item : String := ""
  rest : List String := []

def parseArgs : List String → Cfg → Cfg
  | "--base" :: v :: r, c => parseArgs r { c with base := v }
  | "--out" :: v :: r, c => parseArgs r { c with out := v }
  | "--db" :: v :: r, c => parseArgs r { c with db := v }
  | "--nmir" :: v :: r, c => parseArgs r { c with nmir := v }
  | "--name" :: v :: r, c => parseArgs r { c with name := v }
  | "--repo" :: v :: r, c => parseArgs r { c with repo := v }
  | "--commit" :: v :: r, c => parseArgs r { c with commit := v }
  | "--batch" :: v :: r, c => parseArgs r { c with batch := v.toNat?.getD c.batch }
  | "--md" :: v :: r, c => parseArgs r { c with md := v }
  | "--seed" :: v :: r, c => parseArgs r { c with seed := v }
  | "--model" :: v :: r, c => parseArgs r { c with model := v.toNat?.getD 0 }
  | "--lr" :: v :: r, c => parseArgs r { c with lr := v.toNat?.getD 12 }
  | "--limit" :: v :: r, c => parseArgs r { c with limit := v.toNat?.getD 255 }
  | "--canonical" :: r, c => parseArgs r { c with canonical := true }
  | "--data" :: v :: r, c => parseArgs r { c with data := v }
  | "--root" :: v :: r, c => parseArgs r { c with roots := c.roots ++ [v] }
  | "--bin-limit" :: v :: r, c => parseArgs r { c with binLimit := v.toNat?.getD c.binLimit }
  | "--look" :: v :: r, c => parseArgs r { c with look := v }
  | "--path" :: v :: r, c => parseArgs r { c with qpath := v }
  | "--id" :: v :: r, c => parseArgs r { c with objId := v }
  | "--item" :: v :: r, c => parseArgs r { c with item := v }
  | x :: r, c => parseArgs r { c with rest := c.rest ++ [x] }
  | [], c => c

/-- Every `.nyn` file at or below `dir` (relative to `base`), relative paths, sorted. -/
def listNyn (base : String) (dir : String) : IO (Array String) := do
  let mut found : Array String := #[]
  let mut pending : List String := [dir]
  for _ in [0:100000] do
    match pending with
    | [] => pure ()
    | d :: rest =>
      pending := rest
      let ents ← (System.FilePath.readDir (base ++ "/" ++ d))
      for e in ents do
        let rel := d ++ "/" ++ e.fileName
        if ← System.FilePath.isDir e.path then pending := rel :: pending
        else if e.fileName.endsWith ".nyn" then found := found.push rel
  return found.qsort (· < ·)

structure Prog where
  dir : String
  root : String
  srcDirs : Array String
  files : Array String

structure FileInfo where
  path : String
  bytes : Nat
  module : String
  imports : Array String

def readFileInfo (base path : String) : IO (FileInfo × ByteArray) := do
  let b ← IO.FS.readBinFile (base ++ "/" ++ path)
  let p := parse b
  let imps := p.items.filterMap fun it => if it.kind == "import" then some it.name else none
  return ({ path, bytes := b.size, module := p.module, imports := imps }, b)

structure Census where
  files : Array String
  progs : Array Prog
  uses : Std.HashMap String (Array String)
  infos : Std.HashMap String FileInfo
  reached : Std.HashMap String (Array String)
  totalReach : Std.HashSet String
  extra : Array String
  unresolved : Array (String × String)

def computeCensus (c : Cfg) : IO Census := do
  -- programs
  let mut progs : Array Prog := #[]
  for d in programs do
    let b ← IO.FS.readBinFile (c.base ++ "/" ++ d ++ "/build.nyn")
    let bd := buildDecl b
    let dirs := bd.dirs.map (resolveDir d)
    let mut files : Array String := #[]
    for sd in dirs do files := files ++ (← listNyn c.base sd)
    progs := progs.push { dir := d, root := bd.root, srcDirs := dirs, files := (files.qsort (· < ·)) }
  let mut extra : Array String := #[]
  for d in extraDirs do extra := extra ++ (← listNyn c.base d)
  -- the union of files, with the programs that compile each
  let mut uses : Std.HashMap String (Array String) := {}
  for p in progs do
    for f in p.files do uses := uses.insert f ((uses.getD f #[]).push p.dir)
  for f in extra do uses := uses.insert f ((uses.getD f #[]).push "engine/bake_light")
  let all := (uses.toArray.map (·.1)).qsort (· < ·)
  let buildFiles := programs.map (· ++ "/build.nyn")
  let allWithBuild := (all ++ buildFiles.toArray).qsort (· < ·)
  -- module map
  let mut infos : Std.HashMap String FileInfo := {}
  let mut modOf : Std.HashMap String String := {}
  for f in allWithBuild do
    let (fi, _) ← readFileInfo c.base f
    infos := infos.insert f fi
    if fi.module != "" then modOf := modOf.insert fi.module f
  -- reachability per program
  let mut reached : Std.HashMap String (Array String) := {}
  let mut totalReach : Std.HashSet String := {}
  for p in progs do
    let mut seen : Std.HashSet String := {}
    let mut queue : List String := [p.root, "program.wire"]
    for _ in [0:100000] do
      match queue with
      | [] => pure ()
      | m :: rest =>
        queue := rest
        if !seen.contains m then
          seen := seen.insert m
          match modOf.get? m with
          | none => pure ()
          | some f =>
            for imp in (infos.get? f).map (·.imports) |>.getD #[] do
              match importTarget (fun x => modOf.contains x) imp with
              | some t => queue := t :: queue
              | none => pure ()
    let files := (seen.toList.filterMap fun m => modOf.get? m).toArray.qsort (· < ·)
    reached := reached.insert p.dir files
    for f in files do totalReach := totalReach.insert f
  let mut unresolved : Array (String × String) := #[]
  for f in allWithBuild do
    for imp in ((infos.get? f).map (·.imports)).getD #[] do
      if (importTarget (fun x => modOf.contains x) imp).isNone then unresolved := unresolved.push (f, imp)
  return { files := allWithBuild, progs, uses, infos, reached, totalReach, extra, unresolved }

def census (c : Cfg) : IO UInt32 := do
  let ce ← computeCensus c
  let { files := allWithBuild, progs, uses, infos, reached, totalReach, extra, unresolved } := ce
  let buildFiles := programs.map (· ++ "/build.nyn")
  let all := allWithBuild.filter fun f => !buildFiles.contains f
  -- the report
  let mut md := ""
  md := md ++ "| program | root module | source directories | files compiled | bytes | files reached from the root | bytes reached |\n|---|---|---|---|---|---|---|\n"
  for p in progs do
    let bytes := p.files.foldl (fun a f => a + ((infos.get? f).map (·.bytes) |>.getD 0)) 0
    let rf := reached.getD p.dir #[]
    let rbytes := rf.foldl (fun a f => a + ((infos.get? f).map (·.bytes) |>.getD 0)) 0
    md := md ++ s!"| `{p.dir}` | `{p.root}` | {p.srcDirs.size} | {p.files.size} | {bytes} | {rf.size} | {rbytes} |\n"
  let totalBytes := all.foldl (fun a f => a + ((infos.get? f).map (·.bytes) |>.getD 0)) 0
  let buildBytes := buildFiles.foldl (fun a f => a + ((infos.get? f).map (·.bytes) |>.getD 0)) 0
  md := md ++ s!"\nunique source files {all.size} ({totalBytes} bytes), of which {extra.size} only in the extra directories; build.nyn files {buildFiles.length} ({buildBytes} bytes); reached from some root {totalReach.size}\n"
  md := md ++ s!"imports that name no module of the census: {unresolved.size}
"
  IO.println md
  unless c.md.isEmpty do IO.FS.writeFile c.md md
  unless c.out.isEmpty do
    let mut tsv := "path\tbytes\tmodule\treached\tprograms\n"
    for f in allWithBuild do
      let fi := (infos.get? f).getD { path := f, bytes := 0, module := "", imports := #[] }
      let isBuild := programs.any (f == · ++ "/build.nyn")
      tsv := tsv ++ s!"{f}\t{fi.bytes}\t{fi.module}\t{if totalReach.contains f then "yes" else if isBuild then "build" else "no"}\t{",".intercalate ((uses.getD f #[]).toList.map fun d => (d.splitOn "/").getLast!)}\n"
    IO.FS.writeFile c.out tsv
  return 0


/-! ## The store -/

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

def chunks (n : Nat) (xs : List α) : List (List α) :=
  go (xs.length + 1) xs
where
  go : Nat → List α → List (List α)
    | 0, _ => []
    | _, [] => []
    | f + 1, ys => ys.take (max n 1) :: go f (ys.drop (max n 1))

/-- The head revision's objects. -/
def headSnapshot (sv : Server) : Except String (List (ObjId × SemObject)) := do
  let some r := sv.api.store.head Store.mainBranch | throw "no head revision"
  let some rv := sv.api.store.getRev r | throw "no head revision"
  return rv.snapshot.entries

/-- The package files of the programs: `<program>/nyn.package`. -/
def packageFiles : List String := programs.map (· ++ "/nyn.package")

/-- The snapshot id of the head revision. -/
def snapshotHex (sv : Server) : String :=
  match sv.api.store.head Store.mainBranch with
  | some r => match sv.api.store.getRev r with
    | some rv => rv.snapId.hex
    | none => "none"
  | none => "none"

/-! ## commit -/

def commit (c : Cfg) : IO UInt32 := do
  let ce ← computeCensus c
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
  let mut st := sv0
  let mut n := 1
  let mut reused := 0
  let mut sent := 0
  let mut sentBytes := 0
  let mut srcBytes := 0
  let mut nItems := 0
  let mut nFiles := 0
  let mut taken : Std.HashMap String Nat := {}
  let mut pending : List (List (ObjId × SemObject)) := [typeObjects ++ [kindsObj]]
  for batch in chunks c.batch ce.files.toList do
    let mut objs : Array (ObjId × SemObject) := #[]
    for f in batch do
      let b ← IO.FS.readBinFile (c.base ++ "/" ++ f)
      let p := parse b
      let mod := moduleOf f p
      let (keys, t') := itemKeys mod p.items taken
      taken := t'
      -- every item and the skeleton must read back to the file's bytes before anything is sent
      let skel := fileD (Layer1.sourceIdOfBytes c.repo "100644" f b) mod b.size (partsD c.repo p.items keys p.tail)
      for i in [0:p.items.size] do
        let it := p.items[i]!
        let d := itemD it
        match itemBytes? d with
        | some o => if o != it.attached ++ it.core ++ it.trailing then do IO.eprintln s!"{f}: item {keys[i]!} does not read back"; return 1
        | none => do IO.eprintln s!"{f}: item {keys[i]!} is not a syntax item"; return 1
        objs := objs.push (itemId c.repo keys[i]!, .value ⟨.adt Layer1.tItem [], d⟩)
        nItems := nItems + 1
      if (fileParts? skel).isNone then do IO.eprintln s!"{f}: skeleton does not read back"; return 1
      let sid := Layer1.sourceIdOfBytes c.repo "100644" f b
      if (existing sid).isNone then objs := objs.push (sid, Layer1.sourceObject c.repo "100644" f b)
      objs := objs.push (fileId c.repo f, .value ⟨.adt Layer1.tFile [], skel⟩)
      nFiles := nFiles + 1
      srcBytes := srcBytes + b.size
    pending := pending ++ [objs.toList]
    for grp in pending do
      let ops := grp.map fun (id, o) => J.obj [("put", .arr [.str id, encObject o])]
      for (id, o) in grp do
        if existing id == some (Hash.contentIdOf o).hex then reused := reused + 1
      sent := sent + grp.length
      let params := J.obj [("message", .str c.message), ("ops", .arr ops)]
      let sz := (req n "txn.commit" params).utf8ByteSize
      sentBytes := sentBytes + sz
      let k0 ← IO.monoMsNow
      let (st', r) ← call hooks st n "txn.commit" params
      let k1 ← IO.monoMsNow
      IO.eprintln s!"  txn {n}: {grp.length} objects, {sz} bytes, {k1 - k0} ms"
      n := n + 1
      match r with
      | .error e => do IO.eprintln s!"commit failed: {e}"; Sqlite.close db; return 1
      | .ok _ => st := st'
    pending := []
  -- the package files
  let mut pkgs : Array (ObjId × SemObject) := #[]
  for pf in packageFiles do
    let b ← IO.FS.readBinFile (c.base ++ "/" ++ pf)
    let sid := Layer1.sourceIdOfBytes c.repo "100644" pf b
    if (existing sid).isNone then pkgs := pkgs.push (sid, Layer1.sourceObject c.repo "100644" pf b)
    pkgs := pkgs.push (Layer1.configId c.repo pf, .value ⟨.adt Layer1.tConfig [], Layer1.configD "nyn-package" sid b⟩)
  let ops := pkgs.toList.map fun (id, o) => J.obj [("put", .arr [.str id, encObject o])]
  for (id, o) in pkgs do
    if existing id == some (Hash.contentIdOf o).hex then reused := reused + 1
  sent := sent + pkgs.size
  let (st', r) ← call hooks st n "txn.commit" (J.obj [("message", .str c.message), ("ops", .arr ops)])
  match r with
  | .error e => do IO.eprintln s!"commit failed: {e}"; Sqlite.close db; return 1
  | .ok _ => st := st'
  let (rows1, bytes1) ← storeCounts db
  let dbSize ← fileSize c.db
  IO.println s!"commit: {nFiles} files ({srcBytes} source bytes), {nItems} item objects, {pkgs.size / 2} package files, {n} transactions, {sent} objects sent ({sentBytes} request bytes)"
  IO.println s!"reuse: {reused} of {sent} objects were already in the head revision at the same content id"
  IO.println s!"store: object rows {rows0} -> {rows1} (+{rows1 - rows0}), object bytes {bytes0} -> {bytes1}, database file {dbSize} bytes"
  IO.println s!"snapshot {snapshotHex st}"
  Sqlite.close db
  return 0

/-! ## print -/

/-- Print every stored file back (skeleton plus items from the opened store) and compare with the source. -/
def printBack (c : Cfg) : IO UInt32 := do
  let (db, sv) ← openServer c.db
  let t0 ← IO.monoMsNow
  let objs ← match headSnapshot sv with
    | .ok o => pure o
    | .error e => do IO.eprintln e; Sqlite.close db; return 1
  let itemPre := itemId c.repo ""
  let filePre := fileId c.repo ""
  let cfgPre := Layer1.configId c.repo ""
  let mut items : Std.HashMap String DataVal := {}
  let mut files : Array (String × DataVal) := #[]
  let mut texts : Array (String × DataVal) := #[]
  for (id, o) in objs do
    match o with
    | .value vd =>
      if id.startsWith itemPre then items := items.insert id vd.val
      else if id.startsWith filePre then files := files.push ((id.drop filePre.length).toString, vd.val)
      else if id.startsWith cfgPre then texts := texts.push ((id.drop cfgPre.length).toString, vd.val)
    | _ => pure ()
  files := files.qsort (fun a b => a.1 < b.1)
  let mut ok := 0
  let mut bytes := 0
  let mut bad : Array String := #[]
  let mut used : Std.HashSet String := {}
  for (path, d) in files do
    let src ← try (some <$> IO.FS.readBinFile (c.base ++ "/" ++ path)) catch _ => pure none
    match src, fileParts? d with
    | none, _ => bad := bad.push s!"{path}: cannot read the original"
    | _, none => bad := bad.push s!"{path}: skeleton is not a file"
    | some s, some (_, parts) =>
      let mut out := ByteArray.empty
      let mut fail := false
      for p in parts do
        match p with
        | .inl g => out := out ++ g
        | .inr ref =>
          used := used.insert ref
          match items.get? ref with
          | none => fail := true; bad := bad.push s!"{path}: missing item {ref}"
          | some iv =>
            match itemBytes? iv with
            | some b => out := out ++ b
            | none => fail := true; bad := bad.push s!"{path}: {ref} is not an item"
      if !fail then
        if out == s then
          ok := ok + 1
          bytes := bytes + s.size
        else bad := bad.push s!"{path}: printed bytes differ ({out.size} vs {s.size})"
      unless c.out.isEmpty do
        let dest : System.FilePath := c.out ++ "/" ++ path
        if let some pp := dest.parent then IO.FS.createDirAll pp
        IO.FS.writeBinFile dest out
  let mut pk := 0
  for (path, d) in texts do
    let src ← try (some <$> IO.FS.readBinFile (c.base ++ "/" ++ path)) catch _ => pure none
    match src, d with
    | some s, .con _ 0 [_, _, .lit (.bytes b)] => if s == b then pk := pk + 1 else bad := bad.push s!"{path}: package text differs"
    | _, _ => bad := bad.push s!"{path}: cannot compare"
  let orphan := items.size - used.size
  let t1 ← IO.monoMsNow
  IO.println s!"print: {files.size} file objects, {ok} identical to the originals ({bytes} bytes), {items.size} item objects ({orphan} not referenced by any file), {pk} of {texts.size} package files identical, mismatches {bad.size}, {t1 - t0} ms"
  for m in bad.toList.take 30 do IO.println s!"  {m}"
  Sqlite.close db
  return if bad.isEmpty && orphan == 0 && !files.isEmpty then 0 else 1

/-! ## link -/

/-- `file:line:col` -> (file, line, col). -/
def splitSpan (s : String) : Option (String × Nat × Nat) :=
  match s.splitOn ":" |>.reverse with
  | c :: l :: rest =>
    match c.toNat?, l.toNat? with
    | some c, some l => some (":".intercalate rest.reverse, l, c)
    | _, _ => none
  | _ => none

def link (c : Cfg) : IO UInt32 := do
  let ce ← computeCensus c
  let (db, sv0) ← openServer c.db
  let hooks := dbHooks db
  let objs ← match headSnapshot sv0 with
    | .ok o => pure o
    | .error e => do IO.eprintln e; Sqlite.close db; return 1
  let itemPre := itemId c.repo ""
  let filePre := fileId c.repo ""
  let mut items : Std.HashMap String DataVal := {}
  let mut files : Std.HashMap String DataVal := {}
  for (id, o) in objs do
    match o with
    | .value vd =>
      if id.startsWith itemPre then items := items.insert id vd.val
      else if id.startsWith filePre then files := files.insert (id.drop filePre.length).toString vd.val
    | _ => pure ()
  let nmirBytes ← IO.FS.readBinFile c.nmir
  let m ← match NynPlugin.NMIR.decode nmirBytes with
    | .ok m => pure m
    | .error e => do IO.eprintln s!"nmir: {e}"; Sqlite.close db; return 1
  let prog := (ce.progs.find? (·.dir == "tools/" ++ c.name)).getD { dir := "", root := "", srcDirs := #[], files := #[] }
  let reachedFiles := (ce.reached.getD prog.dir #[])
  -- positions of every item of the program's files
  let mut pos : Std.HashMap String (Array Pos) := {}
  for f in prog.files do
    match files.get? f >>= fileParts? with
    | some (_, parts) => pos := pos.insert f (filePositions itemPre parts (fun id => items.get? id))
    | none => IO.eprintln s!"{f}: no file object in the store"
  -- link every NMIR function
  let mut byItem : Std.HashMap String (Array (String × Nat × Nat)) := {}
  let mut how : Array Nat := #[0, 0, 0, 0]
  let mut unlinked : Array String := #[]
  for i in [0:m.functions.size] do
   match m.functions[i]? with
   | none => pure ()
   | some fn =>
    let r := match splitSpan fn.span with
      | none => none
      | some (file, line, col) =>
        (pos.get? (resolveDir "" file)).bind fun its => linkOf its fn.module fn.written line col
    match r with
    | some (key, h) =>
      how := how.set! h (how[h]! + 1)
      byItem := byItem.insert key ((byItem.getD key #[]).push (fn.symbol, i, h))
    | none =>
      how := how.set! 0 (how[0]! + 1)
      unlinked := unlinked.push fn.symbol
  -- coverage over the function items
  let fnItems (fs : Array String) : Array Pos := fs.foldl (fun a f => a ++ ((pos.getD f #[]).filter (·.kind == "fn"))) #[]
  let allFn := fnItems prog.files
  let reachedFn := fnItems reachedFiles
  let linkedIn (xs : Array Pos) := xs.filter fun p => byItem.contains p.key
  let rl := linkedIn reachedFn
  let al := linkedIn allFn
  let unl := reachedFn.filter fun p => !byItem.contains p.key
  let unlGeneric := (unl.filter (·.generic)).size
  let allCompiledByOthers := ce.files.filter fun f => !programs.any (f == · ++ "/build.nyn") && !prog.files.contains f
  let mut otherFn := 0
  for f in allCompiledByOthers do
    match files.get? f >>= fileParts? with
    | some (_, parts) => otherFn := otherFn + ((filePositions itemPre parts (fun id => items.get? id)).filter (·.kind == "fn")).size
    | none => pure ()
  let nLinked := how[1]! + how[2]! + how[3]!
  IO.println s!"nmir: {c.nmir} ({nmirBytes.size} bytes), {m.functions.size} functions, producer {m.producer}"
  IO.println s!"functions linked to an item: {nLinked} of {m.functions.size} (exact {how[1]!}, by name {how[2]!}, contained {how[3]!}), unlinked {how[0]!}"
  IO.println s!"items with at least one NMIR function: {byItem.size}"
  IO.println s!"fn items of the {c.name} files reached from its root ({reachedFiles.size} files): {reachedFn.size}, linked {rl.size}; unlinked {unl.size} of which generic {unlGeneric}"
  IO.println s!"fn items of all files compiled by {c.name} ({prog.files.size} files): {allFn.size}, linked {al.size}"
  IO.println s!"fn items in files no {c.name} build compiles (bake programs only, no NMIR in Noema: WG-6470): {otherFn}"
  for u in unlinked.toList.take 12 do IO.println s!"  unlinked function {u}"
  unless c.out.isEmpty do
    let mut tsv := "key\tfile\treached\tlinked\tgeneric\n"
    for f in prog.files do
      for p in (pos.getD f #[]).filter (·.kind == "fn") do
        tsv := tsv ++ s!"{p.key}\t{f}\t{reachedFiles.contains f}\t{byItem.contains p.key}\t{p.generic}\n"
    IO.FS.writeFile c.out tsv
  -- commit the links
  let meaning := "nmir." ++ c.name
  let mut linkObjs : Array (ObjId × SemObject) := #[]
  for (key, es) in byItem.toList.toArray.qsort (fun a b => a.1 < b.1) do
    linkObjs := linkObjs.push (linkId key, .value ⟨.adt tLink [], linkD meaning es.toList⟩)
  let summary := DataVal.con tLinkSet 0
    [.lit (.str meaning), natD nmirBytes.size, natD m.functions.size, natD how[1]!, natD how[2]!, natD how[3]!,
     natD how[0]!, namesD unlinked.toList]
  linkObjs := linkObjs.push (linkSetId c.name, .value ⟨.adt tLinkSet [], summary⟩)
  let mut st := sv0
  let mut n := 1
  let groups := [linkTypeObjects] ++ chunks 2000 linkObjs.toList
  for grp in groups do
    let ops := grp.map fun (id, o) => J.obj [("put", .arr [.str id, encObject o])]
    let (st', r) ← call hooks st n "txn.commit" (J.obj [("message", .str "WG-6469: syntax item to NMIR function links"), ("ops", .arr ops)])
    n := n + 1
    match r with
    | .error e => do IO.eprintln s!"commit failed: {e}"; Sqlite.close db; return 1
    | .ok _ => st := st'
  IO.println s!"committed {linkObjs.size} link objects (one per linked item, one summary)"
  Sqlite.close db
  return 0

/-! ## nmir-objects: an NMIR file as per-function objects with contract links (WG-6476) -/

/-- Commit `--nmir FILE` as `nmir.module:<name>`, one `nmir.fn:<name>:<symbol>` per function and one
`l2.link:nmir:<name>:<symbol>` per function (down to the nyn syntax items in the store; `Unlinked` with a reason where
there is none).  Before anything is sent the header and the functions must rebuild the file's bytes; after the commit
the stored objects are read back, rebuilt and encoded again, and every construct is checked against the contract. -/
def nmirObjects (c : Cfg) : IO UInt32 := do
  let (db, sv0) ← openServer c.db
  let hooks := dbHooks db
  let objs ← match headSnapshot sv0 with
    | .ok o => pure o
    | .error _ => pure []
  let itemPre := itemId c.repo ""
  let filePre := fileId c.repo ""
  let mut items : Std.HashMap String DataVal := {}
  let mut files : Std.HashMap String DataVal := {}
  for (id, o) in objs do
    match o with
    | .value vd =>
      if id.startsWith itemPre then items := items.insert id vd.val
      else if id.startsWith filePre then files := files.insert (id.drop filePre.length).toString vd.val
    | _ => pure ()
  let nmirBytes ← IO.FS.readBinFile c.nmir
  let m ← match NynPlugin.NMIR.decode nmirBytes with
    | .ok m => pure m
    | .error e => do IO.eprintln s!"nmir: {e}"; Sqlite.close db; return 1
  let (h, fns) ← match NynPlugin.NmirObj.split c.name m with
    | .ok r => pure r
    | .error e => do IO.eprintln s!"nmir: {e}"; Sqlite.close db; return 1
  let fnMap : Std.HashMap String DataVal := fns.foldl (fun mp (k, d) => mp.insert k d) {}
  match NynPlugin.NmirObj.rebuild h (fnMap[·]?) with
  | .ok m2 =>
    if (NynPlugin.NMIR.encode m2).data != nmirBytes.data then do
      IO.eprintln "the objects do not rebuild the file's bytes"; Sqlite.close db; return 1
  | .error e => do IO.eprintln e; Sqlite.close db; return 1
  -- the positions of the syntax items of every file a function names
  let mut pos : Std.HashMap String (Array Pos) := {}
  for f in m.functions do
    match NynStore.L2.splitSpan f.span with
    | none => pure ()
    | some (file, _, _) =>
      let path := resolveDir "" file
      unless pos.contains path do
        match files.get? path >>= fileParts? with
        | some (_, parts) => pos := pos.insert path (filePositions itemPre parts (fun id => items.get? id))
        | none => pure ()
  let mut linkObjs : Array (ObjId × SemObject) := #[]
  let mut nodes := 0
  for f in m.functions do
    let l := NynStore.L2.linkOf c.repo c.name f (resolveDir "") (pos.get? ·)
    if l.down.any (fun d => match d with | .node .. => true | _ => false) then nodes := nodes + 1
    linkObjs := linkObjs.push l.object
  let fnObjs : Array (ObjId × SemObject) := fns.map fun (k, d) =>
    (NynPlugin.NmirObj.fnPrefix ++ k, .value ⟨.adt (NynPlugin.NmirObj.N "Function") [], d⟩)
  let headerObj : ObjId × SemObject :=
    (NynPlugin.NmirObj.moduleId c.name, .value ⟨.adt (NynPlugin.NmirObj.N "Module") [], h.toD⟩)
  let groups := [NynPlugin.NmirObj.typeObjects ++ Layer2.typeObjects] ++ chunks c.batch ((fnObjs ++ linkObjs).toList)
    ++ [[headerObj]]
  let mut st := sv0
  let mut n := 1
  for grp in groups do
    let ops := grp.map fun (id, o) => J.obj [("put", .arr [.str id, encObject o])]
    let (st', r) ← call hooks st n "txn.commit" (J.obj [("message", .str "WG-6476: NMIR functions as objects"), ("ops", .arr ops)])
    n := n + 1
    match r with
    | .error e => do IO.eprintln s!"commit failed: {e}"; Sqlite.close db; return 1
    | .ok _ => st := st'
  -- read back from the committed head
  let back ← match headSnapshot st with
    | .ok o => pure o
    | .error e => do IO.eprintln e; Sqlite.close db; return 1
  let mut stored : Std.HashMap String DataVal := {}
  for (id, o) in back do
    match o with
    | .value vd => stored := stored.insert id vd.val
    | _ => pure ()
  let fetch (id : String) : Option DataVal := stored.get? id
  let hb ← match (fetch (NynPlugin.NmirObj.moduleId c.name)).bind NynPlugin.NmirObj.Header.ofD with
    | some x => pure x
    | none => do IO.eprintln "the stored header does not read back"; Sqlite.close db; return 1
  let same ← match NynPlugin.NmirObj.rebuild hb (fun k => fetch (NynPlugin.NmirObj.fnPrefix ++ k)) with
    | .ok m2 => pure ((NynPlugin.NMIR.encode m2).data == nmirBytes.data)
    | .error e => do IO.eprintln e; Sqlite.close db; return 1
  let mut problems : Array String := #[]
  let mut cov : Layer2.Coverage := {}
  for (k, _) in fns do
    let id := NynPlugin.NmirObj.fnPrefix ++ k
    match fetch id with
    | some v =>
      problems := problems ++ (Layer2.conformsOne NynPlugin.NmirObj.dialect fetch id v).toArray
      cov := cov.add NynPlugin.NmirObj.dialect fetch id v
    | none => problems := problems.push s!"{id}: not in the store"
  IO.println s!"nmir-objects: {c.nmir} ({nmirBytes.size} bytes): header + {fns.size} function objects + {linkObjs.size} link objects in {n - 1} transactions"
  IO.println s!"nmir-objects: from the store the module encodes to {if same then "the file's bytes" else "DIFFERENT bytes"}; contract: {cov.constructs} constructs, linked to a syntax item {cov.linked}, unlinked with a reason {cov.unlinked}, problems {problems.size}"
  for p in problems.toList.take 10 do IO.println s!"  {p}"
  Sqlite.close db
  return if same && problems.isEmpty then 0 else 1

/-- Parse every census file, require the print to equal the file, count what was found. -/
def check (c : Cfg) : IO UInt32 := do
  let ce ← computeCensus c
  let mut bad : Array String := #[]
  let mut bytes := 0
  let mut files := 0
  let mut kinds : Std.HashMap String Nat := {}
  let mut items := 0
  let mut dupKeys := 0
  let mut tokens := 0
  let mut unknown := 0
  let mut others : Array String := #[]
  let mut dupSample : Array String := #[]
  let mut taken : Std.HashMap String Nat := {}
  for f in ce.files do
    let b ← IO.FS.readBinFile (c.base ++ "/" ++ f)
    let toks := lex b
    let lexed := toks.foldl (fun o t => o ++ t.text) ByteArray.empty
    if lexed != b then bad := bad.push s!"{f}: tokens do not concatenate to the file"
    tokens := tokens + toks.size
    unknown := unknown + (toks.filter fun t => t.kind == kUnknown).size
    let p := parse b
    if p.print != b then bad := bad.push s!"{f}: parts do not print to the file"
    else
      let mut ok := true
      for it in p.items do
        let o := Nodes.print ByteArray.empty (nodesOf it.core)
        if o != it.core then ok := false
        kinds := kinds.insert it.kind (kinds.getD it.kind 0 + 1)
        if it.kind == "other" then others := others.push s!"{f}: {String.fromUTF8! (it.core.extract 0 (min 60 it.core.size))}"
      if !ok then bad := bad.push s!"{f}: a core does not print through its tree"
      else
        files := files + 1
        bytes := bytes + b.size
    items := items + p.items.size
    let (keys, t') := itemKeys (moduleOf f p) p.items taken
    taken := t'
    let dups := keys.filter fun k => (k.splitOn "#").length > 2
    dupKeys := dupKeys + dups.size
    dupSample := dupSample ++ dups
  IO.println s!"check: {ce.files.size} files, {files} round-tripped ({bytes} bytes), mismatches {bad.size}"
  IO.println s!"tokens {tokens}, unknown tokens {unknown}, items {items}, keys numbered for a repeated name {dupKeys}, unresolved imports {ce.unresolved.size}"
  for (k, n) in kinds.toList.toArray.qsort (fun a b => a.1 < b.1) do IO.println s!"  {k}: {n}"
  for d in dupSample.toList.take 25 do IO.println s!"  numbered: {d}"
  for m in bad do IO.println s!"  MISMATCH {m}"
  for o in others.toList.take 20 do IO.println s!"  other: {o}"
  for (f, i) in ce.unresolved.toList.take 20 do IO.println s!"  unresolved import {i} in {f}"
  return if bad.isEmpty then 0 else 1


/-! ## canonical form (WG-6480) -/

/-- Write the canonical text of every census file under `--out` (the package files are copied unchanged), and check:
the canonical text keeps every non-trivia token, printing it again gives the same bytes, and it parses and prints
back losslessly. -/
def canonCmd (c : Cfg) : IO UInt32 := do
  let ce ← computeCensus c
  let mut bad : Array String := #[]
  let mut inBytes := 0
  let mut outBytes := 0
  let mut files := 0
  for f in ce.files do
    let b ← IO.FS.readBinFile (c.base ++ "/" ++ f)
    let o := canon b
    inBytes := inBytes + b.size
    outBytes := outBytes + o.size
    files := files + 1
    if sigTokens o != sigTokens b then bad := bad.push s!"{f}: tokens differ"
    if canon o != o then bad := bad.push s!"{f}: not idempotent"
    if (parse o).print != o then bad := bad.push s!"{f}: canonical text does not read back through the item cut"
    unless c.out.isEmpty do
      let dest : System.FilePath := c.out ++ "/" ++ f
      if let some pp := dest.parent then IO.FS.createDirAll pp
      IO.FS.writeBinFile dest o
  unless c.out.isEmpty do
    for pf in packageFiles do
      let b ← IO.FS.readBinFile (c.base ++ "/" ++ pf)
      let dest : System.FilePath := c.out ++ "/" ++ pf
      if let some pp := dest.parent then IO.FS.createDirAll pp
      IO.FS.writeBinFile dest b
  IO.println s!"canon: {files} files, {inBytes} bytes -> {outBytes} bytes, failures {bad.size}"
  for m in bad.toList.take 40 do IO.println s!"  {m}"
  return if bad.isEmpty then 0 else 1


/-! ## seeds (WG-6480) -/

/-- The coder of a seed: model 0 is the general-purpose one, 1 adds the match model, 2 adds the name-and-structure model. -/
def runCodec (model : Nat) (lr limit : Nat) (segs : Array Nat) (enc : Bool) (src : ByteArray) (n : Nat) (cls : ByteArray) : ByteArray × Array Float :=
  match model with
  | 1 => Codec.run (σ := Unit) { useMatch := true, lr, limit, segs } enc src n cls
  | 2 => Codec.run (σ := Model.S) { Model.params with lr, limit, segs } enc src n cls
  | _ => Codec.run (σ := Unit) { lr, limit, segs } enc src n cls

/-- Code the first `--limit` bytes of a file with a model and print the size (for tuning on a sample). -/
def seedBench (c : Cfg) : IO UInt32 := do
  let b ← IO.FS.readBinFile c.seed
  let n := if c.batch > 1000 then min c.batch b.size else b.size
  let data := b.extract 0 n
  let clsPath : String := (c.seed.dropEnd 4).toString ++ ".cls"
  let cls ← try IO.FS.readBinFile clsPath catch _ => pure ByteArray.empty
  let t0 ← IO.monoMsNow
  let (code, costs) := runCodec c.model c.lr c.limit #[] true data n cls
  let t1 ← IO.monoMsNow
  IO.println s!"bench model {c.model}: {n} bytes -> {code.size} bytes, {t1 - t0} ms"
  let names := ["names", "structure", "literals", "manifest", "comments", "layout"]
  for i in [0:6] do IO.println s!"  cost {names[i]!}: {costs[i]! / 8.0} bytes"
  let (back, _) := runCodec c.model c.lr c.limit #[] false code n ByteArray.empty
  IO.println s!"  decodes to the same bytes: {back == data}"
  return 0

/-- The files of a seed: every census source and the package files under `--base`, as lossless or canonical records. -/
def seedFiles (c : Cfg) : IO (Array (String × ByteArray × Nat)) := do
  let ce ← computeCensus c
  let mut files : Array (String × ByteArray × Nat) := #[]
  for f in ce.files do files := files.push (f, ← IO.FS.readBinFile (c.base ++ "/" ++ f), if c.canonical then 0 else 1)
  for pf in packageFiles do files := files.push (pf, ← IO.FS.readBinFile (c.base ++ "/" ++ pf), 2)
  return files

/-- Make a seed from the original files under `--base`: lossless by default, comment-free canonical with
`--canonical`.  The stream is decoded again before anything is written, and must give the expected files. -/
def seedMake (c : Cfg) : IO UInt32 := do
  let files ← seedFiles c
  match Seed.buildStream files with
  | .error e => do IO.eprintln e; return 1
  | .ok (stream, cls) =>
    let back := Seed.parseStream stream
    match back with
    | .error e => do IO.eprintln s!"stream does not parse: {e}"; return 1
    | .ok fs =>
      for ((path, bytes, fk), (p2, b2)) in files.toList.zip fs.toList do
        let want := if fk == 0 then canon bytes else bytes
        if p2 != path || b2 != want then do IO.eprintln s!"stream does not give back {path}"; return 1
    let t0 ← IO.monoMsNow
    let (code, costs) := runCodec c.model c.lr c.limit #[] true stream stream.size cls
    let t1 ← IO.monoMsNow
    let seed := Seed.pack c.model.toUInt8 (if c.canonical then 1 else 0) stream.size code
    IO.FS.writeBinFile c.out seed
    IO.println s!"seed ({if c.canonical then "canonical" else "lossless"}): {files.size} files, stream {stream.size} bytes, code {code.size} bytes, seed file {seed.size} bytes, {t1 - t0} ms"
    let names := ["names", "structure", "literals", "manifest", "comments", "layout"]
    for i in [0:6] do
      IO.println s!"  cost {names[i]!}: {costs[i]! / 8.0} bytes"
    return 0

/-- Expand a seed to the files under `--out`, then commit them to the store at `--db` and print the snapshot id.
Reads only the seed file. -/
def seedExpand (c : Cfg) : IO UInt32 := do
  let b ← IO.FS.readBinFile c.seed
  match Seed.unpack b with
  | .error e => do IO.eprintln e; return 1
  | .ok (model, _flavor, n, code) =>
    let t0 ← IO.monoMsNow
    let (stream, _) := runCodec model.toNat c.lr c.limit #[] false code n ByteArray.empty
    let t1 ← IO.monoMsNow
    match Seed.parseStream stream with
    | .error e => do IO.eprintln e; return 1
    | .ok files =>
      for (path, bytes) in files do
        let dest : System.FilePath := c.out ++ "/" ++ path
        if let some pp := dest.parent then IO.FS.createDirAll pp
        IO.FS.writeBinFile dest bytes
      IO.println s!"expand: {files.size} files, stream {stream.size} bytes, decoded in {t1 - t0} ms"
      if c.db.isEmpty then return 0 else commit { c with base := c.out }

/-- Write the canonical text (each file after a `path` line) and the token stream of the canonical files under
`--base`, for the external compressors the seed is compared with. -/
def seedStreams (c : Cfg) : IO UInt32 := do
  let ce ← computeCensus c
  let mut text := ByteArray.empty
  for f in ce.files do
    let b ← IO.FS.readBinFile (c.base ++ "/" ++ f)
    text := (text ++ f.toUTF8).push 10 ++ (if c.canonical then canon b else b)
  for pf in packageFiles do
    let b ← IO.FS.readBinFile (c.base ++ "/" ++ pf)
    text := (text ++ pf.toUTF8).push 10 ++ b
  let files ← seedFiles c
  match Seed.buildStream files with
  | .error e => do IO.eprintln e; return 1
  | .ok (stream, cls) =>
    IO.FS.writeBinFile (c.out ++ ".text") text
    IO.FS.writeBinFile (c.out ++ ".tok") stream
    IO.FS.writeBinFile (c.out ++ ".cls") cls
    let mut parts : Array ByteArray := Array.replicate 6 ByteArray.empty
    for i in [0:stream.size] do
      let k := (cls[i]?.getD 0).toNat
      parts := parts.modify k (·.push stream[i]!)
    let names := ["names", "structure", "literals", "manifest", "comments", "layout"]
    let mut line := ""
    for i in [0:6] do
      IO.FS.writeBinFile (c.out ++ "." ++ names[i]!) parts[i]!
      line := line ++ s!" {names[i]!} {parts[i]!.size}"
    IO.println s!"streams: text {text.size} bytes, tokens {stream.size} bytes ({line.trimAscii})"
    return 0

/-- Seed deltas of a chain of commits (WG-6480): the model is primed with the files of `--base` (as a seed stream) and
then codes the files each `--rest` directory holds, one after the other, as the continuing seed; the cost of each
step is the seed delta.  `--md` names the list of paths (one per line) the seed holds. -/
def seedChain (c : Cfg) : IO UInt32 := do
  let list := (← IO.FS.readFile c.md).splitOn "
" |>.filter (· != "")
  let dirs := c.base :: c.rest
  let mut stream := ByteArray.empty
  let mut cls := ByteArray.empty
  let mut segs : Array Nat := #[]
  let mut sizes : Array Nat := #[]
  for d in dirs do
    let mut files : Array (String × ByteArray × Nat) := #[]
    for f in list do
      let p := d ++ "/" ++ f
      if ← System.FilePath.pathExists p then
        let b ← IO.FS.readBinFile p
        files := files.push (f, b, if f.endsWith "nyn.package" then 2 else if c.canonical then 0 else 1)
    match Seed.buildStream files with
    | .error e => do IO.eprintln e; return 1
    | .ok (s, k) =>
      segs := segs.push stream.size
      sizes := sizes.push files.size
      stream := stream ++ s
      cls := cls ++ k
  let t0 ← IO.monoMsNow
  let (code, costs) := runCodec c.model c.lr c.limit segs true stream stream.size cls
  let t1 ← IO.monoMsNow
  IO.println s!"chain model {c.model}: stream {stream.size} bytes, code {code.size} bytes, {t1 - t0} ms"
  for i in [0:segs.size] do
    IO.println s!"step {i}	files {sizes[i]!}	stream {(if i + 1 < segs.size then segs[i + 1]! else stream.size) - segs[i]!}	cost {costs[8 + i]! / 8.0}"
  return 0

/-- Canonical text of every `.nyn` file below `--base`, written under `--out` at the same relative paths. -/
partial def canonWalk (root : System.FilePath) (rel : String) (out : System.FilePath) : IO Nat := do
  let mut n := 0
  for e in (← System.FilePath.readDir (root / rel)) do
    let r := if rel.isEmpty then e.fileName else rel ++ "/" ++ e.fileName
    if ← System.FilePath.isDir e.path then n := n + (← canonWalk root r out)
    else if e.fileName.endsWith ".nyn" then
      let dest := out / r
      if let some pp := dest.parent then IO.FS.createDirAll pp
      IO.FS.writeBinFile dest (canon (← IO.FS.readBinFile e.path))
      n := n + 1
  return n

/-- `item --db DB KEY...`: open the store lazily (`Store.Lazy`, WG-6473) and print each item's bytes from the head
revision of `main`; only the revision rows, the head's entries and the items asked for are read and checked. -/
def itemCmd (c : Cfg) : IO UInt32 := do
  let t0 ← IO.monoMsNow
  let db ← orFail (Store.openStore c.db)
  let lz ← orFail (Store.openLazy db)
  let some h := lz.head Store.mainBranch | do IO.eprintln "no branch main"; return 1
  let mut code : UInt32 := 0
  for key in c.rest do
    let id := if key.startsWith "syn." then key else itemId c.repo key
    match ← orFail (lz.get h id) with
    | some (.value vd) =>
      match itemBytes? vd.val with
      | some b => IO.print (String.fromUTF8? b |>.getD s!"<{b.size} bytes, not UTF-8>")
      | none => IO.eprintln s!"{id}: not a syntax item"; code := 1
    | some _ => IO.eprintln s!"{id}: not a value object"; code := 1
    | none => IO.eprintln s!"{id}: not in revision {h}"; code := 1
  let t1 ← IO.monoMsNow
  IO.eprintln s!"open plus {c.rest.length} item(s): {t1 - t0} ms (revision {h} of {lz.heads.size})"
  Sqlite.close db
  return code

def snapshotCmd (c : Cfg) : IO UInt32 := do
  let (db, sv) ← openServer c.db
  IO.println s!"snapshot {snapshotHex sv}"
  Sqlite.close db
  return 0

/-! ## data inputs (WG-6645): the files the valley's programs read, held as objects and linked to the nyn items -/

/-- One census row of `DATA-INPUTS.tsv` (`scripts/data-census.sh`). -/
structure DataRow where
  role : String
  cls : String
  fmt : String
  readers : List String
  root : String
  rel : String
  bytes : Nat
  sha : String

def dataRows (path : String) : IO (Array DataRow) := do
  let text ← IO.FS.readFile path
  let mut out : Array DataRow := #[]
  for line in text.splitOn "\n" do
    match ((line.splitOn "\r").headD "").splitOn "\t" with
    | [role, cls, fmt, readers, root, rel, bytes, sha] =>
      if role != "role" && bytes != "MISSING" then
        out := out.push { role, cls, fmt, readers := (readers.splitOn ",").filter (· != "-"), root, rel,
                          bytes := bytes.toNat?.getD 0, sha }
    | _ => pure ()
  return out

def rootDirOf (c : Cfg) (root : String) : Option String :=
  c.roots.findSome? fun r =>
    match r.splitOn "=" with
    | [n, d] => if n == root then some d else none
    | _ => none

/-- Literal index of the nyn census: literal -> item ids (one entry per occurrence), by full text and by basename; and
file -> item ids of the whole file. -/
def dataItemIndex (c : Cfg) (files : Array String) :
    IO (Std.HashMap String (Array String) × Std.HashMap String (Array String) × Std.HashMap String (Array String)) := do
  let mut lit : Std.HashMap String (Array String) := {}
  let mut bas : Std.HashMap String (Array String) := {}
  let mut fk : Std.HashMap String (Array String) := {}
  let mut taken : Std.HashMap String Nat := {}
  for f in files do
    let b ← IO.FS.readBinFile (c.base ++ "/" ++ f)
    let p := parse b
    let mod := moduleOf f p
    let (keys, t') := itemKeys mod p.items taken
    taken := t'
    for i in [0:p.items.size] do
      let it := p.items[i]!
      let iid := NynStore.itemId c.repo keys[i]!
      fk := fk.insert f ((fk.getD f #[]).push iid)
      for l in NynStore.stringLiterals (it.attached ++ it.core ++ it.trailing) do
        lit := lit.insert l ((lit.getD l #[]).push iid)
        bas := bas.insert (NynStore.dataBaseName l) ((bas.getD (NynStore.dataBaseName l) #[]).push iid)
  return (lit, bas, fk)

/-- Occurrence counts of each id in an array. -/
def countsOf (a : Array String) : List (String × Nat) :=
  a.foldl (fun (acc : List (String × Nat)) i =>
    match acc.lookup i with
    | some k => (i, k + 1) :: acc.filter (fun p => p.1 != i)
    | none => (i, 1) :: acc) []

/-- The links of one data row: rule 1 (a literal equal to its path), rule 2 (a literal with its file name), rule 4
(every item of the entry file of a program that reads it).  Each entry is (item id, rule, count). -/
def linkEntriesOf (lit bas fk : Std.HashMap String (Array String)) (row : DataRow) : List (String × Nat × Nat) :=
  let r1 := (countsOf ((lit.getD row.rel #[]) ++ (lit.getD ("/" ++ row.rel) #[]))).map fun (i, k) => (i, 1, k)
  let r2 := (countsOf (bas.getD (NynStore.dataBaseName row.rel) #[])).map fun (i, k) => (i, 2, k)
  let r4 := row.readers.foldl (fun acc r =>
    acc ++ ((fk.getD ("tools/" ++ r ++ "/src/main.nyn") #[]).toList.map fun i => (i, 4, 1))) []
  r1 ++ r2 ++ r4

/-- The objects of one data row and the class it was stored as. -/
def rowObjects (dir : String) (row : DataRow) (binLimit : Nat) (es : List (String × Nat × Nat)) (reason : String) :
    IO (Array (ObjId × SemObject) × String) := do
  let path := dir ++ "/" ++ row.rel
  let linkObj : ObjId × SemObject := (dataLinkId row.root row.rel, .value ⟨.adt tDLink [], dLink reason es⟩)
  let textObj (b : ByteArray) (why : String) : ObjId × SemObject :=
    (dataTextId row.root row.rel, .value ⟨.adt tText [], textD row.fmt why b⟩)
  if row.cls == "bin" && row.bytes > binLimit then
    return (#[(dataBlobId row.root row.rel, .value ⟨.adt tBlob [], blobD row.fmt row.bytes row.sha⟩), linkObj], "blob")
  let b ← IO.FS.readBinFile path
  if b.size != row.bytes then
    throw (IO.userError s!"{row.rel}: {b.size} bytes, the census says {row.bytes}")
  if row.cls == "json" then
    match parseJsonFile b with
    | .ok t =>
      match jsonD row.rel b.size t with
      | some dv =>
        if printTreeOf t (b.size + 1) == some b then
          return (#[(dataJsonId row.root row.rel, .value ⟨.adt tJson [], dv⟩), linkObj], "json")
        else
          return (#[textObj b "JSON tree does not print back to the file", linkObj], "text")
      | none => return (#[textObj b "JSON tree is deeper than its size allows", linkObj], "text")
    | .error e => return (#[textObj b s!"JSON does not parse: {e}", linkObj], "text")
  if row.cls == "bin" then
    if Noema.Hash.sha256HexBA b != row.sha then
      throw (IO.userError s!"{row.rel}: sha256 differs from the census")
    return (#[(dataBinId row.root row.rel, .value ⟨.adt tBin [], binD row.fmt b⟩), linkObj], "bin")
  return (#[textObj b s!"not yet structured: no parser for {row.fmt} in Noema yet", linkObj], "text")

def sendObjs (hooks : Rpc.Hooks) (st : Server) (n : Nat) (message : String) (objs : Array (ObjId × SemObject)) :
    IO (Server × Nat × Option String) := do
  let ops := objs.toList.map fun (id, o) => J.obj [("put", .arr [.str id, encObject o])]
  let (st', r) ← call hooks st n "txn.commit" (J.obj [("message", .str message), ("ops", .arr ops)])
  match r with
  | .error e => return (st, n + 1, some e)
  | .ok _ => return (st', n + 1, none)

def dataCommit (c : Cfg) : IO UInt32 := do
  let rows ← dataRows c.data
  if rows.isEmpty then
    IO.eprintln s!"data-commit: no rows in {c.data}"
    return 1
  let ce ← computeCensus c
  let (lit, bas, fk) ← dataItemIndex c ce.files
  let (db, sv0) ← openServer c.db
  let hooks := dbHooks db
  let msg := "WG-6645: data inputs as objects, linked to the nyn items that read them"
  let mut st := sv0
  let mut n := 1
  let mut batch : Array (ObjId × SemObject) := dataTypeObjects.toArray
  let mut batchBytes := 0
  let mut counts : Std.HashMap String Nat := {}
  let mut linked := 0
  let mut unlinked : Array String := #[]
  let mut srcBytes := 0
  let mut rule1 := 0
  let mut rule2 := 0
  let mut rule4 := 0
  for row in rows do
    let some dir := rootDirOf c row.root | do
      IO.eprintln s!"data-commit: no --root {row.root}=DIR"
      Sqlite.close db
      return 1
    let es := linkEntriesOf lit bas fk row
    let reason :=
      if !es.isEmpty then ""
      else if row.readers.isEmpty then "read by no program: the chain runs it or it is compared by hash"
      else "no nyn item names the file, and the entry file of its readers is not in the census"
    let (objs, kind) ← rowObjects dir row c.binLimit es reason
    counts := counts.insert kind (counts.getD kind 0 + 1)
    srcBytes := srcBytes + row.bytes
    if es.isEmpty then unlinked := unlinked.push s!"{row.root}:{row.rel}\t{reason}"
    else linked := linked + 1
    if es.any (fun e => e.2.1 == 1) then rule1 := rule1 + 1
    if es.any (fun e => e.2.1 == 2) then rule2 := rule2 + 1
    if es.any (fun e => e.2.1 == 4) then rule4 := rule4 + 1
    for o in objs do batch := batch.push o
    batchBytes := batchBytes + row.bytes
    if batchBytes ≥ 33554432 || batch.size ≥ 64 then
      let (st', n', e) ← sendObjs hooks st n msg batch
      n := n'
      if let some m := e then
        IO.eprintln s!"commit failed: {m}"
        Sqlite.close db
        return 1
      st := st'
      batch := #[]
      batchBytes := 0
  let (_, _, e) ← sendObjs hooks st n msg batch
  if let some m := e then
    IO.eprintln s!"commit failed: {m}"
    Sqlite.close db
    return 1
  let mut summary := ""
  for (k, v) in counts.toList do
    summary := summary ++ s!" {k} {v}"
  IO.println s!"data: {rows.size} files ({srcBytes} bytes), stored as:{summary}"
  IO.println s!"links: {linked} of {rows.size} files linked; rule 1 (literal path) {rule1}, rule 2 (literal file name) {rule2}, rule 4 (entry file of a reader) {rule4}; unlinked {unlinked.size}"
  unless c.out.isEmpty do
    IO.FS.writeFile (c.out ++ "/data-unlinked.tsv") (String.intercalate "\n" unlinked.toList ++ "\n")
  Sqlite.close db
  return 0

/-- Round trip of the data objects in the head revision: each file's bytes from its stored object. -/
def checkRowData (path : String) (row : DataRow) (d : DataVal) : IO (Except String String) := do
  if let some t := jsonTreeOf? d then
    let s ← IO.FS.readBinFile path
    return if printTreeOf t (d.size + 1) == some s then .ok "json" else .error "JSON tree prints differently"
  match d with
  | .con t 0 [_, _, .lit (.bytes b)] =>
    if t != tText then return .error "not a data object"
    let s ← IO.FS.readBinFile path
    return if b == s then .ok "text" else .error "stored text differs"
  | .con t 0 [_, .lit (.bytes b)] =>
    if t != tBin then return .error "not a data object"
    let s ← IO.FS.readBinFile path
    return if b == s then .ok "bin" else .error "stored bytes differ"
  | .con t 0 [_, sz, .lit (.str sha)] =>
    -- a blob's bytes stay on disk: its size is checked here, its hash by `sha256sum -c` outside the sandbox
    if t != tBlob then return .error "not a data object"
    let size := sz |> Layer1.natOf? |>.getD 0
    let real ← (System.FilePath.metadata path)
    if real.byteSize.toNat != size then return .error s!"blob size {size} differs from the file"
    return if sha == row.sha then .ok "blob" else .error "blob sha256 differs from the census"
  | _ => return .error "not a data object"

def dataPrint (c : Cfg) : IO UInt32 := do
  let rows ← dataRows c.data
  let (db, sv) ← openServer c.db
  let objs ← match headSnapshot sv with
    | .ok o => pure o
    | .error e => do IO.eprintln e; Sqlite.close db; return 1
  let mut m : Std.HashMap String DataVal := {}
  for (id, o) in objs do
    match o with
    | .value vd => if id.startsWith "data." then m := m.insert id vd.val
    | _ => pure ()
  let mut ok : Std.HashMap String Nat := {}
  let mut bad : Array String := #[]
  let mut linksMissing := 0
  for row in rows do
    let some dir := rootDirOf c row.root | do
      IO.eprintln s!"data-print: no --root {row.root}=DIR"
      Sqlite.close db
      return 1
    let cands := [dataJsonId row.root row.rel, dataTextId row.root row.rel, dataBinId row.root row.rel, dataBlobId row.root row.rel]
    match cands.findSome? (fun i => m.get? i |>.map fun d => (i, d)) with
    | none => bad := bad.push s!"{row.rel}: no data object"
    | some (_, d) =>
      match ← checkRowData (dir ++ "/" ++ row.rel) row d with
      | .ok k => ok := ok.insert k (ok.getD k 0 + 1)
      | .error e => bad := bad.push s!"{row.rel}: {e}"
    unless m.contains (dataLinkId row.root row.rel) do linksMissing := linksMissing + 1
  let total := ok.fold (fun a _ v => a + v) 0
  IO.println s!"print: {total} of {rows.size} data files identical to their stored objects ({ok.toList.map (fun (k, v) => s!"{k} {v}")}), links missing {linksMissing}, mismatches {bad.size}"
  for x in bad.toList.take 30 do IO.println s!"  {x}"
  Sqlite.close db
  return if bad.isEmpty && linksMissing == 0 then 0 else 1

/-- A structured value of a stored JSON file: by object id (`--id`) or by the look's `id` member (`--look`), at a
dotted path of keys (`--path palette.foliage`). Prints one JSON line: the object, the path, the value's type and the
value as JSON. -/
def dataQuery (c : Cfg) : IO UInt32 := do
  let (db, sv) ← openServer c.db
  let objs ← match headSnapshot sv with
    | .ok o => pure o
    | .error e => do IO.eprintln e; Sqlite.close db; return 1
  let mut m : Std.HashMap String DataVal := {}
  for (id, o) in objs do
    match o with
    | .value vd => if id.startsWith "data.json:" then m := m.insert id vd.val
    | _ => pure ()
  -- the tree with the size of the value that holds it (the fuel of its printing)
  let hit : Option (String × JN × Nat) :=
    if !c.objId.isEmpty then
      (m.get? c.objId).bind fun d => (jsonTreeOf? d).map fun t => (c.objId, t, d.size + 1)
    else m.toList.findSome? fun (id, d) =>
      match jsonTreeOf? d with
      | some t => if topIdOf? t == some c.look then some (id, t, d.size + 1) else none
      | none => none
  match hit with
  | none =>
    IO.eprintln "data-query: no such JSON object"
    Sqlite.close db
    return 1
  | some (id, t, fuel) =>
    let path := if c.qpath.isEmpty then [] else c.qpath.splitOn "."
    match valueAtPath? t path with
    | none =>
      IO.eprintln s!"data-query: no value at {c.qpath} in {id}"
      Sqlite.close db
      return 1
    | some v =>
      let raw := (String.fromUTF8? ((printNodeF fuel ByteArray.empty v).getD ByteArray.empty |> wsStrip)).getD ""
      IO.println ("{\"object\":\"" ++ id ++ "\",\"path\":\"" ++ c.qpath ++ "\",\"type\":\"" ++ kindWord v ++ "\",\"value\":" ++ raw ++ "}")
      Sqlite.close db
      return 0

/-! ## nmir3-commit and field-query: NMIR's layer 3 in the store (WG-6646) -/

/-- The kernel program of the head revision: its types, effects and definitions. -/
def snapshotProgram (objs : List (ObjId × SemObject)) : Program :=
  let (ts, es, ds) := objs.foldl (fun (acc : Std.HashMap TypeId TypeDecl × Std.HashMap EffId EffDecl ×
      Std.HashMap DefId DefDecl) (id, o) =>
    match o with
    | .type d => (acc.1.insert id d, acc.2.1, acc.2.2)
    | .effect d => (acc.1, acc.2.1.insert id d, acc.2.2)
    | .defn d => (acc.1, acc.2.1, acc.2.2.insert id d)
    | _ => acc) ({}, {}, {})
  { type? := ts.get?, eff? := es.get?, def? := ds.get? }

/-- Translate a program's NMIR to layer 3, summarise its effects, commit every object, then read back: each stored
definition type-checks against the stored program, every function's construct conforms to the dialect contract,
and each translated function has its effect summary. -/
def nmir3Commit (c : Cfg) : IO UInt32 := do
  let (db, sv0) ← openServer c.db
  let hooks := dbHooks db
  let bytes ← IO.FS.readBinFile c.nmir
  let m ← match NynPlugin.NMIR.decode bytes with
    | .ok m => pure m
    | .error e => do IO.eprintln s!"nmir: {e}"; Sqlite.close db; return 1
  let p := NynPlugin.Nmir3.program c.name m
  let sums := NynPlugin.Nmir3.summaries m
  let objs := NynStore.L3.programObjects p sums
  let mut st := sv0
  let mut n := 1
  -- the definitions refer to each other (calls, recursion): they go in one transaction, after the kernel objects
  let isDef (o : ObjId × SemObject) : Bool := match o.2 with | .defn _ => true | _ => false
  let defs := objs.toList.filter isDef
  let rest := objs.toList.filter (!isDef ·)
  for grp in [NynStore.L3.kernelObjects, defs] ++ chunks c.batch rest do
    let ops := grp.map fun (id, o) => J.obj [("put", .arr [.str id, encObject o])]
    let (st', r) ← call hooks st n "txn.commit" (J.obj [("message", .str s!"WG-6646: layer 3 of {c.name}"), ("ops", .arr ops)])
    n := n + 1
    match r with
    | .error e => do IO.eprintln s!"commit failed: {e}"; Sqlite.close db; return 1
    | .ok _ => st := st'
  let back ← match headSnapshot st with
    | .ok o => pure o
    | .error e => do IO.eprintln e; Sqlite.close db; return 1
  let mut values : Std.HashMap String DataVal := {}
  let mut present : Std.HashSet String := {}
  for (id, o) in back do
    present := present.insert id
    match o with
    | .value vd => values := values.insert id vd.val
    | _ => pure ()
  let P := snapshotProgram back
  let fetch (id : String) : Option DataVal :=
    match values.get? id with
    | some v => some v
    | none => if present.contains id then some (.lit (.str id)) else none
  let mut translated := 0
  let mut typeErrors : Array String := #[]
  let mut problems : Array String := #[]
  let mut withFx := 0
  let mut refused : Std.HashMap String Nat := {}
  for (s, r) in p.fns do
    let key := NynPlugin.NmirObj.fnKey c.name s
    match r with
    | .ok _ =>
      match P.def? (NynPlugin.Nmir3.fnDefId c.name s) with
      | some d =>
        translated := translated + 1
        match NynPlugin.Nmir3.checkDef P d with
        | .ok () => pure ()
        | .error e => typeErrors := typeErrors.push s!"{s}: {e.take 200}"
      | none => problems := problems.push s!"{s}: definition not stored"
      if (values.get? (NynStore.L3.fxId c.name s)).isSome then withFx := withFx + 1
    | .error e =>
      let rule := (e.splitOn "|").headD e
      refused := refused.insert rule ((refused.getD rule 0) + 1)
    let id := NynPlugin.NmirObj.fnPrefix ++ key
    match values.get? id with
    | some v => problems := problems ++ (Layer2.conformsOne NynPlugin.NmirObj.dialect fetch id v).toArray
    | none => problems := problems.push s!"{id}: the NMIR function object is not in the store (run nmir-objects first)"
  IO.println s!"nmir3-commit {c.name}: {p.fns.size} functions: {translated} defined in layer 3 and stored, refused {refused.toList}; {objs.size} objects in {n - 1} transactions"
  IO.println s!"nmir3-commit {c.name}: read back: type errors {typeErrors.size}; effect summaries {withFx} of {translated}; contract problems {problems.size}"
  for e in typeErrors.toList.take 5 do IO.println s!"  {e}"
  for e in problems.toList.take 5 do IO.println s!"  {e}"
  Sqlite.close db
  return if typeErrors.isEmpty && problems.isEmpty && withFx == translated then 0 else 1

/-- The value of a named field of what a function builds, from the store alone: the struct's layout from its layer-1
item (`NynStore.Layout`), the function's layer-3 definition evaluated on the reference machine with the stored image,
and the bytes at the field's offset read at the field's type.
`field-query --db D --name PROGRAM --item engine.flora.species#oak --path Genome.leaf_a` -/
def fieldQuery (c : Cfg) : IO UInt32 := do
  let (db, sv) ← openServer c.db
  let objs ← match headSnapshot sv with
    | .ok o => pure o
    | .error e => do IO.eprintln e; Sqlite.close db; return 1
  Sqlite.close db
  let t0 ← IO.monoMsNow
  let report : Except String (Field.Projection × ByteArray × Nat) := do
    let q ← Field.resolve (Field.valuesOf objs) c.repo c.name c.item c.qpath
    let (bytes, steps) ← Field.evaluate (snapshotProgram objs) q
    return (q, bytes, steps)
  match report with
  | .error e => IO.eprintln s!"field-query: {e}"; return 1
  | .ok (q, bytes, steps) =>
    let t1 ← IO.monoMsNow
    IO.println s!"{c.item} {c.qpath}: offset {q.offset} of {q.size} bytes; {Layout.render bytes q.offset 64 q.member}"
    IO.println s!"  by {q.id} on the reference machine: {steps} steps, {t1 - t0} ms"
    return 0

/-! ## Staging a checked inverse. The public driver owns the private working
directory and publishes it only after compiling every predicted module. -/

def requireResult {α : Type} (r : Except String α) : IO α := do
  match r with
  | .ok x => pure x
  | .error e => throw (IO.userError e)

def safePart (s : String) : Bool :=
  !s.isEmpty && s != "." && !s.endsWith "." &&
    s.toList.all (fun c => c.isAlphanum || ['_', '-', '.'].contains c)

def writeStaged (dir path : String) (b : ByteArray) : IO Unit := do
  unless (path.splitOn "/").all safePart do throw (IO.userError s!"inverse.unsafe_path: {path}")
  let dest : System.FilePath := dir ++ "/" ++ path
  if ← dest.pathExists then throw (IO.userError s!"inverse.collision: {path}")
  if let some parent := dest.parent then IO.FS.createDirAll parent
  IO.FS.writeBinFile dest b

def editStage (dir repo : String) (requests : List String) : IO UInt32 := do
  let path := dir ++ "/candidate.db"
  unless (← System.FilePath.pathExists path) && !(← System.FilePath.pathExists (dir ++ "/store.db")) &&
      !requests.isEmpty && requests.length % 6 == 0 do
    throw (IO.userError "inverse.arguments: edit-stage STAGING REPO MODE PROGRAM ITEM PATH OLD VALUE ...")
  let (db,sv) ← openServer path
  try
    let objs ← requireResult (headSnapshot sv)
    let mut values := Field.valuesOf objs
    let mut p := snapshotProgram objs
    let mut ops : Std.HashMap String SemObject := {}
    let mut modules : Std.HashMap String ByteArray := {}
    let mut reports := #[]
    let mut checks := #[]
    for row in chunks 6 requests do
      let [mode,name,key,field,old,value] := row | throw (IO.userError "inverse.arguments")
      unless mode == "field" || mode == "literal" do throw (IO.userError "inverse.mode")
      let r : Inverse.Request := ⟨repo,name,key,field,value,if mode == "literal" then some old else none⟩
      let plan ← requireResult (Inverse.plan values p r)
      let site := plan.site
      let origin := s!"{site.path}:{site.line}:{site.col}"
      IO.println s!"{key} {field} {site.original.spelling} -> {value} at {origin}: {plan.affected.size} definitions"
      reports := reports.push (J.obj [("mode",.str mode), ("program",.str name), ("item",.str key), ("field",.str field),
        ("type",.str site.replacement.ty), ("old",.str site.original.spelling), ("value",.str value),
        ("origin",.str origin), ("sourceItem",.str plan.source), ("definitions",.arr (plan.affected.toList.map J.str))])
      for (root,b) in plan.modules do modules := modules.insert root b
      for (id,o) in plan.changes do
        ops := ops.insert id o
        if let .value v := o then values := values.insert id v.val
      let prior := p
      let defs := ops
      p := { prior with def? := fun k => match defs.get? k with | some (.defn d) => some d | _ => prior.def? k }
      if mode == "field" then checks := checks.push (r,site.replacement)
    -- Check earlier requests again against the combined program.
    for (r,v) in checks do
      let q ← requireResult (Field.resolve values repo r.program r.item r.path)
      let (b,_) ← requireResult (Field.evaluate p q)
      unless Layout.le b q.offset v.size == v.bits do throw (IO.userError s!"inverse.conflict: {r.item} {r.path}")
    let sorted := (ops.toArray.qsort (fun a b => a.1 < b.1)).toList
    let puts := sorted.map fun (id,o) => J.obj [("put",.arr [.str id, encObject o])]
    let auth := sorted.filterMap fun (id,o) => match o with | .source _ => none | _ => some (J.str id)
    let params := J.obj [("ops",.arr puts), ("authorizedChanges",.arr auth),
      ("message",.str s!"Apply {reports.size} checked Nyn edits")]
    let (st,result) ← call (dbHooks db) sv 1 "txn.commit" params
    let _ ← requireResult result
    let back ← requireResult (headSnapshot st)
    let stored := Field.valuesOf back
    let seen := snapshotProgram back
    for (id,o) in sorted do
      match o with
      | .defn d => unless seen.def? id == some d do throw (IO.userError s!"inverse.readback: {id}")
      | .value v => unless stored.get? id == some v.val do throw (IO.userError s!"inverse.readback: {id}")
      | _ => pure ()
    let src := dir ++ "/source"
    let pre := fileId repo ""
    let pkg := Layer1.configId repo ""
    for (id,v) in stored do
      if id.startsWith pre then
        let rel := (id.drop pre.length).toString
        unless rel.endsWith ".nyn" do throw (IO.userError s!"inverse.file_kind: {rel}")
        writeStaged src rel (← requireResult (Inverse.sourceBytes stored repo rel))
      else if id.startsWith pkg then
        let rel := (id.drop pkg.length).toString
        let .con _ 0 [_,_,.lit (.bytes b)] := v | throw (IO.userError "inverse.package")
        unless rel.endsWith "/nyn.package" do throw (IO.userError s!"inverse.config: {rel}")
        writeStaged src rel b
    let roots := modules.toArray.qsort (fun a b => a.1 < b.1)
    for (root,b) in roots do
      let name := (root.splitOn "/").getLastD ""
      let h ← requireResult (Inverse.header stored name)
      let m ← requireResult (Inverse.readModule stored h)
      unless (NynPlugin.NMIR.encode m).data == b.data do throw (IO.userError s!"inverse.readback: {name}")
      writeStaged (dir ++ "/expected") (name ++ ".nmir") b
    let report := J.obj [("base",.str (snapshotHex sv)), ("candidate",.str (snapshotHex st)),
      ("edits",.arr reports.toList), ("programs",.arr (roots.toList.map fun x => J.str x.1))]
    writeStaged dir "plan.json" report.render.toUTF8
    return 0
  finally Sqlite.close db

def main (args : List String) : IO UInt32 :=
  match args with
  | "edit-stage" :: dir :: repo :: r => editStage dir repo r
  | "census" :: r => census (parseArgs r {})
  | "check" :: r => check (parseArgs r {})
  | "commit" :: r => commit (parseArgs r {})
  | "print" :: r => printBack (parseArgs r {})
  | "link" :: r => link (parseArgs r {})
  | "data-commit" :: r => dataCommit (parseArgs r {})
  | "data-print" :: r => dataPrint (parseArgs r {})
  | "data-query" :: r => dataQuery (parseArgs r {})
  | "nmir-objects" :: r => nmirObjects (parseArgs r {})
  | "nmir3-commit" :: r => nmir3Commit (parseArgs r {})
  | "field-query" :: r => fieldQuery (parseArgs r {})
  | "canon" :: r => canonCmd (parseArgs r {})
  | "nmir-remap" :: o :: c :: ro :: rc :: pg :: _ => NynStore.Remap.run o c ro rc pg
  | "canon-tree" :: r => do
    let c := parseArgs r {}
    let n ← canonWalk c.base "" c.out
    IO.println s!"canon-tree: {n} files"
    return 0
  | "snapshot" :: r => snapshotCmd (parseArgs r {})
  | "item" :: r => itemCmd (parseArgs r {})
  | "seed" :: "streams" :: r => seedStreams (parseArgs r {})
  | "seed" :: "chain" :: r => seedChain (parseArgs r {})
  | "seed" :: "bench" :: r => seedBench (parseArgs r {})
  | "seed" :: "make" :: r => seedMake (parseArgs r {})
  | "seed" :: "expand" :: r => seedExpand (parseArgs r {})
  | "nmir" :: f :: _ => do
    let b ← IO.FS.readBinFile f
    match NynPlugin.NMIR.decode b with
    | .error e => IO.eprintln e; return 1
    | .ok m =>
      IO.println s!"functions {m.functions.size}"
      for fn in m.functions do IO.println s!"{fn.symbol}	{fn.written}	{fn.module}	{fn.span}"
      return 0
  | "ls" :: d :: _ => do
    for e in (← System.FilePath.readDir d) do IO.println e.path
    return 0
  | _ => do IO.eprintln "usage: noema-nyn-syntax census|check|commit|print|link"; return 2
