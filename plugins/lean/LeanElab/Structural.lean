import LeanElab.StructuralLayout
import LeanElab.RecSpecialize
import Noema.Graph.DataEval

/-! Symbolic execution of the structural fragment of the checked Noema
machine. Inputs denote arbitrary values of their carrier. A split introduces
fresh variables for every field of every alternative, in declaration order.
A direct recursive reference must decrease on a common algebraic argument
on every path. A local function's self slot remains uninhabited. -/
namespace LeanElab.Structural
open Noema Noema.Layer1
open Noema.Json (J)

/-- The guard is the complete machine expression, not a guessed operator.
Reification uses the same typed interpretation in the worker and on replay. -/
inductive Calculation where
  | primitive (op : Prim)
  | ofNatMod (width : IntWidth) (modulus : Int)
  | guarded (body : Expr)
  | choose
  deriving Inhabited

def Calculation.apply : Calculation → List Symbolic.Scalar → Option Symbolic.Scalar
  | .primitive op,xs => Symbolic.applyPrim op xs
  | .ofNatMod w m,[a] => Symbolic.ofNatMod w a m
  | .guarded body,xs => Symbolic.guarded (xs.map some) body
  | .choose,[c,t,e] => Symbolic.branches c t e
  | _,_ => none

inductive Symbol where
  | arg (index : Nat) (type : Ty)
  | field (parent : Symbol) (index : Nat) (type : Ty)
  | lit (value : Lit)
  | ctor (id : TypeId) (params : List Ty) (index : Nat) (fields : List Symbol)
  | split (major : Symbol) (arms : List Symbol) (type : Ty) (scalar : Option Lean.Name)
  | compute (code : Calculation) (operands : List Symbol) (source : Lean.Name) (type : Ty)
  | branch (condition yes no : Symbol)
  | recur (args : List Symbol) (type : Ty)
  deriving Inhabited

def Symbol.ty : Symbol → Ty
  | .arg _ t | .field _ _ t | .split _ _ t _ | .recur _ t => t
  | .lit l => l.ty
  | .ctor id ts _ _ => .adt id ts
  | .compute _ _ _ t => t
  | .branch _ t _ => t.ty

private structure Scope where
  layout : Layout
  binders : Array Nat
  -- For each fresh case field, the input of which it is a strict part.
  smaller : Array (Option Nat) := #[]

private def Scope.path (s : Scope) : Symbol → Option Nat
  | .arg i _ => s.binders[i]?
  | .recur .. => s.layout.roots.head?
  | .field parent i _ => do
    let n ← s.layout.nodes[← s.path parent]?
    let [fields] := n.branches | none
    fields[i]?
  | _ => none

private def Scope.origin (s : Scope) : Symbol → Option Nat
  | .arg i _ =>
    let arity := s.layout.roots.length - 1
    if i < arity then some i else s.smaller[i - arity]?.join
  | .field x .. => s.origin x
  | _ => none

private def Scope.extend (s : Scope) (major : Symbol) (index : Nat) : Option Scope := do
  let n ← s.layout.nodes[← s.path major]?
  let fields ← n.branches[index]?
  return { s with
    binders := s.binders ++ fields.toArray
    smaller := s.smaller ++ Array.replicate fields.length (s.origin major) }

/-- A free variable at the exact source carrier suffices to check the
operation's domain. Only the catalog worker supplies actual Lean terms. -/
private def Scope.scalar (s : Scope) (x : Symbol) : Option Symbolic.Scalar := do
  let name ← match x with
    | .lit l => return ← Symbolic.literal l
    | .compute _ _ n _ => pure n
    | .split _ _ _ (some n) => pure n
    | _ => do
      let shape ← s.layout.nodes[← s.path x]?
      pure (← Symbolic.carrier shape.tag).1
  Symbolic.ofTerm name (Lean.mkBVar 0)

private def Scope.compute (s : Scope) (op : Calculation) (args : List Symbol) : Option Symbol := do
  let r ← op.apply (← args.mapM s.scalar)
  let (name,t) ← Symbolic.carrier r.ty.toString
  guard (name == r.ty)
  return .compute op args name t

/-- An elimination may itself be the operand of another operation. Check
each arm in its own extended scope. A mixed numeric join can widen to Int
but cannot assume a computed signed result is nonnegative. -/
private def Scope.join (s : Scope) (major : Symbol) (arms : Array Symbol) : Option Lean.Name := do
  let mut out := #[]
  for arm in arms, i in [:arms.size] do
    let localScope ← s.extend major i
    out := out.push (← localScope.scalar arm)
  let first ← out[0]?
  let name := if out.any (·.ty == ``Int) then ``Int else first.ty
  for value in out do discard <| Symbolic.asType name value
  return name

