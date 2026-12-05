import NoemaShell.Sqlite
open NoemaShell

def main (_args : List String) : IO UInt32 := do
  let db ← Sqlite.openDb ":memory:"
  Sqlite.exec db "CREATE TABLE t(a TEXT, b INTEGER)"
  Sqlite.exec db "INSERT INTO t VALUES(?, ?)" #[some "x", some "42"]
  Sqlite.exec db "INSERT INTO t VALUES(?, ?)" #[none, some "7"]
  let rows ← Sqlite.query db "SELECT a, b FROM t ORDER BY b" #[]
  IO.println (repr rows)
  Sqlite.close db
  return 0
