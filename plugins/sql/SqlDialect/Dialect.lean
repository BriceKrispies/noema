import Noema.Layer2.Contract
/-!
# The SQLite SQL dialect (WG-6552)

Layer 2 for SQL files that SQLite reads (`docs/plugins.md`, "The layer-2 dialect contract"): the constructs are the
schema objects of a database built from the corpus SQL: tables, indexes, triggers and views. Each construct is one
object, keyed by the name sqlite gives it in `sqlite_schema`. The layer-1 grammar is `sql` (`plugins/syntax`,
`SyntaxLang.Sql`). No translation to layer 3 exists yet, so the dialect declares no rules.
-/
namespace SqlDialect.Layer2
open Noema.Layer2

/-- The declaration the audit checks (`Dialect.check`). -/
def dialect : Dialect :=
  { name := "sqlite-sql"
    grammar := "sql"
    kinds :=
      [ { name := "table", typeId := "sql.Table", idPrefix := "sql.table:" },
        { name := "index", typeId := "sql.Index", idPrefix := "sql.index:" },
        { name := "trigger", typeId := "sql.Trigger", idPrefix := "sql.trigger:" },
        { name := "view", typeId := "sql.View", idPrefix := "sql.view:" } ]
    rules := []
    keys := "the object's name in sqlite_schema (the table, index, trigger or view name)" }

end SqlDialect.Layer2
