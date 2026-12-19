import NoemaShell.FactStore
import NoemaShell.Computation
import Noema.Query.Derive
import Noema.Query.Impact
import Noema.Query.Nodes
import Noema.Layer1.Query
import SyntaxLang.All
/-!
# The base relations of a snapshot, and `derive` (NM-22)

The shell side of `Noema.Query.Datalog.Source`: the layer-1 trees, kind tables, resolver rows and derived rows of a
head snapshot, read once; the `row` lines of `commit-facts`; and `noema-query derive`, which evaluates every rule file
and commits the derived rows in place of the last run's (`Noema.Query.Derive`).
-/
namespace NoemaShell.QuerySource
open Noema Noema.Query Noema.Layer1 NoemaShell NoemaShell.FactStore

def valueOf? (snap : Snapshot) (id : ObjId) : Option DataVal :=
  match snap.get? id with
  | some (.value vd) => some vd.val
  | _ => none

/-- Every grammar's kind table in the snapshot. -/
def kindTables (es : List (ObjId × SemObject)) : Std.HashMap String (Array String) :=
  es.foldl (fun m (id, o) =>
    if id.startsWith "syn.kinds:" then
      match o with
      | .value vd => match namesOf (vd.val.size + 1) vd.val [] with
        | some ns => m.insert (id.drop 10).toString ns.toArray
        | none => m
      | _ => m
    else m) {}

/-- A grammar's data form, from its syntax plugin. -/
def dataForm (grammar : String) : DataForm :=
  ((SyntaxLang.plugins.find? (·.name == grammar)).map (·.data)).getD {}

/-- A grammar's literal form, from its syntax plugin. -/
def literalForm (grammar : String) : LiteralForm :=
  ((SyntaxLang.plugins.find? (·.name == grammar)).map (·.literals)).getD {}

