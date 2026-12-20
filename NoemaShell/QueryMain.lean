import NoemaShell.Computation
import NoemaShell.Demand
import NoemaShell.FactStore
import NoemaShell.TelemetryQuery
import Noema.Query.Branches
import Noema.Query.SemanticDiff
import Noema.Query.CallSites
import NoemaShell.QuerySource
import Noema.Layer1.Query
import Noema.Query.Census
import Noema.Query.Report
import Noema.Query.Datalog.Base
import Noema.Query.Reach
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
noema-query --db DB commit-facts --repo R FILE...   commit fact files (`Noema.Query.Facts`, resolver `row` lines `Noema.Query.Relations`): sites are checked against layer 1
noema-query --db DB derive --repo R [--rules DIR] [--check | --write-expected] [--stats]
                                               evaluate every rule file (`rules/`) and commit the derived rows (`Noema.Query.Derive`);
                                               `--check` compares each file's rows with its `.expected` fixture instead
noema-query --db DB [--repo R] reach ENTRY     an entry point's sinks, each with its rule, one shortest path and the guards on it,
                                               then the near misses of what it reaches (`Noema.Query.Reach`; reads the last derive)
noema-query --db DB [--repo R] impact --base REV --head REV [--base-db DB] [--head-db DB] [--rules DIR] [--check | --write-expected]
                                               change impact between two revisions (a number or a branch), of DB or of a store
                                               each: the comparison files' rows (`% compare:`, `Noema.Query.Impact`)
noema-query --db DB [--repo R] rows REL        the rows of a declared head as the last derive gave them, one per line, each
                                               column escaped as in a fact file (the SQL parse pass reads `sql_text` so)
noema-query --db DB file-census [--repo R]     per file of layer 1: its form, its constructs, the facts and unknowns sited in it (WG-6553)
noema-query --db DB constructs                 every construct: name, kind, file, extent (widened to the layer-1 item), the reason it has no node
noema-query --db DB literals N|M ...           the constructs whose extent holds a number of every alternative; numbers in strings count
noema-query --db DB batch FILE                 many questions, one per line, answered in one run
noema-query --db DB [--repo R] datalog FILE... | -e TEXT [--stats]   Datalog over the base relations (docs/design/query-datalog.md)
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
  rules : String := "rules"
  check : Bool := false
  write : Bool := false
  stats : Bool := false
  base : String := ""
  head : String := ""
  baseDb : String := ""
  headDb : String := ""
  runs : List String := []
  previews : List String := []
  demand : List String := []
  scopes : List String := []
  waitMs : Nat := 180000
  rest : List String := []

