import Noema.Query.Datalog.Base
import Noema.Query.Report
/-!
# `derive`: the extractor rules of a snapshot as one program (NM-22)

`docs/design/extractors-as-rules.md`, "How rules are stored and run". Every rule file (`rules/common/*.dl`,
`rules/<lang>/*.dl`) is read; together they are one stratified program over the base relations (no prelude, and never
the derived rows of an earlier run). A file's header names what it commits:

```
% exports: api_path, unknown_api_path
% languages: typescript tsx python rust
% task: NM-22
```

* **Exported heads.** Only the relations a file exports are committed; its other heads are helpers. A helper is the
  file's own: two files defining one helper is refused (`derive.helper_shared`), an exported relation may be derived by
  several files. `fold_member`, which `eval_string` reads, is a helper any file may add to. An undeclared exported head
  has two or three columns: the source, optionally one more value, and last the matched node (the `Site`).
  `name(Src, Dst, Site)` gives `derived(name, Src, Dst, How, File, Line)`; `unknown_x(Src, Hint, Site)` gives
  `derived_unknown(x, Src, Hint, <file stem>.x, File, Line)` (the reason of a near miss in `common/dispatch.dl` is
  `dispatch.x`). A two-column head has an empty `Dst` or `Hint`. A site that is not a layer-1 node is refused
  (`derive.site_not_node`).
* **Declared heads** (NM-37). A head of any other arity is declared in the header, its columns typed `str`, `nat` or
  `node` and the site last; an undeclared one is refused by name (`derive.head_undeclared`). Its rows are typed rows
  (`q.DRows`, `Noema.Query.Derived`), checked against the declaration (`derive.column_type`, `derive.column_not_node`)
  and read by later programs under the relation's name. A `% lower:` line maps each row to an edge of the fact
  vocabulary at the row's site, so `callers`, `effects` and `users` answer from it; inside the run those edges are the
  reserved relation `lowered(Rel, Src, Dst, Site)` (NM-25), which rules may read:

```
% exports: route
% schema: route(Handler: str, Verb: str, Path: str, Site: node)
% lower: route(H, V, P, S) -> provides H http:V P
```

