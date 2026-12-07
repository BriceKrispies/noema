import Noema.Layer1.Plugin
/-!
# The SQL syntax plugin (WG-6540)

Layer 1 for SQL files: the manifest of the plugin whose parser is the pinned tree-sitter grammar run by
`nsyn-export` (`plugins/syntax/exporter`).  `claim` is the extension rule below, `parse` is
`nsyn-export region --grammar sql`, `describe` is `nsyn-export describe` and `SyntaxPlugin.describe`.
The pin must equal the exporter's: `noema-syntax plugins --exporter` compares them.
-/
namespace SyntaxLang.Sql
open Noema.Layer1

def plugin : SyntaxPlugin :=
  { name := "sql", languages := [("sql", ["sql"])], pin := "tree-sitter-sequel 0.3.13" }

end SyntaxLang.Sql