def parseArgs : List String → Cfg → Cfg
  | "--db" :: v :: r, c => parseArgs r { c with db := v }
  | "--repo" :: v :: r, c => parseArgs r { c with repo := v }
  | "--rules" :: v :: r, c => parseArgs r { c with rules := v }
  | "--check" :: r, c => parseArgs r { c with check := true }
  | "--write-expected" :: r, c => parseArgs r { c with write := true }
  | "--demand" :: v :: r, c => parseArgs r { c with demand := v :: c.demand }
  | "--scope" :: v :: r, c => parseArgs r { c with scopes := v :: c.scopes }
  | "--wait-ms" :: v :: r, c => parseArgs r { c with waitMs := v.toNat?.getD 0 }
  | "--preview" :: v :: r, c => parseArgs r { c with previews := c.previews ++ [v] }
  | "--run" :: v :: r, c => parseArgs r { c with runs := c.runs ++ [v] }
  | "--stats" :: r, c => parseArgs r { c with stats := true }
  | "--base" :: v :: r, c => parseArgs r { c with base := v }
  | "--head" :: v :: r, c => parseArgs r { c with head := v }
  | "--base-db" :: v :: r, c => parseArgs r { c with baseDb := v }
  | "--head-db" :: v :: r, c => parseArgs r { c with headDb := v }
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
  let mut rawRows : Array (String × Relations.RawRow) := #[]
  for f in c.rest.drop 1 do
    let text ← IO.FS.readFile f
    match parseFile text with
    | .error e => bad := bad.push s!"{f}: {e}"
    | .ok raws =>
      for r in raws do
        match resolve ix (fileId c.repo) (fileBytes snap c.repo) r with
        | .ok fact => facts := facts.push fact
        | .error e => bad := bad.push s!"{f}: {e}"
    let (rs, badRows) := Relations.parseRows text
    rawRows := rawRows ++ (rs.map (f, ·)).toArray
    bad := bad ++ (badRows.map (s!"{f}: " ++ ·)).toArray
  let (rowSets, inexact, badRows) ← QuerySource.resolveRows snap snap.entries ix c.repo (fileBytes snap c.repo) rawRows.toList
  facts := facts ++ inexact
  bad := bad ++ badRows
  for b in bad do IO.eprintln s!"REFUSED {b}"
  let objs := Layer2.typeObjects ++ Query.typeObjects ++ Relations.typeObjects ++ facts.toList.map Fact.object ++
    rowSets.map Relations.RowSet.object
  -- a file's rows of a relation are one object, replaced whole when the file is committed again
  let auth : Std.HashSet ObjId := rowSets.foldl (fun s r => s.insert r.id) {}
  match ← commitOps hooks sv objs [] s!"WG-6596: {facts.size} cross-language facts" auth with
  | .error e => do IO.eprintln e; Sqlite.close db; return 1
  | .ok _ => pure ()
  IO.println s!"committed {facts.size} facts, {rowSets.length} row sets ({(rowSets.map (·.rows.length)).foldl (· + ·) 0} rows), refused {bad.size}"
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

private def branchUsage :=
  "noema-query --db DB [--base REV] branches (DEFINITION [--cases FILE | --verify REPORT] | --all) [--dead]"

private def branchQuery (cfg : Cfg) (args : List String) : IO UInt32 := do
  try
    let dead := args.contains "--dead"
    if !cfg.repo.isEmpty then throw (IO.userError "native branches use a fully qualified definition id, omit --repo")
    let (target,cases,expected) ← match args.filter (· != "--dead") with
      | ["--all"] => pure (none,none,none)
      | [name] => pure (some name,none,none)
      | [name,"--cases",file] => do
        if name == "--all" then throw (IO.userError branchUsage)
        pure (some name,some (← IO.FS.readFile file),none)
      | [name,"--verify",file] => do
        let saved ← IO.ofExcept (Lean.Json.parse (← IO.FS.readFile file))
        let rows ← IO.ofExcept (saved.getObjValAs? (Array Lean.Json) "cases")
        let inputs ← IO.ofExcept (rows.mapM fun row => row.getObjVal? "input")
        let replay := if inputs.isEmpty then none else some (Lean.Json.arr inputs).compress
        pure (some name,replay,some saved)
      | _ => throw (IO.userError branchUsage)
    unless ← (System.FilePath.mk cfg.db).pathExists do throw (IO.userError "missing database")
    let (db,sv) ← openServer cfg.db
    try
      let some id := (if cfg.base.isEmpty then sv.api.store.head Noema.Store.mainBranch else cfg.base.toNat?)
        | throw (IO.userError "expected a revision number")
      let some rev := sv.api.store.getRev id | throw (IO.userError "missing revision")
      let p := (Incr.SnapIndex.of rev.snapshot).toProgram
      unless (Check.checkEntries p rev.snapshot.entries).isEmpty do
        throw (IO.userError "invalid snapshot for branch analysis")
      let stamp := Lean.Json.mkObj [("revision",Lean.toJson id),("snapshot",.str rev.snapId.hex)]
      match target with
      | some name =>
        let data ← IO.ofExcept (Branches.analyze p name cases dead)
        let fresh := data.mergeObj stamp
        if let some saved := expected then
          unless fresh == saved do throw (IO.userError "branch report differs from replay on this revision")
        IO.println fresh.compress
      | none =>
        let mut defs := #[]
        for (name,obj) in rev.snapshot.entries do
          unless obj.kind == "defn" || obj.kind == "primitive" do continue
          let data ← IO.ofExcept (Branches.analyze p name none dead)
          unless data.getObjValD "branches" == .arr #[] do defs := defs.push data
        IO.println (stamp.mergeObj (Lean.Json.mkObj [("definitions",.arr defs)])).compress
      return 0
    finally Sqlite.close db
  catch err =>
    IO.eprintln s!"branch analysis: {err}"
    return 1

