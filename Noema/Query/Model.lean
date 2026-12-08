import Noema.Layer2.Contract
/-!
# Cross-language facts: what a query reads (WG-6596)

A query across languages needs more than the layer-2 constructs: it needs the relations between them (a call, a
read of a table, a use of a settings key, an HTTP request and the handler that answers it) with the place in the
source where each one happens.  Those relations are objects of their own, written once by a link step and read by
every query, so a query never reads a foreign tool's output, only the store.

```
q.Fact = Edge (rel src dst how site file : str) (sl sc el ec : int)          -- q.fact:<rel>:<src>=><dst>@<file>:<span>
       | Unknown (rel src hint reason site file : str) (sl sc el ec : int)   -- q.unknown:<rel>:<src>?<hint>@<file>:<span>
```

* **Names.**  A *construct name* is `<dialect>:<key>`, the id suffix of the construct's `l2.link` object
  (`Noema.Layer2.linkId`), so every source and target of a relation that is a function, type or method is a layer-2
  construct and can be looked up.  Any other thing a relation names is an *entity* with a namespace of its own:
  `sql.table:T`, `sql.column:T.C`, `setting:K`, `http:METHOD /path/{}`, `ffi:SYMBOL`, `effect:KIND:DETAIL`.  The namespaces
  are conventions of the link steps; the engine only compares names.
* **Relations** (`rel`): `calls` (a construct calls a construct), `reads` and `writes` (a construct touches an entity),
  `defines` (a construct, or a file's statement, defines an entity), `provides` and `consumes` (a construct answers or
  uses an endpoint: an HTTP route, a C ABI symbol), `effect` (a construct has an effect of a kind).
* **`how`** names the evidence: the rule or oracle that produced the edge (`rustc-mir`, `sqlite-explain`, ...).
* **Unknown** is a relation that could not be resolved, with the reason: the source construct, a `hint` of what it could
  reach (`;`-separated entity names or `prefix*`; empty means it could reach anything of its own dialect) and the site.
  A query reports the unknowns that can reach what it asks about; it never drops them.
* The **site** is the layer-1 object (`syn.file:` or `syn.item:` id), the file's path in the repository and the span in
  lines and columns from 1.

Everything here is pure.
-/
namespace Noema.Query
open Noema Noema.Layer1

def tFact : TypeId := "q.Fact"

/-- The type declaration, with its object id (a type's object id is its type id). -/
def typeObjects : List (ObjId × SemObject) :=
  [(tFact, .type ⟨0, [⟨"Edge", [.str, .str, .str, .str, .str, .str, .int, .int, .int, .int]⟩,
                      ⟨"Unknown", [.str, .str, .str, .str, .str, .str, .int, .int, .int, .int]⟩]⟩)]

/-- Where a fact happens. -/
structure Site where
  site : String
  file : String
  sl : Nat
  sc : Nat
  el : Nat
  ec : Nat
  deriving Repr, Inhabited, BEq

inductive Fact where
  | edge (rel src dst how : String) (at_ : Site)
  | unknown (rel src hint reason : String) (at_ : Site)
  deriving Repr, Inhabited, BEq

def Fact.rel : Fact → String
  | .edge r .. => r
  | .unknown r .. => r

def Fact.src : Fact → String
  | .edge _ s .. => s
  | .unknown _ s .. => s

def Fact.site : Fact → Site
  | .edge _ _ _ _ a => a
  | .unknown _ _ _ _ a => a

def Site.pos (a : Site) : String := a.file ++ ":" ++ toString a.sl ++ ":" ++ toString a.sc

def Site.span (a : Site) : String :=
  toString a.sl ++ ":" ++ toString a.sc ++ ":" ++ toString a.el ++ ":" ++ toString a.ec

def Fact.toD : Fact → DataVal
  | .edge rel src dst how a =>
    .con tFact 0 [strD rel, strD src, strD dst, strD how, strD a.site, strD a.file, natD a.sl, natD a.sc, natD a.el, natD a.ec]
  | .unknown rel src hint reason a =>
    .con tFact 1 [strD rel, strD src, strD hint, strD reason, strD a.site, strD a.file, natD a.sl, natD a.sc, natD a.el, natD a.ec]

def Fact.ofD : DataVal → Option Fact
  | .con t k [r, s, d, h, si, f, sl, sc, el, ec] =>
    if t != tFact then none else do
      let a : Site := ⟨← strOf? si, ← strOf? f, ← natOf? sl, ← natOf? sc, ← natOf? el, ← natOf? ec⟩
      match k with
      | 0 => some (.edge (← strOf? r) (← strOf? s) (← strOf? d) (← strOf? h) a)
      | 1 => some (.unknown (← strOf? r) (← strOf? s) (← strOf? d) (← strOf? h) a)
      | _ => none
  | _ => none

/-- The object id of a fact: its relation, ends and place, so writing the same fact twice is one object. -/
def Fact.id : Fact → ObjId
  | .edge rel src dst _ a => "q.fact:" ++ rel ++ ":" ++ src ++ "=>" ++ dst ++ "@" ++ a.file ++ ":" ++ a.span
  | .unknown rel src hint _ a => "q.unknown:" ++ rel ++ ":" ++ src ++ "?" ++ hint ++ "@" ++ a.file ++ ":" ++ a.span

def Fact.object (f : Fact) : ObjId × SemObject := (f.id, .value ⟨.adt tFact [], f.toD⟩)

/-- Whether an object id names a fact. -/
def isFactId (id : ObjId) : Bool := id.startsWith "q.fact:" || id.startsWith "q.unknown:"

end Noema.Query
