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
  several files. An exported head has two or three columns: the source, optionally one more value, and last the
  matched node (the `Site`). `name(Src, Dst, Site)` gives `derived(name, Src, Dst, How, File, Line)`;
  `unknown_x(Src, Hint, Site)` gives `derived_unknown(x, Src, Hint, <file stem>.x, File, Line)` (the reason of a
  near miss in `common/dispatch.dl` is `dispatch.x`). A two-column head has an empty `Dst` or `Hint`. Any other arity
  is refused (`derive.head_arity`), as is a site that is not a layer-1 node (`derive.site_not_node`).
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
  deriving Repr, Inhabited

private def words (s : String) : List String :=
  ((s.replace "," " ").splitOn " ").filter (· != "")

def header (text : String) : Header :=
  (text.splitOn "\n").foldl (fun h l =>
    let l := (l.dropEndWhile (· == '\r')).toString.trimAscii.toString
    if l.startsWith "% exports:" then { h with exports := h.exports ++ words (l.drop 10).toString }
    else if l.startsWith "% languages:" then { h with languages := some ((h.languages.getD []) ++ words (l.drop 12).toString) }
    else if l.startsWith "% task:" then { h with task := (l.drop 7).toString.trimAscii.toString }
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

/-- A rule file read: its header and rules (lines counted in the file). -/
structure Loaded where
  file : RuleFile
  header : Header
  rules : List Rule
  deriving Inhabited

def Loaded.exported (l : Loaded) (p : String) : Bool := l.header.exports.contains p

/-- Read and check every rule file. -/
def load (fs : List RuleFile) : Except String (List Loaded) := do
  let mut out : List Loaded := []
  for f in fs do
    let p ← (parse f.text).mapError (s!"{f.path}: " ++ ·)
    let h := header f.text
    let heads := p.rules.map (·.head.pred)
    for e in h.exports do
      unless heads.contains e do throw s!"derive.export_undefined: {f.path}: {e} is exported but no rule derives it"
    for r in p.rules do
      if h.exports.contains r.head.pred && !(r.head.args.length == 2 || r.head.args.length == 3) then
        throw s!"derive.head_arity: {f.path}:{r.line}: an exported head has two or three columns (source, [value,] site); {r.head.pred} has {r.head.args.length}"
    out := out ++ [⟨f, h, p.rules⟩]
  -- a helper belongs to one file
  for a in out do
    for b in out do
      if a.file.path < b.file.path then
        let ha := (a.rules.map (·.head.pred)).eraseDups.filter (!a.exported ·)
        let hb := (b.rules.map (·.head.pred)).eraseDups
        match ha.find? hb.contains with
        | some x => throw s!"derive.helper_shared: {x} is defined in {a.file.path} and {b.file.path}; a helper is its file's own"
        | none =>
          let hb' := hb.filter (!b.exported ·)
          match (a.rules.map (·.head.pred)).eraseDups.find? hb'.contains with
          | some x => throw s!"derive.helper_shared: {x} is defined in {a.file.path} and {b.file.path}; a helper is its file's own"
          | none => pure ()
  return out

/-- The program of every file, in file order. -/
def program (ls : List Loaded) : Datalog.Program := { rules := ls.flatMap (·.rules) }

/-- What a run gives. -/
structure Result where
  rows : List DFact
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
  src : String
  mid : String
  site : String
  deriving Inhabited

/-- Re-fire every rule once on the fixpoint, so each row has its rule: the exported rows, the `fired` counts, and the
files that gave nothing while their language is present (`grammars`: the grammars the snapshot holds). -/
def collect (ls : List Loaded) (d : Db) (grammars : List String) :
    Array Raw × List (String × Nat) × List String := Id.run do
  let mut raws : Array Raw := #[]
  let mut fired : Array (String × Nat) := #[]
  let mut zero : Array String := #[]
  let mut d := d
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
      let unk := r.head.pred.startsWith "unknown_"
      let rel := if unk then (r.head.pred.drop 8).toString else r.head.pred
      for t in uniq do
        let (src, mid, site) := match t.map valText with
          | [a, b] => (a, "", b)
          | [a, b, c] => (a, b, c)
          | _ => ("", "", "")
        raws := raws.push ⟨key, "rule:" ++ key ++ "@" ++ l.file.objId, l.file.stem, rel, unk, src, mid, site⟩
    let present := match l.header.languages with
      | some ls => ls.any grammars.contains
      | none => !grammars.isEmpty
    if total == 0 && present then zero := zero.push l.file.path
  return (raws, fired.toList, zero.toList)

/-- Place every row at its site (`siteOf` gives a node id's file and span, `none` when it is no node; `siteId` the
layer-1 object of a path), then sort on text and make the ids unique: the same rows give the same bytes. -/
def finish (raws : Array Raw) (siteOf : String → Option (String × Nat × Nat × Nat × Nat)) (siteId : String → String)
    (ruleset : String) : List DFact × List String × String := Id.run do
  let mut rows : Array DFact := #[]
  let mut refused : Array String := #[]
  for x in raws do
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
  return (out, refused.toList, sha256HexBA ("\n".intercalate (out.map DFact.line)).toUTF8)

/-- Load the rule files and evaluate them over the base relations (`base` is asked for the rules' relations). -/
def run (fs : List RuleFile) (base : List Rule → List (String × Rel))
    (siteOf : String → Option (String × Nat × Nat × Nat × Nat)) (siteId : String → String) (grammars : List String) :
    Except String Result := do
  let ls ← load fs
  let prog := program ls
  let d ← evaluate (base prog.rules) prog
  let (raws, fired, zero) := collect ls d grammars
  let rs := rulesetId fs
  let (rows, refused, digest) := finish raws siteOf siteId rs
  return { rows, fired, zero, refused, ruleset := rs, digest }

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
  let strip (l : String) : String := match l.splitOn "@q.rule:" with
    | [a, b] => a ++ ((b.splitOn "\t").drop 1 |>.foldl (fun acc x => acc ++ "\t" ++ x) "")
    | _ => l
  (mine.map (strip ∘ DFact.line)).mergeSort fun a b => decide (a ≤ b)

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
  | .error e => e.startsWith "derive.head_arity" | .ok _ => false)
#guard (match load [⟨"a.dl", "% exports: p\nq(1)."⟩] with
  | .error e => e.startsWith "derive.export_undefined" | .ok _ => false)

end Noema.Query.Derive
