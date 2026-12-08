import Noema.Layer2.Contract
/-!
# Python as a layer-2 dialect (WG-6476, WG-6551)

The dialect `python-ast` of `Noema.Layer2` (`docs/plugins.md`, "The layer-2 dialect contract"): CPython 3.10's `ast` and code
objects.  Its **constructs** are the code objects the interpreter compiles, one value object each, all of the type
`py.Construct`, the constructor naming the kind:

| kind | constructor | what CPython compiles |
|---|---|---|
| `module` | `Module` | the module body (`<module>`) |
| `function` | `Function` | a `def` or `async def` |
| `class` | `Class` | a class body |
| `lambda` | `Lambda` | a lambda |
| `comprehension` | `Comprehension` | a list, set or dictionary comprehension, a generator expression |

`py.Construct = Module | Function | Class | Lambda | Comprehension (path : str) (qual : str) (line : int)`: the module path
as the codebase names it (`tools/seed.py`), the qualified name (`fee_quote`, `Api.get`, `main.<locals>.<listcomp>`;
`<module>` for the module) and the line of the defining node.  The **key** is `<path>:<qual>`, with `#n` (n from 1, source
order) when a file holds several constructs of one qualified name: a name the language gives, never a table index; the `#n`
is an ordinal among equal names, because Python gives two lambdas on one line the same qualified name.

Object ids: `py.construct:<key>`; `l2.link:python-ast:<key>` (written at ingest) and `l2.up:python-ast:<key>` (written by
the translation).  The `ast` nodes inside a construct are not objects of their own: they are the construct's tree
(`PythonPlugin.Ast`), linked to layer-1 nodes by `PythonPlugin.Link` as a report.

Translation rules the dialect may cite: `python-ast.function` (a top-level `def` translated or refused with its construct
names), `python-ast.module` (the statements outside functions), `python-ast.construct` (a class, lambda or comprehension,
and a function nested in another construct: no rule covers them yet).
-/
namespace PythonPlugin.L2
open Noema Noema.Layer1 Noema.Layer2

def tConstruct : TypeId := "py.Construct"

/-- The type declaration, with its object id (a type's object id is its type id). -/
def typeObjects : List (ObjId × SemObject) :=
  [(tConstruct, .type ⟨0, ["Module", "Function", "Class", "Lambda", "Comprehension"].map fun n => ⟨n, [.str, .str, .int]⟩⟩)]

def kindNames : List String := ["module", "function", "class", "lambda", "comprehension"]

/-- The dialect declaration. -/
def dialect : Dialect :=
  { name := "python-ast"
    grammar := "python"
    kinds := kindNames.zipIdx.map fun (n, i) =>
      { name := n, typeId := tConstruct, idPrefix := "py.construct:", ctor := some i }
    rules := ["python-ast.function", "python-ast.module", "python-ast.construct"]
    keys := "the module path and the qualified name CPython gives the code object, `<path>:<qual>`, with `#n` among equal names in one file" }

/-- The kind name of an `ast` class that CPython compiles into a code object (`module` for the root). -/
def kindOfClass : String → String
  | "module" => "module"
  | "FunctionDef" | "AsyncFunctionDef" => "function"
  | "ClassDef" => "class"
  | "Lambda" => "lambda"
  | _ => "comprehension"

def ctorOfKind (k : String) : Nat := (kindNames.findIdx? (· == k)).getD 0

def constructId (key : String) : ObjId := "py.construct:" ++ key

/-- The construct's value: its path, qualified name and the line of its defining node. -/
def constructD (kind : String) (path qual : String) (line : Nat) : DataVal :=
  .con tConstruct (ctorOfKind kind) [strD path, strD qual, natD line]

end PythonPlugin.L2
