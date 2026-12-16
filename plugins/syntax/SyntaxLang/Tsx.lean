import Noema.Layer1.Plugin
/-!
# The TSX syntax plugin (WG-6475)

Layer 1 for TSX files: the manifest of the plugin whose parser is the pinned tree-sitter grammar run by
`nsyn-export` (`plugins/syntax/exporter`).  `claim` is the extension rule below, `parse` is
`nsyn-export region --grammar tsx`, `describe` is `nsyn-export describe` and `SyntaxPlugin.describe`.
The pin must equal the exporter's: `noema-syntax check-plugins` compares them.
-/
namespace SyntaxLang.Tsx
open Noema.Layer1

def plugin : SyntaxPlugin :=
  { name := "tsx", languages := [("tsx", ["tsx"])], pin := "tree-sitter-typescript 0.23.2 (LANGUAGE_TSX)",
    literals := { strings := ["string", "template_string"], content := ["string_fragment"], escapes := ["escape_sequence"], holes := ["template_substitution"] } }

end SyntaxLang.Tsx
