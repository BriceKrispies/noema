import Noema.Query.Relations
/-!
# Derived facts: the stored output of the extractor rules (NM-22)

`noema-query derive` evaluates every rule file of a snapshot and commits what their exported heads give, apart from the
facts of the link steps (`q.Fact`), so the rules never read their own output (`docs/design/extractors-as-rules.md`).

```
q.Derived = Edge    (rel src dst how ruleset site file : str) (sl sc el ec : int) (how : str)
          | Unknown (rel src hint reason ruleset site file : str) (sl sc el ec : int) (how : str)
q.Rule    = Rule (path text : str)                                  -- q.rule:<sha256 of the text>
q.Derivation = Derivation (ruleset input : str) (rows : int) (digest : str)   -- q.derivation
```

* `how` of a derived row is its provenance, `rule:<file>:<line>@<object id of the rule file>`; it is the last field
  of both forms, so a near miss names its rule too.
* `ruleset` is the rule set's id (`q.ruleset:<sha256>` over the sorted paths and object ids of the rule files), kept
  beside the snapshot's own id rather than in it (decision 2 of `docs/design/csharp-parity.md`): editing a rule gives a
  new derivation of the same snapshot.
* `q.Derivation` records the last run: the rule set, the id of the inputs it read (`input`), the number of rows and the
  SHA-256 of their sorted text, so two runs over one snapshot can be compared byte for byte.

**Declared heads** (NM-37). A head a rule file declares with `% schema:` has any number of typed columns, the site last,
and is stored as typed rows, one object per relation and file of the site, as resolver rows are (`q.Rows`):

```
q.DRows = DRows (relation path schema ruleset rows : str)   -- q.drows:<relation>:<path>
```

`schema` is the declaration (`route(Handler: str, Verb: str, Path: str, Site: node)`); each line of `rows` is a row's
columns (a `node` column holds the node id), its provenance and its site's file object and span, tab-separated. A
`% lower:` declaration maps each row to an edge of the fact vocabulary (`Lowering`), kept as a `q.Derived` edge at the
row's site, so the prelude and the engine's questions read it.

Pure.
-/
namespace Noema.Query
open Noema Noema.Layer1

def tDerived : TypeId := "q.Derived"
def tRule : TypeId := "q.Rule"
def tDerivation : TypeId := "q.Derivation"
def tDRows : TypeId := "q.DRows"

def derivedTypeObjects : List (ObjId × SemObject) :=
  let row := [.str, .str, .str, .str, .str, .str, .str, .int, .int, .int, .int, .str]
  [(tDerived, .type ⟨0, [⟨"Edge", row⟩, ⟨"Unknown", row⟩]⟩),
   (tRule, .type ⟨0, [⟨"Rule", [.str, .str]⟩]⟩),
   (tDerivation, .type ⟨0, [⟨"Derivation", [.str, .str, .int, .str]⟩]⟩),
   (tDRows, .type ⟨0, [⟨"DRows", [.str, .str, .str, .str, .str]⟩]⟩)]

/-- A derived row: a fact as `q.Fact` has it, the rule that gave it and the rule set. -/
structure DFact where
  fact : Fact
  ruleset : String
  how : String
  deriving Repr, Inhabited, BEq

def DFact.toD (d : DFact) : DataVal :=
  match d.fact with
  | .edge rel src dst how a =>
    .con tDerived 0 [strD rel, strD src, strD dst, strD how, strD d.ruleset, strD a.site, strD a.file,
      natD a.sl, natD a.sc, natD a.el, natD a.ec, strD d.how]
  | .unknown rel src hint reason a =>
    .con tDerived 1 [strD rel, strD src, strD hint, strD reason, strD d.ruleset, strD a.site, strD a.file,
      natD a.sl, natD a.sc, natD a.el, natD a.ec, strD d.how]

def DFact.ofD : DataVal → Option DFact
  | .con t k [r, s, x, y, rs, si, f, sl, sc, el, ec, h] =>
    if t != tDerived then none else do
      let a : Site := ⟨← strOf? si, ← strOf? f, ← natOf? sl, ← natOf? sc, ← natOf? el, ← natOf? ec⟩
      let ruleset ← strOf? rs
      let how ← strOf? h
      match k with
      | 0 => some ⟨.edge (← strOf? r) (← strOf? s) (← strOf? x) (← strOf? y) a, ruleset, how⟩
      | 1 => some ⟨.unknown (← strOf? r) (← strOf? s) (← strOf? x) (← strOf? y) a, ruleset, how⟩
      | _ => none
  | _ => none

/-- The object id: the fact's own id and the rule that gave it, so two rules giving one fact are two rows. -/
def DFact.id (d : DFact) : ObjId := "q.derived:" ++ d.fact.id ++ "|" ++ d.how

