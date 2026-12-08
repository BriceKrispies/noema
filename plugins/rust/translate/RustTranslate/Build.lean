import Noema.Core.Syntax
/-!
# Building kernel expressions by name (WG-6441)

Kernel variables are de Bruijn indices.  The rules build an expression as a function of the environment, a list of
names (locals and temporaries) with the innermost first, and look a name up where it is used, so a sub-expression can
be placed under any number of binders without shifting.  Locals are named by their number, temporaries by
`1000000 + environment length` (unique in scope), the binders of a function by `2000000` and `2000001`.
-/
namespace RustTranslate
open Noema

abbrev Env := List Nat

/-- An expression that waits for its environment. -/
abbrev B := Env → Expr

namespace B

/-- A name not in scope is a bug in the rules; it becomes a variable no environment has, which the checker rejects. -/
def idx (env : Env) (n : Nat) : Nat :=
  match env.findIdx? (· == n) with
  | some i => i
  | none => 1000000000

def lit (e : Expr) : B := fun _ => e
def var (n : Nat) : B := fun env => .var (idx env n)
def prim (p : Prim) (args : List B) : B := fun env => .prim p (args.map fun a => a env)
def app (f a : B) : B := fun env => .app (f env) (a env)
def appN (f : B) (args : List B) : B := args.foldl app f
def ite (c t e : B) : B := fun env => .ite (c env) (t env) (e env)
def con (t : TypeId) (targs : List Ty) (k : Nat) (args : List B) : B :=
  fun env => .con t targs k (args.map fun a => a env)
def ref (d : DefId) (targs : List Ty) : B := fun _ => .ref d targs
def fail (ty : Ty) (msg : String) : B := fun _ => .fail ty msg

/-- Bind `name` to `v` for the rest. -/
def bind (name : Nat) (v : B) (body : B) : B := fun env => .letE (v env) (body (name :: env))

/-- Bind a fresh temporary to `v`; `body` receives its name. -/
def tmp (v : B) (body : Nat → B) : B := fun env =>
  let n := 1000000 + env.length
  .letE (v env) (body n (n :: env))

/-- `case s`; each alternative names the fields it binds (in constructor order) and gives its body. -/
def caseOf (s : B) (alts : List (List Nat × B)) : B := fun env =>
  .case (s env) (alts.map fun (ns, b) => b (ns.reverse ++ env))

/-- `case s` whose alternatives bind fresh names: alternative `j` binds `n_j` fields and gets their names (in field order). -/
def caseF (s : B) (alts : List (Nat × (List Nat → B))) : B := fun env =>
  let base := 1000000 + env.length
  .case (s env) (alts.map fun (n, f) =>
    let ns := (List.range n).map (base + ·)
    f ns (ns.reverse ++ env))

/-- Lift an expression-level rule over builders. -/
def lift1 (f : Expr → Expr) (a : B) : B := fun env => f (a env)
def lift2 (f : Expr → Expr → Expr) (a b : B) : B := fun env => f (a env) (b env)

/-- A function of one argument; the body sees the argument (`2000000`) and the function itself (`2000001`). -/
def fn (dom : Ty) (cod : Ty) (body : B) (effs : List EffId := []) : B := fun env =>
  .fn dom effs cod (body (2000000 :: 2000001 :: env))

/-- A function whose argument is named `n`; `effs` are its latent host effects (WG-6519). -/
def fnNamed (n : Nat) (dom : Ty) (cod : Ty) (body : B) (effs : List EffId := []) : B := fun env =>
  .fn dom effs cod (body (n :: 2000001 :: env))

def close (b : B) : Expr := b []

end B
end RustTranslate
