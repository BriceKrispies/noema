import CsharpExport.Model
import CsharpExport.Layer2
import CsharpExport.Layer3
import CsharpExport.Kernel
import CsharpExport.Translate
import CsharpExport.Claims
import CsharpExport.Query
import CsharpExport.Effects
import CsharpExport.Rows
import CsharpExport.ModelRows
import NoemaShell.FactStore
/-!
# `noema-csharp`: checks and reads a C# semantic export (WG-6542)

    noema-csharp check FILE      decodes the export, re-encodes it (must give the same bytes), checks the census
                                 against the records, lists the effects and the named refusals; exit 1 on any failure
    noema-csharp census FILE     the census (counts by key) and the effects and refusals with their locations
    noema-csharp constructs FILE the layer-2 constructs and their (unlinked, until the store has the syntax) links

The export is written by `plugins/csharp/exporter` and run by `plugins/csharp/scripts/export-quarry.sh`.
-/
namespace CsharpQueryCmd
open Noema Noema.Json Noema.Api NoemaShell NoemaShell.FactStore Noema.Layer1

def flagOf (args : List String) (name : String) : Option String :=
  match args.dropWhile (· != name) with
  | _ :: v :: _ => some v
  | _ => none

def load (path : String) : IO (List CsharpExport.Rec) := do
  match CsharpExport.decodeFile (← IO.FS.readFile path) with
  | .ok r => pure r
  | .error e => throw (IO.userError e)

def facts (path prefix_ : String) (rows : Bool) : IO UInt32 := do
  let recs ← load path
  for l in CsharpExport.Query.facts recs prefix_ rows do IO.println l
  if rows then
    IO.println s!"# resolver rows of files outside the repository (SDK and generator output), not written: {(CsharpExport.Rows.lines recs prefix_).2}"
  return 0

def l2 (path db repo prefix_ : String) : IO UInt32 := do
  let recs ← load path
  let (dbh, sv) ← openServer db
  let some snap := head? sv | do IO.eprintln "no head revision"; return 1
  let fetch (id : ObjId) : Option DataVal := match snap.get? id with | some (.value vd) => some vd.val | _ => none
  let pos (path : String) (lo hi : Nat) : Option (Nat × Nat × Nat × Nat) :=
    ((fetch (Noema.Layer1.fileId repo path)).bind Noema.Layer1.dataToTree).map fun t =>
      let (sl, sc) := CsharpExport.Query.bytePos t lo
      let (el, ec) := CsharpExport.Query.bytePos t hi
      (sl, sc, el, ec)
  let objs := Noema.Query.Spec.objects fetch (Noema.Layer1.fileId repo) (CsharpExport.Query.specs recs prefix_ pos)
  let all := Noema.Layer2.typeObjects ++ CsharpExport.Query.typeObjects ++ objs
  match ← commitObjects (dbHooks dbh) sv all "WG-6596: C# constructs and links" with
  | .error e => do IO.eprintln e; Sqlite.close dbh; return 1
  | .ok _ => pure ()
  IO.println s!"committed {objs.length / 2} constructs"
  Sqlite.close dbh
  return 0

end CsharpQueryCmd

namespace CsharpMain
open CsharpExport

/-- A requested semantic operation, before any edit to the source. Both the
owner and the zero-based Roslyn operation index are required. -/
def changeLiteral (recs : List Rec) (doc index old next : String) : Except String (List Rec) := do
  let selected := fun (r : Rec) => r.tag == "body" && unhex (r.toks.getD 0 "") == doc &&
    r.toks.getD 1 "" == index
  let [r] := recs.filter selected | throw "missing or ambiguous operation"
  unless r.toks.getD 3 "" == "Literal" && unhex (r.toks.getD 4 "") == "string" &&
      r.toks.getD 5 "" == "supported" && r.toks.getD 11 "" == old && old != next &&
      Kernel.hexOf (unhex next) == next do throw "expected a changed string literal at the requested operation"
  let updated := { r with toks := r.toks.set 11 next }
  let _ ← decodeLine (encodeRec updated)
  return recs.map fun row => if selected row then updated else row

def exactRun (path doc casesPath adapter : String) (change : List String) : IO UInt32 := do
  let recs ← CsharpQueryCmd.load path
  unless (censusProblems recs).isEmpty do throw (IO.userError "inconsistent export census")
  let cases ← IO.FS.readFile casesPath
  let mode := if adapter == "-" then "" else adapter
  match change with
  | ["--check", answers] =>
    let expected ← IO.FS.readFile answers
    let n ← IO.ofExcept (Layer3.checkExact recs doc cases expected mode)
    IO.println s!"{n} checked observations"
  | _ =>
    let edited ← match change with
      | [] => pure recs
      | ["--string", i, old, next] => IO.ofExcept (changeLiteral recs doc i old next)
      | ["--string-in", owner, i, old, next] => IO.ofExcept (changeLiteral recs owner i old next)
      | _ => throw (IO.userError "expected --check ANSWERS or --string INDEX OLDHEX NEWHEX")
    let rows ← IO.ofExcept (Layer3.observeExact edited doc cases mode)
    for (id, answer) in rows do IO.println (id ++ "\t" ++ answer)
  return 0

