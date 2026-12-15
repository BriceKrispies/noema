import NoemaShell.FactStore
import Noema.Query.CallSites
import Noema.Layer1.Query
import Noema.Query.Census
import Noema.Query.Report
import Noema.Query.Datalog.Base
/-!
# `noema-query`: queries across languages, answered from the store only (WG-6596)

```
noema-query --db DB callers NAME [--depth N]   who calls NAME, across languages and over HTTP routes and C ABI symbols
noema-query --db DB users NAME                 every reader, writer and definer of a SQL table (T) or column (T.C)
noema-query --db DB readers KEY                every reader of a settings key
noema-query --db DB effects NAME               what NAME does, itself and through everything it calls
noema-query --db DB unknowns                   every relation no link step could resolve, with its reason
noema-query --db DB stats                      the constructs and facts a query reads
noema-query --db DB check                      relations that name a construct the store does not have
noema-query --db DB commit-facts --repo R FILE...   commit fact files (`Noema.Query.Facts`): sites are checked against layer 1
noema-query --db DB file-census [--repo R]     per file of layer 1: its form, its constructs, the facts and unknowns sited in it (WG-6553)
noema-query --db DB constructs                 every construct: name, kind, file, extent (widened to the layer-1 item), the reason it has no node
noema-query --db DB literals N|M ...           the constructs whose extent holds a number of every alternative; numbers in strings count
noema-query --db DB batch FILE                 many questions, one per line, answered in one run
noema-query --db DB datalog FILE... | -e TEXT  Datalog over the constructs and facts (docs/design/query-datalog.md)
noema-query --db DB references SYMBOL | types SYMBOL   compiler references and type observations
noema-query --db DB --repo R call-sites SYMBOL --file DECL_PATH [--also-prefix PREFIX]
noema-query --db DB commit-report FILE...      commit report rows (`Noema.Query.Report`) to the store
noema-query --db DB report NAME [SECTION]      print a stored report
```

A name is a construct name `<dialect>:<key>`, a key, or the end of a key after a separator (`list_tools`).  Every answer
ends with its `unresolved` section.  The database is opened read-only by every command except `commit-facts`.
-/
open Noema Noema.Json Noema.Api NoemaShell NoemaShell.FactStore Noema.Query Noema.Layer1

structure Cfg where
  db : String := ""
  repo : String := ""
  depth : Nat := 1
  rest : List String := []

def parseArgs : List String → Cfg → Cfg
  | "--db" :: v :: r, c => parseArgs r { c with db := v }
  | "--repo" :: v :: r, c => parseArgs r { c with repo := v }
  | "--depth" :: v :: r, c => parseArgs r { c with depth := v.toNat?.getD c.depth }
  | x :: r, c => parseArgs r { c with rest := c.rest ++ [x] }
  | [], c => c

def valueOf? (snap : Snapshot) (id : ObjId) : Option DataVal :=
  match snap.get? id with
  | some (.value vd) => some vd.val
  | _ => none

/-- The exact bytes a layer-1 file holds in the store: its printed tree, or its raw bytes. -/
def fileBytes (snap : Snapshot) (repo path : String) : Option ByteArray :=
  match valueOf? snap (fileId repo path) with
  | some d => (printFile (valueOf? snap) d).toOption
  | none => (valueOf? snap (rawId repo path)).bind bytesOfObject?

