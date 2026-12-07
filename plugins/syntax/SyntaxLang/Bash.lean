import Noema.Layer1.Plugin
/-!
# The shell (bash) syntax plugin (WG-6540)

Layer 1 for shell (bash) files: the manifest of the plugin whose parser is the pinned tree-sitter grammar run by
`nsyn-export` (`plugins/syntax/exporter`).  `claim` is the extension rule below, `parse` is
`nsyn-export region --grammar bash`, `describe` is `nsyn-export describe` and `SyntaxPlugin.describe`.
The pin must equal the exporter's: `noema-syntax plugins --exporter` compares them.
-/
namespace SyntaxLang.Bash
open Noema.Layer1

def plugin : SyntaxPlugin :=
  { name := "bash", languages := [("shell", ["sh", "bash"])], pin := "tree-sitter-bash 0.25.1" }

end SyntaxLang.Bash