* **Roles** (NM-35). A shared rule file names the relations framework files fill, `% roles: registers_role,
  dispatch_role`: a role is a helper any file may add rules to, and it is never exported (`derive.role_exported`).
  So a binding file states which members play a role, and the matching stays in the file that reads the role. A
  shared file also names as roles the helpers it hands to another shared file (registry.dl's matches to pipeline.dl).
* **Provenance.** `How` is `rule:<file>:<line>@<object id>`, the rule's file and line and the file's object
  (`q.rule:<sha256 of its text>`); every row also carries the rule set's id (`Noema.Query.Derived`).
* **Counts.** `fired(Rule, N)` is the number of distinct head rows each rule gives (`<file>:<line>`), helpers included.
  A file whose rules give nothing on a snapshot that holds one of its languages (any language when the header names
  none) is reported (`zero`).
* **Determinism.** The rows are sorted on their text and their ids made unique before they are committed, and the
  run's digest is the SHA-256 of that text: two runs over one snapshot give the same bytes.

Pure: the caller reads the files, evaluates against the base relations it loads, and commits.
-/
namespace Noema.Query.Derive
open Noema Noema.Query Noema.Query.Datalog Noema.Hash Noema.Layer1

structure RuleFile where
  /-- the path under the rules directory, `/`-separated: `common/api-paths.dl` -/
  path : String
  text : String
  deriving Repr, Inhabited

structure Header where
  exports : List String := []
  languages : Option (List String) := none
  task : String := ""
  /-- `% roles:`: helpers any file may add to -/
  roles : List String := []
  /-- `% schema:` and `% lower:` lines, with their line numbers -/
  schemas : List (Nat × String) := []
  lowers : List (Nat × String) := []
  deriving Repr, Inhabited

private def words (s : String) : List String :=
  ((s.replace "," " ").splitOn " ").filter (· != "")

def header (text : String) : Header :=
  let ls := text.splitOn "\n"
  (ls.zip (List.range ls.length)).foldl (fun h (l, i) =>
    let l := (l.dropEndWhile (· == '\r')).toString.trimAscii.toString
    if l.startsWith "% exports:" then { h with exports := h.exports ++ words (l.drop 10).toString }
    else if l.startsWith "% languages:" then { h with languages := some ((h.languages.getD []) ++ words (l.drop 12).toString) }
    else if l.startsWith "% roles:" then { h with roles := h.roles ++ words (l.drop 8).toString }
    else if l.startsWith "% task:" then { h with task := (l.drop 7).toString.trimAscii.toString }
    else if l.startsWith "% schema:" then { h with schemas := h.schemas ++ [(i + 1, (l.drop 9).toString.trimAscii.toString)] }
    else if l.startsWith "% lower:" then { h with lowers := h.lowers ++ [(i + 1, (l.drop 8).toString.trimAscii.toString)] }
    else h) {}

#guard (header "% exports: a, b\n% languages: rust\n% task: NM-22\np(1).").exports == ["a", "b"]

def RuleFile.sha (f : RuleFile) : String := sha256HexBA f.text.toUTF8
def RuleFile.objId (f : RuleFile) : ObjId := ruleObjectId f.sha
/-- The file name without its directory and `.dl`. -/
def RuleFile.stem (f : RuleFile) : String :=
  let n := (f.path.splitOn "/").getLastD f.path
  if n.endsWith ".dl" then (n.dropEnd 3).toString else n

def lessStr (a b : String) : Bool := decide (a < b)

/-- The rule set's id: the SHA-256 of every file's path and object id, sorted by path. -/
def rulesetId (fs : List RuleFile) : String :=
  let lines := (fs.map fun f => f.path ++ "\t" ++ f.objId).mergeSort fun a b => decide (a ≤ b)
  "q.ruleset:" ++ sha256HexBA ("\n".intercalate lines).toUTF8

/-- A rule file read: its header, rules (lines counted in the file), declared heads and lowerings. -/
structure Loaded where
  file : RuleFile
  header : Header
  rules : List Rule
  schemas : List Relations.RelSpec := []
  lowers : List Lowering := []
  deriving Inhabited

def Loaded.exported (l : Loaded) (p : String) : Bool := l.header.exports.contains p

/-- The heads the prelude of every query program defines: a declared head may not take one of their names. -/
def preludeHeads : List String :=
  match parse prelude with
  | .ok p => (p.rules.map (·.head.pred)).eraseDups
  | .error _ => []

/-- Every declared head of the files, once each. -/
def declared (ls : List Loaded) : List Relations.RelSpec :=
  (ls.flatMap (·.schemas)).foldl (fun acc sp => if acc.any (·.name == sp.name) then acc else acc ++ [sp]) []

def lowerings (ls : List Loaded) : List Lowering := ls.flatMap (·.lowers)

/-- A file's `% schema:` and `% lower:` lines, checked. -/
def loadDecls (f : RuleFile) (h : Header) : Except String (List Relations.RelSpec × List Lowering) := do
  let mut sch : List Relations.RelSpec := []
  for (ln, t) in h.schemas do
    let sp ← (parseSchema t).mapError (s!"derive.schema: {f.path}:{ln}: " ++ ·)
    unless h.exports.contains sp.name do
      throw s!"derive.schema_not_exported: {f.path}:{ln}: {sp.name} is declared but the file does not export it"
    if sp.name.startsWith "unknown_" then
      throw s!"derive.schema_unknown: {f.path}:{ln}: a near miss keeps (Src, [Hint,] Site) and is not declared"
    if reservedNames.contains sp.name || preludeHeads.contains sp.name then
      throw s!"derive.schema_reserved: {f.path}:{ln}: {sp.name} is a base relation or a relation of the prelude"
    sch := sch ++ [sp]
  let mut lws : List Lowering := []
  for (ln, t) in h.lowers do
    let lw ← (parseLower t).mapError (s!"derive.lower: {f.path}:{ln}: " ++ ·)
    match sch.find? (·.name == lw.rel) with
    | none => throw s!"derive.lower_undeclared: {f.path}:{ln}: {lw.rel} has no % schema: line in this file"
    | some sp =>
      unless sp.arity == lw.vars.length do
        throw s!"derive.lower_arity: {f.path}:{ln}: {lw.rel} has {sp.arity} columns, the pattern {lw.vars.length}"
    lws := lws ++ [lw]
  return (sch, lws)

/-- Read and check every rule file. -/
def load (fs : List RuleFile) : Except String (List Loaded) := do
  let mut out : List Loaded := []
  for f in fs do
    let p ← (parse f.text).mapError (s!"{f.path}: " ++ ·)
    let h := header f.text
    let heads := p.rules.map (·.head.pred)
    for e in h.exports do
      unless heads.contains e do throw s!"derive.export_undefined: {f.path}: {e} is exported but no rule derives it"
    let (sch, lws) ← loadDecls f h
    out := out ++ [{ file := f, header := h, rules := p.rules, schemas := sch, lowers := lws }]
  -- one declaration per relation, whichever files repeat it
  let all := out.flatMap (·.schemas)
  for a in all do
    match all.find? (fun b => b.name == a.name && schemaText b != schemaText a) with
    | some b => throw s!"derive.schema_conflict: {a.name} is declared as {schemaText a} and as {schemaText b}"
    | none => pure ()
  let decls := declared out
  for l in out do
    for r in l.rules do
      if l.exported r.head.pred then
        let n := r.head.args.length
        match decls.find? (·.name == r.head.pred) with
        | some sp =>
          unless sp.arity == n do
            throw s!"derive.schema_arity: {l.file.path}:{r.line}: {r.head.pred} is declared with {sp.arity} columns, the head has {n}"
        | none =>
          unless n == 2 || n == 3 do
            throw s!"derive.head_undeclared: {l.file.path}:{r.line}: {r.head.pred} has {n} columns; a head other than (Src, [Dst,] Site) is declared with % schema:"
  -- a role is filled by any file and committed by none
  let roles := out.flatMap (·.header.roles)
  for l in out do
    match l.header.exports.find? roles.contains with
    | some x => throw s!"derive.role_exported: {l.file.path}: {x} is a role (% roles:) and is not exported"
    | none => pure ()
  -- a helper belongs to one file, except the declarations `eval_string` reads and the roles
  let own (l : Loaded) : List String :=
    (l.rules.map (·.head.pred)).eraseDups.filter (fun p => p != foldRel && !roles.contains p)
  for a in out do
    for b in out do
      if a.file.path < b.file.path then
        let ha := (own a).filter (!a.exported ·)
        let hb := own b
        match ha.find? hb.contains with
        | some x => throw s!"derive.helper_shared: {x} is defined in {a.file.path} and {b.file.path}; a helper is its file's own"
        | none =>
          let hb' := hb.filter (!b.exported ·)
          match (own a).find? hb'.contains with
          | some x => throw s!"derive.helper_shared: {x} is defined in {a.file.path} and {b.file.path}; a helper is its file's own"
          | none => pure ()
  return out

/-- The program of every file, in file order. -/
def program (ls : List Loaded) : Datalog.Program := { rules := ls.flatMap (·.rules) }

/-! ## The lowered edges inside the run (NM-25)

`lowered(Rel, Src, Dst, Site)` holds the edge each row of a declared head lowers to (`% lower:`), so a rule can read
every derived edge of the vocabulary whichever file declared it (reachability reads them as sinks). It is computed in two
passes: the rules that do not read it to their fixpoint, the lowerings of their rows, then the rules that read it over
those edges and the first pass's relations. A lowered head that reads `lowered` itself would make the edges depend on
themselves and is refused. -/

def loweredRel : String := "lowered"

/-- The edge a declared head's row lowers to, as a `lowered` row: relation, source, destination, site. -/
def lowerTuple (lw : Lowering) (t : Tuple) : Option Tuple :=
  if t.length == lw.vars.length then
    let cols := t.map fun | .str x => x | .nat n => toString n
    let sub := lw.vars.zip cols
    some [.str lw.edge, .str (fillTemplate sub lw.src), .str (fillTemplate sub lw.dst), .str (cols.getLastD "")]
  else none

/-- The heads that read `lowered`, directly or through other heads. -/
def lateHeads (rules : List Rule) : List String :=
  let direct := (rules.filter fun r => (namedPreds [r]).contains loweredRel).map (·.head.pred)
  let g := depGraph rules
  (rules.map (·.head.pred)).eraseDups.filter fun h => direct.contains h || (reachable g h).any direct.contains

/-- Evaluate the program with `lowered` as a base relation (`base` must not hold it). -/
def evaluateLowered (ls : List Loaded) (base : List (String × Rel)) : Except String Db := do
  let prog := program ls
  let late := lateHeads prog.rules
  let lws := lowerings ls
  if let some lw := lws.find? (late.contains ·.rel) then
    throw s!"derive.lowered_cycle: {lw.rel} is lowered and reads {loweredRel}"
  let base := base.filter (·.1 != loweredRel)
  if late.isEmpty then return ← evaluate (base ++ [(loweredRel, #[])]) prog
  let early := prog.rules.filter (!late.contains ·.head.pred)
  let d1 ← evaluate (base ++ [(loweredRel, #[])]) { prog with rules := early }
  let edges := lws.foldl (fun acc lw => (d1.rel lw.rel).foldl (fun acc t =>
    match lowerTuple lw t with | some x => acc.push x | none => acc) acc) #[]
  -- the second pass runs only the rules that read the edges, over the first pass's relations
  let done := (early.map (·.head.pred)).eraseDups.map fun h => (h, d1.rel h)
  evaluate (base ++ [(loweredRel, edges)] ++ done) { prog with rules := prog.rules.filter (late.contains ·.head.pred) }

/-- What a run gives. -/
structure Result where
  rows : List DFact
  /-- the rows of declared heads -/
  wide : List WRow := []
  /-- `(<file>:<line>, distinct head rows)` for every rule, in file and line order -/
  fired : List (String × Nat)
  /-- the files that gave no row on a snapshot holding their language -/
  zero : List String
  /-- rows refused, with the reason -/
  refused : List String
  ruleset : String
  digest : String
  deriving Inhabited

def valText : Val → String
  | .str x => x
  | .nat n => toString n

/-- A row an exported head gave, before its site is placed. -/
structure Raw where
  key : String
  how : String
  stem : String
  rel : String
  unk : Bool
  src : String := ""
  mid : String := ""
  site : String
  /-- a declared head's row: its values as the rule gave them -/
  wide : Bool := false
  vals : List Val := []
  /-- the node ids to place: the site, and a declared head's other `node` columns before it -/
  nodes : List String := []
  deriving Inhabited

/-- Re-fire every rule once on the fixpoint, so each row has its rule: the exported rows, the `fired` counts, and the
files that gave nothing while their language is present (`grammars`: the grammars the snapshot holds). -/
def collect (ls : List Loaded) (d : Db) (grammars : List String) :
    Array Raw × List (String × Nat) × List String := Id.run do
  let mut raws : Array Raw := #[]
  let mut fired : Array (String × Nat) := #[]
  let mut zero : Array String := #[]
  let mut d := d
  let decls := declared ls
  for l in ls do
    let mut total := 0
    for r in l.rules do
      let (d', ts) := r.fire d
      d := d'
      let uniq := (ts.foldl (fun (m : Std.HashSet Tuple) t => m.insert t) {}).toList
      let key := l.file.path ++ ":" ++ toString r.line
      fired := fired.push (key, uniq.length)
      total := total + uniq.length
      if !l.exported r.head.pred then continue
      let how := "rule:" ++ key ++ "@" ++ l.file.objId
      match decls.find? (·.name == r.head.pred) with
      | some sp =>
        for t in uniq do
          let nodes := (sp.cols.zip t).filterMap fun ((_, c), v) => match c, v with
            | .node, .str x => some x
            | _, _ => none
          let site := (t.getLast?.map valText).getD ""
          let x : Raw := { key := key, how := how, stem := l.file.stem, rel := r.head.pred, unk := false, site := site,
                           wide := true, vals := t, nodes := nodes }
          raws := raws.push x
      | none =>
        let unk := r.head.pred.startsWith "unknown_"
        let rel := if unk then (r.head.pred.drop 8).toString else r.head.pred
        for t in uniq do
          let (src, mid, site) := match t.map valText with
            | [a, b] => (a, "", b)
            | [a, b, c] => (a, b, c)
            | _ => ("", "", "")
          raws := raws.push { key := key, how := how, stem := l.file.stem, rel := rel, unk := unk, src := src, mid := mid, site := site, nodes := [site] }
    let present := match l.header.languages with
      | some ls => ls.any grammars.contains
      | none => !grammars.isEmpty
    if total == 0 && present then zero := zero.push l.file.path
  return (raws, fired.toList, zero.toList)

/-- Whether a value has a column's type. -/
def typeOk : Relations.Col → Val → Bool
  | .nat, .nat _ => true
  | .str, .str _ => true
  | .node, .str _ => true
  | _, _ => false

/-- Sorted on their text and without repeats: the same rows give the same list. -/
def sortWide (ws : List WRow) : List WRow :=
  let keyed := ws.map fun w => (w.line ++ "\t" ++ Relations.renderRow w.fields, w)
  let sorted := keyed.mergeSort fun a b => decide (a.1 ≤ b.1)
  (sorted.foldr (fun x acc => match acc with | y :: _ => if y.1 == x.1 then acc else x :: acc | [] => [x]) []).map (·.2)

/-- Place every row at its site (`siteOf` gives a node id's file and span, `none` when it is no node; `siteId` the
layer-1 object of a path), check a declared head's row against its declaration and lower it, then sort on text and make
the ids unique: the same rows give the same bytes. The digest covers the rows of declared heads too. -/
def finish (raws : Array Raw) (siteOf : String → Option (String × Nat × Nat × Nat × Nat)) (siteId : String → String)
    (ruleset : String) (decls : List Relations.RelSpec := []) (lowers : List Lowering := []) :
    List DFact × List WRow × List String × String := Id.run do
  let mut rows : Array DFact := #[]
  let mut wide : Array WRow := #[]
  let mut refused : Array String := #[]
  for x in raws do
    if x.wide then
      let some sp := decls.find? (·.name == x.rel)
        | refused := refused.push s!"derive.head_undeclared: {x.key}: {x.rel}"
      match (sp.cols.zip x.vals).find? (fun ((_, c), v) => !typeOk c v) with
      | some ((cn, c), v) =>
        refused := refused.push s!"derive.column_type: {x.key}: {x.rel}.{cn} is {colName c}, `{valText v}` is not"
      | none =>
        match x.nodes.dropLast.find? (siteOf · |>.isNone) with
        | some b => refused := refused.push s!"derive.column_not_node: {x.key}: {x.rel}: `{b}` is not a layer-1 node"
        | none =>
          match siteOf x.site with
          | none => refused := refused.push s!"derive.site_not_node: {x.key}: {x.rel}: `{x.site}` is not a layer-1 node"
          | some (path, sl, sc, el, ec) =>
            let w : WRow := ⟨x.rel, x.vals.map valText, ruleset, x.how, ⟨siteId path, path, sl, sc, el, ec⟩⟩
            wide := wide.push w
            for lw in lowers do
              match lw.apply w with
              | some d => rows := rows.push d
              | none => pure ()
    else
    match siteOf x.site with
    | none => refused := refused.push s!"derive.site_not_node: {x.key}: {x.rel}: `{x.site}` is not a layer-1 node"
    | some (path, sl, sc, el, ec) =>
      let a : Site := ⟨siteId path, path, sl, sc, el, ec⟩
      let f : Fact := if x.unk then .unknown x.rel x.src x.mid (x.stem ++ "." ++ x.rel) a else .edge x.rel x.src x.mid x.how a
      rows := rows.push ⟨f, ruleset, x.how⟩
  let keyed := rows.toList.map fun r => (r.line ++ "\t" ++ r.id, r)
  let sorted := keyed.mergeSort fun a b => decide (a.1 ≤ b.1)
  let uniq := sorted.foldr (fun x acc => match acc with | y :: _ => if y.2.id == x.2.id then acc else x :: acc | [] => [x]) []
  let out := uniq.map (·.2)
  let ws := sortWide wide.toList
  return (out, ws, refused.toList, sha256HexBA ("\n".intercalate (out.map DFact.line ++ ws.map WRow.line)).toUTF8)

/-- Load the rule files and evaluate them over the base relations (`base` is asked for the rules' relations). -/
def run (fs : List RuleFile) (base : List Rule → List (String × Rel))
    (siteOf : String → Option (String × Nat × Nat × Nat × Nat)) (siteId : String → String) (grammars : List String) :
    Except String Result := do
  let ls ← load fs
  let prog := program ls
  let d ← evaluateLowered ls (base prog.rules)
  let (raws, fired, zero) := collect ls d grammars
  let rs := rulesetId fs
  let (rows, wide, refused, digest) := finish raws siteOf siteId rs (declared ls) (lowerings ls)
  return { rows, wide, fired, zero, refused, ruleset := rs, digest }

/-- The report rows of a run: `fired` (one per rule) and `zero` (one per silent file). -/
def reportRows (r : Result) : List Row :=
  let fired := r.fired.zip (List.range r.fired.length) |>.map fun ((k, n), i) => (⟨"derive", "fired", k, toString n, i⟩ : Row)
  let zero := r.zero.zip (List.range r.zero.length) |>.map fun (f, i) => (⟨"derive", "zero", f, "no rows", i⟩ : Row)
  [⟨"derive", "fired", columnsKey, "line\trows", 0⟩, ⟨"derive", "zero", columnsKey, "line\treason", 0⟩] ++ fired ++ zero

/-! ## Fixtures -/

/-- The rows a file's rules derived, as fixture lines: without the rule file's object id, which changes with every edit
of the file. -/
def fixtureLines (r : Result) (path : String) : List String :=
  let mine := r.rows.filter (·.how.startsWith ("rule:" ++ path ++ ":"))
  let wide := r.wide.filter (·.how.startsWith ("rule:" ++ path ++ ":"))
  let strip (l : String) : String := match l.splitOn "@q.rule:" with
    | [a, b] => a ++ ((b.splitOn "\t").drop 1 |>.foldl (fun acc x => acc ++ "\t" ++ x) "")
    | _ => l
  -- a column may hold a line break (a multi-line SQL text): kept on one fixture line
  let flat (l : String) : String := l.foldl (fun acc c => if c == '\n' then acc ++ "\\n" else if c == '\r' then acc ++ "\\r" else acc.push c) ""
  ((mine.map DFact.line ++ wide.map WRow.line).map (flat ∘ strip)).mergeSort fun a b => decide (a ≤ b)

/-- Compare a file's rows with its fixture: the lines only expected (`-`) and only derived (`+`). -/
def diffFixture (expected got : List String) : List String :=
  let clean := expected.filter fun l => !l.trimAscii.isEmpty && !l.startsWith "#"
  (clean.filter (!got.contains ·)).map ("- " ++ ·) ++ (got.filter (!clean.contains ·)).map ("+ " ++ ·)

/-! ## Checks -/

private def demoBase (_ : List Rule) : List (String × Rel) :=
  [("literal", #[[.str "a.ts#3", .str "/api/x"], [.str "a.ts#7", .str "plain"]]),
   ("encloses", #[[.str "ts:f", .str "a.ts#3"], [.str "ts:g", .str "a.ts#7"]])] ++
  (reservedNames.filter (fun n => n != "literal" && n != "encloses")).map (·, #[])

private def demoSite (id : String) : Option (String × Nat × Nat × Nat × Nat) :=
  if id.startsWith "a.ts#" then some ("a.ts", 1, 1, 1, 9) else none

private def demoFiles : List RuleFile :=
  [⟨"common/paths.dl", "% exports: api_path\n% languages: typescript\napi_path(F, P, S) :- literal(S, P), starts_with(P, \"/api/\"), encloses(F, S).\n"⟩,
   ⟨"common/none.dl", "% exports: never\nnever(F, S) :- encloses(F, S), F = \"nobody\".\n"⟩]

#guard (run demoFiles demoBase demoSite (fun p => "syn.file:r:" ++ p) ["typescript"]).toOption.map (fun r =>
  (r.rows.map DFact.line).map (fun l => (l.splitOn "@").headD l)) == some ["derived\tapi_path\tts:f\t/api/x\trule:common/paths.dl:3"]
#guard (run demoFiles demoBase demoSite (fun p => "syn.file:r:" ++ p) ["typescript"]).toOption.map (·.zero) == some ["common/none.dl"]
#guard (run demoFiles demoBase demoSite (fun p => "syn.file:r:" ++ p) ["typescript"]).toOption.map (·.fired) ==
  some [("common/paths.dl:3", 1), ("common/none.dl:2", 0)]
-- two runs give the same digest whatever the order of the base rows
#guard (run demoFiles demoBase demoSite (fun p => "syn.file:r:" ++ p) []).toOption.map (·.digest) ==
  (run demoFiles (fun rs => (demoBase rs).map fun (n, r) => (n, r.reverse)) demoSite (fun p => "syn.file:r:" ++ p) []).toOption.map (·.digest)
#guard (match load [⟨"a.dl", "% exports: p\np(X, X) :- q(X).\nq(1)."⟩, ⟨"b.dl", "q(2)."⟩] with
  | .error e => e.startsWith "derive.helper_shared: q" | .ok _ => false)
#guard (match load [⟨"a.dl", "% exports: p\np(X, Y, Z, W) :- q(X, Y, Z, W).\nq(1, 2, 3, 4)."⟩] with
  | .error e => e.startsWith "derive.head_undeclared: a.dl:2: p has 4 columns" | .ok _ => false)
#guard (match load [⟨"a.dl", "% exports: p\nq(1)."⟩] with
  | .error e => e.startsWith "derive.export_undefined" | .ok _ => false)

-- declared heads: typed rows, lowered to an edge at the row's site, in the fixture and the digest
private def wideFile : RuleFile := ⟨"common/endpoints.dl", "% exports: endpoint
% schema: endpoint(Fn: str, Verb: str, Path: str, Depth: nat, Site: node)
% lower: endpoint(F, V, P, D, S) -> provides F http:V P
endpoint(F, \"GET\", P, 1, S) :- literal(S, P), starts_with(P, \"/api/\"), encloses(F, S).
"⟩

private def runWide (fs : List RuleFile) (rev : Bool := false) : Except String Result :=
  run fs (fun rs => if rev then (demoBase rs).map (fun (n, r) => (n, r.reverse)) else demoBase rs) demoSite
    (fun p => "syn.file:r:" ++ p) ["typescript"]

#guard (runWide [wideFile]).toOption.map (fun r => (r.wide.map (·.cols), r.rows.map (·.fact.rel), r.refused)) ==
  some ([["ts:f", "GET", "/api/x", "1", "a.ts#3"]], ["provides"], [])
#guard (runWide [wideFile]).toOption.map (fixtureLines · "common/endpoints.dl") == some [
  "derived\tprovides\tts:f\thttp:GET /api/x\trule:common/endpoints.dl:4\ta.ts:1",
  "derived_row\tendpoint\tts:f\tGET\t/api/x\t1\trule:common/endpoints.dl:4\ta.ts:1"]
-- the lowered edge is at the row's site
#guard (runWide [wideFile]).toOption.map (fun r => r.rows.map (·.fact.site) == r.wide.map (·.at_)) == some true
-- two runs give the same digest whatever the order of the base rows, and the digest covers the declared rows
#guard (runWide [wideFile]).toOption.map (·.digest) == (runWide [wideFile] true).toOption.map (·.digest)
#guard (runWide [wideFile]).toOption.map (·.digest) != (runWide [demoFiles.headD wideFile]).toOption.map (·.digest)
-- a row that does not fit its declaration is refused by name
#guard (runWide [⟨"x.dl", "% exports: e\n% schema: e(F: str, N: nat, S: node)\ne(F, P, S) :- literal(S, P), encloses(F, S).\n"⟩]).toOption.map
  (fun r => (r.wide.length, r.refused.all (·.startsWith "derive.column_type: x.dl:3: e.N is nat"))) == some (0, true)
#guard (runWide [⟨"x.dl", "% exports: e\n% schema: e(F: node, P: str, S: node)\ne(F, P, S) :- literal(S, P), encloses(F, S).\n"⟩]).toOption.map
  (fun r => r.refused.all (·.startsWith "derive.column_not_node")) == some true
-- declarations are checked
private def loadErr (fs : List RuleFile) (code : String) : Bool :=
  match load fs with | .error e => e.startsWith code | .ok _ => false
#guard loadErr [⟨"a.dl", "% exports: p\n% schema: p(A: str, B: str, S: node)\np(1, 2) :- q(1).\nq(1)."⟩] "derive.schema_arity: a.dl:3"
#guard loadErr [⟨"a.dl", "% exports: p\n% schema: q(A: str, S: node)\np(1, 2)."⟩] "derive.schema_not_exported"
#guard loadErr [⟨"a.dl", "% exports: provides\n% schema: provides(A: str, S: node)\nprovides(1, 2)."⟩] "derive.schema_reserved"
#guard loadErr [⟨"a.dl", "% exports: p\n% schema: p(A: str, S: node)\np(1, 2)."⟩, ⟨"b.dl", "% exports: p\n% schema: p(B: str, S: node)\np(1, 2)."⟩]
  "derive.schema_conflict"
#guard loadErr [⟨"a.dl", "% exports: p\n% schema: p(A: str, S: node)\n% lower: p(A, S) -> serves A x\np(1, 2)."⟩] "derive.lower: a.dl:3"
#guard loadErr [⟨"a.dl", "% exports: p\n% lower: p(A, S) -> calls A x\np(1, 2)."⟩] "derive.lower_undeclared"
-- a rule reads the lowered edges of every file's declared heads, at their sites
private def sinkFile : RuleFile := ⟨"common/sinks.dl", "% exports: sink_of
sink_of(F, D, S) :- lowered(\"provides\", F, D, S).
"⟩
#guard (runWide [wideFile, sinkFile]).toOption.map (fun r => r.rows.filter (·.fact.rel == "sink_of") |>.map (·.line)) ==
  some ["derived\tsink_of\tts:f\thttp:GET /api/x\trule:common/sinks.dl:2@" ++ sinkFile.objId ++ "\ta.ts:1"]
-- without a reader, nothing changes
#guard (runWide [wideFile]).toOption.map (·.digest) == (runWide [wideFile, ⟨"x.dl", "q(1)."⟩]).toOption.map (·.digest)
-- a lowered head may not read the lowered edges
#guard (match runWide [⟨"common/loop.dl", "% exports: endpoint
% schema: endpoint(Fn: str, Verb: str, Path: str, Depth: nat, Site: node)
% lower: endpoint(F, V, P, D, S) -> provides F http:V P
endpoint(F, \"GET\", P, 1, S) :- lowered(\"provides\", F, P, S).
"⟩] with | .error e => e.startsWith "derive.lowered_cycle: endpoint" | .ok _ => false)
-- `lowered` is the run's own: a rule may not define it
#guard (match runWide [⟨"x.dl", "lowered(\"a\", \"b\", \"c\", \"d\")."⟩] with | .error e => e.startsWith "datalog.reserved" | .ok _ => false)
-- `fold_member` may be added to by several files
#guard (load [⟨"a.dl", "fold_member(\"m\", \"concat\")."⟩, ⟨"b.dl", "fold_member(\"n\", \"join\")."⟩]).toOption.isSome
-- a role named by `% roles:` may be filled by several files, and is never exported
#guard (load [⟨"common/r.dl", "% roles: role\n% exports: p\np(X, S) :- role(X, S)."⟩, ⟨"x/a.dl", "role(\"m\", \"n\")."⟩,
  ⟨"x/b.dl", "role(\"k\", \"n\")."⟩]).toOption.isSome
#guard loadErr [⟨"a.dl", "% roles: p\n% exports: p\np(1, 2)."⟩] "derive.role_exported"
#guard loadErr [⟨"common/r.dl", "% exports: p\np(X, S) :- role(X, S)."⟩, ⟨"x/a.dl", "role(\"m\", \"n\")."⟩,
  ⟨"x/b.dl", "role(\"k\", \"n\")."⟩] "derive.helper_shared: role"

end Noema.Query.Derive