private def diffUsage :=
  "noema-query --db DB semantic-diff DEFINITION --base REV --head REV (--cases FILE | --verify REPORT) [--fuel N]"

private def semanticQuery (cfg : Cfg) (args : List String) : IO UInt32 := do
  try
    if !cfg.repo.isEmpty || !cfg.baseDb.isEmpty || !cfg.headDb.isEmpty ||
       cfg.base.isEmpty || cfg.head.isEmpty || cfg.db.isEmpty then throw (IO.userError diffUsage)
    let (args, budget) ← match args with
      | name :: "--fuel" :: n :: rest => pure (name :: rest, some n)
      | [name, mode, path, "--fuel", n] => pure ([name, mode, path], some n)
      | rest => pure (rest, none)
    let [name, mode, path] := args | throw (IO.userError diffUsage)
    unless mode == "--cases" || mode == "--verify" do throw (IO.userError diffUsage)
    let raw ← IO.FS.readFile path
    let data ← IO.ofExcept (Noema.Json.parse raw)
    let verify := mode == "--verify"
    let some fuel := (match budget with
      | some n => n.toNat?
      | none => if verify then data.get? "fuel" >>= J.getNat? else some 200000)
      | throw (IO.userError "missing or invalid fuel")
    let inputs ← if verify then do
      let some rows := data.get? "cases" >>= J.getArr? | throw (IO.userError "missing cases")
      rows.mapM fun row => do
        let some input := row.get? "input" | throw (IO.userError "missing replay input")
        pure input
    else do
      let .arr rows := data | throw (IO.userError "expected array of cases")
      pure rows
    unless ← (System.FilePath.mk cfg.db).pathExists do throw (IO.userError "missing database")
    let (db, sv) ← openServer cfg.db
    try
      let load := fun (key : String) => do
        let some id := key.toNat? <|> sv.api.store.head key | throw (IO.userError s!"unknown revision {key}")
        let some rev := sv.api.store.getRev id | throw (IO.userError s!"missing revision {id}")
        let p := (Incr.SnapIndex.of rev.snapshot).toProgram
        unless (Check.checkEntries p rev.snapshot.entries).isEmpty do
          throw (IO.userError s!"invalid snapshot at {id}")
        pure (p, J.obj [("revision", .num id), ("snapshot", .str rev.snapId.hex)])
      let (p, base) ← Telemetry.span "semantic-diff.base" (load cfg.base)
      let (q, head) ← Telemetry.span "semantic-diff.head" (load cfg.head)
      Telemetry.attr "definition" (fun _ => name)
      Telemetry.attr "base.snapshot" (fun _ => (TelProfile.fStr base "snapshot").getD "")
      Telemetry.attr "head.snapshot" (fun _ => (TelProfile.fStr head "snapshot").getD "")
      Telemetry.count "semantic-diff.cases" inputs.length
      let rows ← IO.ofExcept (← Telemetry.spanPure (fun _ => "semantic-diff.replay") fun _ =>
        SemanticDiff.analyze p q name fuel inputs)
      let report := J.obj [("scope", .str "supplied native calls and ordered external requests"),
        ("definition", .str name), ("base", base), ("head", head), ("fuel", .num fuel),
        ("summary", SemanticDiff.summary rows), ("cases", .arr rows)]
      let output ← Telemetry.spanPure (fun _ => "semantic-diff.render") fun _ => report.render
      if verify then
        unless (← IO.ofExcept (Lean.Json.parse raw)) == (← IO.ofExcept (Lean.Json.parse output)) do
          throw (IO.userError "semantic comparison differs from replay")
      IO.println output
      return 0
    finally Sqlite.close db
  catch err =>
    IO.eprintln s!"semantic comparison: {err}"
    return 1

