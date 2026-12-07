import Noema.Layer1.Plugin
/-!
# The YAML syntax plugin (WG-6540)

Layer 1 for YAML files: the manifest of the plugin whose parser is the pinned tree-sitter grammar run by
`nsyn-export` (`plugins/syntax/exporter`).  `claim` is the extension rule below, `parse` is
`nsyn-export region --grammar yaml`, `describe` is `nsyn-export describe` and `SyntaxPlugin.describe`.
The pin must equal the exporter's: `noema-syntax plugins --exporter` compares them.
-/
namespace SyntaxLang.Yaml
open Noema.Layer1

def plugin : SyntaxPlugin :=
  { name := "yaml", languages := [("yaml", ["yaml", "yml"])], pin := "tree-sitter-yaml 0.7.1" }

end SyntaxLang.Yaml
