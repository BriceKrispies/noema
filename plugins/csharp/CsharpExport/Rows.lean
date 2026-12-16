import CsharpExport.Model
import Noema.Query.Relations
/-!
# The resolver rows of a C# export (NM-21)

The exporter writes the resolver relations of `docs/design/csharp-parity.md` as `row` records: the relation, the file,
the byte range the row is keyed by, and one hex field per column (`Noema.Query.Relations.schema`).  A node column is a
byte range `bLO-HI` in the row's own file.  `unknown` (relation, subject, node, reason) is the exporter's own: a guard
past its caps (`guard.capped`).

`problems` checks every row against the schema's column kinds (the decoder already checked the arity); `lines` gives
the fact-file lines that `noema-query commit-facts` reads: `row` lines for the files of the repository (`src` files),
`unknown` facts for the `unknown` rows.  Rows of SDK-generated and source-generated files are counted, not written:
those files are not in layer 1.  Pure.
-/
namespace CsharpExport.Rows
open CsharpExport Noema.Query Noema.Query.Relations

structure Row where
  rel : String
  file : String
  lo : Nat
  hi : Nat
  cols : List String
  deriving Repr, Inhabited, BEq

def ofRec (r : Rec) : Option Row :=
  if r.tag != "row" then none else
  match r.toks with
  | rel :: f :: lo :: hi :: cols => some ⟨rel, unhex f, natOf lo, natOf hi, cols.map unhex⟩
  | _ => none

/-- A node column: `bLO-HI` with `LO ≤ HI`. -/
def nodeOk (s : String) : Bool :=
  s.startsWith "b" &&
    match (s.drop 1).toString.splitOn "-" with
    | [a, b] => match a.toNat?, b.toNat? with
      | some x, some y => isNat a && isNat b && x ≤ y
      | _, _ => false
    | _ => false

#guard nodeOk "b0-3" && !nodeOk "b3-0" && !nodeOk "3-4" && !nodeOk "b01-4"

/-- The column kinds of a row's relation. -/
def kinds (rel : String) : List Col :=
  if rel == "unknown" then [.str, .str, .node, .str] else ((spec? rel).map fun s => s.cols.map (·.2)).getD []

/-- What is wrong with one row, if anything. -/
def rowProblem (r : Row) : Option String :=
  if r.lo > r.hi then some s!"row {r.rel} in {r.file}: range {r.lo}-{r.hi}"
  else
    match ((kinds r.rel).zip r.cols).find? fun (k, v) =>
      (k == .node && !nodeOk v) || (k == .nat && !isNat v) with
    | some (k, v) => some s!"row {r.rel} in {r.file} at b{r.lo}-{r.hi}: `{v}` is not a {repr k} column"
    | none => none

def problems (recs : List Rec) : List String :=
  recs.filterMap fun r => (ofRec r).bind rowProblem

#guard rowProblem ⟨"guard", "a.cs", 0, 4, ["b0-4", "0", "b1-2", "1"]⟩ == none
#guard (rowProblem ⟨"guard", "a.cs", 0, 4, ["b0-4", "x", "b1-2", "1"]⟩).isSome
#guard (rowProblem ⟨"call", "a.cs", 0, 4, ["0-4", "c", "t", "invoke"]⟩).isSome

/-- The files of the repository the export read: `file` records of kind `src`. -/
def srcFiles (recs : List Rec) : Std.HashSet String :=
  recs.foldl (fun s r => if r.tag == "file" && r.toks.getD 3 "" == "src" then s.insert (unhex (r.toks.getD 0 "")) else s) {}

/-- The project files the export loaded (`loaded` records). -/
def projectFiles (recs : List Rec) : Std.HashSet String :=
  recs.foldl (fun s r => if r.tag == "loaded" then s.insert (unhex (r.toks.getD 0 "")) else s) {}

/-- The fact lines of the rows (`prefix_` is the projects' directory in the repository), and the number of rows left out
because their file is not a source file of the repository. A `manifest` row is keyed by its project file (NM-26), whose
`File` column is a path in the repository as well. -/
def lines (recs : List Rec) (prefix_ : String) : Array String × Nat := Id.run do
  let src := srcFiles recs
  let projs := projectFiles recs
  let mut out : Array String := #[]
  let mut skipped := 0
  for r in recs do
    match ofRec r with
    | none => pure ()
    | some row =>
      let isManifest := row.rel == "manifest" && projs.contains row.file
      if !src.contains row.file && !isManifest then skipped := skipped + 1
      else
        let path := prefix_ ++ "/" ++ row.file
        let row := if isManifest then { row with cols := row.cols.modifyHead (prefix_ ++ "/" ++ ·) } else row
        let site := s!"b{row.lo}-{row.hi}"
        if row.rel == "unknown" then
          match row.cols with
          | [rel, subj, _, reason] =>
            out := out.push ("\t".intercalate ["unknown", rel, escape (if subj.isEmpty then "@enclosing" else subj), "", escape reason, escape path, site])
          | _ => pure ()
        else
          out := out.push ("\t".intercalate (["row", row.rel] ++ row.cols.map escape ++ [escape path, site]))
  return (out, skipped)

-- a manifest row of a loaded project is written, its `File` prefixed; a row of a file the export did not read is not
#guard (lines [⟨"loaded", ["612e637370726f6a"]⟩, ⟨"row", ["manifest", "612e637370726f6a", "0", "0", "612e637370726f6a", "6b", "31"]⟩,
  ⟨"row", ["manifest", "622e637370726f6a", "0", "0", "622e637370726f6a", "6b", "31"]⟩] "d").1 ==
  #["row\tmanifest\td/a.csproj\tk\t1\td/a.csproj\tb0-0"]

/-- Rows per relation, in name order. -/
def counts (recs : List Rec) : List (String × Nat) :=
  let m : Std.HashMap String Nat := recs.foldl (fun m r =>
    if r.tag == "row" then let k := r.toks.getD 0 ""; m.insert k (m.getD k 0 + 1) else m) {}
  m.toList.mergeSort fun a b => decide (a.1 ≤ b.1)

end CsharpExport.Rows
