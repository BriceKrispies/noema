import NynSyntax.Parse
import Std.Data.HashMap
/-!
# Keys of syntax items (WG-6469)

An item's key is its module path and its name, never a position: `<module>#<name>`.  The name is the declared
name for a declaration (`objects_build`), `import <path>` for an import, `module` for the module header,
`impl <Interface> for <Type>` for an impl, and so on (`classify` in `Parse.lean`).  A name that repeats in one
module gets `#2`, `#3`, ... in file order, so moving an item up or down its file, or editing another item, keeps
its key.  A file with no `module` item (a `build.nyn`) is its own module: `file:<path>`.
-/
namespace NynSyntax

def moduleOf (path : String) (p : Parsed) : String := if p.module == "" then "file:" ++ path else p.module

/-- The display name of an item: what the key's name part is. -/
def itemName (it : ItemSlice) : String :=
  match it.kind with
  | "module" => "module"
  | "import" => "import " ++ it.name
  | "other" => "other"
  | _ => it.name

/-- The keys of a file's items, in order.  Repeats within the file are numbered; `taken` holds the keys already
used by other files of the same module (a module may span files). -/
def itemKeys (mod : String) (items : Array ItemSlice) (taken : Std.HashMap String Nat) :
    Array String × Std.HashMap String Nat := Id.run do
  let mut seen := taken
  let mut keys : Array String := #[]
  for it in items do
    let base := mod ++ "#" ++ itemName it
    let n := (seen.getD base 0) + 1
    seen := seen.insert base n
    keys := keys.push (if n == 1 then base else base ++ "#" ++ toString n)
  return (keys, seen)

end NynSyntax
