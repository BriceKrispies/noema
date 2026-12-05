import Noema.Core.Syntax
/-!
# Named construction terms

A convenience *construction* vocabulary for clients (agents, tests, packages)
that prefer named binders.  `NExpr.toDB` resolves names to de Bruijn indices
and is the only way named terms enter the canonical representation; names are
not stored.  The reverse direction (`Noema.Project.Text`) generates fresh names
for human-readable projections.
-/
namespace Noema

inductive NExpr where
  | var (x : String)
  | lit (l : Lit)
  /-- `fn self x : dom -[eff]→ cod := body` -/
  | fn (self x : String) (dom : Ty) (eff : List EffId) (cod : Ty) (body : NExpr)
  | app (f a : NExpr)
  | letE (x : String) (v body : NExpr)
  | ref (d : DefId) (targs : List Ty)
  | con (t : TypeId) (targs : List Ty) (ctor : Nat) (args : List NExpr)
  /-- each alternative names the constructor's fields, first field first -/
  | case (scrut : NExpr) (alts : List (List String × NExpr))
  | prim (p : Prim) (args : List NExpr)
  | ite (c t e : NExpr)
  | perform (op : EffId) (arg : NExpr)
  | fail (ty : Ty) (msg : String)
  deriving Repr, Inhabited

def lookupIdx (x : String) : List String → Nat → Option Nat
  | [], _ => none
  | y :: ys, i => if x = y then some i else lookupIdx x ys (i + 1)

mutual
/-- Resolve names; unbound names are an error. -/
def NExpr.toDB (ctx : List String) : NExpr → Except String Expr
  | .var x => match lookupIdx x ctx 0 with
    | some i => .ok (.var i)
    | none => .error s!"unbound name '{x}'"
  | .lit l => .ok (.lit l)
  | .fn self x dom eff cod body => do
    let b ← NExpr.toDB (x :: self :: ctx) body
    .ok (.fn dom eff cod b)
  | .app f a => do .ok (.app (← NExpr.toDB ctx f) (← NExpr.toDB ctx a))
  | .letE x v b => do .ok (.letE (← NExpr.toDB ctx v) (← NExpr.toDB (x :: ctx) b))
  | .ref d ts => .ok (.ref d ts)
  | .con t ts k args => do .ok (.con t ts k (← NExpr.toDBList ctx args))
  | .case s alts => do .ok (.case (← NExpr.toDB ctx s) (← NExpr.toDBAlts ctx alts))
  | .prim p args => do .ok (.prim p (← NExpr.toDBList ctx args))
  | .ite c t e => do .ok (.ite (← NExpr.toDB ctx c) (← NExpr.toDB ctx t) (← NExpr.toDB ctx e))
  | .perform op a => do .ok (.perform op (← NExpr.toDB ctx a))
  | .fail ty m => .ok (.fail ty m)
def NExpr.toDBList (ctx : List String) : List NExpr → Except String (List Expr)
  | [] => .ok []
  | e :: es => do .ok ((← NExpr.toDB ctx e) :: (← NExpr.toDBList ctx es))
def NExpr.toDBAlts (ctx : List String) : List (List String × NExpr) → Except String (List Expr)
  | [] => .ok []
  | (xs, e) :: rest => do .ok ((← NExpr.toDB (xs.reverse ++ ctx) e) :: (← NExpr.toDBAlts ctx rest))
end

/-! ## Short constructors -/
namespace N
def v (x : String) : NExpr := .var x
def int (n : Int) : NExpr := .lit (.int n)
def bool (b : Bool) : NExpr := .lit (.bool b)
def str (s : String) : NExpr := .lit (.str s)
def unit : NExpr := .lit .unit
def u64 (n : UInt64) : NExpr := .lit (.u64 n)
def lam (x : String) (dom : Ty) (cod : Ty) (body : NExpr) (eff : List EffId := []) : NExpr :=
  .fn "_self" x dom eff cod body
def app2 (f a b : NExpr) : NExpr := .app (.app f a) b
def app3 (f a b c : NExpr) : NExpr := .app (.app (.app f a) b) c
def add (a b : NExpr) : NExpr := .prim .intAdd [a, b]
def sub (a b : NExpr) : NExpr := .prim .intSub [a, b]
def mul (a b : NExpr) : NExpr := .prim .intMul [a, b]
def lt (a b : NExpr) : NExpr := .prim .intLt [a, b]
def le (a b : NExpr) : NExpr := .prim .intLe [a, b]
def eq (a b : NExpr) : NExpr := .prim .intEq [a, b]
end N

def Ty.fn1 (a b : Ty) (eff : List EffId := []) : Ty := .arrow a eff b
def Ty.fn2 (a b c : Ty) (eff : List EffId := []) : Ty := .arrow a [] (.arrow b eff c)

end Noema
