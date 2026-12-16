import Noema.Layer1.Plugin
/-!
# The XML syntax plugin (NM-26)

Layer 1 for XML files, MSBuild project and property files, .NET configuration files and XML solution files: the
manifest of the plugin whose parser is the pinned tree-sitter grammar run by `nsyn-export` (`plugins/syntax/exporter`).
`claim` is the extension rule below, `parse` is `nsyn-export region --grammar xml`, `describe` is `nsyn-export
describe` and `SyntaxPlugin.describe`. The pin must equal the exporter's: `noema-syntax plugins --exporter` compares
them.

An attribute value is a literal: its characters are the grammar's `PseudoAttValue_token*` tokens. A value holding an
entity or character reference (`&amp;`, `&#10;`) has no literal, since the escape cooker does not read XML references.
For `data_key` an element is keyed by its tag name and an attribute by `@` and its name.
-/
namespace SyntaxLang.Xml
open Noema.Layer1

def plugin : SyntaxPlugin :=
  { name := "xml",
    languages := [("xml", ["xml", "svg", "csproj", "vbproj", "fsproj", "props", "targets", "config", "slnx", "nuspec", "resx"])],
    pin := "tree-sitter-xml 0.7.0 (LANGUAGE_XML)",
    literals := { strings := ["AttValue"], content := ["PseudoAttValue_token1", "PseudoAttValue_token2"] },
    data := { members := [("element", [0, 1], ""), ("Attribute", [0], "@")], scalars := ["AttValue", "CharData"] } }

end SyntaxLang.Xml
