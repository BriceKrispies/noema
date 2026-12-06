import NynPlugin.SpirvKir
/-!
# `NynPlugin.SpirvArena`: nyn's type arena queries and the std140 layout derivation (WG-6399)

Pure functions over the dump's type table: `underlying`, the governing kind, the flag fields, the record and
array structure the device lowering walks, and `derive` (nyn's `nyn_semantics::std140`): the block layout a
`uniform`, `push` or `storage` resource lowers to.  Nothing here allocates an id; the lowering
(`NynPlugin.SpirvLower`) asks and then declares.
-/
namespace NynPlugin
namespace Spv

abbrev Arena := Array KType

/-- Type kinds, the numbers of the dump's vocabulary. -/
def kStruct : Nat := 5
def kArray : Nat := 2
def kPointer : Nat := 1
def kInstance : Nat := 10
def kDistinct : Nat := 11
def kRange : Nat := 15

/-- Primitive codes. -/
def pMask : Nat := 0
def pI32 : Nat := 3
def pI64 : Nat := 4
def pU32 : Nat := 9
def pU64 : Nat := 10
def pF32 : Nat := 14
def pVoid : Nat := 18
def pNever : Nat := 19

def flagBit (t : KType) (bit : Nat) : Bool := (t.flags / 2 ^ bit) % 2 == 1

def KType.isDeviceResource (t : KType) : Bool := flagBit t 8
def KType.resourceKind (t : KType) : Nat := (t.flags / 65536) % 16
def KType.format (t : KType) : Nat := (t.flags / 1048576) % 64
def KType.isVector (t : KType) : Bool := flagBit t 27
def KType.isMatrix (t : KType) : Bool := flagBit t 28
def KType.isInclusive (t : KType) : Bool := flagBit t 3
def KType.isReference (t : KType) : Bool := flagBit t 12
def KType.isConst (t : KType) : Bool := flagBit t 0
def KType.isSubstituted (t : KType) : Bool := flagBit t 4

def kindOf (a : Arena) (i : Nat) : Nat := match a[i]? with | some t => t.kind | none => 13

/-- Peel every `distinct` wrapper. -/
def underlying (a : Arena) (i : Nat) : Nat := Id.run do
  let mut cur := i
  for _ in [0:a.size + 1] do
    match a[cur]? with
    | some t =>
      if t.kind == kDistinct then
        match t.target with
        | some x => cur := x
        | none => return cur
      else return cur
    | none => return cur
  return cur

def governingKind (a : Arena) (i : Nat) : Nat :=
  let own := kindOf a i
  if own == kInstance then (match a[i]? >>= (·.target) with | some t => kindOf a t | none => own) else own

def primitiveOf (a : Arena) (i : Nat) : Option Nat := (a[underlying a i]?) >>= (·.prim)

def isRecord (a : Arena) (i : Nat) : Bool :=
  let k := kindOf a i
  k == kStruct || (k == kInstance && match a[i]? with
    | some t => !t.isDeviceResource && !t.members.isEmpty
    | none => false)

def isComposite (a : Arena) (i : Nat) : Bool := isRecord a i || kindOf a i == kArray

/-- The referent of a `reference` pointer, with whether it is shared (const). -/
def referenceOf (a : Arena) (i : Nat) : Option (Nat × Bool) :=
  match a[i]? with
  | some t => if t.kind == kPointer && t.isReference then (t.target.map fun x => (x, t.isConst)) else none
  | none => none

def indexedParts (a : Arena) (i : Nat) : List (Nat × Nat) :=
  match a[i]? with
  | none => []
  | some t =>
    if kindOf a i == kArray then (match t.target with | some e => [(underlying a e, 0)] | none => [])
    else (t.members.toList.zipIdx.map fun (m, k) => (underlying a m.ty, k))

def recordLevels (a : Arena) (i : Nat) (limit : Nat) : List (List Nat) := Id.run do
  let root := underlying a i
  let mut level : List Nat := if isComposite a root then [root] else []
  let mut out : List (List Nat) := []
  for _ in [0:limit] do
    if level.isEmpty then break
    out := out ++ [level]
    level := (level.map fun r => (indexedParts a r).map (·.1)).flatten.filter (isComposite a)
  return out

def nestLimit : Nat := 8
def nesting (a : Arena) (i : Nat) : List (List Nat) := recordLevels a i nestLimit
def tooDeep (a : Arena) (i : Nat) : Bool := (recordLevels a i (nestLimit + 1)).length > nestLimit

/-- `nyn_semantics::std140::matrix_columns`. -/
def matrixColumns (a : Arena) (i : Nat) : Option Nat :=
  match a[underlying a i]? with
  | none => none
  | some t =>
    if !t.isMatrix then none else
    let cols := t.members.toList.map fun m => underlying a m.ty
    let lanes := cols.map fun c => match a[c]? with
      | some ct => if ct.isVector then ct.members.size else 0
      | none => 0
    let first := lanes.headD 0
    let floats := cols.all fun c => match a[c]? with
      | some ct => ct.members.toList.all fun m => primitiveOf a m.ty == some pF32
      | none => false
    if floats && (cols.length == 3 || cols.length == 4) && (first == 3 || first == 4)
        && lanes.all (· == first) then some cols.length else none

/-- The payload of a `uniform(T)` or `push(T)` resource. -/
def resourcePayload (a : Arena) (i : Nat) : Option Nat :=
  match a[underlying a i]? with
  | none => none
  | some t =>
    if t.isDeviceResource && t.kind == kInstance && t.isSubstituted && t.members.size == 1
        && (t.resourceKind == 0 || t.resourceKind == 3) then (t.members[0]?).map (·.ty) else none

/-- Device resource kinds. -/
def rUniform : Nat := 0
def rStorage : Nat := 1
def rWorkgroup : Nat := 2
def rPush : Nat := 3
def rSampler : Nat := 12
def rSamplerComparison : Nat := 13

def resourceKindOf (a : Arena) (i : Nat) : Option Nat :=
  match a[underlying a i]? with
  | some t => if t.isDeviceResource then some t.resourceKind else none
  | none => none

/-- (dim, depth, arrayed, sampled) of an image kind. -/
def imageShape (kind : Nat) : Option (Nat × Nat × Nat × Nat) :=
  match kind with
  | 4 => some (1, 0, 0, 1) | 5 => some (1, 0, 1, 1) | 6 => some (2, 0, 0, 1) | 7 => some (3, 0, 0, 1)
  | 8 => some (1, 1, 0, 1) | 9 => some (1, 0, 0, 2) | 10 => some (1, 0, 1, 2) | 11 => some (2, 0, 0, 2)
  | 14 => some (1, 1, 1, 1) | 15 => some (3, 0, 1, 1)
  | _ => none

def isArrayable (k : Nat) : Bool := (imageShape k).isSome || k == rSampler || k == rSamplerComparison

def bindingArray (a : Arena) (i : Nat) : Option (Nat × Nat) :=
  match a[underlying a i]? with
  | some t =>
    if t.kind == kArray then
      match t.target with
      | some e => if t.length > 0 && (match resourceKindOf a e with | some k => isArrayable k | none => false)
                  then some (e, t.length) else none
      | none => none
    else none
  | none => none

def isHandleKind (k : Nat) : Bool := k != rUniform && k != rPush

def isHandle (a : Arena) (i : Nat) : Bool :=
  (match resourceKindOf a i with | some k => isHandleKind k | none => false) || (bindingArray a i).isSome

def isBlock (a : Arena) (i : Nat) : Bool :=
  match resourceKindOf a i with | some k => !isHandleKind k | none => false

def isResource (a : Arena) (i : Nat) : Bool := (resourcePayload a i).isSome && isBlock a i

def argument (a : Arena) (i n : Nat) : Option Nat := (a[underlying a i]?) >>= fun t => t.args[n]?

def integerWidth (a : Arena) (i : Nat) : Nat :=
  match primitiveOf a i with
  | some p => if p == pU64 || p == pI64 then 64 else if p == pU32 || p == pI32 then 32 else 0
  | none => 0

/-! ## std140 / std430 layout -/

/-- Node kinds of a layout. -/
def lScalar : Nat := 0
def lRecord : Nat := 1
def lArray : Nat := 2
def lVector : Nat := 3
def lMatrix : Nat := 4

structure LNode where
  kind : Nat
  ty : Nat
  prim : Option Nat
  size : Nat
  align : Nat
  stride : Nat
  length : Nat
  children : Array Nat
  offsets : Array Nat
  deriving Inhabited

structure Layout where
  nodes : Array LNode
  root : Nat

def roundUp (v a : Nat) : Nat := let a := max a 1; (v + a - 1) / a * a

def Layout.kind (l : Layout) (nd : Nat) : Nat := match l.nodes[nd]? with | some n => n.kind | none => lScalar
def Layout.typeOf (l : Layout) (nd : Nat) : Option Nat := (l.nodes[nd]?).map (·.ty)
def Layout.isAggregate (k : Nat) : Bool := k == lRecord || k == lVector || k == lMatrix
def Layout.member (l : Layout) (nd i : Nat) : Option Nat :=
  match l.nodes[nd]? with
  | some n => if Layout.isAggregate n.kind then n.children[i]? else none
  | none => none
def Layout.count (l : Layout) (nd : Nat) : Option Nat :=
  (l.nodes[nd]?).map fun n => if n.kind == lArray then n.length else n.children.size
def Layout.memberOffset (l : Layout) (nd i : Nat) : Option Nat :=
  match l.nodes[nd]? with
  | some n => if Layout.isAggregate n.kind then n.offsets[i]? else none
  | none => none
def Layout.element (l : Layout) (nd : Nat) : Option Nat :=
  match l.nodes[nd]? with | some n => if n.kind == lArray then n.children[0]? else none | none => none
def Layout.stride? (l : Layout) (nd : Nat) : Option Nat :=
  match l.nodes[nd]? with | some n => if n.kind == lArray then some n.stride else none | none => none
def Layout.length? (l : Layout) (nd : Nat) : Option Nat :=
  match l.nodes[nd]? with | some n => if n.kind == lArray then some n.length else none | none => none
def Layout.size (l : Layout) : Nat := match l.nodes[l.root]? with | some n => n.size | none => 0
def Layout.align (l : Layout) : Nat := match l.nodes[l.root]? with | some n => n.align | none => 0

def isWide (p : Nat) : Bool := p == pU64 || p == pI64

/-- Whether a primitive is a device scalar in `space` (0 uniform, 1 storage). -/
def primitiveOk (p space : Nat) : Bool :=
  p == pF32 || p == pI32 || p == pU32 || (space == 1 && isWide p)

/-- What `children_of` describes: kind, child types, array length, primitive. -/
def childrenOf (a : Arena) (i space : Nat) : Except String (Nat × Array Nat × Nat × Option Nat) :=
  match a[i]? with
  | none => .error "a type the front end could not resolve"
  | some t =>
    let kind := governingKind a i
    let resource := t.isDeviceResource
    let vector := t.isVector
    let members := t.members.map (·.ty)
    let matrix := (matrixColumns a i).isSome
    let record := kind == kStruct && !resource && !vector && !matrix
    let array := kind == kArray
    let lanes := members.size
    if resource then .error "a resource inside a payload"
    else if vector then
      if lanes == 2 || lanes == 3 || lanes == 4 then .ok (lVector, members, 0, none)
      else .error "a device vector of other than two, three or four components"
    else if matrix then .ok (lMatrix, members, 0, none)
    else if record then
      if members.isEmpty then .error "a record with no members" else .ok (lRecord, members, 0, none)
    else if array then
      if t.length == 0 then .error "a zero-length array"
      else .ok (lArray, (t.target.map fun x => #[x]).getD #[], t.length, none)
    else match t.prim with
      | some p => if primitiveOk p space then .ok (lScalar, #[], 0, some p) else .error "a primitive with no device scalar here"
      | none => .error "a type with no std140 representation"

def sizeNode (nodes : Array LNode) (nd space : Nat) : Array LNode := Id.run do
  let n := (nodes[nd]?.getD default)
  let sizes : List (Nat × Nat) := n.children.toList.map fun c => ((nodes[c]?.getD default).size, (nodes[c]?.getD default).align)
  let aggAlign (al : Nat) : Nat := if space == 0 then roundUp al 16 else al
  let elementAlign := match sizes.head? with | some (_, al) => aggAlign al | none => 16
  let stride := match sizes.head? with | some (s, _) => roundUp s elementAlign | none => 0
  let recordAlign := aggAlign (sizes.foldl (fun acc (_, al) => max acc al) 1)
  let mut offs : Array Nat := #[]
  let mut cursor := 0
  for (s, al) in sizes do
    let o := roundUp cursor al
    offs := offs.push o
    cursor := o + s
  let vectorAlign := if sizes.length == 2 then 8 else 16
  let scalarSize := if n.prim.any isWide then 8 else 4
  let (size, align) :=
    if n.kind == lScalar then (scalarSize, scalarSize)
    else if n.kind == lArray then (n.length * stride, elementAlign)
    else if n.kind == lVector then (cursor, vectorAlign)
    else (roundUp cursor recordAlign, recordAlign)
  let n' := { n with size := size, align := align, stride := if n.kind == lArray then stride else 0,
                     offsets := if n.kind == lArray then #[] else offs }
  return nodes.setIfInBounds nd n'

structure Visit where
  ty : Nat
  slot : Nat

/-- `derive_in`: the layout of `ty` in `space` (0 std140 uniform, 1 std430 storage). -/
def deriveIn (a : Arena) (ty space : Nat) : Except String Layout := Id.run do
  let placeholder (t : Nat) : LNode :=
    { kind := lScalar, ty := t, prim := none, size := 0, align := 0, stride := 0, length := 0, children := #[], offsets := #[] }
  let mut nodes : Array LNode := #[placeholder ty]
  let mut stack : List Visit := [{ ty := ty, slot := 0 }]
  let mut refused : Option String := none
  for _ in [0:65536] do
    match stack with
    | [] => break
    | v :: rest =>
      if refused.isSome then break
      stack := rest
      let u := underlying a v.ty
      let distinct := (a[v.ty]?).any fun t => t.kind == kDistinct
      let aggregate := let k := governingKind a u; k == kStruct || k == kArray || k == kInstance
      if distinct && aggregate then
        refused := some "a distinct record or array"
      else match childrenOf a u space with
        | .error r => refused := some r
        | .ok (kind, children, length, prim) =>
          let first := nodes.size
          let slots := children.toList.zipIdx.map fun (_, k) => first + k
          for c in children do nodes := nodes.push (placeholder c)
          nodes := nodes.modify v.slot fun n =>
            { n with kind := kind, ty := u, prim := prim, length := length, children := slots.toArray }
          let pushed := (children.toList.zip slots).map fun (c, s) => { ty := c, slot := s : Visit }
          stack := pushed ++ stack
  if !stack.isEmpty && refused.isNone then refused := some "too many nodes"
  match refused with
  | some r => return .error r
  | none =>
    for k in [0:nodes.size] do
      nodes := sizeNode nodes (nodes.size - 1 - k) space
    return .ok { nodes := nodes, root := 0 }

def blockLimit : Nat := 16384

def deriveBlock (a : Arena) (payload : Nat) : Except String Layout :=
  match deriveIn a payload 0 with
  | .error e => .error e
  | .ok l =>
    if l.kind l.root != lRecord then .error "not a structure"
    else if l.size > blockLimit then .error "a block larger than 16384 bytes" else .ok l

/-- Whether a layout node is, or is an array of, a matrix. -/
def holdsMatrix (l : Layout) : Nat -> Nat -> Bool
  | 0, _ => false
  | fuel + 1, nd =>
    l.kind nd == lMatrix || (match l.element nd with | some e => l.kind nd == lArray && holdsMatrix l fuel e | none => false)

end Spv
end NynPlugin
