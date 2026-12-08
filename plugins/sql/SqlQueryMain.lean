import SqlDialect.Query
import NoemaShell.FactStore
/-!
# `noema-sql-query` (WG-6596)

    noema-sql-query l2 --db DB --repo R --file PATH --dump DUMP      commit the constructs of the SQL file PATH
    noema-sql-query facts --db DB --repo R --file PATH --dump DUMP   print the facts, for `noema-query commit-facts`

`DUMP` is the oracle dump of the file (`plugins/sql/oracle/expected/file-*.txt`); the file's bytes come from the store.
-/
open Noema Noema.Json Noema.Api NoemaShell NoemaShell.FactStore Noema.Layer1

def flagOf (args : List String) (name : String) : Option String :=
  match args.dropWhile (· != name) with
  | _ :: v :: _ => some v
  | _ => none

def main (args : List String) : IO UInt32 := do
  let (some db, some path, some dumpPath) := (flagOf args "--db", flagOf args "--file", flagOf args "--dump")
    | do IO.eprintln "usage: noema-sql-query l2|facts --db DB --repo R --file PATH --dump DUMP"; return 2
  let repo := (flagOf args "--repo").getD "quarry"
  let (dbh, sv) ← openServer db
  let some snap := head? sv | do IO.eprintln "no head revision"; return 1
  let valueOf (id : ObjId) : Option DataVal := match snap.get? id with | some (.value vd) => some vd.val | _ => none
  -- a file with parse errors is kept as its bytes (`syn.raw:`), any other is a tree
  let (fid, bytes?) := match valueOf (fileId repo path) with
    | some d => (fileId repo path, (printFile valueOf d).toOption)
    | none => (rawId repo path, (valueOf (rawId repo path)).bind bytesOfObject?)
  let some bytes := bytes? | do IO.eprintln s!"{path}: not in the store"; return 1
  let some dump := SqlDialect.Dump.parse (← IO.FS.readFile dumpPath) | do IO.eprintln "dump does not parse"; return 1
  let (specs, lines) := SqlDialect.Query.analyse path bytes dump
  if args.head? == some "l2" then
    let objs := Noema.Query.Spec.objects valueOf (fun _ => fid) specs
    match ← commitObjects (dbHooks dbh) sv (Noema.Layer2.typeObjects ++ SqlDialect.Query.typeObjects ++ objs) "WG-6596: SQL constructs and links" with
    | .error e => do IO.eprintln e; Sqlite.close dbh; return 1
    | .ok _ => IO.println s!"committed {specs.length} constructs"
  else
    for l in lines do IO.println l
  Sqlite.close dbh
  return 0
