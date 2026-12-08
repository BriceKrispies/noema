import CsharpExport.Model
import CsharpExport.Layer2
import CsharpExport.SqlLinks
import CsharpExport.Layer3
import CsharpExport.Kernel
import CsharpExport.Translate
import CsharpExport.Claims
import CsharpExport.QueryCmd
/-!
# `noema-csharp`: checks and reads a C# semantic export (WG-6542)

    noema-csharp check FILE      decodes the export, re-encodes it (must give the same bytes), checks the census
                                 against the records, lists the effects and the named refusals; exit 1 on any failure
    noema-csharp census FILE     the census (counts by key) and the effects and refusals with their locations
    noema-csharp constructs FILE the layer-2 constructs and their (unlinked, until the store has the syntax) links

The export is written by `plugins/csharp/exporter` and run by `plugins/csharp/scripts/export-quarry.sh`.
-/
namespace CsharpMain
open CsharpExport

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
      report recs
      for f in findings recs do IO.println f
      IO.println s!"round trip: {if exact then "identical" else "DIFFERENT"}"
      IO.println s!"census: {if problems.isEmpty then "consistent" else "inconsistent"}"
      for p in problems do IO.println s!"  {p}"
      return if exact && problems.isEmpty then 0 else 1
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
  | ["sql", path, dumpPath] => do
    let recs ← match decodeFile (← IO.FS.readFile path) with
      | .ok r => pure r
      | .error e => throw (IO.userError e)
    let objs := SqlLinks.tableObjects (← IO.FS.readFile dumpPath)
    let txs := recs.filterMap SqlLinks.decodeText
    for tx in txs do
      for l in SqlLinks.linesOf objs tx do IO.println l
    IO.println s!"sql strings: {txs.length}, schema objects: {objs.length}"
    return 0
  | ["claims", path] => do
    let recs ← match decodeFile (← IO.FS.readFile path) with
      | .ok r => pure r
      | .error e => throw (IO.userError e)
    let (lines, ok) := Claims.report recs
    for l in lines do IO.println l
    return if ok then 0 else 1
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
  | "facts" :: path :: rest => CsharpExport.QueryCmd.facts path ((CsharpExport.QueryCmd.flagOf rest "--prefix").getD "dotnet")
  | "route-facts" :: rest =>
    CsharpExport.QueryCmd.routeFacts ((CsharpExport.QueryCmd.flagOf rest "--db").getD "") ((CsharpExport.QueryCmd.flagOf rest "--repo").getD "quarry")
  | "l2" :: path :: rest =>
    CsharpExport.QueryCmd.l2 path ((CsharpExport.QueryCmd.flagOf rest "--db").getD "") ((CsharpExport.QueryCmd.flagOf rest "--repo").getD "quarry")
      ((CsharpExport.QueryCmd.flagOf rest "--prefix").getD "dotnet")
  | _ => do
    IO.eprintln "usage: noema-csharp check FILE | census FILE | constructs FILE | sql FILE SCHEMA-DUMP"
    return 2

end CsharpMain

def main (args : List String) : IO UInt32 := CsharpMain.run args
