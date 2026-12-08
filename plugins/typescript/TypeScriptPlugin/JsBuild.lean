import Noema.Core.Syntax
import Noema.Core.Num
/-!
# A builder for kernel expressions with named variables (WG-6576)

The library definitions (`TypeScriptPlugin.JsLib`) are kernel expressions, whose variables are de Bruijn indices. Writing
them by index is error-prone, so they are written against this builder: an expression is a function of the number of
binders in scope, and a variable is the level at which it was bound. `B.run` closes an expression at depth 0.

The builder only produces `Noema.Expr`: nothing here is a kernel construct.
-/
namespace TypeScriptPlugin.JsBuild

open Noema

/-- An expression under construction: given the number of binders in scope, the kernel expression. -/
abbrev B := Nat → Expr

def B.run (b : B) : Expr := b 0

/-- The variable bound at level `lvl` (its index is the distance from the use). -/
def vB (lvl : Nat) : B := fun d => .var (d - 1 - lvl)

def litB (l : Lit) : B := fun _ => .lit l
def exB (e : Expr) : B := fun _ => e

def appB (f a : B) : B := fun d => .app (f d) (a d)
def app2B (f a b : B) : B := appB (appB f a) b
def app3B (f a b c : B) : B := appB (app2B f a b) c
def app4B (f a b c e : B) : B := appB (app3B f a b c) e
def refB (d : DefId) : B := fun _ => .ref d []
def call1 (d : DefId) (a : B) : B := appB (refB d) a
def call2 (d : DefId) (a b : B) : B := app2B (refB d) a b
def call3 (d : DefId) (a b c : B) : B := app3B (refB d) a b c
def call4 (d : DefId) (a b c e : B) : B := app4B (refB d) a b c e

def iteB (c t e : B) : B := fun d => .ite (c d) (t d) (e d)
def primB (p : Prim) (args : List B) : B := fun d => .prim p (args.map (· d))
def failB (ty : Ty) (msg : String) : B := fun _ => .fail ty msg
def conB (t : TypeId) (k : Nat) (args : List B) : B := fun d => .con t [] k (args.map (· d))

/-- `let x = value in body x`. -/
def letB (value : B) (body : B → B) : B := fun d => .letE (value d) (body (vB d) (d + 1))

/-- A function of one argument (`arg`) that may call itself (`self`). -/
def fnB (dom : Ty) (eff : List EffId) (cod : Ty) (body : B → B → B) : B := fun d =>
  .fn dom eff cod (body (vB (d + 1)) (vB d) (d + 2))

/-- `case scrut` with alternatives that bind their fields, in field order. `alts` gives, for each alternative, its number
of fields and its body over those fields. -/
def caseB (scrut : B) (alts : List (Nat × (List B → B))) : B := fun d =>
  .case (scrut d) (alts.map fun (p : Nat × (List B → B)) =>
    let n := p.1
    p.2 ((List.range n).map fun i => vB (d + i)) (d + n))

/-! ### Types -/

def arrowN : List Ty → Ty → Ty
  | [], cod => cod
  | t :: ts, cod => .arrow t [] (arrowN ts cod)

/-- A curried library function of one to four arguments, defined by its body over the arguments. The result is the
`DefDecl` whose body is the nested `fn`s. -/
def def1 (a : Ty) (cod : Ty) (body : B → B) : DefDecl :=
  { params := 0, ty := .arrow a [] cod, body := (fnB a [] cod fun x _ => body x).run }

def def2 (a b : Ty) (cod : Ty) (body : B → B → B) : DefDecl :=
  { params := 0, ty := arrowN [a, b] cod
    body := (fnB a [] (.arrow b [] cod) fun x _ => fnB b [] cod fun y _ => body x y).run }

def def3 (a b c : Ty) (cod : Ty) (body : B → B → B → B) : DefDecl :=
  { params := 0, ty := arrowN [a, b, c] cod
    body := (fnB a [] (arrowN [b, c] cod) fun x _ =>
      fnB b [] (.arrow c [] cod) fun y _ => fnB c [] cod fun z _ => body x y z).run }

def def4 (a b c e : Ty) (cod : Ty) (body : B → B → B → B → B) : DefDecl :=
  { params := 0, ty := arrowN [a, b, c, e] cod
    body := (fnB a [] (arrowN [b, c, e] cod) fun x _ =>
      fnB b [] (arrowN [c, e] cod) fun y _ =>
        fnB c [] (.arrow e [] cod) fun z _ => fnB e [] cod fun w _ => body x y z w).run }

/-- A recursive function over two arguments: the first fn's `self` is the whole function, so a recursive call goes
through the definition's own name (`me`). -/
def def2rec (me : DefId) (a b : Ty) (cod : Ty) (body : B → B → B → B) : DefDecl :=
  def2 a b cod fun x y => body (refB me) x y

end TypeScriptPlugin.JsBuild