def DFact.object (d : DFact) : ObjId × SemObject := (d.id, .value ⟨.adt tDerived [], d.toD⟩)

/-- One line of text per derived row (the fixture and digest form): kind, relation, ends, provenance, place. -/
def DFact.line : DFact → String
  | ⟨.edge rel src dst how a, _, _⟩ => "\t".intercalate ["derived", rel, src, dst, how, a.file ++ ":" ++ toString a.sl]
  | ⟨.unknown rel src hint reason a, _, how⟩ =>
    "\t".intercalate ["derived_unknown", rel, src, hint, reason, how, a.file ++ ":" ++ toString a.sl]

def ruleObjectId (sha : String) : ObjId := "q.rule:" ++ sha

def ruleObject (sha path text : String) : ObjId × SemObject :=
  (ruleObjectId sha, .value ⟨.adt tRule [], .con tRule 0 [strD path, strD text]⟩)

def derivationId : ObjId := "q.derivation"

def isDRowsId (id : ObjId) : Bool := id.startsWith "q.drows:"

def derivationObject (ruleset input digest : String) (rows : Nat) : ObjId × SemObject :=
  (derivationId, .value ⟨.adt tDerivation [], .con tDerivation 0 [strD ruleset, strD input, natD rows, strD digest]⟩)

/-- Whether an object belongs to a derivation (and is replaced whole by the next one). -/
def isDerivationObject (id : ObjId) : Bool :=
  id.startsWith "q.derived:" || id.startsWith "q.rule:" || id == derivationId || id.startsWith "q.row:derive:" ||
    id.startsWith "q.drows:"

#guard (let d : DFact := ⟨.edge "calls" "a" "b" "rule:x.dl:1@q.rule:00" ⟨"syn.file:r:a.ts", "a.ts", 1, 1, 1, 4⟩, "q.ruleset:00", "rule:x.dl:1@q.rule:00"⟩
  DFact.ofD d.toD == some d)

/-! ## Declared heads -/


def colName : Relations.Col → String
  | .node => "node" | .nat => "nat" | .str => "str"

/-- A declaration as written: `route(Handler: str, Verb: str, Path: str, Site: node)`. -/
def schemaText (s : Relations.RelSpec) : String :=
  s.name ++ "(" ++ ", ".intercalate (s.cols.map fun (n, c) => n ++ ": " ++ colName c) ++ ")"

private def isIdent (x : String) : Bool :=
  !x.isEmpty && x.all (fun c => c.isAlphanum || c == '_')

/-- Read a declaration: a relation name and its typed columns, the last a `node` (the site); names distinct. -/
def parseSchema (text : String) : Except String Relations.RelSpec := do
  let t := text.trimAscii.toString
  match t.splitOn "(" with
  | [name, rest] =>
    let name := name.trimAscii.toString
    unless isIdent name do throw s!"`{name}` is not a relation name"
    unless rest.endsWith ")" do throw "the column list does not end with `)`"
    let cols ← ((rest.dropEnd 1).toString.splitOn ",").mapM fun c => do
      match c.splitOn ":" with
      | [n, k] =>
        let n := n.trimAscii.toString
        unless isIdent n do throw s!"`{n}` is not a column name"
        match k.trimAscii.toString with
        | "str" => pure (n, Relations.Col.str)
        | "nat" => pure (n, .nat)
        | "node" => pure (n, .node)
        | o => throw s!"column {n}: `{o}` is not a column type (str, nat, node)"
      | _ => throw s!"`{c.trimAscii}` is not `Name: type`"
    match cols.getLast? with
    | some (_, Relations.Col.node) => pure ()
    | _ => throw "the last column is the site and has type node"
    unless (cols.map (·.1)).eraseDups.length == cols.length do throw "two columns have one name"
    return ⟨name, cols⟩
  | _ => throw "not `name(Col: type, ...)`"

#guard (parseSchema "route(Handler: str, Verb: str, Path: str, Site: node)").toOption.map schemaText ==
  some "route(Handler: str, Verb: str, Path: str, Site: node)"
#guard (parseSchema "p(A: str, S: str)").toOption.isNone && (parseSchema "p(A: num, S: node)").toOption.isNone

/-- A row of a declared head: its columns as text (a `node` column is the node id; the site last), the rule that gave
it, the rule set, and the site placed in layer 1. -/
structure WRow where
  rel : String
  cols : List String
  ruleset : String
  how : String
  at_ : Site
  deriving Repr, Inhabited, BEq

/-- The fixture and digest line: the relation, the columns before the site, the provenance and the site's place. -/
def WRow.line (w : WRow) : String :=
  "\t".intercalate (["derived_row", w.rel] ++ w.cols.dropLast ++ [w.how, w.at_.file ++ ":" ++ toString w.at_.sl])

