import LeanElab.Specialize

/-! A first-order wrapper may be the specialization of a recursive
combinator at one fixed callback. Unfold the combinator once, redirecting
only recursive calls with that very same callback. The structural checker
still requires descent and kernel equality for all constructor equations. -/
namespace LeanElab.RecSpecialize
open Noema

private structure Wrapper where
  root : ObjId
  arity : Nat
  helper : ObjId
  params : List Ty
  varying : Nat

private abbrev M := StateT Nat Option

/-- On the callback side check that it cannot observe a varying argument.
On the combinator side require the same function parameter at every
back edge. Count the actual binders of each constructor alternative. -/
private def walk (p : Program) (w : Wrapper) (callback : Bool) :
    Nat → List Ty → Expr → M Expr
  | 0,_,_ => failure
  | depth+1,env,e => do
    let n+1 ← get | failure
    set n
    let visit := walk p w callback depth
    let child := visit env
    match e with
    | .var i =>
      guard (i < env.length)
      if callback then
        let localSlots := env.length - 2*w.arity
        guard (i < localSlots || i ≥ localSlots + 2*w.varying)
      return e
    | .lit _ => return e
    | .ref id _ =>
      guard (id != w.helper && id != w.root)
      return e
    | .fn a [] b body =>
      return .fn a [] b (← visit (a :: .arrow a [] b :: env) body)
    | .app f x =>
      if let .ref id ts := f then
        if id == w.helper then
          guard (!callback && ts == w.params && env.length ≥ 2)
          -- The helper's outermost argument is the callback. Each fn
          -- introduces its argument and its unused self slot.
          guard (x == .var (env.length - 2))
          let mut call := Expr.ref w.root []
          for i in [:w.arity - w.varying] do
            call := .app call (.var (env.length + 2*(w.arity-1-i)))
          return call
      return .app (← child f) (← child x)
    | .letE v body =>
      let .ok t := Check.infer p env [] v | failure
      return .letE (← child v) (← visit (t :: env) body)
    | .case s arms =>
      let .ok (.adt id ts) := Check.infer p env [] s | failure
      let some td := p.type? id | failure
      guard (td.ctors.length == arms.length && arms.length ≤ 32)
      let mut out := #[]
      for arm in arms, c in td.ctors do
        out := out.push (← visit ((c.inst ts).reverse ++ env) arm)
      return .case (← child s) out.toList
    | .con id ts k args => return .con id ts k (← args.mapM child)
    | .prim op args => return .prim op (← args.mapM child)
    | .ite c a b => return .ite (← child c) (← child a) (← child b)
    | _ => failure

/-- Recognize a saturated application to a fixed closure and a suffix of
unmodified parameters. No declaration or collection names are involved. -/
def unfoldWrapper (p : Program) (root : ObjId) : Option Expr := do
  let d ← p.def? root
  guard (d.params == 0)
  let mut body := d.body
  let mut binders := []
  let mut env := []
  for _ in [:12] do
    let .fn a [] b next := body | break
    binders := (a,b) :: binders
    env := a :: .arrow a [] b :: env
    body := next
  let mut args := []
  for _ in [:13] do
    let .app f x := body | break
    args := x :: args
    body := f
  let .ref helper ts := body | none
  let cb :: suffix := args | none
  guard (helper != root && !suffix.isEmpty && suffix.length ≤ binders.length)
  guard (cb matches .fn .. | .ref ..)
  for x in suffix.reverse, i in [:suffix.length] do guard (x == .var (2*i))
  let h ← p.def? helper
  guard (h.params == ts.length && ts.all Ty.closed)
  let .fn (.arrow ..) [] _ _ := h.body | none
  let w := Wrapper.mk root binders.length helper ts suffix.length
  discard <| (walk p w true 96 env cb).run' 1024
  let step ← (walk p w false 96 [] (h.body.substTy ts)).run' 1024
  let mut result := args.foldl Expr.app step
  for (a,b) in binders do result := .fn a [] b result
  let .ok ty := Check.infer p [] [] result | none
  guard (ty == d.ty)
  Specialize.specializeOpen p result root

end LeanElab.RecSpecialize
