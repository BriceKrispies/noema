import Noema.Layer1.Plugin
/-!
# The Python syntax plugin (WG-6475)

Layer 1 for Python files: the manifest of the plugin whose parser is the pinned tree-sitter grammar run by
`nsyn-export` (`plugins/syntax/exporter`).  `claim` is the extension rule below, `parse` is
`nsyn-export region --grammar python`, `describe` is `nsyn-export describe` and `SyntaxPlugin.describe`.
The pin must equal the exporter's: `noema-syntax check-plugins` compares them.
-/
namespace SyntaxLang.Python
open Noema.Layer1

def plugin : SyntaxPlugin :=
  { name := "python", languages := [("python", ["py"])], pin := "tree-sitter-python 0.25.0",
    literals := { strings := ["string"], content := ["string_content"], escapes := ["escape_sequence", "escape_interpolation"], holes := ["interpolation"] } }

end SyntaxLang.Python
