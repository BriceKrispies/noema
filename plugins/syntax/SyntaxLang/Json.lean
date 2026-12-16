import Noema.Layer1.Plugin
/-!
# The JSON and JSONC syntax plugin (WG-6540)

Layer 1 for JSON and JSONC files: the manifest of the plugin whose parser is the pinned tree-sitter grammar run by
`nsyn-export` (`plugins/syntax/exporter`).  `claim` is the extension rule below, `parse` is
`nsyn-export region --grammar json`, `describe` is `nsyn-export describe` and `SyntaxPlugin.describe`.
The pin must equal the exporter's: `noema-syntax plugins --exporter` compares them.
-/
namespace SyntaxLang.Json
open Noema.Layer1

def plugin : SyntaxPlugin :=
  { name := "json", languages := [("json", ["json", "jsonc"])], pin := "tree-sitter-json 0.24.8",
    literals := { strings := ["string"], content := ["string_content"], escapes := ["escape_sequence"] },
    data := { members := [("pair", [0], "")], sequences := [("array", ["[", ",", "]", "comment"])],
              scalars := ["string", "number", "true", "false", "null"] } }

end SyntaxLang.Json
