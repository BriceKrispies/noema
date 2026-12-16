import LeanElab.Index
import Noema.Graph.DataEval

/-! Symbolic execution of the structural fragment of the checked Noema
machine. Inputs denote arbitrary values of their carrier. A split introduces
fresh variables for every field of every alternative, in declaration order.
A function's self slot is deliberately uninhabited. -/
namespace LeanElab.Structural
open Noema Noema.Layer1
open Noema.Json (J)

def tableTy := "lean.checked.StructuralDefinition"
def types : List (ObjId × SemObject) :=
  [(tableTy,.type ⟨0,[⟨"Structural",[.str,.str,SourceSeq.ty .str,.str]⟩]⟩)]

inductive Symbol where
  | arg (index : Nat) (type : Ty)
  | field (parent : Symbol) (index : Nat) (type : Ty)
  | lit (value : Lit)
  | ctor (id : TypeId) (params : List Ty) (index : Nat) (fields : List Symbol)
  | split (major : Symbol) (arms : List Symbol) (type : Ty)
  deriving Inhabited

def Symbol.ty : Symbol → Ty
  | .arg _ t | .field _ _ t | .split _ _ t => t
  | .lit l => l.ty
  | .ctor id ts _ _ => .adt id ts

structure Result where
  domains : List Ty
  result : Ty
  body : Symbol
  size : Nat

private def firstOrder (t : Ty) : Bool := Id.run do
  -- Polymorphic instantiation can duplicate a type argument. Charge each
  -- occurrence rather than following an exponentially shared type tree.
  let mut work := [t]
  for _ in [:256] do
    let x :: rest := work | return true
    match x with
    | .adt _ ts =>
      if ts.length > 32 then return false
      work := ts ++ rest
    | .array a => work := a :: rest
    | .arrow .. => return false
    | _ => work := rest
  return work.isEmpty

private abbrev Slots := List (Option Symbol)
private abbrev M := StateT Nat Option

private def spend : M Unit := do
  let n+1 ← get | failure
  set n

/-- Saturate first-order calls in a fresh environment. The checked fragment
is pure and total, so collecting all arguments before a beta step is sound.
No call on the expanding path can be made a second time. -/
private def reduce (prog : Program) : Nat → Nat → List ObjId → Slots → Expr → List Symbol → M Symbol
  | 0,_,_,_,_,_ => failure
  | depth+1,base,path,slots,e,args => do
    spend
    match e with
    | .var i =>
      guard args.isEmpty
      let some (some x) := slots[i]? | failure
      return x
    | .lit l =>
      guard args.isEmpty
      return .lit l
    | .letE v b =>
      let x ← reduce prog depth base path slots v []
      reduce prog depth base path (some x :: slots) b args
    | .app f a =>
      let x ← reduce prog depth base path slots a []
      reduce prog depth base path slots f (x :: args)
    | .ref id ts =>
      guard (!path.contains id && ts.all (fun t => firstOrder t && t.closed))
      let some d := prog.def? id | failure
      guard (d.params == ts.length)
      reduce prog depth base (id :: path) [] (d.body.substTy ts) args
    | .fn t [] _ b =>
      let x :: rest := args | failure
      guard (t == x.ty)
      reduce prog depth base path (some x :: none :: slots) b rest
    | .con id ts k fields =>
      guard args.isEmpty
      let some td := prog.type? id | failure
      let some c := td.ctors[k]? | failure
      guard (firstOrder (.adt id ts))
      let xs ← fields.mapM fun f => reduce prog depth base path slots f []
      guard (ts.length == td.arity && xs.map Symbol.ty == c.inst ts)
      return .ctor id ts k xs
    | .case src alts =>
      let x ← reduce prog depth base path slots src []
      let .adt id ts := x.ty | failure
      let some td := prog.type? id | failure
      guard (alts.length == td.ctors.length && !alts.isEmpty && alts.length ≤ 16)
      if let .ctor _ _ k values := x then
        let some alt := alts[k]? | failure
        let some c := td.ctors[k]? | failure
        guard (values.map Symbol.ty == c.inst ts)
        return ← reduce prog depth base path ((values.reverse.map some) ++ slots) alt args
      guard (x matches .arg .. | .field ..)
      let mut arms := #[]
      for c in td.ctors, alt in alts do
        spend
        let fields := c.inst ts
        guard (fields.length ≤ 64 && base + fields.length ≤ 128 && fields.all firstOrder)
        let values := fields.zipIdx.map fun (t,i) =>
          if alts.length == 1 then Symbol.field x i t else Symbol.arg (base+i) t
        let locals := (values.reverse.map some) ++ slots
        let next := if alts.length == 1 then base else base + fields.length
        arms := arms.push (← reduce prog depth next path locals alt args)
      let some first := arms[0]? | failure
      if arms.size == 1 then return first
      guard (arms.all fun b => b.ty == first.ty)
      return .split x arms.toList first.ty
    | _ => failure

