import Noema.Build.Named
import Noema.Core.Check

/-! Bounded specialization of a checked, closed Noema definition.
Expand pure references in their own empty lexical scope, then reduce
applications of statically known functions. Strict argument computations
stay in the residual program. This is a preprocessing step, not evidence
of totality or of agreement with a Lean declaration. -/
namespace LeanElab.Specialize
open Noema

private abbrev M := StateT Nat Option

private def spend : M Unit := do
  let n+1 ← get | failure
  set n

private def fresh : M String := do
  spend
  return "v" ++ toString (← get)

private def short (xs : List α) := (xs.drop 64).isEmpty

/-- Count type occurrences after substitution, including duplicated
arguments. Reject open slots rather than defaulting them to Unit. -/
private def instantiate (p : Program) : Nat → List Ty → Ty → M Ty
  | 0,_,_ => failure
  | depth+1,ts,t => do
    spend
    match t with
    | .tvar i =>
      let some actual := ts[i]? | failure
      instantiate p depth [] actual
    | .adt id args =>
      let some td := p.type? id | failure
      guard (short args && args.length == td.arity)
      return .adt id (← args.mapM (instantiate p depth ts))
    | .array a => return .array (← instantiate p depth ts a)
    | .arrow a [] b => return .arrow (← instantiate p depth ts a) [] (← instantiate p depth ts b)
    | .arrow .. => failure
    | _ => return t

private def firstOrder : Ty → Bool
  | .arrow .. | .tvar _ => false
  | .array a => firstOrder a
  | .adt _ args => args.all firstOrder
  | _ => true

private structure Typed where
  ty : Ty
  body : Expr

/-- Only direct applications of the explicitly open induction variable
can survive expansion. A bare variable, type instantiation, or partial
application must not turn into a callback. -/
private def openCall? (hole : Option ObjId) (e : Expr) : Option (ObjId × List Expr) := do
  let id ← hole
  let mut f := e
  let mut args := []
  for _ in [:16] do
    let .app g x := f | break
    args := x :: args
    f := g
  let .ref n [] := f | none
  guard (id == n && !args.isEmpty)
  return (id,args)

/-- Validate the *entire* dependency tree, even the bodies of callbacks
a combinator might not invoke. A missing slot denotes an unavailable
function self binder. Constructor fields follow the machine's reverse
index order, independently of how many binders a surrounding lambda has. -/
private def expand (p : Program) (hole : Option ObjId) :
    Nat → List ObjId → List Ty → List (Option Ty) → Expr → M Typed
  | 0,_,_,_,_ => failure
  | depth+1,path,ts,env,e => do
    spend
    let visit := expand p hole depth path ts env
    let inst := instantiate p 32 ts
    if let some (id,args) := openCall? hole e then
      let some d := p.def? id | failure
      guard (d.params == 0)
      let mut ty ← instantiate p 32 [] d.ty
      let mut call := Expr.ref id []
      for x in args do
        let .arrow a [] b := ty | failure
        let r ← visit x
        guard (firstOrder a && a == r.ty)
        call := .app call r.body
        ty := b
      guard (firstOrder ty)
      return ⟨ty,call⟩
    match e with
    | .var i =>
      let some (some t) := env[i]? | failure
      return ⟨t,e⟩
    | .lit l => return ⟨l.ty,e⟩
    | .fn a [] b body =>
      let a ← inst a
      let b ← inst b
      let r ← expand p hole depth path ts (some a :: none :: env) body
      guard (r.ty == b)
      return ⟨.arrow a [] b, .fn a [] b r.body⟩
    | .app f x =>
      let g ← visit f
      let .arrow a [] b := g.ty | failure
      let v ← visit x
      guard (a == v.ty)
      return ⟨b,.app g.body v.body⟩
    | .ref id args =>
      let some d := p.def? id | failure
      guard (hole != some id && !path.contains id && short args && args.length == d.params)
      let sub ← args.mapM inst
      let t ← instantiate p 32 sub d.ty
      let r ← expand p hole depth (id :: path) sub [] d.body
      guard (t == r.ty)
      return r
    | .letE x body =>
      let v ← visit x
      let r ← expand p hole depth path ts (some v.ty :: env) body
      return ⟨r.ty,.letE v.body r.body⟩
    | .prim op args =>
      -- Array operations can have function operands and embedded type
      -- variables. They require separate semantics for applying callbacks.
      guard (op.arrOp?.isNone && !(op matches .callForeign ..) && short args)
      let vs ← args.mapM visit
      guard (vs.map Typed.ty == op.sig.1)
      return ⟨op.sig.2,.prim op (vs.map Typed.body)⟩
    | .con id args k xs =>
      let .adt _ sub ← inst (.adt id args) | failure
      let some td := p.type? id | failure
      guard (short td.ctors && short xs)
      let some ctor := td.ctors[k]? | failure
      guard (short ctor.fields)
      let fields ← ctor.fields.mapM (instantiate p 32 sub)
      let vs ← xs.mapM visit
      guard (fields.all firstOrder && fields == vs.map Typed.ty)
      return ⟨.adt id sub,.con id sub k (vs.map Typed.body)⟩
    | .case scrut alts =>
      let s ← visit scrut
      let .adt id sub := s.ty | failure
      let some td := p.type? id | failure
      guard (short td.ctors && short alts && td.ctors.length == alts.length)
      let mut arms := #[]
      for ctor in td.ctors, alt in alts do
        guard (short ctor.fields)
        let fields ← ctor.fields.mapM (instantiate p 32 sub)
        guard (fields.all firstOrder)
        arms := arms.push (← expand p hole depth path ts (fields.reverse.map some ++ env) alt)
      let some first := arms[0]? | failure
      guard (firstOrder first.ty && arms.all (·.ty == first.ty))
      return ⟨first.ty,.case s.body (arms.toList.map Typed.body)⟩
    | .ite c t f =>
      let a ← visit c
      let b ← visit t
      let d ← visit f
      guard (a.ty == .bool && b.ty == d.ty && firstOrder b.ty)
      return ⟨b.ty,.ite a.body b.body d.body⟩
    | .fn .. | .perform .. | .fail .. => failure

