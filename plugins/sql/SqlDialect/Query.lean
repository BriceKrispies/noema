import SqlDialect.Dump
import Noema.Query.Link
import Noema.Query.Facts
/-!
# SQL definitions for cross-language queries (WG-6596)

The constructs of dialect `sqlite-sql` (table, index, trigger, view: the objects of `sqlite_schema`) and the facts that
define them, from the oracle dump of a SQL file (`plugins/sql/oracle`, the engine's own answer) and the file's bytes:

* `defines`: the construct defines `sql.table:T`, `sql.index:I`, `sql.trigger:G`, `sql.view:V`, and each column of a table
  (`sql.column:T.C`, from the dump's `pragma_table_info` rows) at the column's line in the statement;
* `writes`: a trigger writes the tables its own text inserts into, updates or deletes from.

A statement's place is found by its keywords and name in the file (`CREATE TABLE [IF NOT EXISTS] name`, upper case) and ends
at the first `;` (a trigger at `END;`).  A definition the file does not show in that form is an unknown `defines`, with the
reason, not dropped.  Pure.
-/
namespace SqlDialect.Query
open Noema Noema.Layer1 Noema.Query SqlDialect.Dump

def dialectName : String := "sqlite-sql"

def typeOf : String → TypeId
  | "table" => "sql.Table"
  | "index" => "sql.Index"
  | "trigger" => "sql.Trigger"
  | _ => "sql.View"

def typeObjects : List (ObjId × SemObject) :=
  ["table", "index", "trigger", "view"].map fun k =>
    (typeOf k, .type ⟨0, [⟨"Def", [.str, .str, .int]⟩]⟩)

/-- Where `needle` first occurs in `hay` at or after `from_`. -/
def findFrom (hay needle : ByteArray) (from_ : Nat) : Option Nat := Id.run do
  let n := needle.size
  if n == 0 || hay.size < n then return none
  for i in [from_:hay.size - n + 1] do
    let mut ok := true
    for j in [0:n] do
      if hay.data.getD (i + j) 0 != needle.data.getD j 0 then ok := false; break
    if ok then return some i
  return none

structure Def where
  kind : String
  name : String
  table : String
  sql : String
  lo : Nat
  hi : Nat

def kw : String → String
  | "table" => "TABLE"
  | "index" => "INDEX"
  | "trigger" => "TRIGGER"
  | _ => "VIEW"

/-- The span of a definition's statement in the file. -/
def spanOf (file : ByteArray) (kind name : String) : Option (Nat × Nat) :=
  let heads := [s!"CREATE {kw kind} IF NOT EXISTS {name}", s!"CREATE {kw kind} {name}", s!"CREATE UNIQUE {kw kind} IF NOT EXISTS {name}"]
  match heads.findSome? fun h => findFrom file h.toUTF8 0 with
  | none => none
  | some lo =>
    let endPat := if kind == "trigger" then "END;" else ";"
    match findFrom file endPat.toUTF8 lo with
    | some e => some (lo, e + endPat.length)
    | none => none

/-- The names a trigger's text writes: after `INSERT INTO`, `UPDATE` or `DELETE FROM`. -/
def triggerWrites (sql : String) : List String :=
  let ws := (sql.splitOn " ").flatMap (·.splitOn "\n") |>.filter (· != "")
  let rec go : List String → List String
    | a :: b :: c :: rest =>
      if a.toUpper == "INSERT" && b.toUpper == "INTO" then c :: go (b :: c :: rest)
      else if a.toUpper == "DELETE" && b.toUpper == "FROM" then c :: go (b :: c :: rest)
      else if a.toUpper == "UPDATE" then b :: go (b :: c :: rest)
      else go (b :: c :: rest)
    | _ => []
  (go ws).eraseDups

def line (k rel src dst how path : String) (lo hi : Nat) : String :=
  "\t".intercalate [k, rel, escape src, escape dst, how, escape path, s!"b{lo}-{hi}"]

/-- The constructs (specs) and fact lines of a dump and the file it was made from. -/
def analyse (path : String) (file : ByteArray) (dump : List Line) : List Spec × List String := Id.run do
  let st := lineStarts file
  let mut specs : List Spec := []
  let mut out : List String := []
  for l in dump do
    match l with
    | .record "S" [k, n, t, _, s] =>
      match k.text?, n.text?, t.text?, s.text? with
      | some kind, some name, some _, some sql =>
        match spanOf file kind name with
        | none => out := out ++ [line "unknown" "defines" s!"{dialectName}:{name}" s!"sql.{kind}:{name}" "the file does not show this statement in the form `CREATE {kw kind} [IF NOT EXISTS] name`" path 0 file.size]
        | some (lo, hi) =>
          let (sl, sc) := lineCol st lo
          let (el, ec) := lineCol st hi
          specs := specs ++ [{ dialect := dialectName, kind, key := name, objId := s!"sql.{kind}:{name}", typeId := typeOf kind
                               value := .con (typeOf kind) 0 [strD name, strD path, natD sl], path, sl, sc, el, ec }]
          out := out ++ [line "edge" "defines" s!"{dialectName}:{name}" s!"sql.{kind}:{name}" "sqlite-schema" path lo hi]
          if kind == "trigger" then
            for w in triggerWrites sql do
              out := out ++ [line "edge" "writes" s!"{dialectName}:{name}" s!"sql.table:{w}" "trigger-text" path lo hi]
          if kind == "table" then
            for c in dump do
              match c with
              | .record "C" (tv :: _ :: cv :: _) =>
                match tv.text?, cv.text? with
                | some tn, some cn =>
                  if tn == name then
                    -- the column's own line in the statement, else the statement
                    let body := (file.extract lo hi)
                    let pos := (findFrom body s!"\n    {cn} ".toUTF8 0).map (· + 5)
                    let (a, b) := match pos with | some p => (lo + p, lo + p + cn.length) | none => (lo, hi)
                    out := out ++ [line "edge" "defines" s!"{dialectName}:{name}" s!"sql.column:{name}.{cn}" "sqlite-schema" path a b]
                | _, _ => pure ()
              | _ => pure ()
      | _, _, _, _ => pure ()
    | _ => pure ()
  return (specs, out)

end SqlDialect.Query
