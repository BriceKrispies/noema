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
  { name := "csharp", languages := [("c#", ["cs"])], pin := "tree-sitter-c-sharp 0.23.5",
    -- the compiler cooks C# literals (verbatim, raw, UTF-8, char): their value is the resolver's constant; the tree
    -- forms below give only a template's text
    literals := {
      strings := ["string_literal", "verbatim_string_literal", "raw_string_literal", "character_literal",
        "interpolated_string_expression"],
      content := ["string_content"], escapes := ["escape_sequence"], holes := ["interpolation"], fromResolver := true } }

end SyntaxLang.CSharp