/-- Substitution may share a subtree. Bound the expanded syntax before
constructing a Lean term, not just the number of machine reductions. -/
private def measure : Nat → Symbol → M Nat
  | 0,_ => failure
  | n+1,x => do
    spend
    match x with
    | .field parent .. => measure n parent
    | .ctor _ _ _ fields => return (← fields.mapM (measure n)).sum
    | .split major arms _ =>
      return arms.length + (← measure n major) + (← arms.mapM (measure n)).sum
    | _ => return 0

def symbolic (prog : Program) (id : String) : Option Result := do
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
  let (body,_) ← (reduce prog 128 args.size [id] [] d.body args.toList).run 1024
  guard (body.ty == result)
  let (branches,remaining) ← (measure 96 body).run 1024
  guard (branches ≤ 64)
  return ⟨domains,result,body,1024 - remaining⟩

/-- Check the entire translated closure, including the type declarations
used only by a projection or a call. Its digest covers names as well as
object contents, avoiding reliance on the body hash of the root alone. -/
def certificate (name id : String) (objects : List (ObjId × SemObject)) :
    Option (DataVal × Result) := do
  let ids := objects.map Prod.fst
  guard (ids.length ≤ 64 && ids.eraseDups == ids && ids.contains id)
  for (_,obj) in objects do
    match obj with
    | .type t =>
      guard (t.arity ≤ 32 && t.ctors.length ≤ 64 &&
        t.ctors.all fun c => c.fields.length ≤ 64 && c.fields.all firstOrder)
    | .defn _ => pure ()
    | _ => failure
  let scope := Snapshot.ofList objects
  let .ok _ := Check.checkSnapshot scope | none
  let result ← symbolic scope.toProgram id
  let ds := objects.toArray.map fun (k,o) =>
    DataVal.con "Member" 0 [strD k,strD (Hash.contentIdOfBA o).hex]
  let bound := DataVal.con tableTy 0 [strD name,strD id,SourceSeq.pack ds]
  let digest := Hash.sha256HexBA (Fast.encodeDataBA bound)
  let values := SourceSeq.pack (ids.toArray.map strD)
  return (.con tableTy 0 [strD name,strD id,values,strD digest],result)

def replay (snap : Snapshot) (value : DataVal) : Except String J := do
  let .con ty 0 [.lit (.str name),.lit (.str id),ids,_] := value | throw "invalid structural agreement"
  unless ty == tableTy do throw "wrong structural agreement type"
  let some rows := SourceSeq.unpack ids | throw "invalid member list"
  let objects ← rows.mapM fun row => do
    let .lit (.str k) := row | throw "invalid member id"
    let some o := snap.get? k | throw s!"missing structural dependency {k}"
    return (k,o)
  let some (rebuilt,result) := certificate name id objects | throw "invalid structural program"
  unless rebuilt == value do throw "structural certificate or dependency changed"
  return .obj [("name",.str name),("id",.str id),("agreement",.str "structuralKernelDefEq"),
    ("domains",.arr (result.domains.map Api.encTy)),("returns",Api.encTy result.result),
    ("members",.num objects.length),("symbolicNodes",.num result.size),("calls",.arr [])]

end LeanElab.Structural
