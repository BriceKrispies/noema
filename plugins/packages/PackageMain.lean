import NoemaShell.FactStore
import SemanticPackage.Model

open Noema NoemaShell

def main (args : List String) : IO UInt32 := do
  match args with
  | ["validate", ns, path] =>
    IO.ofExcept (SemanticPackage.validate ns (← IO.FS.readFile path))
  | ["validate", ns, path, entry] =>
    IO.ofExcept (SemanticPackage.validate ns (← IO.FS.readFile path) (some entry))
  | ["eval", db, path] =>
    let (h, sv) ← openServer db
    Sqlite.close h
    let some s := FactStore.head? sv | throw (IO.userError "no store head")
    let j ← IO.ofExcept (Json.parse (← IO.FS.readFile path))
    let out ← IO.ofExcept (SemanticPackage.batch s j)
    IO.println out.render
  | _ =>
    IO.eprintln "usage: noema-packages validate NAMESPACE FILE [ENTRY] | eval DB CALLS"
    return 2
  return 0