def commitFacts (c : Cfg) : IO UInt32 := do
  if c.repo.isEmpty || c.rest.isEmpty then do IO.eprintln "usage: commit-facts --repo R FILE..."; return 2
  let (db, sv) ← openServer c.db
  let hooks := dbHooks db
  let some snap := head? sv | do IO.eprintln "no head revision"; return 1
  let ix := (Index.ofEntries snap.entries).widened fun p =>
    (valueOf? snap (fileId c.repo p)).bind dataToTree
  let mut facts : Array Fact := #[]
  let mut bad : Array String := #[]
  for f in c.rest.drop 1 do
    match parseFile (← IO.FS.readFile f) with
    | .error e => bad := bad.push s!"{f}: {e}"
    | .ok raws =>
      for r in raws do
        match resolve ix (fileId c.repo) (fileBytes snap c.repo) r with
        | .ok fact => facts := facts.push fact
        | .error e => bad := bad.push s!"{f}: {e}"
  for b in bad do IO.eprintln s!"REFUSED {b}"
  let objs := Layer2.typeObjects ++ Query.typeObjects ++ facts.toList.map Fact.object
  match ← commitObjects hooks sv objs s!"WG-6596: {facts.size} cross-language facts" with
  | .error e => do IO.eprintln e; Sqlite.close db; return 1
  | .ok _ => pure ()
  IO.println s!"committed {facts.size} facts, refused {bad.size}"
  Sqlite.close db
  return if bad.isEmpty then 0 else 1

/-- The answer to one question over an index, `none` for a word that is no question. -/
def answer (ix : Index) (cmd arg : String) (depth : Nat) : Option (List String) :=
  match cmd with
  | "callers" => if arg.isEmpty then none else some (callers ix arg depth)
  | "users" => if arg.isEmpty then none else some (users ix arg)
  | "readers" => if arg.isEmpty then none else some (readers ix arg)
  | "effects" => if arg.isEmpty then none else some (effects ix arg)
  | "references" => if arg.isEmpty then none else some (QuerySources.answer ix "references" arg true)
  | "types" => if arg.isEmpty then none else some (QuerySources.answer ix "type" arg false)
  | "unknowns" => some (unknowns ix)
  | "stats" => some (stats ix)
  | "check" => some (match check ix with | [] => ["check: ok"] | ps => s!"check: {ps.length} problems" :: ps)
  | _ => none

/-- The head snapshot with the widened index: what `file-census` and `literals` read. -/
def withSnap (c : Cfg) : IO (Option (Snapshot × Index)) := do
  let (db, sv) ← openServer c.db
  let r := match head? sv with
    | some snap =>
      let repo := if c.repo.isEmpty then "quarry" else c.repo
      let ix := (QuerySources.index snap).widened fun p => (valueOf? snap (fileId repo p)).bind dataToTree
      some (snap, ix)
    | none => none
  Sqlite.close db
  return r

def treeOf (snap : Snapshot) (repo : String) (p : String) : Option Tree :=
  (valueOf? snap (fileId repo p)).bind dataToTree

