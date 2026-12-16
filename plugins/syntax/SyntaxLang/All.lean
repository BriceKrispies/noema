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
import SyntaxLang.Xml
import SyntaxLang.Seed
/-!
# The registered syntax plugins (WG-6475, WG-6540)

The order is the claim order; no two plugins claim the same extension.
-/
namespace SyntaxLang
open Noema.Layer1

def plugins : List SyntaxPlugin :=
  [JavaScript.plugin, TypeScript.plugin, Tsx.plugin, CSharp.plugin, Python.plugin, Go.plugin, Rust.plugin,
   Html.plugin, Css.plugin, Json.plugin, Yaml.plugin, Toml.plugin, Markdown.plugin, Sql.plugin, Bash.plugin, Xml.plugin]

end SyntaxLang