def loc (r : Rec) (fileIdx spanIdx : Nat) : String :=
  let f := unhex (r.toks.getD fileIdx "")
  let (sl, sc, _, _) := spanAt r spanIdx
  s!"{f}:{sl}:{sc}"

/-- Effects and refusals, with the owner and the location of each. -/
def findings (recs : List Rec) : List String :=
  recs.filterMap fun r =>
    match r.tag with
    | "effect" =>
      some s!"effect {r.toks.getD 1 ""} in {unhex (r.toks.getD 0 "")} at {loc r 3 4} ({unhex (r.toks.getD 2 "")})"
    | "refusal" =>
      some s!"refusal {unhex (r.toks.getD 1 "")} in {unhex (r.toks.getD 0 "")} at {loc r 2 3}"
    -- what did not load (NM-20)
    | "unloaded" =>
      some s!"unloaded {r.toks.getD 1 ""} {unhex (r.toks.getD 0 "")} ({unhex (r.toks.getD 2 "")})"
    | "loadproblem" =>
      some s!"load {r.toks.getD 0 ""} {unhex (r.toks.getD 1 "")} ({unhex (r.toks.getD 2 "")})"
    | "loaddiag" =>
      some s!"unresolved {r.toks.getD 0 ""} at {loc r 1 2} ({unhex (r.toks.getD 6 "")})"
    | "analyzer" =>
      let st := r.toks.getD 1 ""
      if st == "generators" || st == "no-generators" then none
      else some s!"analyzer {st} {unhex (r.toks.getD 0 "")} ({unhex (r.toks.getD 3 "")})"
    | _ => none

def countTags (recs : List Rec) : List (String × Nat) :=
  tags.map fun t => (t, (recs.filter (·.tag == t)).length)

def report (recs : List Rec) : IO Unit := do
  for (t, n) in countTags recs do
    IO.println s!"{t}\t{n}"

/-- The layer-3 agreement (WG-6542): a cases file named for its function runs the translated body against the
recorded outputs; `models.cases.tsv` checks the library models. `--mutate` runs the mutant, which must disagree. -/
def agreeRun (exportPath casesPath outPath : String) (mutant : Bool) : IO UInt32 := do
  let recs ← match decodeFile (← IO.FS.readFile exportPath) with
    | .ok r => pure r
    | .error e => throw (IO.userError e)
  let name := (System.FilePath.mk casesPath).fileName.getD ""
  let cases ← IO.FS.readFile casesPath
  let outs ← IO.FS.readFile outPath
  if name == "regex.cases.tsv" then
    let (ok, bad, refused) := Layer3.checkRegex cases outs mutant
    IO.println s!"regex{if mutant then " (mutant)" else ""}: {ok} agree, {bad.length} disagree, {refused.length} refused by name"
    for r in refused do IO.println s!"  REFUSED {r}"
    for b in bad.take 20 do IO.println s!"  {b}"
    return (if mutant then (if bad.isEmpty then 1 else 0) else (if bad.isEmpty then 0 else 1))
  if name == "models.cases.tsv" then
    let (ok, bad) := Layer3.checkModels cases outs
    IO.println s!"models: {ok} agree, {bad.length} disagree"
    for b in bad do IO.println s!"  {b}"
    return (if bad.isEmpty then 0 else 1)
  let fn := (name.splitOn ".cases.tsv").headD name
  match Layer3.checkFn recs fn cases outs mutant with
  | .error e => do IO.eprintln e; return 1
  | .ok (ok, bad) =>
    IO.println s!"{fn}{if mutant then " (mutant)" else ""}: {ok} agree, {bad.length} disagree"
    for b in bad.take 20 do IO.println s!"  {b}"
    -- the mutant must disagree; the real translation must agree on every case
    return (if mutant then (if bad.isEmpty then 1 else 0) else (if bad.isEmpty then 0 else 1))

