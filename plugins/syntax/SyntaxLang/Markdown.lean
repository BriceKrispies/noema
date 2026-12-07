import Noema.Layer1.Plugin
/-!
# The Markdown (the block grammar) syntax plugin (WG-6540)

Layer 1 for Markdown (the block grammar) files: the manifest of the plugin whose parser is the pinned tree-sitter grammar run by
`nsyn-export` (`plugins/syntax/exporter`).  `claim` is the extension rule below, `parse` is
`nsyn-export region --grammar markdown`, `describe` is `nsyn-export describe` and `SyntaxPlugin.describe`.
The pin must equal the exporter's: `noema-syntax plugins --exporter` compares them.
-/
namespace SyntaxLang.Markdown
open Noema.Layer1

def plugin : SyntaxPlugin :=
  { name := "markdown", languages := [("markdown", ["md", "markdown"])], pin := "tree-sitter-md 0.3.2" }

end SyntaxLang.Markdown