private def Scope.conforms (s : Scope) : Nat → Nat → Symbol → Option Unit
  | 0,_,_ => failure
  | depth+1,i,x => do
    let n ← s.layout.nodes[i]?
    match x with
    | .ctor id _ k xs =>
      let fields ← n.branches[k]?
      guard (id == n.tag && fields.length == xs.length)
      for j in fields, child in xs do s.conforms depth j child
    | .split major arms .. =>
      for arm in arms, k in [:arms.length] do (← s.extend major k).conforms depth i arm
    | .branch _ yes no =>
      s.conforms depth i yes
      s.conforms depth i no
    | _ =>
      if s.path x == some i then return ()
      let (ty,_) ← Symbolic.carrier n.tag
      discard <| Symbolic.asType ty (← s.scalar x)

private def guarded? (s : Scope) (e : Expr) (slots : List (Option Symbol)) : Option Symbol := do
  -- The recognized guards inspect only the newest one or two slots. Never
  -- pull in an unrelated self slot, field or discarded computation.
  let some a :: rest := slots | none
  if let some x := s.compute (.guarded e) [a] then return x
  let some b :: _ := rest | none
  s.compute (.guarded e) [a,b]

structure Result where
  domains : List Ty
  result : Ty
  body : Symbol
  size : Nat
  recArg : Option Nat
  specialized : Bool

private def firstOrder (t : Ty) : Bool := Id.run do
  -- Polymorphic instantiation can duplicate a type argument. Charge each
  -- occurrence rather than following an exponentially shared type tree.
  let mut work := [t]
  for _ in [:256] do
    let x :: rest := work | return true
    match x with
    | .adt _ ts =>
      if ts.length > maxLayoutParams then return false
      work := ts ++ rest
    | .array a => work := a :: rest
    | .arrow .. => return false
    | _ => work := rest
  return work.isEmpty

private abbrev Slots := List (Option Symbol)
private structure Budget where
  left : Nat := 1024
  decreasing : Option (List Nat) := none

private abbrev M := StateT Budget Option

private def spend : M Unit := do
  let n+1 := (← get).left | failure
  modify fun b => { b with left := n }

/-- Substitution may share a subtree. Bound the expanded syntax before
constructing a Lean term, not just the number of machine reductions. -/
private def measure : Nat → Symbol → M Nat
  | 0,_ => failure
  | n+1,x => do
    spend
    match x with
    | .field parent .. => measure n parent
    | .ctor _ _ _ fields | .compute _ fields .. | .recur fields _ =>
      return (← fields.mapM (measure n)).sum
    | .branch cond yes no =>
      return 2 + (← measure n cond) + (← measure n yes) + (← measure n no)
    | .split major arms .. =>
      return arms.length + (← measure n major) + (← arms.mapM (measure n)).sum
    | _ => return 0

/-- Validate even calls discarded by strict lets. Reconstructed expressions
are never evidence of descent: only a variable bound by eliminating an
input, or a projection rooted in such a variable, is smaller. The same
argument must decrease for every call, including calls in different arms. -/
private def Scope.recursiveCall (s : Scope) (prog : Program) (id : String) (args : List Symbol) :
    M Symbol := do
  let some d := prog.def? id | failure
  let roots := s.layout.roots.tail
  guard (args.length == roots.length)
  let mut ty := d.ty
  let mut candidates := #[]
  for a in args, r in roots, i in [:args.length] do
    let .arrow t [] rest := ty | failure
    guard (a.ty == t)
    discard <| measure 96 a
    let some () := s.conforms 96 r a | failure
    if (t matches .adt ..) && s.origin a == some i && s.path a == some r then
      match a with
      | .arg j _ => if j ≥ roots.length then candidates := candidates.push i
      | .field .. => candidates := candidates.push i
      | _ => pure ()
    ty := rest
  let common := match (← get).decreasing with
    | none => candidates.toList
    | some prev => prev.filter candidates.contains
  guard (!common.isEmpty)
  modify fun b => { b with decreasing := some common }
  return .recur args ty