/-- The stored fields of a row. -/
def WRow.fields (w : WRow) : List String :=
  w.cols ++ [w.how, w.at_.site, toString w.at_.sl, toString w.at_.sc, toString w.at_.el, toString w.at_.ec]

/-- The rows of one declared relation whose site is in one file. -/
structure DRowSet where
  schema : Relations.RelSpec
  path : String
  ruleset : String
  rows : List WRow
  deriving Repr, Inhabited

def DRowSet.id (r : DRowSet) : ObjId := "q.drows:" ++ r.schema.name ++ ":" ++ r.path

def DRowSet.toD (r : DRowSet) : DataVal :=
  .con tDRows 0 [strD r.schema.name, strD r.path, strD (schemaText r.schema), strD r.ruleset,
    strD ("\n".intercalate (r.rows.map fun w => Relations.renderRow w.fields))]

def DRowSet.ofD : DataVal → Option DRowSet
  | .con ty 0 [a, b, c, d, e] =>
    if ty != tDRows then none else do
      let name ← strOf? a
      let path ← strOf? b
      let sp ← (parseSchema (← strOf? c)).toOption
      if sp.name != name then none else
      let ruleset ← strOf? d
      let body ← strOf? e
      let n := sp.arity
      let rows ← (if body.isEmpty then [] else body.splitOn "\n").mapM fun l =>
        let fs := (l.splitOn "\t").map unescape
        if fs.length != n + 6 then none else do
          let nat (i : Nat) : Option Nat := (fs.getD i "").toNat?
          some ⟨name, fs.take n, ruleset, fs.getD n "", ⟨fs.getD (n + 1) "", path, ← nat (n + 2), ← nat (n + 3), ← nat (n + 4), ← nat (n + 5)⟩⟩
      some ⟨sp, path, ruleset, rows⟩
  | _ => none

def DRowSet.object (r : DRowSet) : ObjId × SemObject := (r.id, .value ⟨.adt tDRows [], r.toD⟩)


/-- The Datalog tuples of a row set: its declared columns, `nat` columns as numbers. -/
def DRowSet.tuples (r : DRowSet) : Array (List Datalog.Val) :=
  r.rows.toArray.map fun w => Relations.tupleOf r.schema w.cols

