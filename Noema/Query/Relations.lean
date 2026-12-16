import Noema.Query.Facts
import Noema.Query.Datalog.Syntax
/-!
# Resolver relations: the schema of `row` lines (NM-22)

An exporter of any language hands the resolver's knowledge (declarations, types, calls, constants) to the store as
`row` lines of a fact file (`Noema.Query.Facts`), tab-separated like the other kinds:

```
row     <relation> <col1> ... <colN> <path> <site>
```

`schema` below lists every relation with its columns (`docs/design/csharp-parity.md`, "The resolver relations"). A
column is a `node`, a `nat` or a `str`:

* a `node` column is written as a site in the row's own file (`bLO-HI` or `SL:SC-EL:EC`) and stored as the id of the
  layer-1 node with exactly that range (`Noema.Query.SynRel`; the deepest when several share it). When no node has it,
  the smallest node holding it is taken and an `unknown site.inexact` fact names the range;
* a `nat` column is a decimal number;
* a `str` column is any text: a symbol id, a `tref:`, a `lib:` id, a kind, a value.

`commit-facts` checks the relation and its arity (`row.unknown_relation`, `row.arity`), checks `<path> <site>` against
layer 1 as it does an edge's, and commits one `q.Rows` object per relation and file, its rows sorted:

```
q.Rows = Rows (relation path rows : str)      -- q.rows:<relation>:<path>; rows: one line per row, columns tab-separated
```

The type is `q.Rows`: `q.Row` is the stored report row (`Noema.Query.Report`). Every relation is a reserved base
relation of the Datalog (`Noema.Query.Datalog.Base`). Pure.
-/
namespace Noema.Query.Relations
open Noema Noema.Layer1 Noema.Query

inductive Col where
  | node | nat | str
  deriving BEq, Repr, Inhabited

structure RelSpec where
  name : String
  cols : List (String × Col)
  deriving Repr, Inhabited

def RelSpec.arity (r : RelSpec) : Nat := r.cols.length

private def n (x : String) : String × Col := (x, .node)
private def k (x : String) : String × Col := (x, .nat)
private def t (x : String) : String × Col := (x, .str)

