/-!
# SQLite boundary (imperative shell)

Thin `@[extern]` bindings to `ffi/noema_sqlite.c`.  No semantic logic lives
here: callers receive rows of nullable text and must validate them in the pure
core (`Noema.Persist`).  SQLite contents are treated as untrusted input.
-/
namespace NoemaShell.Sqlite

opaque DbPointed : NonemptyType
/-- An open SQLite connection (external object, closed on finalisation). -/
def Db : Type := DbPointed.type
instance : Nonempty Db := DbPointed.property

@[extern "noema_sqlite_open"]
opaque openDb (path : @& String) : IO Db

/-- Never create or migrate a database for a read-only projection. -/
@[extern "noema_sqlite_open_readonly"]
opaque openReadOnly (path : @& String) : IO Db

@[extern "noema_sqlite_close"]
opaque close (db : @& Db) : IO Unit

/-- Run exactly one SQL statement with positional text/NULL parameters. -/
@[extern "noema_sqlite_query"]
opaque query (db : @& Db) (sql : @& String) (params : @& Array (Option String)) : IO (Array (Array (Option String)))

def exec (db : Db) (sql : String) (params : Array (Option String) := #[]) : IO Unit := do
  let _ ← query db sql params

end NoemaShell.Sqlite
