import Noema.Graph.Object
import Noema.Core.Safety
/-!
# The `meta.` package: Noema programs as Noema values

Reflection.  Kernel expressions, types and semantic objects are represented as
ordinary Noema values of algebraic types declared under the reserved id prefix
`meta.`, so metaprograms written in Noema can inspect and construct programs.

Representation (see `Noema.Meta.Quote`):
* naturals (de Bruijn indices, constructor indices, arities) are kernel `int`
  literals; decoding a negative integer **fails** (`none`);
* strings are kernel `str`, booleans `bool`, `u64` payloads `u64` literals;
* lists are `meta.List 'a` (`nil` | `cons 'a (meta.List 'a)`);
* every other syntactic category is the algebraic type of the same name, with
  constructors in the order of the Lean inductive (`Ty`, `Lit`, `Prim`, `Expr`).

A metaprogram's output is data only; see `Noema.Meta.Propose`.
-/
namespace Noema
namespace Meta

def tList (a : Ty) : Ty := .adt "meta.List" [a]
def tTy : Ty := .adt "meta.Ty" []
def tLit : Ty := .adt "meta.Lit" []
def tPrim : Ty := .adt "meta.Prim" []
def tExpr : Ty := .adt "meta.Expr" []
def tCtor : Ty := .adt "meta.Ctor" []
def tObj : Ty := .adt "meta.Obj" []
def tOp : Ty := .adt "meta.Op" []

def mkCtor (n : String) (fs : List Ty := []) : CtorDecl := ⟨n, fs⟩

/-- Names of the primitive constructors, in `Prim` order. -/
def primNames : List String :=
  ["intAdd", "intSub", "intMul", "intDiv", "intMod", "intNeg", "intLt", "intLe", "intEq",
   "boolNot", "boolAnd", "boolOr", "boolEq", "strAppend", "strEq", "strLen", "strOfInt",
   "u64Add", "u64Sub", "u64Mul", "u64AddChecked", "u64SubChecked", "u64MulChecked",
   "u64Lt", "u64Eq", "u64OfInt", "u64ToInt"]

def listDecl : TypeDecl :=
  ⟨1, [mkCtor "nil", mkCtor "cons" [.tvar 0, tList (.tvar 0)]]⟩

def tyDecl : TypeDecl :=
  ⟨0, [mkCtor "int", mkCtor "bool", mkCtor "str", mkCtor "unit", mkCtor "u64",
       mkCtor "tvar" [.int], mkCtor "arrow" [tTy, tList .str, tTy],
       mkCtor "adt" [.str, tList tTy]]⟩

def litDecl : TypeDecl :=
  ⟨0, [mkCtor "int" [.int], mkCtor "bool" [.bool], mkCtor "str" [.str], mkCtor "unit",
       mkCtor "u64" [.u64]]⟩

def primDecl : TypeDecl := ⟨0, primNames.map fun n => mkCtor n⟩

def exprDecl : TypeDecl :=
  ⟨0, [mkCtor "var" [.int], mkCtor "lit" [tLit],
       mkCtor "fn" [tTy, tList .str, tTy, tExpr],
       mkCtor "app" [tExpr, tExpr], mkCtor "letE" [tExpr, tExpr],
       mkCtor "ref" [.str, tList tTy],
       mkCtor "con" [.str, tList tTy, .int, tList tExpr],
       mkCtor "case" [tExpr, tList tExpr],
       mkCtor "prim" [tPrim, tList tExpr], mkCtor "ite" [tExpr, tExpr, tExpr],
       mkCtor "perform" [.str, tExpr], mkCtor "fail" [tTy, .str]]⟩

def ctorDecl : TypeDecl := ⟨0, [mkCtor "ctor" [.str, tList tTy]]⟩

def objDecl : TypeDecl :=
  ⟨0, [mkCtor "defn" [.int, tTy, tExpr], mkCtor "type" [.int, tList tCtor],
       mkCtor "effect" [tTy, tTy]]⟩

def opDecl : TypeDecl := ⟨0, [mkCtor "put" [.str, tObj], mkCtor "remove" [.str]]⟩

/-- The declarations of the meta package. -/
def metaPackage : List (ObjId × SemObject) :=
  [("meta.Ctor", .type ctorDecl), ("meta.Expr", .type exprDecl), ("meta.Lit", .type litDecl),
   ("meta.List", .type listDecl), ("meta.Obj", .type objDecl), ("meta.Op", .type opDecl),
   ("meta.Prim", .type primDecl), ("meta.Ty", .type tyDecl)]

/-- The meta package as a snapshot (inserted in canonical order). -/
def metaSnapshot : Snapshot :=
  metaPackage.foldl (fun s e => s.insert e.1 e.2) Snapshot.empty

/-- A program contains the meta package. -/
def HasMeta (P : Program) : Prop :=
  ∀ id td, (id, SemObject.type td) ∈ metaPackage → P.type? id = some td

theorem metaSnapshot_hasMeta : HasMeta metaSnapshot.toProgram := by
  intro id td h
  simp only [metaPackage, List.mem_cons, Prod.mk.injEq, SemObject.type.injEq,
    List.not_mem_nil, or_false] at h
  rcases h with ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩ |
    ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩ <;> rfl

end Meta
end Noema
