import Noema.Lang.Kernel
/-!
# The Noema language, Tier 0: a snapshot as clauses (WG-6693)

The canonical text of a set of layer-3 objects is one clause per object, in object-id order, one line each:

```
object(eid.palette.len, defn(defDecl(0, arrow(adt(eid.Palette, []), [], int), fn(...)))).
object(eid.type.Rgba8, type(typeDecl(0, [ctorDecl("Rgba8", [u8, u8, u8, u8])]))).
object('eid.spec.REQ-ASE-400', note('eid.spec.REQ-ASE-400', "...")).
```

`object(Id, T)` is the clause family of `.nmseed` (`docs/design/native-seed.md`) extended to layer 3: `T` is
the canonical term of the `SemObject`, derived from the Lean inductives (`Noema.Lang.Derive`), so every
kind, present and future, has exactly one writing.  Reading builds the `SemObject` values themselves (no
parallel syntax tree), so equal terms are equal objects and equal content ids.

* `parseObjects` is total: a text is a list of objects or one positioned refusal, and nothing is
  produced on a refusal (the caller commits only a success).
* `fmtText` is the normal form: parse, order by object id, print.  Layout (white space, line breaks) and
  clause order are normalised; the objects are not touched.  A text that is the output of `printObjects`
  is a fixed point of `fmtText` (checked by `noema-lang roundtrip`).
-/
namespace Noema.Lang

def objectTerm (id : ObjId) (o : SemObject) : Term := mkApp "object" [encId id, toTerm o]

/-- The canonical text of a list of objects, in the given order (a snapshot's own order is by id). -/
def printObjects (entries : List (ObjId × SemObject)) : String :=
  entries.foldl (init := "") fun acc (id, o) => Term.clauseInto (objectTerm id o) acc

def printSnapshot (s : Snapshot) : String := printObjects s.entries

def decodeObject (t : Term) : Except Err (ObjId × SemObject) :=
  match t with
  | .app _ "object" [i, o] => do return (← decId i, ← ofTerm o)
  | .app _ "object" args => t.fail s!"object takes 2 arguments (an id and a term), found {args.length}"
  | _ => t.fail s!"expected an object(Id, Term) clause, found {t.describe}"

/-- Read a text.  Refused, with the position of the first problem, when a clause is malformed or ill-kinded
(a constructor of the wrong arity or with a field of the wrong shape, a number out of range) or when an id
is written twice. -/
def parseObjects (text : String) : Except Err (Array (ObjId × SemObject)) := do
  let clauses ← parseClauses text
  let mut out : Array (ObjId × SemObject) := Array.mkEmpty clauses.size
  let mut seen : Std.HashSet ObjId := {}
  for c in clauses do
    let (id, o) ← decodeObject c
    if seen.contains id then
      throw ⟨c.pos, s!"object '{id}' is written twice"⟩
    seen := seen.insert id
    out := out.push (id, o)
  return out

/-- The normal form of a text: its objects, in id order, as canonical text. -/
def fmtText (text : String) : Except Err String := do
  let objs ← parseObjects text
  return printSnapshot (Snapshot.ofList objs.toList)

end Noema.Lang
