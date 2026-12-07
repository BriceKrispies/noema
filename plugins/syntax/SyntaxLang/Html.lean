import Noema.Layer1.Plugin
/-!
# The HTML syntax plugin (WG-6540)

Layer 1 for HTML files: the manifest of the plugin whose parser is the pinned tree-sitter grammar run by
`nsyn-export` (`plugins/syntax/exporter`).  `claim` is the extension rule below, `parse` is
`nsyn-export region --grammar html`, `describe` is `nsyn-export describe` and `SyntaxPlugin.describe`.
The pin must equal the exporter's: `noema-syntax plugins --exporter` compares them.
-/
namespace SyntaxLang.Html
open Noema.Layer1

def plugin : SyntaxPlugin :=
  { name := "html", languages := [("html", ["html", "htm"])], pin := "tree-sitter-html 0.23.2" }

end SyntaxLang.Html
