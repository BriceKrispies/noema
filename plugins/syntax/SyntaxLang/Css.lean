import Noema.Layer1.Plugin
/-!
# The CSS syntax plugin (WG-6540)

Layer 1 for CSS files: the manifest of the plugin whose parser is the pinned tree-sitter grammar run by
`nsyn-export` (`plugins/syntax/exporter`).  `claim` is the extension rule below, `parse` is
`nsyn-export region --grammar css`, `describe` is `nsyn-export describe` and `SyntaxPlugin.describe`.
The pin must equal the exporter's: `noema-syntax plugins --exporter` compares them.
-/
namespace SyntaxLang.Css
open Noema.Layer1

def plugin : SyntaxPlugin :=
  { name := "css", languages := [("css", ["css"])], pin := "tree-sitter-css 0.25.0" }

end SyntaxLang.Css
