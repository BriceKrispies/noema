import LeanElab.Index
import LeanElab.Symbolic

/-! A finite graph of concrete source carriers. Two instantiations such
as Option Nat and Option Int can have the same Noema type. Keep distinct
nodes, including on recursive edges, for checked replay and invocation. -/
namespace LeanElab.Structural
open Noema Noema.Layer1

structure Shape where
  tag : String
  params : List Nat
  branches : List (List Nat)
  deriving Inhabited

structure Layout where
  roots : List Nat -- return type followed by each argument
  nodes : Array Shape

/-- Charge the declaration closure and the concrete carrier graph separately.
Each parameter, constructor (even a nullary one) and field costs one unit.
The concrete graph also pays for its roots. Multiple instantiations of a
generic declaration must fit together, even when their fields are shared. -/
def maxLayoutWork := 4096
def maxLayoutNodes := 512
def maxLayoutParams := 32
def maxLayoutFields := 64

/-- Splitting a symbolic value creates one handler per constructor and
requires checking all the eliminator equations. Merely carrying the type
through a record or constructing one of its values does neither. -/
def maxCaseArms := 32

def chargeConstructor (used fields : Nat) : Option Nat := do
  let next := used + 1 + fields
  guard (fields ≤ maxLayoutFields && next ≤ maxLayoutWork)
  return next

def tableTy := "lean.checked.StructuralDefinitionV2"
def legacyTy := "lean.checked.StructuralDefinition"
def isTable (s : String) : Bool := s == tableTy || s == legacyTy
private def scopeTy := "lean.checked.StructuralScope"
private def nodeTy := "lean.checked.StructuralCarrier"
def types : List (ObjId × SemObject) :=
  let ns := SourceSeq.ty .int
  [(legacyTy,.type ⟨0,[⟨"Structural",[.str,.str,SourceSeq.ty .str,.str]⟩]⟩),
   (nodeTy,.type ⟨0,[⟨"Carrier",[.str,ns,SourceSeq.ty ns]⟩]⟩),
   (scopeTy,.type ⟨0,[⟨"Scope",[SourceSeq.ty .str,ns,SourceSeq.ty (.adt nodeTy [])]⟩]⟩),
   (tableTy,.type ⟨0,[⟨"Structural",[.str,.str,.adt scopeTy [],.str]⟩]⟩)]

private def indices (xs : List Nat) := SourceSeq.pack (xs.toArray.map natD)
private def readIndices (v : DataVal) : Option (List Nat) := do
  (← SourceSeq.unpack v).mapM natOf?

def Layout.encode (g : Layout) (ids : DataVal) : DataVal :=
  let nodes := g.nodes.map fun s => DataVal.con nodeTy 0
    [strD s.tag,indices s.params,SourceSeq.pack (s.branches.toArray.map indices)]
  .con scopeTy 0 [ids,indices g.roots,SourceSeq.pack nodes]

private def Layout.checkSize (g : Layout) : Option Unit := do
  guard (g.nodes.size ≤ maxLayoutNodes)
  let mut used := g.roots.length
  for n in g.nodes do
    used := used + n.params.length
    guard (n.params.length ≤ maxLayoutParams && used ≤ maxLayoutWork)
    for row in n.branches do
      used ← chargeConstructor used row.length
  guard (used ≤ maxLayoutWork)

def Layout.decode (v : DataVal) : Option (DataVal × Layout) := do
  let .con t 0 [ids,roots,fields] := v | none
  guard (t == scopeTy)
  let nodes ← (← SourceSeq.unpack fields).toArray.mapM fun n => do
    let .con u 0 [.lit (.str tag),ps,rows] := n | none
    guard (u == nodeTy)
    let cs ← (← SourceSeq.unpack rows).mapM readIndices
    return Shape.mk tag (← readIndices ps) cs
  let g := Layout.mk (← readIndices roots) nodes
  g.checkSize
  guard (g.encode ids == v)
  return (ids,g)