/-- The trees of a layer-1 file; `[]` for a file kept as bytes. -/
def treesOf (snap : Snapshot) (kinds : Std.HashMap String (Array String)) (repo path : String) :
    Except String (List SynRel.STree) :=
  match valueOf? snap (fileId repo path) with
  | none => .ok []
  | some d => SynRel.fileTrees (valueOf? snap) (fun g => kinds.getD g #[]) path d

/-- The base relations' source of a head snapshot. `wide` adds the typed rows of the last derivation's declared heads
(`q.DRows`), which a query program reads and `derive` never does. -/
def sourceOf (snap : Snapshot) (es : List (ObjId × SemObject)) (ix : Index) (repo : String)
    (langs : Option (List String) := none) (wide : Bool := false) : Datalog.Source :=
  let kinds := kindTables es
  let rowSets := es.filterMap fun (id, o) =>
    if Relations.isRowsId id then (match o with | .value vd => Relations.RowSet.ofD vd.val | _ => none) else none
  let derived := es.filterMap fun (id, o) =>
    if id.startsWith "q.derived:" then (match o with | .value vd => DFact.ofD vd.val | _ => none) else none
  let fired := es.filterMap fun (id, o) =>
    if id.startsWith "q.row:derive:fired:" then
      (match o with
       | .value vd => (Row.ofD vd.val).bind fun r => if r.key == columnsKey then none else some (r.key, r.cols.toNat?.getD 0)
       | _ => none)
    else none
  let wideSets := if !wide then [] else es.filterMap fun (id, o) =>
    if isDRowsId id then (match o with | .value vd => DRowSet.ofD vd.val | _ => none) else none
  { ix, native := some snap, toksOf := fun p => (QuerySources.tokens snap repo p).orElse fun _ => (valueOf? snap (fileId repo p)).bind dataToTree |>.map (treeTokens #[]),
    treesOf := treesOf snap kinds repo, literalForm, dataForm, rowSets, derived, fired, langs, wide := wideSets }

/-- The head snapshot, its entries and its widened index. -/
def headOf (sv : Api.Server) (repo : String) : Option (Snapshot × List (ObjId × SemObject) × Index) := do
  let snap ← head? sv
  let es := snap.entries
  let ix := (QuerySources.index snap).widened fun p => (valueOf? snap (fileId repo p)).bind dataToTree
  some (snap, es, ix)

/-- Bind the path cache to one repository, grammar table and immutable snapshot. -/
private def treeReader (snap : Snapshot) (kinds : Std.HashMap String (Array String)) (repo : String) :
    IO (String → IO (Except String (List SynRel.STree))) := do
  let c ← IO.mkRef ({} : Std.HashMap String (Except String (List SynRel.STree)))
  let validate ← NoemaShell.Computation.validationEnabled
  return fun path => do
    match (← c.get).get? path with
    | some t =>
      unless validate do return t
      let same := fun a b => match a, b with
        | Except.ok (x : List SynRel.STree), Except.ok y => x == y
        | Except.error (x : String), Except.error y => x == y
        | _, _ => false
      try NoemaShell.Computation.verify "query.trees" same t (do return treesOf snap kinds repo path)
      catch e => c.modify (·.erase path); throw e
    | none =>
      let t := treesOf snap kinds repo path
      c.modify (·.insert path t)
      return t

/-- The file and span of a node id, held in its host file (a node of an embedded tree is placed at its region). -/
def siteOfNode (ts : List SynRel.STree) (id : String) : Option (Nat × Nat × Nat × Nat) :=
  (SynRel.spanOf ts (SynRel.topId id)).bind fun n => if n.isSyntax then some (n.sl, n.sc, n.el, n.ec) else none

/-- Size of the rows of a relation: rows and text bytes (8 per number). -/
def relSize (r : Datalog.Rel) : Nat × Nat :=
  (r.size, r.foldl (fun n t => t.foldl (fun n v => n + match v with | .str x => x.utf8ByteSize | .nat _ => 8) n) 0)

/-! ## `row` lines of `commit-facts` -/

/-- Resolve the `row` lines of fact files: rows grouped into row sets, the `site.inexact` facts, and the refusals. -/
def resolveRows (snap : Snapshot) (es : List (ObjId × SemObject)) (ix : Index) (repo : String)
    (bytes : String → Option ByteArray) (raws : List (String × Relations.RawRow)) :
    IO (List Relations.RowSet × Array Fact × Array String) := do
  let kinds := kindTables es
  let cachedTrees ← treeReader snap kinds repo
  let mut rows : Array (String × String × List String) := #[]
  let mut facts : Array Fact := #[]
  let mut bad : Array String := #[]
  for (src, r) in raws do
    let some sp := Relations.spec? r.rel | do bad := bad.push s!"{src}: row.unknown_relation: {r.rel}"; continue
    unless ix.files.contains r.path do bad := bad.push s!"{src}: {r.path}: not a file of layer 1"; continue
    let some bs := bytes r.path | do bad := bad.push s!"{src}: {r.path}: no bytes to read the site from"; continue
    match Relations.bytesOfSite bs r.site with
    | .error e => bad := bad.push s!"{src}: {r.rel}: {e}"; continue
    | .ok _ => pure ()
    let ts ← cachedTrees r.path
    let mut cols : Array String := #[]
    let mut ok := true
    for ((cn, ck), v) in sp.cols.zip r.cols do
      if ck != .node then cols := cols.push v; continue
      match Relations.bytesOfSite bs v, ts with
      | .error e, _ => bad := bad.push s!"{src}: {r.rel}.{cn}: {e}"; ok := false
      | _, .error e => bad := bad.push s!"{src}: {r.path}: {e}"; ok := false
      | _, .ok [] => bad := bad.push s!"{src}: {r.path}: no syntax tree (kept as bytes)"; ok := false
      | .ok (lo, hi), .ok (host :: _) =>
        match SynRel.nodeAt host lo hi with
        | none => bad := bad.push s!"{src}: {r.rel}.{cn}: no node holds b{lo}-{hi}"; ok := false
        | some (i, exact) =>
          cols := cols.push (host.id i)
          unless exact do
            let raw : Raw := ⟨true, r.rel, "@enclosing", s!"{cn} b{lo}-{hi}", "site.inexact", r.path, s!"b{lo}-{hi}"⟩
            match resolve ix (fileId repo) bytes raw with
            | .ok f => facts := facts.push f
            | .error e => bad := bad.push s!"{src}: {e}"
    if ok then rows := rows.push (r.rel, r.path, cols.toList)
  return (Relations.group rows, facts, bad)

/-! ## `derive` -/

structure DeriveCfg where
  db : String
  repo : String
  rules : String := "rules"
  check : Bool := false
  write : Bool := false
  stats : Bool := false

/-- Every `.dl` file under the rules directory, `/`-separated paths relative to it, sorted. -/
def ruleFiles (dir : String) : IO (List Derive.RuleFile) := do
  let root := System.FilePath.mk dir
  unless ← root.isDir do return []
  let all ← System.FilePath.walkDir root
  let rel (p : System.FilePath) : String :=
    let s := p.toString.replace "\\" "/"
    let r := (root.toString.replace "\\" "/")
    let r := if r.endsWith "/" then r else r ++ "/"
    if s.startsWith r then (s.drop r.length).toString else s
  let dls := (all.filter (·.extension == some "dl")).toList.map fun p => (rel p, p)
  let sorted := dls.mergeSort fun a b => decide (a.1 ≤ b.1)
  sorted.mapM fun (r, p) => do return ⟨r, ← IO.FS.readFile p⟩

/-- The id of what a derivation reads: every object of the snapshot except a derivation's own. -/
def inputId (sv : Api.Server) : String :=
  match sv.api.store.head Store.mainBranch >>= sv.api.store.getRev with
  | none => ""
  | some rv =>
    let cm := rv.cmap.get
    let lines := rv.snap.get.entries.filterMap fun (id, _) =>
      if isDerivationObject id then none else some (id ++ "\t" ++ ((cm.get? id).map (·.hex)).getD "")
    "snapshot-input:" ++ Hash.sha256HexBA ("\n".intercalate lines).toUTF8

def derive (c : DeriveCfg) : IO UInt32 := do
  -- comparison files (`% compare:`) read two snapshots and are run by `impact`, not here
  let files := (← ruleFiles c.rules).filter (!Impact.isCompare ·.text)
  if files.isEmpty then do IO.eprintln s!"derive: no rule files under {c.rules}"; return 2
  let loaded ← match Derive.load files with
    | .ok l => pure l
    | .error e => do IO.eprintln e; return 1
  let prog := Derive.program loaded
  let t0 ← IO.monoMsNow
  let (db, sv) ← openServer c.db
  let some (snap, es, ix) := headOf sv c.repo | do IO.eprintln "no head revision"; Sqlite.close db; return 1
  let langs := if loaded.all (·.header.languages.isSome) then
      some (loaded.flatMap fun l => l.header.languages.getD []).eraseDups else none
  let src := sourceOf snap es ix c.repo langs
  let (base, badTrees) := Datalog.baseFor src prog.rules
  for b in badTrees do IO.eprintln s!"TREE {b}"
  let t1 ← IO.monoMsNow
  if c.stats then
    for (n, r) in base do
      let (k, b) := relSize r
      if k > 0 then IO.eprintln s!"base {n}: {k} rows, {b} bytes"
    IO.eprintln s!"base built in {t1 - t0} ms (store open included)"
  let d ← match Derive.evaluateLowered loaded base with
    | .ok d => pure d
    | .error e => do IO.eprintln e; Sqlite.close db; return 1
  let kinds := kindTables es
  let grammars := (ix.files.toList.filterMap fun p => (valueOf? snap (fileId c.repo p)).bind fun v =>
    (fileInfo? v).map (·.head.grammar)).eraseDups
  let (raws, fired, zero) := Derive.collect loaded d grammars
  let t2 ← IO.monoMsNow
  -- place the sites and the other node columns: walk only the files the rows name
  let cachedTrees ← treeReader snap kinds c.repo
  let mut spans : Std.HashMap String (String × Nat × Nat × Nat × Nat) := {}
  for x in raws do
    for n in x.nodes do
      let path := (n.splitOn "#").headD n
      if !n.contains '#' || spans.contains n then continue
      match ← cachedTrees path with
      | .ok ts => match siteOfNode ts n with
        | some (sl, sc, el, ec) => spans := spans.insert n (path, sl, sc, el, ec)
        | none => pure ()
      | .error _ => pure ()
  let rs := Derive.rulesetId files
  let decls := Derive.declared loaded
  let (rows, wide, refused, digest) := Derive.finish raws (spans.get? ·) (fileId c.repo) rs decls (Derive.lowerings loaded)
  let r : Derive.Result := { rows, wide, fired, zero, refused, ruleset := rs, digest }
  let wideSets := groupWide decls rs wide
  for x in refused do IO.eprintln s!"REFUSED {x}"
  for z in zero do IO.println s!"ZERO {z}: no rows on a snapshot that holds its language"
  let nUnk := (rows.filter fun x => match x.fact with | .unknown .. => true | _ => false).length
  IO.println s!"derive: {files.length} rule files, {prog.rules.length} rules, {rows.length} rows ({nUnk} unknown), {wide.length} declared-head rows, {refused.length} refused, {zero.length} silent files"
  IO.println s!"rule set {rs}"
  IO.println s!"digest {digest}"
  if c.stats then IO.eprintln s!"evaluated in {t2 - t1} ms"
  if c.check || c.write then
    Sqlite.close db
    let mut drift := 0
    for f in files do
      let got := Derive.fixtureLines r f.path
      let exp := System.FilePath.mk c.rules / ((f.path.dropEnd 3).toString ++ ".expected")
      if c.write then
        IO.FS.writeFile exp ("\n".intercalate got ++ (if got.isEmpty then "" else "\n"))
        IO.println s!"wrote {exp} ({got.length} rows)"
      else if ← exp.pathExists then
        let want := ((← IO.FS.readFile exp).splitOn "\n").map fun l => (l.dropEndWhile (· == '\r')).toString
        let diff := Derive.diffFixture want got
        if diff.isEmpty then IO.println s!"ok {f.path} ({got.length} rows)"
        else
          drift := drift + 1
          IO.println s!"DRIFT {f.path}"
          for l in diff do IO.println s!"  {l}"
      else
        drift := drift + 1
        IO.println s!"MISSING {exp}"
    return if drift == 0 && refused.isEmpty then 0 else 1
  -- the run replaces the last one whole: the changed and removed objects of the last run are authorized changes
  let puts := derivedTypeObjects ++ reportTypeObjects ++ files.map (fun f => ruleObject f.sha f.path f.text) ++
    rows.map DFact.object ++ wideSets.map DRowSet.object ++ (Derive.reportRows r).map Row.object ++
    [derivationObject rs (inputId sv) digest (rows.length + wide.length)]
  let fresh : Std.HashMap ObjId SemObject := puts.foldl (fun m (id, o) => m.insert id o) {}
  let removes := es.filterMap fun (id, o) =>
    if isDerivationObject id && (fresh.get? id).all (fun n => !decide (n = o)) then some id else none
  let old : Std.HashMap ObjId SemObject := es.foldl (fun m (id, o) => if isDerivationObject id then m.insert id o else m) {}
  let removes := removes.filter (!fresh.contains ·)
  let puts := puts.filter fun (id, o) => !(old.get? id).any (fun p => decide (p = o))
  let auth : Std.HashSet ObjId := (removes ++ (puts.filter (old.contains ·.1)).map (·.1)).foldl (·.insert ·) {}
  if !puts.isEmpty || !removes.isEmpty then
    match ← commitOps (dbHooks db) sv puts removes s!"NM-22: derive {rows.length} rows with {rs}" auth with
    | .error e => do IO.eprintln e; Sqlite.close db; return 1
    | .ok _ => pure ()
  let t3 ← IO.monoMsNow
  if c.stats then IO.eprintln s!"committed in {t3 - t2} ms"
  IO.println s!"committed {rows.length} rows and {wide.length} declared-head rows in {wideSets.length} row sets, removed {removes.length} objects of the last derivation"
  Sqlite.close db
  return if refused.isEmpty then 0 else 1


/-! ## `impact` (NM-34) -/

/-- The snapshot of a revision, named by its number or by a branch. -/
def snapAt (sv : Api.Server) (spec : String) : Option Snapshot := do
  let r ← match spec.toNat? with
    | some n => some n
    | none => sv.api.store.head spec
  let rv ← sv.api.store.getRev r
  some rv.snapshot

structure ImpactCfg where
  db : String
  repo : String
  rules : String
  base : String
  head : String
  /-- the store of each side, when it is not `db` -/
  baseDb : String := ""
  headDb : String := ""
  check : Bool := false
  write : Bool := false

/-- One side's prefixed base relations: the snapshot of a revision of a store. -/
def impactSide (c : ImpactCfg) (prog : Impact.Cmp) (dbPath spec name : String) :
    IO (Option (List (String × Datalog.Rel) × List String)) := do
  let (db, sv) ← openServer dbPath
  let r := (snapAt sv spec).map fun snap =>
    let es := snap.entries
    let ix := (QuerySources.index snap).widened fun p => (valueOf? snap (fileId c.repo p)).bind dataToTree
    Impact.sideBase (sourceOf snap es ix c.repo (wide := true)) prog name
  Sqlite.close db
  return r

/-- Evaluate the comparison files (`% compare:`) over two revisions, of one store or of two, and print their rows, or
check them against each file's `.expected` fixture. -/
def impact (c : ImpactCfg) : IO UInt32 := do
  let files := (← ruleFiles c.rules).filter (Impact.isCompare ·.text)
  if files.isEmpty then do IO.eprintln s!"impact: no comparison files (% compare:) under {c.rules}"; return 2
  let prog ← match Impact.load files with
    | .ok p => pure p
    | .error e => do IO.eprintln e; return 1
  let bdb := if c.baseDb.isEmpty then c.db else c.baseDb
  let hdb := if c.headDb.isEmpty then c.db else c.headDb
  let some (bb, bad1) ← impactSide c prog bdb c.base "base" | do IO.eprintln s!"impact: no revision {c.base} in {bdb}"; return 1
  let some (hb, bad2) ← impactSide c prog hdb c.head "head" | do IO.eprintln s!"impact: no revision {c.head} in {hdb}"; return 1
  for b in bad1 ++ bad2 do IO.eprintln s!"TREE {b}"
  let outs ← match Impact.run (bb ++ hb) prog with
    | .ok o => pure o
    | .error e => do IO.eprintln e; return 1
  if !c.check && !c.write then
    for (_, ls) in outs do
      for l in ls do IO.println l
    return 0
  let mut drift := 0
  for (f, got) in outs do
    let exp := System.FilePath.mk c.rules / ((f.path.dropEnd 3).toString ++ ".expected")
    if c.write then
      IO.FS.writeFile exp ("\n".intercalate got ++ (if got.isEmpty then "" else "\n"))
      IO.println s!"wrote {exp} ({got.length} rows)"
    else if ← exp.pathExists then
      let want := ((← IO.FS.readFile exp).splitOn "\n").map fun l => (l.dropEndWhile (· == '\r')).toString
      let diff := Derive.diffFixture want got
      if diff.isEmpty then IO.println s!"ok {f.path} ({got.length} rows)"
      else
        drift := drift + 1
        IO.println s!"DRIFT {f.path}"
        for l in diff do IO.println s!"  {l}"
    else
      drift := drift + 1
      IO.println s!"MISSING {exp}"
  return if drift == 0 then 0 else 1

end NoemaShell.QuerySource
