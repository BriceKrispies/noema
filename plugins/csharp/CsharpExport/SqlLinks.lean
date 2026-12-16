import CsharpExport.Model
/-!
# The SQL-sink `text` records, for layer 3 only (WG-6542; NM-30)

The exporter records the text of each string argument of a SQL sink (`text` records, `Model.lean`). Layer 3 reads them:
the translation finds the statement of an effect site (`Translate.lean`) and the coverage report names its tables
(`Layer3.effectLine`). Linking statements to tables is not done here: since NM-30 the rules do it
(`rules/common/sql.dl` and the bindings `rules/csharp/sql-*.dl`), with the SQL parse pass of `plugins/sql/touch.sh`
between two derives, and this module's link step and the `noema-csharp sql` command are retired.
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

end CsharpExport.SqlLinks