private def simple : String → Option Ty
  | "ByteArray" => some .bytes
  | "PUnit" => some .unit
  | "Char" => some .char
  | s => (Symbolic.carrier s).map Prod.snd

private def pair (xs : List Nat) (ys : List Ty) : Option (List (Nat × Ty)) := do
  guard (xs.length == ys.length)
  return xs.zip ys

/-- Check the erased machine type on every edge of the graph. Traversing
from the result and arguments also excludes detached, unverified nodes. -/
def Layout.check (g : Layout) (prog : Program) (ts : List Ty) : Option Unit := do
  g.checkSize
  let mut pending ← pair g.roots ts
  let mut seen : Std.HashMap Nat Ty := {}
  for _ in [:maxLayoutWork] do
    let (i,t) :: rest := pending | break
    pending := rest
    if let some prev := seen[i]? then
      guard (prev == t)
      continue
    seen := seen.insert i t
    let n ← g.nodes[i]?
    match t with
    | .adt id args =>
      let decl ← prog.type? id
      guard (id == n.tag && decl.arity == args.length && decl.ctors.length == n.branches.length)
      pending := (← pair n.params args) ++ pending
      for c in decl.ctors, row in n.branches do
        pending := (← pair row (c.inst args)) ++ pending
    | .array elem =>
      guard (n.tag == "Array" && n.branches.isEmpty)
      pending := (← pair n.params [elem]) ++ pending
    | _ =>
      guard (n.params.isEmpty && n.branches.isEmpty && simple n.tag == some t)
  guard (pending.isEmpty && seen.size == g.nodes.size)

/-- Check the complete signature once for an invocation. Empty arrays
have no elements from which to recover the type of their parameter. -/
def Layout.forCall (signature : DataVal) (prog : Program) (ty : Ty) (arity : Nat) : Option Layout := do
  guard (0 < arity && arity ≤ 12)
  let (_,g) ← Layout.decode signature
  let mut domains := #[]
  let mut result := ty
  for _ in [:arity] do
    let .arrow t [] rest := result | none
    domains := domains.push t
    result := rest
  g.check prog (result :: domains.toList)
  return g

/-- Arrays are first-order machine values, but cannot be stored as
DataVal. Walk values alongside both their machine type and their source
carrier, including unobserved fields and every element of an array. -/
private def accepts (g : Layout) (prog : Program) :
    Nat → Nat → Ty → Value → StateT Nat Option Unit
  | 0,_,_,_ => failure
  | depth+1,i,t,x => do
    let remaining+1 ← get | failure
    set remaining
    let some n := g.nodes[i]? | failure
    match t,x with
    | _,.lit l =>
      guard (l.ty == t && simple n.tag == some t)
      if let .int v := l then guard (n.tag == "Int" || (n.tag == "Nat" && v ≥ 0))
    | .array elem,.arr vs =>
      let [j] := n.params | failure
      guard (n.tag == "Array" && n.branches.isEmpty && vs.size ≤ remaining)
      for v in vs do accepts g prog depth j elem v
    | .adt id params,.con actual k fields =>
      guard (actual == id && n.tag == id)
      let some decl := prog.type? id | failure
      let some c := decl.ctors[k]? | failure
      let some row := n.branches[k]? | failure
      let types := c.inst params
      guard (row.length == types.length && fields.length == row.length && row.length ≤ remaining)
      for j in row, field in fields, ty in types do accepts g prog depth j ty field
    | _,_ => failure

/-- Root zero is the result. Count occurrences, including repeated
subtrees, to bound both input checking and serialization of results. -/
def Layout.validValue (g : Layout) (prog : Program) (root : Nat) (ty : Ty) (x : Value) : Bool :=
  match g.roots[root]? with
  | some i => ((accepts g prog 128 i ty x).run 16384).isSome
  | none => false

end LeanElab.Structural
