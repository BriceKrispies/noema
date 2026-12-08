import Noema.Layer2.Contract
/-!
# The TypeScript and JavaScript checked dialect, layer 2 (WG-6541)

The checked program of a tsconfig (TypeScript, and JavaScript under `checkJs`) is one dialect of the layer-2 contract
(`docs/plugins.md`). Its constructs are the functions and the classes of the checked program; each is one object,
`ts.fn:<key>` or `ts.class:<key>`, with the key `<file>:<symbol path>` (the file's path within the project and the
symbol's name path, never a table index).

No `l2.link` or `l2.up` objects are written yet: linking to the layer-1 syntax items needs the store ingest, and the
layer-3 translation rules wait on the JavaScript semantics (WG-6549). The rules list is therefore empty; the census
(`TypeScriptPlugin.Census`) names every construct that is not translated.
-/
namespace TypeScriptPlugin.L2

open Noema.Layer2

/-- The dialect declaration. Its grammar is the layer-1 TypeScript grammar; `.tsx` files and JavaScript files are
ingested under their own grammars, and their constructs use this dialect as well. -/
def dialect : Dialect :=
  { name := "ts-checked"
    grammar := "typescript"
    kinds :=
      [ { name := "fn", typeId := "ts.Fn", idPrefix := "ts.fn:" },
        { name := "class", typeId := "ts.Class", idPrefix := "ts.class:" } ]
    rules := ["ts-checked.function", "ts-checked.class"]
    keys := "the file path within the project and the symbol's name path, as <file>:<symbol path>" }

end TypeScriptPlugin.L2
