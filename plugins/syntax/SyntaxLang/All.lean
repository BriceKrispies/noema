import SyntaxLang.JavaScript
import SyntaxLang.TypeScript
import SyntaxLang.Tsx
import SyntaxLang.CSharp
import SyntaxLang.Python
import SyntaxLang.Go
import SyntaxLang.Rust
/-!
# The registered syntax plugins (WG-6475)

The order is the claim order; no two plugins claim the same extension.
-/
namespace SyntaxLang
open Noema.Layer1

def plugins : List SyntaxPlugin :=
  [JavaScript.plugin, TypeScript.plugin, Tsx.plugin, CSharp.plugin, Python.plugin, Go.plugin, Rust.plugin]

end SyntaxLang
