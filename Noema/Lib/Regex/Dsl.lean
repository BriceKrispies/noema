import Noema.Core.Syntax
/-!
# A builder for kernel expressions over named binders (WG-6621)

Library definitions are kernel expressions whose variables are de Bruijn indices. They are written against this builder:
an expression is a function of the number of binders in scope, and a variable is the level at which it was bound.
`B.run` closes an expression at depth 0.

The builder is language-neutral and produces only `Noema.Expr`: it is the same shape as the builder of the TypeScript
plugin, kept here because the shared regular-expression matcher (`Noema.Regex`) may not import a plugin.
-/
namespace Noema.Regex.Dsl

open Noema

/-- An expression under construction: given the number of binders in scope, the kernel expression. -/
abbrev B := Nat → Expr

def B.run (b : B) : Expr := b 0

/-- The variable bound at level `lvl`. -/
def vB (lvl : Nat) : B := fun d => .var (d - 1 - lvl)

def litB (l : Lit) : B := fun _ => .lit l
def intB (i : Int) : B := litB (.int i)
def boolB (b : Bool) : B := litB (.bool b)

def appB (f a : B) : B := fun d => .app (f d) (a d)

/-- Applies `f` to every argument in turn. -/
def appsB (f : B) (args : List B) : B := args.foldl appB f

def refB (d : DefId) : B := fun _ => .ref d []
/-- A call of a library definition with its curried arguments. -/
def callB (d : DefId) (args : List B) : B := appsB (refB d) args

def iteB (c t e : B) : B := fun d => .ite (c d) (t d) (e d)
def primB (p : Prim) (args : List B) : B := fun d => .prim p (args.map (· d))
def failB (ty : Ty) (msg : String) : B := fun _ => .fail ty msg
def conB (t : TypeId) (k : Nat) (args : List B) : B := fun d => .con t [] k (args.map (· d))

/-- `let x = value in body x`. -/
def letB (value : B) (body : B → B) : B := fun d => .letE (value d) (body (vB d) (d + 1))

/-- A function of one argument; `body` receives the argument. The kernel's `fn` binds the argument at index 0 and the
closure itself at index 1 (`Noema.Machine`), so the argument is the binder one level out from the body's own scope. -/
def fnB (dom cod : Ty) (body : B → B) : B := fun d => .fn dom [] cod (body (vB (d + 1)) (d + 2))

/-- A curried function of the given argument types; `body` receives the arguments in order. -/
def fnsAux (tys : List Ty) (cod : Ty) (acc : List B) (body : List B → B) : B :=
  match tys with
  | [] => body acc.reverse
  | t :: ts => fnB t (arrowN ts cod) fun x => fnsAux ts cod (x :: acc) body
where
  arrowN : List Ty → Ty → Ty
    | [], c => c
    | t :: ts, c => .arrow t [] (arrowN ts c)

/-- The curried function of the given argument types, as a `Expr` closed at depth 0. -/
def fnsB (tys : List Ty) (cod : Ty) (body : List B → B) : Expr := (fnsAux tys cod [] body).run

/-- A curried function of two arguments as a value (a closure), for continuations. -/
def lam2 (d1 d2 cod : Ty) (body : B → B → B) : B :=
  fnB d1 (.arrow d2 [] cod) fun x => fnB d2 cod fun y => body x y

/-- `case scrut` whose alternatives bind their fields: `alts` gives, for each constructor in order, its number of
fields and its body over those fields. -/
def caseB (scrut : B) (alts : List (Nat × (List B → B))) : B := fun d =>
  .case (scrut d) (alts.map fun (p : Nat × (List B → B)) =>
    p.2 ((List.range p.1).map fun i => vB (d + i)) (d + p.1))

/-! ### Operators -/

def andB (x y : B) : B := iteB x y (boolB false)
def orB (x y : B) : B := iteB x (boolB true) y
def notB (x : B) : B := primB .boolNot [x]
def xorB (x y : B) : B := iteB x (notB y) y
def eqB (x y : B) : B := primB .intEq [x, y]
def ltB (x y : B) : B := primB .intLt [x, y]
def leB (x y : B) : B := primB .intLe [x, y]
def addB (x y : B) : B := primB .intAdd [x, y]
def subB (x y : B) : B := primB .intSub [x, y]
def mulB (x y : B) : B := primB .intMul [x, y]
def divB (x y : B) : B := primB .intDiv [x, y]

/-- The code unit at index `i` of a UTF-16LE byte string, as an `int`. -/
def unitAt (s i : B) : B := primB (.iToInt .u16) [primB (.bytesGet (.int .u16)) [s, mulB i (intB 2)]]
/-- The length of a UTF-16LE byte string in code units. -/
def unitLen (s : B) : B := divB (primB .bytesLen [s]) (intB 2)
/-- The substring of `n` code units from unit `from`. -/
def unitSub (s from_ n : B) : B := primB .bytesSlice [s, mulB from_ (intB 2), mulB n (intB 2)]
def bytesCat (x y : B) : B := primB .bytesConcat [x, y]
def emptyBytesB : B := litB (.bytes ByteArray.empty)

def arrLenB (t : Ty) (a : B) : B := primB (.arrLen t) [a]
def arrGetB (t : Ty) (a i : B) : B := primB (.arrGet t) [a, i]
def arrEmptyB (t : Ty) : B := primB (.arrEmpty t) []
def arrPushB (t : Ty) (a x : B) : B := primB (.arrPush t) [a, x]

end Noema.Regex.Dsl
