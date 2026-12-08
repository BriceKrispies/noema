import SqlDialect.Dump
import SqlDialect.Schema
import SqlDialect.Dialect
import SqlDialect.Seeds
import SqlDialect.Loader
import SqlDialect.Ini
import SqlDialect.Tree
import SqlDialect.Links
import Noema.Graph.Hash
/-!
# `noema-sql check DIR` (WG-6552)

Reads the oracle dumps in DIR (`plugins/sql/oracle/expected`, or a fresh run of `oracle.sh`), and for each one:
decodes it, checks that printing the decoded lines gives the file's bytes back, counts its records, and runs the
schema's consistency checks (`SqlDialect.Schema.problems`). A dump the engine refused (`ERROR`) is reported as the
oracle's refusal. The dialect declaration is checked with the layer-2 contract.

Exit 0 when every dump decodes exactly, has no problems, and the dialect is well formed; 1 otherwise.
-/
open SqlDialect SqlDialect.Dump SqlDialect.Schema SqlDialect.Seeds SqlDialect.Loader SqlDialect.Links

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

/-- The oracle's answer for one link: none when the dump agrees, else what differs. The checks are the ones the dump can
answer: a created table's columns, an index's table and fields, a view's name, and an added column (against the
migration history). An UPDATE has no oracle check yet and is counted as unchecked. -/
def checkLink (ls hist : List Line) (l : Link) : Option String :=
  match l.kind with
  | "create_table" =>
    let t := l.defines.headD ""
    let want := l.defines.drop 1 |>.map fun q => (q.drop (t.length + 1)).toString
    if !(objects ls |>.any fun o => o.kind == "table" && o.name == t) then some s!"no table {t} in the dump"
    else if (columnsOf ls t).map (·.name) != want then some s!"columns of {t}: the dump has {(columnsOf ls t).map (·.name)}, the link {want}"
    else none
  | "create_index" =>
    let idx := l.defines.headD ""
    let table := l.reads.headD ""
    let fields := (l.reads.drop 1).map fun q => (q.drop (table.length + 1)).toString
    if !(objects ls |>.any fun o => o.kind == "index" && o.name == idx && o.tbl == table) then
      some s!"no index {idx} on {table} in the dump"
    else
      let got := ls.filterMap fun
        | .record "X" [tb, ix, _, _, nm] => if tb.text? == some table && ix.text? == some idx then nm.text? else none
        | _ => none
      if got != fields then some s!"index fields of {idx}: the dump has {got}, the link {fields}" else none
  | "create_view" =>
    let v := l.defines.headD ""
    if objects ls |>.any fun o => o.kind == "view" && o.name == v then none else some s!"no view {v} in the dump"
  | "alter_table" =>
    let t := l.writes.headD ""
    match l.defines with
    | [q] =>
      let col := (q.drop (t.length + 1)).toString
      let cs := (columnsOf hist t).map (·.name)
      if cs.getLast? == some col then none
      else some s!"added column {col} is not the last column of {t} in the migration history"
    | _ => some "an ALTER TABLE link must define one column"
  | _ => none

/-- Checks the statement links of every layer-1 SQL tree against the oracle dumps (`expected/file-*.txt` and
`expected/history.txt`). Refused top-level nodes are reported by name. -/
def checkLinks (trees kinds expected : System.FilePath) : IO Bool := do
  let names := SqlDialect.Tree.kindNamesOf (← IO.FS.readFile kinds)
  let some hist := parse (← IO.FS.readFile (expected / "history.txt"))
    | do IO.println "history.txt: FAIL not a dump"; return false
  let entries ← trees.readDir
  let mut ok := true
  for e in entries.qsort (fun a b => a.fileName < b.fileName) do
    let n := e.fileName
    unless n.endsWith ".nsyn" do continue
    let bytes ← IO.FS.readBinFile (trees / n)
    let some own := parse (← IO.FS.readFile (expected / ("file-" ++ (n.take (n.length - 5)).toString ++ ".txt")))
      | do IO.println s!"{n}: FAIL no dump"; ok := false; continue
    -- a file the engine refuses alone needs the tables before it: its oracle is the migration history
    let ls := match own with
      | [.refused _] => hist
      | _ => own
    match Noema.Layer1.decode bytes with
    | .error err =>
      IO.println s!"{n}: FAIL not an NSYN blob: {err}"; ok := false
    | .ok t =>
      match SqlDialect.Tree.root t with
      | none => IO.println s!"{n}: FAIL the tree does not decode"; ok := false
      | some r =>
        let mut linked := 0
        let mut refused := 0
        let mut checked := 0
        let mut unchecked := 0
        for res in linksOf names r do
          match res with
          | .error (.errorNode i) =>
            refused := refused + 1
            IO.println s!"  statement {i}: refused by layer 1, a top-level node the grammar does not parse"
          | .error (.errorInside i) =>
            refused := refused + 1
            IO.println s!"  statement {i}: refused by layer 1, the statement holds ERROR nodes"
          | .ok l =>
            linked := linked + 1
            if l.kind == "update" then unchecked := unchecked + 1
            else
              match checkLink ls hist l with
              | none => checked := checked + 1
              | some msg =>
                ok := false
                IO.println s!"  statement {l.ord} ({l.kind}): FAIL {msg}"
        IO.println s!"{n}: {linked} statements linked, {checked} checked against the oracle, {unchecked} unchecked, {refused} refused"
  return ok

/-- `noema-sql tree BLOB KINDS`: the layer-1 tree of an NSYN blob, one node per line, with the kind names. -/
def showTree (blob kinds : System.FilePath) : IO UInt32 := do
  let bytes ← IO.FS.readBinFile blob
  let names := SqlDialect.Tree.kindNamesOf (← IO.FS.readFile kinds)
  match Noema.Layer1.decode bytes with
  | .error e =>
    IO.println s!"not an NSYN blob: {e}"
    return 1
  | .ok t =>
    match SqlDialect.Tree.root t with
    | none =>
      IO.println "the tree does not decode"
      return 1
    | some r =>
      for l in SqlDialect.Tree.render names 0 r do IO.println l
      return 0

def main (args : List String) : IO UInt32 := do
  match args with
  | ["tree", blob, kinds] => showTree blob kinds
  | ["links", trees, kinds, expected] => do
    return if (← checkLinks trees kinds expected) then 0 else 1
  | ["check", dir] => check dir
  | ["check", dir, corpus] => check dir (some corpus)
  | _ =>
    IO.eprintln "usage: noema-sql check DIR [CORPUS]"
    return 2
