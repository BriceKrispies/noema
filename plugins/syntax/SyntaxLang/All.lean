import SyntaxLang.JavaScript
import SyntaxLang.TypeScript
import SyntaxLang.Tsx
import SyntaxLang.CSharp
import SyntaxLang.Python
import SyntaxLang.Go
import SyntaxLang.Rust
import SyntaxLang.Html
import SyntaxLang.Css
import SyntaxLang.Json
import SyntaxLang.Yaml
import SyntaxLang.Toml
import SyntaxLang.Markdown
import SyntaxLang.Sql
import SyntaxLang.Bash
import SyntaxLang.Seed
/-!
# The registered syntax plugins (WG-6475, WG-6540)

The order is the claim order; no two plugins claim the same extension.
-/
namespace SyntaxLang
open Noema.Layer1

def plugins : List SyntaxPlugin :=
  [JavaScript.plugin, TypeScript.plugin, Tsx.plugin, CSharp.plugin, Python.plugin, Go.plugin, Rust.plugin,
   Html.plugin, Css.plugin, Json.plugin, Yaml.plugin, Toml.plugin, Markdown.plugin, Sql.plugin, Bash.plugin,
   {name := "c", languages := [("c", ["c", "h", "inc"])], pin := "tree-sitter-c 0.24.2"},
   {name := "xml", languages := [("xml", ["xml", "svg", "csproj", "fsproj", "vbproj", "props", "targets", "config"])],
    pin := "tree-sitter-xml 0.7.0 (LANGUAGE_XML)"},
   {name := "powershell", languages := [("powershell", ["ps1", "psm1"])], pin := "tree-sitter-powershell 0.26.6"},
   {name := "java", languages := [("java", ["java"])], pin := "tree-sitter-java 0.23.5"},
   {name := "command-lines", languages := [("command-lines", ["script","batch","trace","transcript"])], pin := "command-lines 1"},
   {name := "operator-terms", languages := [("operator-terms", ["noema"])], pin := "operator-terms 1"},
   -- Region grammars have no file extensions. A fence's language selects the
   -- reader, while standalone files retain their normal plugin and evidence.
   {name := "gfm-table", languages := [("gfm-table", [])], pin := "pulldown-cmark 0.12.2 + pipe cells 1"},
   {name := "utf8-lines", languages := [("utf8-lines", [])], pin := "utf8-lines 1"}]

end SyntaxLang
