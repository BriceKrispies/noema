import Noema.Layer1.Plugin
/-!
# The Rust syntax plugin (WG-6475)

Layer 1 for Rust files: the manifest of the plugin whose parser is the pinned tree-sitter grammar run by
`nsyn-export` (`plugins/syntax/exporter`).  `claim` is the extension rule below, `parse` is
`nsyn-export region --grammar rust`, `describe` is `nsyn-export describe` and `SyntaxPlugin.describe`.
The pin must equal the exporter's: `noema-syntax check-plugins` compares them.
-/
namespace SyntaxLang.Rust
open Noema.Layer1

def plugin : SyntaxPlugin :=
  { name := "rust", languages := [("rust", ["rs"])], pin := "tree-sitter-rust 0.24.2",
    literals := { strings := ["string_literal", "raw_string_literal"], content := ["string_content"], escapes := ["escape_sequence"] } }

end SyntaxLang.Rust