/-- Saturate first-order calls in a fresh environment. The checked fragment
is pure and total, so collecting all arguments before a beta step is sound.
Only the root may call itself, on a structural subterm. -/
private def reduce (prog : Program) : Nat → Option Scope → Nat → List ObjId → Slots → Expr → List Symbol → M Symbol
  | 0,_,_,_,_,_,_ => failure
  | depth+1,scope,base,path,slots,e,args => do
    spend
    match e with
    | .var i =>
      guard args.isEmpty
      let some (some x) := slots[i]? | failure
      return x
    | .lit l =>
      guard args.isEmpty
      return .lit l
    | .prim (.iOfInt w) [.prim .intMod [a,.lit (.int m)]] =>
      let some s := scope | failure
      guard args.isEmpty
      let x ← reduce prog depth scope base path slots a []
      let some v := s.compute (.ofNatMod w m) [x] | failure
      return v
    | .prim op xs =>
      let some s := scope | failure
      guard args.isEmpty
      let vs ← xs.mapM fun x => reduce prog depth scope base path slots x []
      let some v := s.compute (.primitive op) vs | failure
      return v
    | .ite c t f =>
      let some s := scope | failure
      guard args.isEmpty
      if let some result := guarded? s e slots then return result
      let cond ← reduce prog depth scope base path slots c []
      let yes ← reduce prog depth scope base path slots t []
      let no ← reduce prog depth scope base path slots f []
      guard (yes.ty == no.ty && (s.scalar cond).any (·.ty == ``Bool))
      if let some result := s.compute .choose [cond,yes,no] then return result
      return .branch cond yes no
    | .letE v b =>
      let x ← reduce prog depth scope base path slots v []
      reduce prog depth scope base path (some x :: slots) b args
    | .app f a =>
      let x ← reduce prog depth scope base path slots a []
      reduce prog depth scope base path slots f (x :: args)
    | .ref id ts =>
      if path == [id] then
        let some s := scope | failure
        guard ts.isEmpty
        return ← s.recursiveCall prog id args
      guard (!path.contains id && ts.all (fun t => firstOrder t && t.closed))
      let some d := prog.def? id | failure
      guard (d.params == ts.length)
      reduce prog depth scope base (id :: path) [] (d.body.substTy ts) args
    | .fn t [] _ b =>
      let x :: rest := args | failure
      guard (t == x.ty)
      reduce prog depth scope base path (some x :: none :: slots) b rest
    | .con id ts k fields =>
      guard args.isEmpty
      let some td := prog.type? id | failure
      let some c := td.ctors[k]? | failure
      guard (firstOrder (.adt id ts))
      let xs ← fields.mapM fun f => reduce prog depth scope base path slots f []
      guard (ts.length == td.arity && xs.map Symbol.ty == c.inst ts)
      return .ctor id ts k xs
    | .case src alts =>
      let x ← reduce prog depth scope base path slots src []
      let .adt id ts := x.ty | failure
      let some td := prog.type? id | failure
      guard (alts.length == td.ctors.length && !alts.isEmpty && alts.length ≤ maxCaseArms)
      if let .ctor _ _ k values := x then
        let some alt := alts[k]? | failure
        let some c := td.ctors[k]? | failure
        guard (values.map Symbol.ty == c.inst ts)
        return ← reduce prog depth scope base path ((values.reverse.map some) ++ slots) alt args
      guard (x matches .arg .. | .field ..)
      let mut arms := #[]
      for c in td.ctors, alt in alts, k in [:alts.length] do
        spend
        let fields := c.inst ts
        guard (fields.length ≤ maxLayoutFields && base + fields.length ≤ 128 && fields.all firstOrder)
        let values := fields.zipIdx.map fun (t,i) =>
          if alts.length == 1 then Symbol.field x i t else Symbol.arg (base+i) t
        let locals := (values.reverse.map some) ++ slots
        let next := if alts.length == 1 then base else base + fields.length
        let nested ← match scope with
          | some s => do
            if alts.length == 1 then pure scope else do
              let some child := s.extend x k | failure
              guard (child.binders.size == next)
              pure (some child)
          | none => pure none
        arms := arms.push (← reduce prog depth nested next path locals alt args)
      let some first := arms[0]? | failure
      if arms.size == 1 then return first
      guard (arms.all fun b => b.ty == first.ty)
      return .split x arms.toList first.ty (scope.bind (·.join x arms))
    | _ => failure