def run : List String → IO UInt32
  | ["check", path] => do
    let s ← IO.FS.readFile path
    match decodeFile s with
    | .error e =>
      IO.eprintln s!"decode: {e}"
      return 1
    | .ok recs =>
      let exact := encodeFile recs == s
      let problems := censusProblems recs
      let rowProblems := CsharpExport.Rows.problems recs
      report recs
      for f in findings recs do IO.println f
      for (rel, n) in CsharpExport.Rows.counts recs do IO.println s!"rows {rel}\t{n}"
      IO.println s!"round trip: {if exact then "identical" else "DIFFERENT"}"
      IO.println s!"census: {if problems.isEmpty then "consistent" else "inconsistent"}"
      for p in problems do IO.println s!"  {p}"
      IO.println s!"rows: {if rowProblems.isEmpty then "well-formed" else "MALFORMED"}"
      for p in rowProblems.take 20 do IO.println s!"  {p}"
      return if exact && problems.isEmpty && rowProblems.isEmpty then 0 else 1
  | ["census", path] => do
    let recs ← match decodeFile (← IO.FS.readFile path) with
      | .ok r => pure r
      | .error e => throw (IO.userError e)
    for (k, n) in censusOf recs do IO.println s!"{k}\t{n}"
    for f in findings recs do IO.println f
    return 0
  | ["constructs", path] => do
    let recs ← match decodeFile (← IO.FS.readFile path) with
      | .ok r => pure r
      | .error e => throw (IO.userError e)
    let cs := L2.constructs recs
    for c in cs do
      let l := L2.linkOf c none
      IO.println s!"{c.kind}\t{c.key}\t{c.file}\t{repr l.down}"
    IO.println s!"constructs: {cs.length}"
    return 0
  | ["claims", path] => do
    let recs ← match decodeFile (← IO.FS.readFile path) with
      | .ok r => pure r
      | .error e => throw (IO.userError e)
    let (lines, ok) := Claims.report recs
    for l in lines do IO.println l
    return if ok then 0 else 1
  | ["effects", path] => do
    for l in CsharpExport.Effects.report (← CsharpQueryCmd.load path) do IO.println l
    return 0
  | "observe-exact" :: path :: doc :: casesPath :: adapter :: change =>
    exactRun path doc casesPath adapter change
  | ["agree", path, casesPath, outPath] => agreeRun path casesPath outPath false
  | ["agree", path, casesPath, outPath, "--mutate"] => agreeRun path casesPath outPath true
  | "coverage" :: path :: rest => do
    let recs ← match decodeFile (← IO.FS.readFile path) with
      | .ok r => pure r
      | .error e => throw (IO.userError e)
    -- the sqlite resolution of WG-6552, when given: `--sql resolve-statements.txt resolve.txt`
    let resolved ← match rest with
      | ["--sql", stmts, verdicts] =>
        pure (Layer3.parseResolved (← IO.FS.readFile stmts) (← IO.FS.readFile verdicts))
      | _ => pure []
    let (done, r, top, refused, effects) := Layer3.coverage recs resolved
    IO.println s!"member bodies: {done.length + r}, translated {done.length}, refused {r}"
    IO.println "translated members:"
    for m in done do IO.println s!"  {m}"
    IO.println "effects of the translated members:"
    for e in effects do IO.println s!"  {e}"
    IO.println "top refusals:"
    for (why, n) in top.take 25 do IO.println s!"  {n}  {why}"
    IO.println "refused members:"
    for (m, why) in refused do IO.println s!"  {why}  {m}"
    return 0
  | ["model-check", path] => do
    let s ← IO.FS.readFile path
    match ModelRows.decode s with
    | .error e => do IO.eprintln s!"model: {e}"; return 1
    | .ok ls =>
      for (k, n) in ModelRows.counts ls do IO.println s!"{k}\t{n}"
      let exact := ModelRows.encode ls == s
      IO.println s!"round trip: {if exact then "identical" else "DIFFERENT"}"
      return if exact then 0 else 1
  | "model-facts" :: path :: rest => do
    let ls ← match ModelRows.decode (← IO.FS.readFile path) with
      | .ok ls => pure ls
      | .error e => throw (IO.userError s!"model: {e}")
    let some exp := CsharpQueryCmd.flagOf rest "--export" | do IO.eprintln "model-facts needs --export EXPORT.nsem"; return 2
    let (out, left) := ModelRows.facts (← CsharpQueryCmd.load exp) ls ((CsharpQueryCmd.flagOf rest "--prefix").getD "dotnet")
    for l in out do IO.println l
    for l in left do IO.println s!"# model.unplaced: {l}"
    return 0
  | "facts" :: path :: rest =>
    CsharpQueryCmd.facts path ((CsharpQueryCmd.flagOf rest "--prefix").getD "dotnet") (!rest.contains "--no-rows")
  | "l2" :: path :: rest =>
    CsharpQueryCmd.l2 path ((CsharpQueryCmd.flagOf rest "--db").getD "") ((CsharpQueryCmd.flagOf rest "--repo").getD "quarry")
      ((CsharpQueryCmd.flagOf rest "--prefix").getD "dotnet")
  | _ => do
    IO.eprintln "usage: noema-csharp check FILE | census FILE | constructs FILE"
    IO.eprintln "  observe-exact FILE DOC CASES ADAPTER|- [--check ANSWERS | --string INDEX OLDHEX NEWHEX | --string-in OWNER INDEX OLDHEX NEWHEX]"
    return 2

end CsharpMain

/-!
# `noema-csharp l2` and `noema-csharp facts` (WG-6596)

    noema-csharp l2 EXPORT --db DB --repo NAME --prefix DIR    commit the constructs and their l2.link objects
    noema-csharp model-check MODEL                              the runtime model oracle's output (NM-32): decodes it,
                                                              counts it, checks it re-encodes to the same bytes
    noema-csharp model-facts MODEL --export EXPORT --prefix DIR  its rows as fact lines, placed at the declarations
                                                              of the export
    noema-csharp facts EXPORT --prefix DIR [--no-rows]        print the facts and the resolver rows (NM-21), for
                                                              `noema-query commit-facts`

`DIR` is where the exported projects lie in the ingested repository (`dotnet`).
-/
def main (args : List String) : IO UInt32 := CsharpMain.run args