def tokensOf (snap : Snapshot) (repo path : String) : Option (Array Tok) :=
  (QuerySources.tokens snap repo path).orElse fun _ => (treeOf snap repo path).map (treeTokens #[])

def commitReport (c : Cfg) : IO UInt32 := do
  if c.rest.length < 2 then do IO.eprintln "usage: commit-report FILE..."; return 2
  let (db, sv) ← openServer c.db
  let hooks := dbHooks db
  let mut rows : Array Row := #[]
  for f in c.rest.drop 1 do
    match parseRows (← IO.FS.readFile f) with
    | .error e => do IO.eprintln s!"REFUSED {f}: {e}"; Sqlite.close db; return 1
    | .ok rs => rows := rows ++ rs.toArray
  let some snap := head? sv | do IO.eprintln "no head revision"; Sqlite.close db; return 1
  let _ := snap
  let objs := reportTypeObjects ++ rows.toList.map Row.object
  match ← commitObjects hooks sv objs s!"WG-6553: {rows.size} report rows" with
  | .error e => do IO.eprintln e; Sqlite.close db; return 1
  | .ok _ => pure ()
  IO.println s!"committed {rows.size} report rows"
  Sqlite.close db
  return 0

def printStored (c : Cfg) : IO UInt32 := do
  match c.rest with
  | _ :: name :: more =>
    let (db, sv) ← openServer c.db
    let rows := match head? sv with
      | some snap => snap.entries.filterMap fun (id, o) =>
          if isRowId id then (match o with | .value vd => Row.ofD vd.val | _ => none) else none
      | none => []
    Sqlite.close db
    for l in printReport name rows more.head? do IO.println l
    return 0
  | _ => do IO.eprintln "usage: report NAME [SECTION]"; return 2

private def callSiteUsage := "noema-query --db DB --repo R call-sites SYMBOL --file DECL_PATH [--also-prefix PREFIX]"

private def callSiteHelp := callSiteUsage ++ "\n" ++
  "List direct TypeScript identifier calls with one-based UTF-16 token positions. " ++
  "target rows refer to the selected lexical binding, including import aliases. " ++
  "--also-prefix matches decoded identifier names, and callee preserves the written spelling. " ++
  "Other bindings matching the prefix appear as other. Unresolved matches appear as unknown. " ++
  "Each resolved row names its binding. Unknown rows carry a reason.\n" ++
  "Select target positions with jq '.calls[] | select(.kind == \"target\") | {file,line,column,callee}'."

private def printCallSites (c : Cfg) (name file : String) (pre : Option String) : IO UInt32 := do
  if c.db.isEmpty || c.repo.isEmpty || name.isEmpty || file.isEmpty || pre == some "" then
    IO.eprintln callSiteUsage
    return 2
  unless ← (System.FilePath.mk c.db).pathExists do IO.eprintln s!"missing database {c.db}"; return 1
  let db ← Sqlite.openDb c.db
  try
    let store ← orFail (NoemaShell.Store.openLazy db)
    let some h := store.head Noema.Store.mainBranch | do IO.eprintln "no head revision"; return 1
    let some obj ← orFail (store.get h (CallSites.key c.repo) (keep := false)) | do
      IO.eprintln "identifier call-site index unavailable; re-ingest the project"
      return 1
    match CallSites.answer obj c.repo file name pre with
    | .ok result => IO.println result.render; return 0
    | .error e => IO.eprintln e; return 1
  finally Sqlite.close db

def main (args : List String) : IO UInt32 := do
  let c := parseArgs args {}
  match c.rest with
  | ["--help"] | ["-h"] =>
    IO.println "noema-query --db DB (callers|references|types|users|readers|effects) NAME"
    IO.println "Other commands: unknowns, stats, check, constructs, file-census, literals, datalog, batch, commit-facts, report, commit-report."
    IO.println callSiteHelp
    return 0
  | ["call-sites","--help"] => IO.println callSiteHelp; return 0
  | ["call-sites",name,"--file",file] => printCallSites c name file none
  | ["call-sites",name,"--file",file,"--also-prefix",pre]
  | ["call-sites",name,"--also-prefix",pre,"--file",file] => printCallSites c name file (some pre)
  | "call-sites" :: _ => IO.eprintln callSiteUsage; return 2
  | "commit-facts" :: _ => commitFacts c
  | "commit-report" :: _ => commitReport c
  | "report" :: _ => printStored c
  | "file-census" :: _ =>
    match ← withSnap c with
    | none => do IO.eprintln "no head revision"; return 1
    | some (snap, ix) =>
      let repo := if c.repo.isEmpty then "quarry" else c.repo
      -- a tree of items; a tree that holds regions (nested languages) or refs, which the constructs' link steps cannot read as one tree;
      -- or a file kept as its exact bytes
      let registered := Std.HashSet.ofList ((QuerySources.sourceFiles snap).toList.map Prod.snd)
      let form (p : String) : String :=
        if (treeOf snap repo p).isSome then "tree"
        else if (valueOf? snap (fileId repo p)).isSome then "tree-with-regions"
        else if (valueOf? snap (rawId repo p)).isSome then "bytes"
        else if registered.contains p then "plugin-source" else "absent"
      for l in fileCensus ix form do IO.println l
      -- project configuration (build files, manifests) is held as `syn.config:` objects: bytes with a kind, no tree
      let configs := snap.entries.filterMap fun (id, _) =>
        if id.startsWith "syn.config:" then (match (id.drop 11).toString.splitOn ":" with | _ :: t :: ts => some (":".intercalate (t :: ts)) | _ => none) else none
      for p in sortStrings configs do IO.println s!"{p}\tconfig\t\t0\t0"
      return 0
  | "constructs" :: _ =>
    match ← withSnap c with
    | none => do IO.eprintln "no head revision"; return 1
    | some (_, ix) =>
      for k in ix.constructs do
        IO.println s!"{k.name}\t{k.kind}\t{k.file}\t{k.sl}:{k.sc}-{k.el}:{k.ec}\t{k.reason}"
      return 0
  | "datalog" :: srcs =>
    let text ← match srcs with
      | ["-e", t] => pure t
      | [] => do IO.eprintln "usage: datalog FILE... | -e TEXT"; return 2
      | fs => pure ("\n".intercalate (← fs.mapM fun (f : String) => IO.FS.readFile (System.FilePath.mk f)))
    match ← withSnap c with
    | none => do IO.eprintln "no head revision"; return 1
    | some (snap, ix) =>
      let repo := if c.repo.isEmpty then "quarry" else c.repo
      match Datalog.run (Datalog.baseRelations ix (tokensOf snap repo)) text with
      | .error e => do IO.eprintln e; return 1
      | .ok answers =>
        for (q, rows) in answers do
          IO.println s!"### line {q.line}: {q.atom.pred}"
          for r in rows do IO.println (Datalog.Tuple.line r)
          IO.println s!"({rows.length} rows)"
        return 0
  | "literals" :: qs =>
    match ← withSnap c with
    | none => do IO.eprintln "no head revision"; return 1
    | some (snap, ix) =>
      let repo := if c.repo.isEmpty then "quarry" else c.repo
      for l in literalHits ix (tokensOf snap repo) (qs.map fun q => q.splitOn "|") do IO.println l
      return 0
  | cmd :: more =>
    if c.db.isEmpty then do IO.eprintln "--db DB is required"; return 2
    let ix ← loadIndex c.db
    let arg := more.headD ""
    let out : Option (List String) :=
      match cmd with
      | "batch" =>
        none
      | _ => answer ix cmd arg c.depth
    if cmd == "batch" then
      -- one question per line: `callers NAME [DEPTH]`, `users NAME`, `readers KEY`, `effects NAME`, `unknowns`; each answer follows its `### line`
      let mut bad := 0
      for line in (← IO.FS.readFile arg).splitOn "\n" do
        let ws := (line.dropEndWhile (· == '\r')).toString.splitOn " " |>.filter (· != "")
        match ws with
        | [] => pure ()
        | w :: _ =>
          if w.startsWith "#" then pure () else
          let depth := (ws.getLast?.bind String.toNat?).getD 1
          let name := if ws.length ≥ 3 && (ws.getLast?.bind String.toNat?).isSome then " ".intercalate (ws.drop 1 |>.dropLast) else " ".intercalate (ws.drop 1)
          IO.println s!"### {" ".intercalate ws}"
          match answer ix w name depth with
          | some ls => for l in ls do IO.println l
          | none => do IO.println s!"no such question `{w}`"; bad := bad + 1
      return (if bad == 0 then 0 else 1)
    match out with
    | some ls => do for l in ls do IO.println l
                    return (if cmd == "check" && ls.length > 1 then 1 else 0)
    | none => do IO.eprintln "usage: noema-query --db DB (callers|references|types|users|readers|effects) NAME | unknowns | stats | check | commit-facts --repo R FILE..."; return 2
  | [] => do IO.eprintln "usage: noema-query --db DB (callers|references|types|users|readers|effects) NAME | unknowns | stats | check | commit-facts --repo R FILE..."; return 2
