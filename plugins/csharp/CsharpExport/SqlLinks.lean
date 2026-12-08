import CsharpExport.Model
import SqlDialect.Schema
/-!
# C# SQL-string links (WG-6542, WG-6552)

The exporter records the text of each string argument of a SQL sink (`text` records, `Model.lean`): a constant string,
an interpolated string with its constant holes filled in, or a dynamic string. This module links the statements of those
texts to the table objects of the schema the pinned sqlite3 builds from `corpus/db/schema.sql` (the dump
`plugins/sql/oracle/expected/file-db_schema.txt`, read by `SqlDialect.Schema`), the same objects the Rust literals link to.

Rules, per text that is an SQL statement (its first word is `SELECT`, `INSERT`, `UPDATE`, `DELETE`, `REPLACE` or `WITH`):

* a statement with an unresolved hole, or a dynamic string, is a named refusal, and links nothing from it;
* a table reference is `FROM` or `JOIN` (a read; a write for `DELETE`), `INTO` (a write) or `UPDATE` at the start (a write);
  a reference followed by `(` is a subquery and is not a table;
* a table reference that names no table or view of the schema is a named refusal (a CTE name, a typo, another database).

A text that is not an SQL statement is not a link and not a refusal (it is a message, or a format string).
-/
namespace CsharpExport.SqlLinks
open CsharpExport

/-- One recorded SQL-sink string argument. -/
structure TextRec where
  owner : String
  file : String
  line : Nat
  col : Nat
  kind : String
  sink : String
  unresolved : Nat
  holes : String
  value : String
  deriving Repr

def decodeText (r : Rec) : Option TextRec :=
  if r.tag != "text" then none else
  match r.toks with
  | [owner, file, l, c, _, _, kind, sink, unres, holes, value] =>
    some { owner := unhex owner, file := unhex file, line := natOf l, col := natOf c, kind, sink := unhex sink,
           unresolved := natOf unres, holes := unhex holes, value := unhex value }
  | _ => none

/-- The tokens of a text: words (letters, digits, `_`), quoted names, and each punctuation character. -/
def tokens (s : String) : List String := Id.run do
  let mut out : Array String := #[]
  let mut cur := ""
  for c in s.toList do
    if c.isAlphanum || c == '_' || c == '@' || c == '.' then cur := cur.push c
    else
      if !cur.isEmpty then out := out.push cur; cur := ""
      if !c.isWhitespace then out := out.push (String.singleton c)
  if !cur.isEmpty then out := out.push cur
  return out.toList

def upper (s : String) : String := s.toUpper

def isStatement (toks : List String) : Bool :=
  match toks with
  | w :: _ => ["SELECT", "INSERT", "UPDATE", "DELETE", "REPLACE", "WITH"].contains (upper w)
  | [] => false

/-- A table reference's role. -/
inductive Role where
  | read | write
  deriving BEq, Repr

/-- The table references of a statement, in order: the name and the role. A name that is a parameter (`@x`), a
subquery (`(`) or a keyword is not one. -/
def refsOf (toks : List String) : List (String × Role) :=
  let stmt := (toks.headD "").toUpper
  let isName (t : String) : Bool :=
    !t.isEmpty && !t.startsWith "@" && t.all (fun c => c.isAlphanum || c == '_') &&
      !["SELECT", "WHERE", "VALUES", "SET", "AS", "ON", "ORDER", "GROUP", "LEFT", "INNER", "JOIN", "FROM", "INTO"].contains t.toUpper
  let target (u : String) : Option Role :=
    if u == "FROM" || u == "JOIN" then some (if stmt == "DELETE" && u == "FROM" then .write else .read)
    else if u == "INTO" then some .write
    else none
  -- the fuel is the token count: the scan is structural on it
  let rec go : Nat → List String → List (String × Role)
    | 0, _ => []
    | _ + 1, [] => []
    | k + 1, t :: rest =>
      match rest with
      | [] => []
      | n :: more =>
        if t.toUpper == "UPDATE" && t == toks.headD "" && isName n then (n, .write) :: go k more
        else match target t.toUpper with
          | some role => if isName n then (n, role) :: go k more else go k rest
          | none => go k rest
  go toks.length toks

/-- The names of the tables and views of a schema dump (`plugins/sql/oracle/expected`). -/
def tableObjects (dump : String) : List String :=
  match SqlDialect.Dump.parse dump with
  | none => []
  | some ls => (SqlDialect.Schema.objects ls).filter (fun o => o.kind == "table" || o.kind == "view") |>.map (·.name)

/-- The link or refusal lines of one recorded text, given the schema's object names (tables and views). -/
def linesOf (objects : List String) (tx : TextRec) : List String :=
  let where_ := s!"{tx.file}:{tx.line}:{tx.col}"
  if tx.kind == "dynamic" then [s!"refused {where_} {tx.sink} dynamic SQL: {tx.holes}"]
  else
    let toks := tokens tx.value
    if !isStatement toks then []
    else if tx.unresolved > 0 then [s!"refused {where_} {tx.sink} unresolved hole: {tx.holes}"]
    else
      (refsOf toks).map fun (name, role) =>
        if objects.contains name then
          s!"link {where_} {tx.sink} {if role == .read then "read" else "write"} {name}"
        else s!"refused {where_} {tx.sink} no table or view {name} in the schema"

end CsharpExport.SqlLinks
