import Noema.Layer1.Plugin
/-!
# The JavaScript syntax plugin (WG-6475)

Layer 1 for JavaScript files: the manifest of the plugin whose parser is the pinned tree-sitter grammar run by
`nsyn-export` (`plugins/syntax/exporter`).  `claim` is the extension rule below, `parse` is
`nsyn-export region --grammar javascript`, `describe` is `nsyn-export describe` and `SyntaxPlugin.describe`.
The pin must equal the exporter's: `noema-syntax check-plugins` compares them.
-/
namespace SyntaxLang.JavaScript
open Noema.Layer1

def plugin : SyntaxPlugin :=
  { name := "javascript", languages := [("javascript", ["js", "mjs", "cjs", "jsx"])], pin := "tree-sitter-javascript 0.25.0",
    literals := { strings := ["string", "template_string"], content := ["string_fragment"], escapes := ["escape_sequence"], holes := ["template_substitution"] } }

end SyntaxLang.JavaScript