/-- Group rows into one row set per relation and file of the site, each sorted on its line and without repeats. -/
def groupWide (schemas : List Relations.RelSpec) (ruleset : String) (rows : List WRow) : List DRowSet := Id.run do
  let mut m : Std.HashMap (String × String) (Array WRow) := {}
  for w in rows do
    m := m.insert (w.rel, w.at_.file) ((m.getD (w.rel, w.at_.file) #[]).push w)
  let keys := (m.toList.map (·.1)).mergeSort fun a b => decide (a.1 < b.1 || (a.1 == b.1 && a.2 ≤ b.2))
  return keys.filterMap fun key => (schemas.find? (·.name == key.1)).map fun sp =>
    let ws := (m.getD key #[]).toList.mergeSort fun a b => decide (Relations.renderRow a.fields ≤ Relations.renderRow b.fields)
    ⟨sp, key.2, ruleset, ws.foldr (fun w acc => match acc with | v :: _ => if v == w then acc else w :: acc | [] => [w]) []⟩

#guard (let sp : Relations.RelSpec := ⟨"route", [("H", .str), ("N", .nat), ("S", .node)]⟩
  let w : WRow := ⟨"route", ["cs:A", "2", "a.cs#4"], "q.ruleset:0", "rule:r.dl:3@q.rule:0", ⟨"syn.file:r:a.cs", "a.cs", 3, 1, 3, 9⟩⟩
  match groupWide [sp] "q.ruleset:0" [w, w] with
  | [r] => (DRowSet.ofD r.toD).map (fun x => (x.rows, x.tuples.toList)) ==
      some ([w], [[Datalog.Val.str "cs:A", .nat 2, .str "a.cs#4"]])
  | _ => false)

/-! ## Lowering a declared head to the edge vocabulary -/

/-- The edge relations of the fact vocabulary (`Noema.Query.Model`), which the engine's questions read. -/
def edgeVocabulary : List String := ["calls", "reads", "writes", "defines", "provides", "consumes", "effect"]

/-- `% lower: route(H, V, P, S) -> provides H http:V P`: each row of `route` gives the edge `provides` from the
source template to the destination template (every word after the source), a pattern variable in either replaced by
its column. -/
structure Lowering where
  rel : String
  vars : List String
  edge : String
  src : String
  dst : String
  deriving Repr, Inhabited, BEq

/-- A template with every run of letters, digits and `_` that is a pattern variable replaced by its value. -/
def fillTemplate (sub : List (String × String)) (t : String) : String :=
  let flush (out cur : String) : String := out ++ ((sub.lookup cur).getD cur)
  let (out, cur) := t.toList.foldl (fun (out, cur) c =>
    if c.isAlphanum || c == '_' then (out, cur.push c) else ((flush out cur).push c, "")) ("", "")
  flush out cur

#guard fillTemplate [("V", "GET"), ("P", "/a/{id}")] "http:V P" == "http:GET /a/{id}"

/-- A declaration as written, before its relation is checked against the vocabulary. -/
def parseLowerRaw (text : String) : Except String Lowering := do
  match text.splitOn "->" with
  | [lhs, rhs] =>
    match lhs.trimAscii.toString.splitOn "(" with
    | [name, rest] =>
      let name := name.trimAscii.toString
      unless isIdent name && rest.trimAscii.toString.endsWith ")" do throw "not `name(Var, ...) -> edge Src Dst`"
      let vars := ((rest.trimAscii.toString.dropEnd 1).toString.splitOn ",").map (·.trimAscii.toString)
      unless vars.all (fun v => isIdent v && (v.front.isUpper)) do throw "the pattern's arguments are variables"
      unless vars.eraseDups.length == vars.length do throw "a pattern variable is repeated"
      match (rhs.splitOn " ").filter (· != "") with
      | edge :: src :: dst => return ⟨name, vars, edge, src, " ".intercalate dst⟩
      | _ => throw "the right side is `edge Src Dst`"
    | _ => throw "not `name(Var, ...) -> edge Src Dst`"
  | _ => throw "no `->`"

/-- The relation must be an edge of the vocabulary. -/
def Lowering.checkEdge (lw : Lowering) : Except String Lowering :=
  if edgeVocabulary.contains lw.edge then .ok lw
  else .error s!"`{lw.edge}` is not an edge relation ({", ".intercalate edgeVocabulary})"

def parseLower (text : String) : Except String Lowering := (parseLowerRaw text).bind Lowering.checkEdge

/-- A lowering the parser accepts names an edge of the vocabulary. -/
theorem parseLower_edge (text : String) (lw : Lowering) (h : parseLower text = .ok lw) :
    edgeVocabulary.contains lw.edge = true := by
  unfold parseLower at h
  cases hr : parseLowerRaw text with
  | error e => rw [hr] at h; cases h
  | ok l =>
    rw [hr] at h
    simp only [Except.bind] at h
    unfold Lowering.checkEdge at h
    split at h
    · cases h; assumption
    · cases h

/-- The edge a row lowers to: at the row's site, with the row's provenance and rule set. -/
def Lowering.apply (lw : Lowering) (w : WRow) : Option DFact :=
  if w.rel == lw.rel && w.cols.length == lw.vars.length then
    let sub := lw.vars.zip w.cols
    some ⟨.edge lw.edge (fillTemplate sub lw.src) (fillTemplate sub lw.dst) w.how w.at_, w.ruleset, w.how⟩
  else none

/-- Lowering keeps the site: the edge is placed where the row is, with its provenance and rule set, under the declared
edge relation. -/
theorem Lowering.apply_site (lw : Lowering) (w : WRow) (d : DFact) (h : lw.apply w = some d) :
    d.fact.site = w.at_ ∧ d.how = w.how ∧ d.ruleset = w.ruleset ∧ d.fact.rel = lw.edge := by
  unfold Lowering.apply at h
  split at h
  · cases h; exact ⟨rfl, rfl, rfl, rfl⟩
  · cases h

#guard (parseLower "route(H, V, P, S) -> provides H http:V P").toOption ==
  some ⟨"route", ["H", "V", "P", "S"], "provides", "H", "http:V P"⟩
#guard (parseLower "route(H, V, P, S) -> serves H http:V P").toOption.isNone
#guard (let w : WRow := ⟨"route", ["cs:M", "GET", "/a", "a.cs#4"], "q.ruleset:0", "rule:r.dl:3@q.rule:0", ⟨"syn.file:r:a.cs", "a.cs", 3, 1, 3, 9⟩⟩
  ((parseLower "route(H, V, P, S) -> provides H http:V P").toOption.bind (·.apply w)).map (·.line) ==
    some "derived\tprovides\tcs:M\thttp:GET /a\trule:r.dl:3@q.rule:0\ta.cs:3")

/-- The derived edges of the fact vocabulary in a snapshot's entries (lowered rows and exported heads named after an
edge relation): what the engine's questions read beside the link steps' facts. A query program reads them as
`derived` instead, so `fact` stays the link steps' own. -/
def derivedEdges (es : List (ObjId × SemObject)) : Array Fact :=
  es.foldl (fun acc (id, o) =>
    if !id.startsWith "q.derived:" then acc else
    match o with
    | .value vd => match DFact.ofD vd.val with
      | some ⟨f@(.edge rel ..), _, _⟩ => if edgeVocabulary.contains rel then acc.push f else acc
      | _ => acc
    | _ => acc) #[]

end Noema.Query
