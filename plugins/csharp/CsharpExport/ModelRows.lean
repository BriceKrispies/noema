import CsharpExport.Rows
/-!
# The runtime model oracle's output (NM-32)

The oracle (`plugins/csharp/oracle`, run by the exporter's `--model` mode in the sandbox) builds the program's own ORM
model and writes what it says as rows of the schema's `orm_*` and `evidence` relations (`Noema.Query.Relations`):

```
nmodel  1
row     <relation> <col1> ... <colN>
unknown <reason> <subject> <hint>
```

Fields are escaped as in a fact file. The lines after the first are sorted and distinct, so the file is canonical:
`decode` checks every line against the schema and `encode` of what it decodes must give the same bytes
(`noema-csharp model-check`). The oracle knows types, not places, so `facts` places each row at the declaration of
its subject in the export (`decl` rows): the type for `orm_entity`, `orm_column` and `orm_inherits`, the context for
the others. A row whose subject has no declaration in the repository is placed at the context's; one with neither is
counted, not written (`model.unplaced`). An `unknown` line becomes an `unknown` fact of relation `orm`. Nothing here
names an ORM. Pure.
-/
namespace CsharpExport.ModelRows
open CsharpExport Noema.Query Noema.Query.Relations

inductive Line where
  | row (rel : String) (cols : List String)
  | unknown (reason subject hint : String)
  deriving Repr, Inhabited, BEq

def Line.text : Line → String
  | .row rel cols => "\t".intercalate (["row", rel] ++ cols.map escape)
  | .unknown r s h => "\t".intercalate ["unknown", escape r, escape s, escape h]

def header : String := "nmodel\t1"

def decodeLine (l : String) : Except String Line :=
  match (l.splitOn "\t").map unescape with
  | "row" :: rel :: cols =>
    match spec? rel with
    | none => .error s!"row.unknown_relation: {rel}"
    | some sp =>
      if cols.length != sp.arity then .error s!"row.arity: {rel} takes {sp.arity} columns, this row has {cols.length}"
      else if sp.cols.any (·.2 == .node) then .error s!"row.node: {rel} has a node column, which the oracle cannot give"
      else match (sp.cols.zip cols).find? (fun ((_, c), v) => c == .nat && !isNat v) with
        | some ((cn, _), v) => .error s!"row.column: {rel}.{cn} is a number, `{v}` is not"
        | none => .ok (.row rel cols)
  | ["unknown", r, s, h] => .ok (.unknown r s h)
  | _ => .error "not a row or unknown line"

/-- The lines of a model file, or the first problem. Checks the header, each line, and that the lines are sorted and
distinct (as the oracle writes them). -/
def decode (text : String) : Except String (List Line) := do
  let ls := text.splitOn "\n"
  if ls.head? != some header then throw "the first line is not `nmodel 1`"
  if !text.endsWith "\n" then throw "the file does not end with a line break"
  let body := (ls.drop 1).dropLast
  let mut out : List Line := []
  let mut prev : Option String := none
  let mut i := 2
  for l in body do
    if let some p := prev then
      if !(p < l) then throw s!"line {i}: not after the line before it (the lines are sorted and distinct)"
    match decodeLine l with
    | .ok x => out := x :: out
    | .error e => throw s!"line {i}: {e}"
    prev := some l
    i := i + 1
  return out.reverse

def encode (ls : List Line) : String := String.join ((header :: ls.map Line.text).map (· ++ "\n"))

#guard ((decode "nmodel\t1\nrow\torm_entity\tC\tT\tt\t\n").map encode).toOption == some "nmodel\t1\nrow\torm_entity\tC\tT\tt\t\n"
#guard ((decode "nmodel\t1\nrow\torm_column\tC\tT\tP\tt\tc\tyes\n").toOption).isNone
#guard ((decode "nmodel\t1\nrow\torm_entity\tC\tT\tt\t\nrow\torm_entity\tC\tA\tt\t\n").toOption).isNone
#guard ((decode "nmodel\t1\nrow\tnope\tx\n").toOption).isNone
#guard ((decode "nmodel\t1\nunknown\torm.model_failed\tC\twhy\n").toOption).isSome

/-- Rows per relation, then refusals per reason, in name order. -/
def counts (ls : List Line) : List (String × Nat) :=
  let m : Std.HashMap String Nat := ls.foldl (fun m l =>
    let k := match l with | .row rel _ => rel | .unknown r _ _ => "unknown " ++ r
    m.insert k (m.getD k 0 + 1)) {}
  m.toList.mergeSort fun a b => decide (a.1 ≤ b.1)

/-- The column naming the row's subject: the mapped type, else the context. -/
def subjectCol (rel : String) : Nat :=
  if rel == "orm_entity" || rel == "orm_column" || rel == "orm_inherits" then 1 else 0

/-- Where each repository symbol is declared: its first `decl` row in a source file (file, then position). -/
def declSites (recs : List Rec) : Std.HashMap String (String × Nat × Nat) := Id.run do
  let src := Rows.srcFiles recs
  let mut m : Std.HashMap String (String × Nat × Nat) := {}
  for r in recs do
    if let some row := Rows.ofRec r then
      if row.rel == "decl" && src.contains row.file then
        let sym := row.cols.getD 0 ""
        if !m.contains sym then m := m.insert sym (row.file, row.lo, row.hi)
  return m

/-- The fact lines of a model (`prefix_` is the projects' directory in the repository), and the lines left out because
neither their subject nor their context is declared in the repository. -/
def facts (recs : List Rec) (ls : List Line) (prefix_ : String) : Array String × List String := Id.run do
  let sites := declSites recs
  let place (syms : List String) : Option (String × String) :=
    (syms.findSome? sites.get?).map fun (f, lo, hi) => (prefix_ ++ "/" ++ f, s!"b{lo}-{hi}")
  let mut out : Array String := #[]
  let mut left : List String := []
  for l in ls do
    match l with
    | .row rel cols =>
      match place [cols.getD (subjectCol rel) "", cols.getD 0 ""] with
      | some (path, site) => out := out.push ("\t".intercalate (["row", rel] ++ cols.map escape ++ [escape path, site]))
      | none => left := left ++ [l.text]
    | .unknown reason subj hint =>
      match place [subj] with
      | some (path, site) => out := out.push ("\t".intercalate ["unknown", "orm", escape subj, escape hint, escape reason, escape path, site])
      | none => left := left ++ [l.text]
  return (out, left)

end CsharpExport.ModelRows