def symbolic (prog : Program) (id : String) (layout : Option Layout) : Option Result := do
  let d ← prog.def? id
  guard (d.params == 0)
  let mut result := d.ty
  let mut args := #[]
  for i in [:12] do
    let .arrow dom [] cod := result | break
    guard (firstOrder dom && dom.closed)
    args := args.push (Symbol.arg i dom)
    result := cod
  guard (!args.isEmpty && firstOrder result && result.closed)
  let domains := args.toList.map Symbol.ty
  guard ((result :: domains).any (fun t => t matches .adt ..))
  if let some g := layout then g.check prog (result :: domains)
  let scope := layout.map fun g => Scope.mk g g.roots.tail.toArray #[]
  let execute := fun e => (reduce prog 128 scope args.size [id] [] e args.toList).run {}
  let ((body,budget),specialized) ← match execute d.body with
    | some ok => some (ok,false)
    | none => do
      -- The stored program and all its dependencies remain the original
      -- checked objects. Recompute the specialization on every replay.
      guard layout.isSome
      let adapted ← Specialize.specializeOpen prog d.body id <|>
        RecSpecialize.unfoldWrapper prog id
      let r ← execute adapted
      pure (r,true)
  guard (body.ty == result)
  let (branches,remaining) ← (measure 96 body).run {}
  guard (branches ≤ 64)
  if let some s := scope then s.conforms 96 (← s.layout.roots.head?) body
  return ⟨domains,result,body,1024 - remaining.left,budget.decreasing.bind List.head?,specialized⟩

/-- Check the entire translated closure, including the type declarations
used only by a projection or a call. Its digest covers names as well as
object contents, avoiding reliance on the body hash of the root alone. -/
def certificate (name id : String) (objects : List (ObjId × SemObject)) (layout : Option Layout) :
    Option (DataVal × Result) := do
  let ids := objects.map Prod.fst
  guard (ids.length ≤ 64 && ids.eraseDups == ids && ids.contains id)
  let mut used := 0
  for (_,obj) in objects do
    match obj with
    | .type t =>
      used := used + t.arity
      guard (t.arity ≤ maxLayoutParams && used ≤ maxLayoutWork)
      let mut names : Std.HashSet String := {}
      for c in t.ctors do
        used ← chargeConstructor used c.fields.length
        guard (!names.contains c.name && c.fields.all firstOrder)
        names := names.insert c.name
    | .defn _ => pure ()
    | _ => failure
  let scope := Snapshot.ofList objects
  let .ok _ := Check.checkSnapshot scope | none
  guard (Check.wfSnapshot scope).isEmpty
  let result ← symbolic scope.toProgram id layout
  let ds := objects.toArray.map fun (k,o) =>
    DataVal.con "Member" 0 [strD k,strD (Hash.contentIdOfBA o).hex]
  let version := if layout.isSome then tableTy else legacyTy
  let wrap := fun (v : DataVal) => (layout.map (·.encode v)).getD v
  let bound := DataVal.con version 0 [strD name,strD id,wrap (SourceSeq.pack ds)]
  let digest := Hash.sha256HexBA (Fast.encodeDataBA bound)
  let values := SourceSeq.pack (ids.toArray.map strD)
  return (.con version 0 [strD name,strD id,wrap values,strD digest],result)

def replay (snap : Snapshot) (value : DataVal) : Except String J := do
  let .con ty 0 [.lit (.str name),.lit (.str id),ids,_] := value | throw "invalid structural agreement"
  unless isTable ty do throw "wrong structural agreement type"
  let (ids,layout) ← if ty == legacyTy then pure (ids,none) else do
    let some (members,g) := Layout.decode ids | throw "invalid structural carrier graph"
    pure (members,some g)
  let some rows := SourceSeq.unpack ids | throw "invalid member list"
  let objects ← rows.mapM fun row => do
    let .lit (.str k) := row | throw "invalid member id"
    let some o := snap.get? k | throw s!"missing structural dependency {k}"
    return (k,o)
  let some (rebuilt,result) := certificate name id objects layout | throw "invalid structural program"
  unless rebuilt == value do throw "structural certificate or dependency changed"
  return .obj <| [("name",.str name),("id",.str id),("agreement",.str "structuralKernelDefEq"),
    ("domains",.arr (result.domains.map Api.encTy)),("returns",Api.encTy result.result),
    ("members",.num objects.length),("symbolicNodes",.num result.size),("calls",.arr [])] ++
    (result.recArg.map fun i => [("decreasingArgument", J.num i)]).getD [] ++
    (if result.specialized then [("specialized",.bool true)] else [])

end LeanElab.Structural
