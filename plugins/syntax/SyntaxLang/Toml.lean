import Noema.Layer1.Plugin
/-!
# The TOML syntax plugin (WG-6540)

Layer 1 for TOML files: the manifest of the plugin whose parser is the pinned tree-sitter grammar run by
`nsyn-export` (`plugins/syntax/exporter`).  `claim` is the extension rule below, `parse` is
`nsyn-export region --grammar toml`, `describe` is `nsyn-export describe` and `SyntaxPlugin.describe`.
The pin must equal the exporter's: `noema-syntax plugins --exporter` compares them.
-/
namespace SyntaxLang.Toml
open Noema.Layer1

def plugin : SyntaxPlugin :=
  { name := "toml", languages := [("toml", ["toml","scene"])], pin := "tree-sitter-toml-ng 0.7.0" }

end SyntaxLang.Toml
