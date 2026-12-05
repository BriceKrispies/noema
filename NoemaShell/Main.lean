import NoemaShell.Rpc
import NoemaShell.Store
open NoemaShell Noema

def usage : String :=
  "noema [--db PATH] rpc                  serve JSON-RPC 2.0 on stdin/stdout (one request per line)\n" ++
  "noema [--db PATH] call METHOD [PARAMS] answer one request (PARAMS: JSON object)\n" ++
  "noema describe                         print the self-description of the API\n" ++
  "noema --db PATH integrity              validate the database (SQLite checks + full semantic re-validation)\n" ++
  "noema --db PATH backup FILE | export FILE | gc\n" ++
  "Without --db the store lives in memory for the session."

def orFail {α : Type} (x : Store.M α) : IO α := do
  match ← x.run with
  | .ok a => pure a
  | .error e => throw (IO.userError e.describe)

/-- Open (or create) a database and load its store, installing the trusted
foundation on a fresh database. -/
def openServer (path : String) : IO (Sqlite.Db × Api.Server) := do
  let db ← orFail (Store.openStore path)
  let s ← orFail (Store.loadStore db)
  let s ← if s.revs.length == 1 then do
      orFail (Store.appendCommit db s Api.genesisStore); pure Api.genesisStore
    else pure s
  pure (db, { api := { store := s, policy := Api.defaultPolicy } })

def dbHooks (db : Sqlite.Db) : Rpc.Hooks where
  persist a b := do
    match ← (Store.appendCommit db a.api.store b.api.store).run with
    | .ok _ => pure none
    | .error e => pure (some e.describe)
  reload sv := do
    match ← (Store.loadStore db).run with
    | .ok s => pure { sv with api := { sv.api with store := s } }
    | .error _ => pure sv

def runWith (db? : Option String) (k : Rpc.Hooks → Api.Server → IO UInt32) : IO UInt32 := do
  match db? with
  | none => k {} Api.Server.init
  | some p =>
    let (db, sv) ← openServer p
    let r ← k (dbHooks db) sv
    Sqlite.close db
    pure r

def dispatch (db? : Option String) : List String → IO UInt32
  | ["rpc"] => runWith db? fun h sv => do discard <| Rpc.serve h sv; pure 0
  | ["describe"] => runWith none fun h sv => do IO.println (← Rpc.step h sv (Rpc.request "noema.describe" "{}")).2; pure 0
  | ["call", m] => runWith db? fun h sv => do IO.println (← Rpc.step h sv (Rpc.request m "{}")).2; pure 0
  | ["call", m, p] => runWith db? fun h sv => do IO.println (← Rpc.step h sv (Rpc.request m p)).2; pure 0
  | ["integrity"] => match db? with
    | some p => do
      let (db, _) ← openServer p
      let s ← orFail (Store.integrityCheck db)
      IO.println s!"\{\"ok\":true,\"revisions\":{s.revs.length}}"; Sqlite.close db; pure 0
    | none => do IO.eprintln usage; pure 2
  | ["backup", f] => withDb db? fun db => orFail (Store.backup db f)
  | ["export", f] => withDb db? fun db => orFail (Store.exportFile db f)
  | ["gc"] => withDb db? fun db => do let n ← orFail (Store.gc db); IO.println s!"\{\"collected\":{n}}"
  | _ => do IO.eprintln usage; pure 2
where
  withDb (db? : Option String) (f : Sqlite.Db → IO Unit) : IO UInt32 := do
    match db? with
    | some p => let (db, _) ← openServer p; f db; Sqlite.close db; pure 0
    | none => IO.eprintln usage; pure 2

def main (args : List String) : IO UInt32 := do
  try
    match args with
    | "--db" :: p :: rest => dispatch (some p) rest
    | rest => dispatch none rest
  catch e =>
    IO.eprintln s!"noema: {e}"
    pure 1
