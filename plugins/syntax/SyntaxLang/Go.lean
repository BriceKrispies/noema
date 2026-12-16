import Noema.Layer1.Plugin
/-!
# The Go syntax plugin (WG-6475)

Layer 1 for Go files: the manifest of the plugin whose parser is the pinned tree-sitter grammar run by
`nsyn-export` (`plugins/syntax/exporter`).  `claim` is the extension rule below, `parse` is
`nsyn-export region --grammar go`, `describe` is `nsyn-export describe` and `SyntaxPlugin.describe`.
The pin must equal the exporter's: `noema-syntax check-plugins` compares them.
-/
namespace SyntaxLang.Go
open Noema.Layer1

def plugin : SyntaxPlugin :=
  { name := "go", languages := [("go", ["go"])], pin := "tree-sitter-go 0.25.0",
    literals := { strings := ["interpreted_string_literal", "raw_string_literal"], content := ["interpreted_string_literal_content", "raw_string_literal_content"], escapes := ["escape_sequence"] } }

end SyntaxLang.Go
