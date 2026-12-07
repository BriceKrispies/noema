import SqlDialect.Dump
import SqlDialect.Schema
import SqlDialect.Dialect
/-!
# `noema-sql check DIR` (WG-6552)

Reads the oracle dumps in DIR (`plugins/sql/oracle/expected`, or a fresh run of `oracle.sh`), and for each one:
decodes it, checks that printing the decoded lines gives the file's bytes back, counts its records, and runs the
schema's consistency checks (`SqlDialect.Schema.problems`). A dump the engine refused (`ERROR`) is reported as the
oracle's refusal. The dialect declaration is checked with the layer-2 contract.

Exit 0 when every dump decodes exactly, has no problems, and the dialect is well formed; 1 otherwise.
-/
open SqlDialect.Dump SqlDialect.Schema

/-- The dumps of a directory, in name order: `file-*.txt`, `applied.txt` and `seeded.txt`. -/
def dumpNames (dir : System.FilePath) : IO (List String) := do
  let entries ← dir.readDir
  let names := entries.toList.map (·.fileName)
  let keep := names.filter fun n =>
    (n.startsWith "file-" && n.endsWith ".txt") || n == "applied.txt" || n == "seeded.txt"
  return keep.toArray.qsort (· < ·) |>.toList

/-- Checks one dump; returns whether it passed. -/
def checkOne (name text : String) : IO Bool := do
  match parse text with
  | none =>
    IO.println s!"{name}: FAIL not a dump"
    return false
  | some ls =>
    if print ls != text then
      IO.println s!"{name}: FAIL printing the decoded lines does not give the file's bytes"
      return false
    match ls with
    | [.refused msg] =>
      IO.println s!"{name}: refused by the engine (oracle answer): {msg}"
      return true
    | _ =>
      let ps := problems ls
      let fams := families ls
      let counts := " ".intercalate (fams.filter (·.2 > 0) |>.map fun (f, n) => s!"{f}={n}")
      if ps.isEmpty then
        IO.println s!"{name}: ok ({counts})"
        return true
      else
        IO.println s!"{name}: FAIL ({counts})"
        for p in ps do IO.println s!"  {p}"
        return false

def check (dir : System.FilePath) : IO UInt32 := do
  let names ← dumpNames dir
  if names.isEmpty then
    IO.println s!"no dumps in {dir}"
    return 1
  let mut ok := true
  for n in names do
    let text ← IO.FS.readFile (dir / n)
    unless (← checkOne n text) do ok := false
  let dialectProblems := Noema.Layer2.Dialect.check SqlDialect.Layer2.dialect
  for p in dialectProblems do
    IO.println s!"dialect: {p}"
    ok := false
  IO.println s!"dumps: {names.length}, {if ok then "all pass" else "failures"}"
  return if ok then 0 else 1

def main (args : List String) : IO UInt32 := do
  match args with
  | ["check", dir] => check dir
  | _ =>
    IO.eprintln "usage: noema-sql check DIR"
    return 2