/-- A producer may publish immutable observations before it has a checked
revision. Never merge snapshots, allow a preview to shadow a store relation,
or infer absence outside the explicitly requested scopes. -/
private def readPreviews (files : List String) : IO (List (String × Datalog.Rel)) := do
  let mut owner := none
  let mut scopes : Std.HashSet String := {}
  let mut relations : Std.HashMap String (Nat × Datalog.Rel) := {}
  let mut batches : Datalog.Rel := #[]
  for file in files do
    let doc ← IO.ofExcept (Lean.Json.parse (← IO.FS.readFile file))
    let field := fun name => IO.ofExcept (doc.getObjValAs? String name)
    unless (← field "schema") == "noema.preview.v1" do throw (IO.userError "unknown preview schema")
    let run ← field "snapshot"
    let producer ← field "producer"
    let scope ← field "scope"
    let state ← field "state"
    if [run,producer,scope,state].any (·.isEmpty) || scopes.contains scope then
      throw (IO.userError "empty preview metadata or duplicate scope")
    if owner.isSome && owner != some (run, producer) then throw (IO.userError "mixed preview snapshots")
    owner := some (run, producer)
    scopes := scopes.insert scope
    batches := batches.push [.str run,.str producer,.str scope,.str state]
    let data ← IO.ofExcept (doc.getObjValAs? (Array Lean.Json) "relations")
    for entry in data do
      let name ← IO.ofExcept (entry.getObjValAs? String "name")
      let arity ← IO.ofExcept (entry.getObjValAs? Nat "arity")
      unless name.startsWith "preview_" && name != "preview_batch" && arity > 0 do
        throw (IO.userError "invalid preview relation")
      let (k, prior) := relations.getD name (arity, #[])
      if arity != k then throw (IO.userError s!"inconsistent preview arity for {name}")
      let mut rows := prior
      for row in (← IO.ofExcept (entry.getObjValAs? (Array (Array Lean.Json)) "rows")) do
        unless row.size == k do throw (IO.userError s!"invalid preview row for {name}")
        let tuple ← row.toList.mapM fun v => do
          match v with
          | .str s => pure (Datalog.Val.str s)
          | _ => pure (Datalog.Val.nat (← IO.ofExcept v.getNat?))
        rows := rows.push tuple
      relations := relations.insert name (k, rows)
    IO.eprintln s!"preview only / {producer} / {run} / {state} / {scope}"
  return ("preview_batch",batches) :: relations.toList.map fun (name, _, rows) => (name, rows)

def main (args : List String) : IO UInt32 := do
  let c := parseArgs args {}
  if (!c.scopes.isEmpty && c.demand.isEmpty) || c.demand.length > 1 ||
      (!c.demand.isEmpty && (!c.previews.isEmpty || c.waitMs == 0 || c.waitMs > 595000)) then
    IO.eprintln "expected one --demand DIR [--scope KEY ...] [--wait-ms 1..595000]"
    return 2
  if (!c.previews.isEmpty || !c.demand.isEmpty) && (c.rest.head? != some "datalog" || !c.db.isEmpty || !c.runs.isEmpty ||
      !c.baseDb.isEmpty || !c.headDb.isEmpty || !c.base.isEmpty || !c.head.isEmpty || !c.repo.isEmpty) then
    IO.eprintln "--preview or --demand takes datalog and only reads one observation source"
    return 2
  let c := match c.rest with
    | "telemetry" :: run :: rest =>
      let src := if rest.isEmpty then ["-e", "? telemetry_run(R,S,E). ? telemetry_accounting(R,Wall,Ops,Leaves,Wait,Gap,Missing). ? telemetry_phase(R,P,Ms). ? telemetry_test(R,L,T,Ms,E)."] else rest
      { c with runs := run :: c.runs, rest := "datalog" :: src }
    | _ => c
  match c.rest with
  | ["--help"] | ["-h"] =>
    IO.println "noema-query --db DB (callers|references|types|users|readers|effects) NAME"
    IO.println "noema-query --demand DIR [--scope KEY ...] [--wait-ms N] datalog -e PROGRAM"
    IO.println "noema-query --preview FILE [--preview FILE...] datalog -e PROGRAM   read observations from one snapshot"
    IO.println "Other commands: unknowns, stats, check, constructs, file-census, literals, datalog, batch, commit-facts, report, commit-report."
    IO.println "noema-query telemetry RUN [-e PROGRAM | FILE]  or  [--db DB] datalog --run RUN... -e PROGRAM"
    IO.println branchUsage
    IO.println diffUsage
    IO.println callSiteHelp
    return 0
  | ["semantic-diff", "--help"] => IO.println diffUsage; return 0
  | "semantic-diff" :: _ => Telemetry.withSwitch args fun clean => do
    let cfg := parseArgs clean {}
    semanticQuery cfg cfg.rest.tail
  | ["branches","--help"] => IO.println branchUsage; return 0
  | "branches" :: rest => branchQuery c rest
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
  | "derive" :: _ =>
    let repo := if c.repo.isEmpty then "quarry" else c.repo
    QuerySource.derive { db := c.db, repo, rules := c.rules, check := c.check, write := c.write, stats := c.stats }
  | "impact" :: _ =>
    if c.base.isEmpty || c.head.isEmpty || (c.db.isEmpty && (c.baseDb.isEmpty || c.headDb.isEmpty)) then do IO.eprintln "usage: impact --base REV|BRANCH --head REV|BRANCH"; return 2
    let repo := if c.repo.isEmpty then "quarry" else c.repo
    QuerySource.impact { db := c.db, repo := repo, rules := c.rules, base := c.base, head := c.head,
                         baseDb := c.baseDb, headDb := c.headDb, check := c.check, write := c.write }
  | "datalog" :: srcs =>
    let text ← match srcs with
      | ["-e", t] => pure t
      | [] => do IO.eprintln "usage: datalog FILE... | -e TEXT"; return 2
      | fs => pure ("\n".intercalate (← fs.mapM fun (f : String) => IO.FS.readFile (System.FilePath.mk f)))
    let t0 ← IO.monoMsNow
    let input ← Computation.source text
    let parsed ← input.node.derive "query.parse" fun s => pure (Datalog.prepareProgram s)
    -- Plan from every rule body (including negation and aggregates) and
    -- query. Preserve full row statistics and the independent validation path.
    let summaryOnly ← if c.runs.isEmpty || c.stats || (← Computation.validationEnabled) then pure false else do
      match ← parsed.get with
      | .error _ => pure false
      | .ok p =>
        let deps := Datalog.namedPreds p.rules ++ p.queries.map (·.atom.pred) ++ p.rules.map (·.head.pred)
        pure (deps.contains "telemetry_summary" && deps.all fun n =>
          !n.startsWith "telemetry_" || n == "telemetry_summary" || n == "telemetry_run")
    let obs ← try TelemetryQuery.load c.runs summaryOnly catch e => do IO.eprintln e; return 1
    let mut base : List (String × Datalog.Rel) := [("fact", #[]), ("derived", #[]), ("construct", #[])]
    if let [dir] := c.demand then
      match ← parsed.get with
      | .error e => IO.eprintln e; return 1
      | .ok p =>
        try base ← Telemetry.stage "query.demand" (Demand.load dir p c.scopes c.waitMs)
        catch e => IO.eprintln e; return 1
    else if !c.previews.isEmpty then
      try base ← Telemetry.stage "query.preview" (readPreviews c.previews)
      catch e => IO.eprintln e; return 1
    else if !c.db.isEmpty || c.runs.isEmpty then
      let (db, sv) ← openServer c.db
      let repo := if c.repo.isEmpty then "quarry" else c.repo
      let some (snap, es, ix) := QuerySource.headOf sv repo | do IO.eprintln "no head revision"; Sqlite.close db; return 1
      Sqlite.close db
      let t1 ← IO.monoMsNow
      if c.stats then IO.eprintln s!"store opened in {t1 - t0} ms"
      let src := QuerySource.sourceOf snap es ix repo (wide := true)
      let rules ← match ← parsed.get with
        | .ok p => pure (p.rules ++ p.queries.map fun q => { head := ⟨"?", []⟩, body := [.simple (.pos q.atom)], line := q.line })
        | .error e => do IO.eprintln e; return 1
      let (stored, badTrees) := Datalog.baseFor src rules
      for b in badTrees do IO.eprintln s!"TREE {b}"
      base := stored
    for (key, _) in obs do
      if base.any (·.1 == key) then IO.eprintln s!"conflicting stored relation {key}"; return 1
    base := base ++ obs
    if c.stats then
      for (n, r) in base do
        let (k, b) := QuerySource.relSize r
        if k > 0 then IO.eprintln s!"base {n}: {k} rows, {b} bytes"
      IO.eprintln s!"base ready in {(← IO.monoMsNow) - t0} ms"
    let t2 ← IO.monoMsNow
    let program ← if ← Computation.validationEnabled then
        parsed.validate "query.parse" fun a b => match a, b with
          | .ok x, .ok y => x == y
          | .error x, .error y => x == y
          | _, _ => false
      else parsed.get
    match program.bind (Datalog.runProgram base) with
      | .error e => do IO.eprintln e; return 1
      | .ok answers =>
        if c.stats then IO.eprintln s!"answered in {(← IO.monoMsNow) - t2} ms"
        for (q, rows) in answers do
          IO.println s!"### line {q.line}: {q.atom.pred}"
          for r in rows do IO.println (Datalog.Tuple.line r)
          IO.println s!"({rows.length} rows)"
        return 0
  | "reach" :: arg :: _ =>
    let (db, sv) ← openServer c.db
    let repo := if c.repo.isEmpty then "quarry" else c.repo
    let some (snap, es, ix) := QuerySource.headOf sv repo | do IO.eprintln "no head revision"; Sqlite.close db; return 1
    Sqlite.close db
    let src := QuerySource.sourceOf snap es ix repo (wide := true)
    let rowsOf (rel : String) : List WRow := src.wide.flatMap fun w => if w.schema.name == rel then w.rows else []
    let rows : Reach.Rows := { entry := rowsOf "entry", reaches := rowsOf "reaches", steps := rowsOf "reach_step",
                               sinks := rowsOf "sink", guarded := rowsOf "guarded", derived := src.derived }
    -- a condition's text is its node's source, layout collapsed
    let kinds := QuerySource.kindTables es
    let text (id : String) : String :=
      let path := (id.splitOn "#").headD id
      match QuerySource.treesOf snap kinds repo path with
      | .ok ts =>
        match ts.findSome? (fun t => if id.startsWith t.pre then ((id.drop t.pre.length).toString.toNat?).map (t, ·) else none) with
        | some (t, i) => Reach.collapse (SynRel.subtreeText ({} : LiteralForm) t.ns i)
        | none => id
      | .error _ => id
    for l in Reach.answer rows text arg do IO.println l
    return 0
  | "rows" :: rel :: _ =>
    -- a declared head's rows of the last derive, one per line, columns escaped as a fact file's
    let (db, sv) ← openServer c.db
    let repo := if c.repo.isEmpty then "quarry" else c.repo
    let some (snap, es, ix) := QuerySource.headOf sv repo | do IO.eprintln "no head revision"; Sqlite.close db; return 1
    Sqlite.close db
    let src := QuerySource.sourceOf snap es ix repo (wide := true)
    for w in src.wide do
      if w.schema.name == rel then
        for r in w.rows do IO.println ("\t".intercalate (r.cols.map escape))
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
    | none => do IO.eprintln "usage: noema-query --db DB (callers|references|types|users|readers|effects) NAME | reach ENTRY | unknowns | stats | check | commit-facts --repo R FILE..."; return 2
  | [] => do IO.eprintln "usage: noema-query --db DB (callers|references|types|users|readers|effects) NAME | reach ENTRY | unknowns | stats | check | commit-facts --repo R FILE..."; return 2
