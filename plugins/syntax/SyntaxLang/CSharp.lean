import Noema.Layer1.Plugin
/-!
# The C# syntax plugin (WG-6475)

Layer 1 for C# files: the manifest of the plugin whose parser is the pinned tree-sitter grammar run by
`nsyn-export` (`plugins/syntax/exporter`).  `claim` is the extension rule below, `parse` is
`nsyn-export region --grammar csharp`, `describe` is `nsyn-export describe` and `SyntaxPlugin.describe`.
The pin must equal the exporter's: `noema-syntax check-plugins` compares them.
-/
namespace SyntaxLang.CSharp
open Noema.Layer1

def plugin : SyntaxPlugin :=
  { name := "csharp", languages := [("c#", ["cs"])], pin := "tree-sitter-c-sharp 0.23.5" }

end SyntaxLang.CSharp