/-- The environment of a function is fixed at its definition, never at
its use. Data variables refer to globally fresh residual names. -/
private inductive Cell where
  | data (ty : Ty) (term : NExpr)
  | closure (dom cod : Ty) (body : Expr) (env : List (Option Cell))

private abbrev Bindings := List (String × NExpr)

private structure Block where
  value : Cell
  before : Bindings := []

private def wrap (xs : Bindings) (body : NExpr) : NExpr :=
  xs.foldr (fun (name,v) b => .letE name v b) body

private def Block.data (block : Block) : M (Ty × NExpr) := do
  let .data ty e := block.value | failure
  return (ty,wrap block.before e)

/-- Store data arguments exactly once, even when the formal is unused.
Only an already evaluated variable or literal can be substituted directly.
Retain source data lets as well, including the binders of guarded primitives.
A closure costs no evaluation, but the computations that produced it do. -/
private def bindValue (block : Block) (sourceLet : Bool) : M (Bindings × Cell) := do
  match block.value with
  | .closure .. => return (block.before,block.value)
  | .data ty e =>
    if !sourceLet && (e matches .var _ | .lit _) then return (block.before,block.value)
    let x ← fresh
    return ([(x,wrap block.before e)],.data ty (.var x))

private def reduce (p : Program) (hole : Option ObjId) : Nat → List (Option Cell) → Expr → M Block
  | 0,_,_ => failure
  | depth+1,env,e => do
    spend
    let visit := reduce p hole depth env
    let data := fun x => do (← visit x).data
    if let some (id,args) := openCall? hole e then
      let some d := p.def? id | failure
      let mut ty := d.ty
      let mut call := NExpr.ref id []
      for x in args do
        let .arrow a [] b := ty | failure
        let (actual,arg) ← data x
        guard (actual == a)
        call := .app call arg
        ty := b
      guard (firstOrder ty)
      return { value := .data ty call }
    match e with
    | .var i =>
      let some (some v) := env[i]? | failure
      return { value := v }
    | .lit l => return { value := .data l.ty (.lit l) }
    | .fn dom [] cod body => return { value := .closure dom cod body env }
    | .app f x =>
      let g ← visit f
      let .closure _ _ body captured := g.value | failure
      let (bindings,v) ← bindValue (← visit x) false
      let r ← reduce p hole depth (some v :: none :: captured) body
      return {r with before := g.before ++ bindings ++ r.before}
    | .letE x body =>
      let (bindings,v) ← bindValue (← visit x) true
      let r ← reduce p hole depth (some v :: env) body
      return { r with before := bindings ++ r.before }
    | .prim op args =>
      let xs ← args.mapM data
      return { value := .data op.sig.2 (.prim op (xs.map Prod.snd)) }
    | .con id ts k args =>
      let xs ← args.mapM data
      return { value := .data (.adt id ts) (.con id ts k (xs.map Prod.snd)) }
    | .ite c t f =>
      let (_,a) ← data c
      let (ty,b) ← data t
      let (_,d) ← data f
      return { value := .data ty (.ite a b d) }
    | .case scrut alts =>
      let (.adt id ts,s) ← data scrut | failure
      let some td := p.type? id | failure
      let mut arms := #[]
      let mut result := none
      for ctor in td.ctors, alt in alts do
        let fields ← ctor.fields.mapM (instantiate p 32 ts)
        let names ← fields.mapM (fun _ => fresh)
        let vars := (fields.zip names).map fun (ty,x) => some (Cell.data ty (.var x))
        let (ty,body) ← (← reduce p hole depth (vars.reverse ++ env) alt).data
        arms := arms.push (names,body)
        result := some ty
      let some ty := result | failure
      return { value := .data ty (.case s arms.toList) }
    | _ => failure

