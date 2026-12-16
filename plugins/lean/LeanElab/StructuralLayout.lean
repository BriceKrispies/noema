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

def Layout.decode (v : DataVal) : Option (DataVal × Layout) := do
  let .con t 0 [ids,roots,fields] := v | none
  guard (t == scopeTy)
  let nodes ← (← SourceSeq.unpack fields).toArray.mapM fun n => do
    let .con u 0 [.lit (.str tag),ps,rows] := n | none
    guard (u == nodeTy)
    let cs ← (← SourceSeq.unpack rows).mapM readIndices
    return Shape.mk tag (← readIndices ps) cs
  let g := Layout.mk (← readIndices roots) nodes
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
  guard (g.nodes.size ≤ 512)
  let mut pending ← pair g.roots ts
  let mut seen : Std.HashMap Nat Ty := {}
  for _ in [:4096] do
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
      guard (id == n.tag && decl.ctors.length == n.branches.length)
      pending := (← pair n.params args) ++ pending
      for c in decl.ctors, row in n.branches do
        pending := (← pair row (c.inst args)) ++ pending
    | .array elem =>
      guard (n.tag == "Array" && n.branches.isEmpty)
      pending := (← pair n.params [elem]) ++ pending
    | _ =>
      guard (n.params.isEmpty && n.branches.isEmpty && simple n.tag == some t)
  guard (pending.isEmpty && seen.size == g.nodes.size)

private def accepts (g : Layout) : Nat → Nat → DataVal → Bool
  | 0,_,_ => false
  | depth+1,i,x => Id.run do
    let some n := g.nodes[i]? | return false
    match x with
    | .lit (.int v) => return n.tag == "Int" || (n.tag == "Nat" && v ≥ 0)
    | .lit l => return simple n.tag == some l.ty
    | .con id k fields =>
      let some indices := n.branches[k]? | return false
      return id == n.tag && indices.length == fields.length &&
        (indices.zip fields).all (fun (j,f) => accepts g depth j f)

/-- Called in addition to the machine's ordinary DataVal type check. -/
def validInput (signature : DataVal) (i : Nat) (x : DataVal) : Bool := Id.run do
  let some (_,g) := Layout.decode signature | return false
  let some root := g.roots[i + 1]? | return false
  return accepts g 128 root x

end LeanElab.Structural
