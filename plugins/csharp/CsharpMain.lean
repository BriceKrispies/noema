import CsharpExport.Model
import CsharpExport.Layer2
import CsharpExport.SqlLinks
import CsharpExport.Layer3
import CsharpExport.Claims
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

/-- The layer-3 agreement of ClrType (WG-6542): the kernel against the recorded runtime outputs. With `mutant`,
the kernel is mutated first, and the run passes only when the check catches the mutant. -/
def agreeRun (path casesPath recordedPath : String) (mutant : Bool) : IO UInt32 := do
  let recs ← match decodeFile (← IO.FS.readFile path) with
    | .ok r => pure r
    | .error e => throw (IO.userError e)
  let some doc := Layer3.memberDoc recs "M:Quarry.SchemaGen.SchemaGenerator.ClrType("
    | do IO.eprintln "the member ClrType is not in the export"; return 1
  let sw ← match Layer3.translate recs doc with
    | .ok sw => pure sw
    | .error e => do IO.eprintln s!"layer 3 refused: {e}"; return 1
  let sw := if mutant then Layer3.mutate sw else sw
  let cases := Layer3.readCases (← IO.FS.readFile casesPath)
  let recorded := Layer3.readRecorded (← IO.FS.readFile recordedPath)
  let (ok, bad) := Layer3.agreement sw cases recorded
  IO.println s!"ClrType: {cases.length} cases, agree {ok}, disagree {bad.length}{if mutant then " (mutant)" else ""}"
  for id in bad do IO.println s!"  disagree case {id}"
  if mutant then return (if bad.isEmpty then 1 else 0)
  return (if bad.isEmpty then 0 else 1)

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
  | ["agree", path, casesPath, recordedPath] => agreeRun path casesPath recordedPath false
  | ["agree", path, casesPath, recordedPath, "--mutate"] => agreeRun path casesPath recordedPath true
  | _ => do
    IO.eprintln "usage: noema-csharp check FILE | census FILE | constructs FILE | sql FILE SCHEMA-DUMP"
    return 2

end CsharpMain

def main (args : List String) : IO UInt32 := CsharpMain.run args