/-- Every resolver relation and its columns. `resolves` and `manifest` are written by any exporter or configuration
reader the same way; `resolves` is also given every `call` site and target (`Datalog.Base`). -/
def schema : List RelSpec := [
  ⟨"decl", [t "Sym", t "Kind", t "Name", t "Container", n "Node"]⟩,
  ⟨"type_kind", [t "Sym", t "K"]⟩,
  ⟨"modifier", [t "Sym", t "M"]⟩,
  ⟨"inherits", [t "Type", t "Base"]⟩,
  ⟨"implements", [t "Type", t "Iface"]⟩,
  ⟨"implements_direct", [t "Type", t "Iface"]⟩,
  ⟨"type_ref", [t "Ref", t "Def"]⟩,
  ⟨"type_ref_arg", [t "Ref", k "I", t "Arg"]⟩,
  ⟨"type_param", [t "Sym", k "I", t "Name"]⟩,
  ⟨"type_param_constraint", [t "Sym", k "I", t "Kind", t "Ref"]⟩,
  ⟨"overrides", [t "Member", t "Base"]⟩,
  ⟨"implements_member", [t "Member", t "IfaceMember"]⟩,
  ⟨"member_type", [t "Sym", t "Ref"]⟩,
  ⟨"param", [t "Sym", k "I", t "Name", t "Ref"]⟩,
  ⟨"attribute", [t "Sym", t "Class", k "Index", t "Name", t "Value"]⟩,
  ⟨"call", [n "Site", t "Caller", t "Target", t "Kind"]⟩,
  ⟨"call_type_arg", [n "Site", k "I", t "Ref"]⟩,
  ⟨"receiver", [n "Site", t "Ref"]⟩,
  ⟨"arg", [n "Site", k "I", t "Param", n "Node"]⟩,
  ⟨"value_type", [n "Node", t "Ref"]⟩,
  ⟨"const_value", [n "Node", t "Value"]⟩,
  ⟨"assign", [n "Site", t "Target", n "Value"]⟩,
  ⟨"lambda", [n "Node", t "Owner", t "Kind"]⟩,
  ⟨"catch", [n "Node", t "Owner", t "Ref", t "Var"]⟩,
  ⟨"catch_filter", [n "Node", n "Expr"]⟩,
  ⟨"throw", [n "Node", t "Owner", t "Ref"]⟩,
  ⟨"guard", [n "Site", k "Alt", n "Cond", k "Polarity"]⟩,
  ⟨"metric", [t "Sym", t "Name", k "N"]⟩,
  ⟨"resolves", [n "Ref", t "Decl"]⟩,
  ⟨"manifest", [t "File", t "Key", t "Value"]⟩,
  -- an ORM's mapping as the program's own built model gives it (NM-32); `Ctx` is the context type, `Nullable` 0 or 1
  ⟨"orm_entity", [t "Ctx", t "ClrType", t "Table", t "Schema"]⟩,
  ⟨"orm_column", [t "Ctx", t "ClrType", t "Property", t "Table", t "Column", k "Nullable"]⟩,
  ⟨"orm_join", [t "Ctx", t "Table", t "EntityA", t "NavA", t "EntityB", t "NavB"]⟩,
  ⟨"orm_join_column", [t "Ctx", t "Table", t "Entity", t "Column"]⟩,
  ⟨"orm_inherits", [t "Ctx", t "ClrType", t "Base", t "Strategy"]⟩,
  -- how a subject's rows were obtained, when not from the sources alone: the trust ledger's entry (`oracle-run`)
  ⟨"evidence", [t "Subject", t "Class", t "Source"]⟩,
  -- what an SQL text touches, as the pinned SQL grammar parses it (NM-30, `plugins/sql/touch.sh`): Kind `read`,
  -- `write`, `define`, `proc`, `statement` (Name the statement's kind), `error` or `unparsed` (Name the reason)
  ⟨"sql_touch", [t "Text", t "Kind", t "Name"]⟩]

def spec? (rel : String) : Option RelSpec := schema.find? (·.name == rel)

def names : List String := schema.map (·.name)

#guard names.eraseDups.length == names.length
#guard schema.all fun r => (r.cols.map (·.1)).eraseDups.length == r.arity
#guard (spec? "arg").map RelSpec.arity == some 4 && (spec? "nope").isNone

/-! ## Row lines -/

/-- A `row` line as written: the relation, its columns, the file and the site. -/
structure RawRow where
  rel : String
  cols : List String
  path : String
  site : String
  deriving Repr, Inhabited, BEq

/-- One `row` line (already split into its unescaped fields, `row` first); checked against the schema. -/
def parseRow (fields : List String) : Except String RawRow :=
  match fields with
  | "row" :: rel :: rest =>
    match spec? rel with
    | none => .error s!"row.unknown_relation: {rel}"
    | some sp =>
      if rest.length != sp.arity + 2 then
        .error s!"row.arity: {rel} takes {sp.arity} columns, this row has {rest.length - min rest.length 2}"
      else
        let cols := rest.take sp.arity
        match (sp.cols.zip cols).find? (fun ((_, c), v) => c == .nat && v.toNat?.isNone) with
        | some ((cn, _), v) => .error s!"row.column: {rel}.{cn} is a number, `{v}` is not"
        | none => .ok ⟨rel, cols, rest.getD sp.arity "", rest.getD (sp.arity + 1) ""⟩
  | _ => .error "not a row line"

/-- The `row` lines of a fact file (the other lines are `Facts.parseFile`'s), and each refused line with its reason:
a bad row is refused by name, the others are kept. -/
def parseRows (text : String) : List RawRow × List String :=
  ((text.splitOn "\n").zip (List.range (text.splitOn "\n").length)).foldl (fun (ok, bad) (l, i) =>
    let l := (l.dropEnd (if l.endsWith "\r" then 1 else 0)).toString
    if !l.startsWith "row\t" then (ok, bad) else
    match parseRow ((l.splitOn "\t").map unescape) with
    | .ok r => (ok ++ [r], bad)
    | .error e => (ok, bad ++ [s!"line {i + 1}: {e}"])) ([], [])

#guard (parseRows "# x\nrow\tmodifier\tcs:A\tstatic\ta.cs\tb0-3\nedge\tcalls\ta\tb\th\ta.cs\t1:1-1:2").1.length == 1
#guard (parseRows "row\tnope\tx\ta.cs\tb0-1\nrow\tmodifier\tcs:A\tstatic\ta.cs\tb0-3").2 == ["line 1: row.unknown_relation: nope"]
#guard (parseRows "row\tmodifier\tx\ta.cs\tb0-1").2.all (·.startsWith "line 1: row.arity: modifier takes 2")
#guard (parseRows "row\tmetric\ts\tloc\tmany\ta.cs\tb0-1").2.all (·.startsWith "line 1: row.column: metric.N")

/-- The byte range a site names, given the file's bytes. -/
def bytesOfSite (bytes : ByteArray) (site : String) : Except String (Nat × Nat) := do
  if site.startsWith "b" then
    match (site.drop 1).toString.splitOn "-" with
    | [a, b] =>
      let lo ← parseNat a
      let hi ← parseNat b
      if hi > bytes.size || lo > hi then throw s!"byte range {lo}..{hi} is outside the file ({bytes.size} bytes)"
      return (lo, hi)
    | _ => throw s!"bad byte site `{site}`"
  else
    let (sl, sc, el, ec) ← spanOfSite bytes site
    let st := lineStarts bytes
    let off (l c : Nat) : Except String Nat :=
      if l == 0 || c == 0 || l > st.size then .error s!"site `{site}` is outside the file" else .ok (st.getD (l - 1) 0 + c - 1)
    let lo ← off sl sc
    let hi ← off el ec
    if hi > bytes.size || lo > hi then throw s!"site `{site}` is outside the file"
    return (lo, hi)

#guard (bytesOfSite "ab\ncd".toUTF8 "2:1-2:3").toOption == some (3, 5) && (bytesOfSite "ab\ncd".toUTF8 "b1-2").toOption == some (1, 2)

/-! ## Stored rows -/

def tRows : TypeId := "q.Rows"

def typeObjects : List (ObjId × SemObject) :=
  [(tRows, .type ⟨0, [⟨"Rows", [.str, .str, .str]⟩]⟩)]

/-- The rows of one relation from one file, each row its stored columns. -/
structure RowSet where
  rel : String
  path : String
  rows : List (List String)
  deriving Repr, Inhabited, BEq

def renderRow (cols : List String) : String := "\t".intercalate (cols.map escape)

def RowSet.id (r : RowSet) : ObjId := "q.rows:" ++ r.rel ++ ":" ++ r.path

def RowSet.toD (r : RowSet) : DataVal :=
  .con tRows 0 [strD r.rel, strD r.path, strD ("\n".intercalate (r.rows.map renderRow))]

def RowSet.ofD : DataVal → Option RowSet
  | .con ty 0 [a, b, c] =>
    if ty != tRows then none else do
      let body ← strOf? c
      let rows := if body.isEmpty then [] else (body.splitOn "\n").map fun l => (l.splitOn "\t").map unescape
      some ⟨← strOf? a, ← strOf? b, rows⟩
  | _ => none

def RowSet.object (r : RowSet) : ObjId × SemObject := (r.id, .value ⟨.adt tRows [], r.toD⟩)

def isRowsId (id : ObjId) : Bool := id.startsWith "q.rows:"

/-- Sorted, without repeats: the stored order of a row set, so the same rows are the same object. -/
def sortRows (rows : List (List String)) : List (List String) :=
  let lines := (rows.map renderRow).mergeSort (fun a b => decide (a ≤ b))
  let uniq := lines.foldr (fun l acc => match acc with | h :: _ => if h == l then acc else l :: acc | [] => [l]) []
  uniq.map fun l => (l.splitOn "\t").map unescape

/-- Group resolved rows (relation, path, stored columns) into one sorted row set per relation and file. -/
def group (rows : Array (String × String × List String)) : List RowSet := Id.run do
  let mut m : Std.HashMap (String × String) (Array (List String)) := {}
  for (rel, path, cols) in rows do
    m := m.insert (rel, path) ((m.getD (rel, path) #[]).push cols)
  let keys := (m.toList.map (·.1)).mergeSort fun a b => decide (a.1 < b.1 || (a.1 == b.1 && a.2 ≤ b.2))
  return keys.map fun key => ⟨key.1, key.2, sortRows (m.getD key #[]).toList⟩

#guard (let r : RowSet := ⟨"modifier", "a.cs", [["x\ty", "static"]]⟩; RowSet.ofD r.toD == some r)
#guard sortRows [["b"], ["a"], ["b"]] == [["a"], ["b"]]

/-- The Datalog tuple of a stored row: `nat` columns are numbers. -/
def tupleOf (sp : RelSpec) (cols : List String) : List Datalog.Val :=
  (sp.cols.zip cols).map fun ((_, c), v) => if c == .nat then .nat (v.toNat?.getD 0) else .str v

end Noema.Query.Relations
