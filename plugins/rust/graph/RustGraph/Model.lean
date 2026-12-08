import RustMir.Store
import RustGraph.Walk
/-!
# The Rust graph's objects (WG-6446)

Every object is a value object of a type declared here (`typeObjects`, ids `rust.g.<Type>`); the generic list,
option and pair types are the MIR model's (`rust.mir.List`, `.Option`, `.Pair`), and the item records keep the
model's own types (`rust.mir.Body`, `.AdtDef`, `.ImplDef`, `.TraitDef`) with the indices of the item's own tables.

## Object ids (the key scheme)

```
rust.g.item:<unique path>      the item of that def path: a body, ADT, impl, trait or type alias, or a Stub
rust.g.loc:<unique path>       where the item sits in the source (absolute span) and the syntax item it comes from
rust.g.in:<unique path>        the edges that point at that def (callers, type users, impls, ...): derived index
rust.g.crate:<crate>           the crate's header and its members in the order of the NMRX blob
```

The unique path is rustc's own def path with its disambiguators, prefixed by the crate (`nyn_source::paths::{impl#3}::display`),
never a table index.  An item's content is its own record: its callees, types and defs are named by their unique
paths inside it, never by position and never by content, so a change to one function changes that function's item
and nothing it calls or is called by.
-/
namespace RustGraph
open Noema RustMir

abbrev NTy' := Noema.Ty

def G (n : String) : TypeId := "rust.g." ++ n
def gT (n : String) : NTy' := .adt (G n) []
def strT : NTy' := .str

def tGSpan := G "Span"
def tTabs := G "Tabs"
def tInfo := G "Info"
def tItem := G "Item"
def tEdges := G "Edges"
def tCall := G "CallEdge"
def tFieldE := G "FieldEdge"
def tCtorE := G "CtorEdge"
def tImplItemE := G "ImplItemEdge"
def tLoc := G "Loc"
def tIn := G "In"
def tCrate := G "Crate"

def itemId (key : String) : ObjId := "rust.g.item:" ++ key
def locId (key : String) : ObjId := "rust.g.loc:" ++ key
def inId (key : String) : ObjId := "rust.g.in:" ++ key
def crateId (name : String) : ObjId := "rust.g.crate:" ++ name
def calleeId (key : String) : ObjId := "rust.g.callee:" ++ key

def gcon (t : String) (k : Nat) (args : List DataVal) : DataVal := .con (G t) k args
def intD (i : Int) : DataVal := .lit (.int i)
def strD (s : String) : DataVal := .lit (.str s)
def bytesD (b : ByteArray) : DataVal := .lit (.bytes b)

/-- The generic `rust.mir` shapes at this module's types. -/
def lstT (t : NTy') : NTy' := .adt tList [t]
def optT (t : NTy') : NTy' := .adt tOpt [t]
def pairT (a b : NTy') : NTy' := .adt tPair [a, b]

def gdecl (n : String) (ctors : List (String × List NTy')) : ObjId × SemObject :=
  (G n, .type ⟨0, ctors.map fun (c, fs) => ⟨c, fs⟩⟩)

/-- The type declarations of the graph (the MIR model's own types are `RustMir.typeObjects`). -/
def typeObjects : List (ObjId × SemObject) :=
  [gdecl "Span" [("Span", [.int, .int, .int, .int, .int])],
   gdecl "Tabs"
     [("Tabs", [lstT .bytes, lstT (gT "Span"), lstT strT, lstT (.adt (T "Ty") []), lstT (.adt (T "Const") []),
        lstT (.adt (T "Alloc") [])])],
   gdecl "Info" [("Info", [.int, .int, .bytes, .bytes, .bool])],
   gdecl "CallEdge" [("Call", [strT, .int, .int, .int])],
   gdecl "FieldEdge" [("Field", [strT, .int, .int, .int])],
   gdecl "CtorEdge" [("Ctor", [strT, .int, .int])],
   gdecl "ImplItemEdge" [("ImplItem", [strT, optT strT])],
   gdecl "Edges"
     [("Edges", [lstT (gT "CallEdge"), lstT strT, lstT strT, lstT (gT "FieldEdge"), lstT (gT "CtorEdge"),
        lstT strT, lstT strT, lstT (gT "ImplItemEdge"), lstT strT])],
   gdecl "Item"
     [("Fn", [gT "Info", gT "Tabs", .adt (T "Body") [], gT "Edges"]),
      ("Adt", [gT "Info", gT "Tabs", .adt (T "AdtDef") [], gT "Edges"]),
      ("Impl", [gT "Info", gT "Tabs", .adt (T "ImplDef") [], gT "Edges"]),
      ("Trait", [gT "Info", gT "Tabs", .adt (T "TraitDef") [], gT "Edges"]),
      ("Alias", [gT "Info", gT "Tabs", pairT .int .int, gT "Edges"]),
      ("Stub", [gT "Info"]),
      ("Promoted", [gT "Info", gT "Tabs", .adt (T "PromotedBody") [], gT "Edges"]),
      ("Callee", [gT "Info", gT "Tabs", .adt (T "CalleeDef") [], gT "Edges"]),
      ("Instance", [gT "Info", gT "Tabs", .adt (T "InstanceBody") [], gT "Edges"]),
      ("AdtProj", [gT "Info", gT "Tabs", .adt (T "AdtProj") [], gT "Edges"])],
   gdecl "Loc" [("Loc", [.bytes, .int, .int, .int, .int, optT strT, .int])],
   gdecl "In"
     [("In", [lstT (gT "CallEdge"), lstT strT, lstT strT, lstT (gT "FieldEdge"), lstT (gT "CtorEdge"),
        lstT strT, lstT strT, lstT strT])],
   gdecl "Crate"
     [("Crate", [.bytes, .bytes, .bytes, .bool, lstT strT, lstT strT, lstT strT, lstT strT, lstT strT,
        lstT strT, lstT strT, lstT strT, lstT strT, lstT strT, lstT (gT "View")])],
   gdecl "View" [("View", [strT, .bytes, .bool])]]

/-- Everything a commit needs declared before the first graph object. -/
def allTypeObjects : List (ObjId × SemObject) := RustMir.typeObjects ++ typeObjects

/-! ## Reading values -/

def intOf : DataVal → Option Int
  | .lit (.int i) => some i
  | _ => none

def strOf : DataVal → Option String
  | .lit (.str s) => some s
  | _ => none

def listOf {α : Type} (f : DataVal → Option α) (d : DataVal) : Option (List α) := RustMir.lstOf f d

def lstS (xs : List String) : DataVal := lstD (xs.map strD)

/-! ## What a def is -/

/-- A def's kind, class (0 is stored as 1: a def is local only in its own crate), crate, readable path, and whether it
is declared in an `extern` block. -/
structure Info where
  kind : Nat
  cls : Nat
  crate : ByteArray
  display : ByteArray
  foreign : Bool

def Info.toD (i : Info) : DataVal :=
  gcon "Info" 0 [nD i.kind, nD i.cls, bytesD i.crate, bytesD i.display, bD i.foreign]

def Info.ofD : DataVal → Option Info
  | .con _ 0 [k, c, cr, d, f] => do some ⟨← nOf k, ← nOf c, ← bytesOf cr, ← bytesOf d, ← bOf f⟩
  | _ => none

/-- A def kind that names a type (struct, union, enum, trait, alias, foreign type, trait alias, associated type,
opaque type). -/
def isTypeKind (k : Nat) : Bool := k == 1 || k == 2 || k == 3 || k == 5 || k == 6 || k == 7 || k == 8 || k == 9 || k == 25

end RustGraph