/-- Preserve the curried root. Computations incurred while obtaining a
partial application stay *outside* its residual lambda. Open function
parameters have no known callback body and cannot be specialized. -/
private def finish (p : Program) (hole : Option ObjId) : Nat → Block → M NExpr
  | 0,_ => failure
  | depth+1,r => do
    spend
    match r.value with
    | .data ty term =>
      guard (firstOrder ty)
      return wrap r.before term
    | .closure dom cod body env =>
      guard (firstOrder dom)
      let arg ← fresh
      let self ← fresh
      let v := Cell.data dom (.var arg)
      let next ← reduce p hole 128 (some v :: none :: env) body
      return wrap r.before (.fn self arg dom [] cod (← finish p hole depth next))

/-- Check residual tree depth and expanded size before resolving names or
invoking the checker. The work counter alone cannot bound nested lets
built by a series of partial applications. -/
private def measure : Nat → NExpr → M Unit
  | 0,_ => failure
  | n+1,e => do
    spend
    match e with
    | .var _ | .lit _ | .ref _ [] => pure ()
    | .app f a => measure n f; measure n a
    | .fn _ _ _ [] _ body => measure n body
    | .letE _ v body => measure n v; measure n body
    | .prim _ args | .con _ _ _ args => args.forM (measure n)
    | .ite c t f => measure n c; measure n t; measure n f
    | .case s alts => measure n s; alts.forM fun (_,a) => measure n a
    | _ => failure

private def run (prog : Program) (root : Expr) (hole : Option ObjId) : Option Expr := do
  let expanded ← (expand prog hole 128 [] [] [] root).run' 8192
  let specializeRoot : M NExpr := do
    finish prog hole 16 (← reduce prog hole 128 [] expanded.body)
  let term ← specializeRoot.run' 4096
  discard <| (measure 128 term).run' 2048
  let .ok body := term.toDB [] | none
  let .ok ty := Check.infer prog [] [] body | none
  guard (ty == expanded.ty)
  return body

/-- Specialize a monomorphic body in a checked snapshot. No source
declaration is needed to run this pass, including during readback. -/
def specializeBody (prog : Program) (root : Expr) : Option Expr :=
  run prog root none

/-- For structural induction only. The caller supplies one opaque, typed
constant and must separately justify every residual call by induction.
This pass neither assumes that constant is total nor drops its calls. -/
def specializeOpen (prog : Program) (root : Expr) (opaqueId : ObjId) : Option Expr :=
  run prog root (some opaqueId)

/-- Return the entire curried definition, checked against its declaration.
Starting at the reference also puts its identity on the expansion path. -/
def specialize (prog : Program) (id : ObjId) : Option Expr :=
  specializeBody prog (.ref id [])

end LeanElab.Specialize
