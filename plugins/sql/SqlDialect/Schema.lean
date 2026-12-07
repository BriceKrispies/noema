import SqlDialect.Dump
/-!
# The SQL schema Noema holds, and its consistency (WG-6552)

The schema of one corpus SQL file is the dump of the database the pinned sqlite3 built from it (`Dump`). This module
reads that dump into the objects it names (tables, columns, foreign keys, indexes, triggers, views, seeded rows)
and checks that they fit together: every column, key, index and row refers to a table the dump names, column
positions run from 0, every foreign key's columns exist, every index listed by `pragma_index_list` is an index object
of the same table with its `pragma_index_info` columns, and every seeded row has as many values as its table has
columns.

The objects are read from the dump, not from a second parse of the SQL text: sqlite's own parser is the front end
(`docs/VISION.md`, "Prefer the language's own toolchain as the oracle"). What this module adds is the layer-2 meaning
and the checks above; the statements' links to layer 1 are a separate step.
-/
namespace SqlDialect.Schema
open SqlDialect.Dump

/-- A `sqlite_schema` row: an object of the database. -/
structure Obj where
  kind : String
  name : String
  tbl : String
  sql : Option String
  deriving Repr, BEq

/-- A `pragma_table_info` row. -/
structure Col where
  table : String
  cid : Int
  name : String
  ty : String
  notnull : Int
  pk : Int
  deriving Repr, BEq

def objOf : List Value → Option Obj
  | [t, n, tb, _, sq] => do
    let kind ← t.text?
    let name ← n.text?
    let tbl ← tb.text?
    pure { kind, name, tbl, sql := sq.text? }
  | _ => none

def colOf : List Value → Option Col
  | [t, c, n, ty, nn, _, pk] => do
    let table ← t.text?
    let cid ← c.int?
    let name ← n.text?
    let ty ← ty.text?
    let notnull ← nn.int?
    let pk ← pk.int?
    pure { table, cid, name, ty, notnull, pk }
  | _ => none

def objects (ls : List Line) : List Obj :=
  ls.filterMap fun
    | .record "S" fs => objOf fs
    | _ => none

def columns (ls : List Line) : List Col :=
  ls.filterMap fun
    | .record "C" fs => colOf fs
    | _ => none

def tableNames (ls : List Line) : List String :=
  (objects ls).filter (·.kind == "table") |>.map (·.name)

def columnsOf (ls : List Line) (t : String) : List Col :=
  (columns ls).filter (·.table == t)

/-- The indexes of a table as `pragma_index_list` names them, in their order. -/
def indexesOf (ls : List Line) (t : String) : List String :=
  ls.filterMap fun
    | .record "I" [tb, _, nm, _, _, _] => if tb.text? == some t then nm.text? else none
    | _ => none

/-- The problems of a dump's schema: empty when every object fits with the others. -/
def problems (ls : List Line) : List String := Id.run do
  let tables := tableNames ls
  let objs := objects ls
  let mut ps : List String := []
  -- every row of the C, F, I, X and R families names a table of the dump
  for l in ls do
    let named : Option String := match l with
      | .record "C" (t :: _) => t.text?
      | .record "F" (t :: _) => t.text?
      | .record "I" (t :: _) => t.text?
      | .record "X" (t :: _) => t.text?
      | .seeded t _ => some t
      | _ => none
    if let some t := named then
      unless tables.contains t do
        ps := ps ++ [s!"row names no table: {t}"]
  -- each table has columns, and their positions are 0, 1, 2, ... in file order
  for t in tables do
    let cs := columnsOf ls t
    if cs.isEmpty then ps := ps ++ [s!"table {t} has no columns"]
    unless (cs.map (·.cid)) == (List.range cs.length).map Int.ofNat do
      ps := ps ++ [s!"table {t}: column positions are not 0..n-1"]
  -- foreign keys: the referencing column is a column of the table, the target is a table of the dump
  for l in ls do
    match l with
    | .record "F" [tb, _, _, target, fromCol, _, _, _, _] =>
      match tb.text?, target.text?, fromCol.text? with
      | some t, some tg, some fr =>
        unless tables.contains tg do ps := ps ++ [s!"{t}: foreign key to a missing table {tg}"]
        unless (columnsOf ls t).any (·.name == fr) do
          ps := ps ++ [s!"{t}: foreign key column {fr} is not a column"]
      | _, _, _ => ps := ps ++ ["foreign key with a non-text field"]
    | _ => pure ()
  -- indexes: every listed index is an index object of its table, and index_info names the listed index
  for l in ls do
    match l with
    | .record "I" (tb :: _ :: nm :: _) =>
      match tb.text?, nm.text? with
      | some t, some n =>
        unless objs.any (fun o => o.kind == "index" && o.name == n && o.tbl == t) do
          ps := ps ++ [s!"{t}: index {n} is listed but is not an index object of the table"]
      | _, _ => ps := ps ++ ["index list with a non-text field"]
    | .record "X" (tb :: nm :: _) =>
      match tb.text?, nm.text? with
      | some t, some n =>
        unless indexesOf ls t |>.contains n do
          ps := ps ++ [s!"{t}: index_info for {n}, which index_list does not list"]
      | _, _ => ps := ps ++ ["index info with a non-text field"]
    | _ => pure ()
  -- seeded rows: as many values as the table has columns
  for l in ls do
    match l with
    | .seeded t vs =>
      if tables.contains t && vs.length != (columnsOf ls t).length then
        ps := ps ++ [s!"{t}: a seeded row has {vs.length} values for {(columnsOf ls t).length} columns"]
    | _ => pure ()
  return ps

/-- How many lines of each family the dump holds: `S`, `C`, `F`, `I`, `X`, `R` and `ERROR`. -/
def families (ls : List Line) : List (String × Nat) :=
  let tagOf : Line → String := fun
    | .record t _ => t
    | .seeded _ _ => "R"
    | .refused _ => "ERROR"
  ["S", "C", "F", "I", "X", "R", "ERROR"].map fun f => (f, (ls.filter (tagOf · == f)).length)

end SqlDialect.Schema
