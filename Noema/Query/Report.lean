import Noema.Query.Facts
/-!
# Stored reports (WG-6553)

A report is a set of rows, each one an object of the store, so a report is printed from the store and nothing else.  A
row belongs to a report and a section, has a key and an order, and holds its columns as one text (tab-separated).  The
row with the key `~columns` of a section describes it: its first column is the style (`block`: a row is a heading and one
line per column; `line`: a row is one line) and the others name the columns.  Every report of every kind (a gap report, a
coverage table, an agreement matrix) is the same object; nothing here knows what the rows mean.

```
q.Row = Row (report section key cols : str) (ord : int)     -- q.row:<report>:<section>:<key>
```

Everything here is pure.
-/
namespace Noema.Query
open Noema Noema.Layer1

def tRow : TypeId := "q.Row"

/-- The type declaration, with its object id (a type's object id is its type id). -/
def reportTypeObjects : List (ObjId × SemObject) :=
  [(tRow, .type ⟨0, [⟨"Row", [.str, .str, .str, .str, .int]⟩]⟩)]

structure Row where
  report : String
  section_ : String
  key : String
  /-- the columns, separated by a tab -/
  cols : String
  ord : Nat
  deriving Repr, Inhabited, BEq

def Row.toD (r : Row) : DataVal :=
  .con tRow 0 [strD r.report, strD r.section_, strD r.key, strD r.cols, natD r.ord]

def Row.ofD : DataVal → Option Row
  | .con t 0 [a, b, k, c, o] =>
    if t != tRow then none else do
      some ⟨← strOf? a, ← strOf? b, ← strOf? k, ← strOf? c, ← natOf? o⟩
  | _ => none

def Row.id (r : Row) : ObjId := "q.row:" ++ r.report ++ ":" ++ r.section_ ++ ":" ++ r.key

def Row.object (r : Row) : ObjId × SemObject := (r.id, .value ⟨.adt tRow [], r.toD⟩)

def isRowId (id : ObjId) : Bool := id.startsWith "q.row:"

/-- The key of the row that describes a section. -/
def columnsKey : String := "~columns"

/-- One line of a report file: `report TAB section TAB ord TAB key TAB col TAB col ...`; `none` for a blank line or a comment. -/
def parseRowLine (line : String) : Except String (Option Row) :=
  if line.trimAscii.isEmpty || line.startsWith "#" then .ok none
  else
    match (line.splitOn "\t").map unescape with
    | r :: s :: o :: k :: cols =>
      match o.toNat? with
      | some n => .ok (some ⟨r, s, k, "\t".intercalate cols, n⟩)
      | none => .error s!"the order `{o}` is not a number"
    | _ => .error "a row needs a report, a section, an order and a key"

def parseRows (text : String) : Except String (List Row) :=
  (text.splitOn "\n").foldlM (fun acc l => do
    match ← parseRowLine (l.dropEndWhile (· == '\r')).toString with
    | some r => pure (acc ++ [r])
    | none => pure acc) []

private def rowLess (a b : Row) : Bool := a.ord < b.ord || (a.ord == b.ord && a.key < b.key)

/-- The sections of a report in order of their first appearance by name. -/
def reportSections (rows : List Row) : List String :=
  (rows.map (·.section_)).foldl (fun acc s => if acc.contains s then acc else acc ++ [s]) []

/-- A report as lines: for each section, its heading with the row count, then its rows by order and key. -/
def printReport (name : String) (rows : List Row) (only : Option String := none) : List String := Id.run do
  let mine := rows.filter (·.report == name)
  if mine.isEmpty then return [s!"report {name}: no rows in the store"]
  let mut out : List String := [s!"report {name}"]
  for sec in reportSections mine do
    if only.isNone || only == some sec then
      let inSec := mine.filter (·.section_ == sec)
      let hdr := inSec.find? (·.key == columnsKey)
      let body := (inSec.filter (·.key != columnsKey)).toArray.qsort rowLess |>.toList
      let hcols := (hdr.map (·.cols)).getD "line" |>.splitOn "\t"
      let style := hcols.headD "line"
      let names := hcols.drop 1
      out := out ++ [s!"== {sec} ({body.length})"]
      for r in body do
        let cs := r.cols.splitOn "\t"
        if style == "block" then
          out := out ++ [s!"  {r.key}"]
          for (n, v) in names.zip cs do
            if !v.isEmpty then out := out ++ [s!"      {n}: {v}"]
        else
          out := out ++ [s!"  {r.key}  " ++ "  |  ".intercalate cs]
  return out

end Noema.Query
