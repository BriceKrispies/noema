import SqlDialect.Dump
import SqlDialect.Schema
import SqlDialect.Dialect
import SqlDialect.Seeds
import SqlDialect.Loader
import SqlDialect.Ini
import Noema.Graph.Hash
/-!
# `noema-sql check DIR` (WG-6552)

Reads the oracle dumps in DIR (`plugins/sql/oracle/expected`, or a fresh run of `oracle.sh`), and for each one:
decodes it, checks that printing the decoded lines gives the file's bytes back, counts its records, and runs the
schema's consistency checks (`SqlDialect.Schema.problems`). A dump the engine refused (`ERROR`) is reported as the
oracle's refusal. The dialect declaration is checked with the layer-2 contract.

Exit 0 when every dump decodes exactly, has no problems, and the dialect is well formed; 1 otherwise.
-/
open SqlDialect SqlDialect.Dump SqlDialect.Schema SqlDialect.Seeds SqlDialect.Loader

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

/-- The seed files of the corpus, decoded (`Seeds`), and every row the loader writes (`Loader`), against the dump.
Every row must equal the dump's row: the seed rows, the reservations, the fee ledger and the audit rows, computed
with the clock the oracle recorded. -/
def checkSeeds (corpus : System.FilePath) (clockAt : String) (ls : List Line) : IO Bool := do
  let readB (rel : String) : IO (List UInt8) := do return (← IO.FS.readBinFile (corpus / rel)).toList
  let fail (msg : String) : IO Bool := do
    IO.println msg
    return false
  let latin ← readB "db/seeds/members-latin1.csv"
  let utf16 ← readB "db/seeds/members-utf16.csv"
  let toolsB ← readB "db/seeds/tools.csv"
  let settingsB ← readB "db/seeds/settings.csv"
  let auditB ← readB "db/seeds/audit_events.csv"
  let resB ← readB "db/seeds/reservations.csv"
  let iniB ← readB "config/quarry.ini"
  let latinText := decodeLatin1 latin
  let some utf16Text := decodeUtf16LEBom utf16 | fail "members-utf16: FAIL a seed file does not decode"
  let some toolsText := decodeUtf8Bom toolsB | fail "tools: FAIL a seed file does not decode"
  let some settingsText := decodeUtf8Bom settingsB | fail "settings: FAIL a seed file does not decode"
  let some auditText := decodeUtf8Bom auditB | fail "audit_events: FAIL a seed file does not decode"
  let some resText := decodeUtf8Bom resB | fail "reservations: FAIL a seed file does not decode"
  let some iniText := decodeUtf8Bom iniB | fail "quarry.ini: FAIL not UTF-8"
  let some memA := csvTableRows (columnsOf ls "members") "members" latinText
    | fail "members-latin1: FAIL a record does not fit the table"
  let some memB := csvTableRows (columnsOf ls "members") "members" utf16Text
    | fail "members-utf16: FAIL a record does not fit the table"
  let some toolRows := csvTableRows (columnsOf ls "tools") "tools" toolsText
    | fail "tools: FAIL a record does not fit the table"
  let some settingRows := csvTableRows (columnsOf ls "settings") "settings" settingsText
    | fail "settings: FAIL a record does not fit the table"
  let some auditRows := csvTableRows (columnsOf ls "audit_events") "audit_events" auditText
    | fail "audit_events: FAIL a record does not fit the table"
  let some mmRes := (Ini.get iniText "fees" "mismatch_reservation").bind String.toNat?
    | fail "quarry.ini: FAIL no mismatch_reservation"
  let some mmCents := (Ini.get iniText "fees" "mismatch_cents").bind String.toNat?
    | fail "quarry.ini: FAIL no mismatch_cents"
  -- the inputs the loader's computation reads: members (id, tier, handle), tools (id, class, photo), photo hashes
  let members := membersOf latinText ++ membersOf utf16Text
  let tools := toolsOf toolsText
  let mut photos : List (String × String) := []
  for file in photoFiles tools do
    let bytes ← readB ("db/seeds/" ++ file)
    photos := photos ++ [(file, Noema.Hash.sha256HexBA ⟨bytes.toArray⟩)]
  let (rh, rrecs) := split resText
  let some (resv, ledger, audit) :=
      derive clockAt ⟨mmRes, mmCents⟩ members tools photos auditRows rh rrecs
    | fail "the loader's rows cannot be computed (fee rule, mismatch or a missing id)"
  let mut ok := true
  for (t, want) in [("members", memA ++ memB), ("tools", toolRows), ("settings", settingRows),
                    ("reservations", resv), ("fee_ledger", ledger), ("audit_events", audit)] do
    let got := sortByKey true (dumpRows ls t)
    let wantS := sortByKey true want
    if got == wantS then
      IO.println s!"{t}: ok, all {want.length} rows equal the dump"
    else
      IO.println s!"{t}: FAIL: the dump has {got.length} rows, the seed files and the fee rule give {want.length}"
      ok := false
  return ok

def check (dir : System.FilePath) (corpus : Option System.FilePath := none) : IO UInt32 := do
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
  if let some c := corpus then
    let seeded ← IO.FS.readFile (dir / "seeded.txt")
    let clock := (← IO.FS.readFile (dir / "clock.txt")).trimAscii.toString
    let clockAt := (clock.replace " " "T") ++ "Z"
    match parse seeded with
    | some ls =>
      unless (← checkSeeds c clockAt ls) do ok := false
    | none => IO.println "seeded.txt: not a dump"; ok := false
  return if ok then 0 else 1

def main (args : List String) : IO UInt32 := do
  match args with
  | ["check", dir] => check dir
  | ["check", dir, corpus] => check dir (some corpus)
  | _ =>
    IO.eprintln "usage: noema-sql check DIR [CORPUS]"
    return 2
