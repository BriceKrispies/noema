import NynPlugin.SpirvAccess
/-!
# `NynPlugin.SpirvDevice`: the device operations (WG-6399)

`spv_device.rs` as Noema definitions: the 114 `@device_operation` spellings of nyn's gpu library and what
each lowers to (storage and workgroup memory with bounds guards, atomics, barriers, images, samplers,
derivatives, `discard`, the GLSL.std.450 and bit operations, matrix products, `march`).
-/
namespace NynPlugin
namespace Spv
open Codegen.Spirv

structure Call where
  node : Nat
  args : Array Nat
  children : Array Nat

def Call.arg (c : Call) (n : Nat) : Nat := c.args[n]?.getD 0
def Call.child (c : Call) (n : Nat) : Option Nat := c.children[n]?

def vectorTy (scalar count : Nat) : L Nat := declare Op.typeVector 0 [scalar, count]
def intConst (v : Nat) : L Nat := do constant (← intTy) v
def nullOf (t : Nat) : L Nat := declare Op.constantNull 1 [t]
def andOf (a b : Nat) : L Nat := do instruction Op.logicalAnd (← boolTy) [a, b]

def handleOfChild (child : Option Nat) : L (Option (Handle × Nat)) := do
  match child with
  | none => return none
  | some c =>
    match (← tyOfE c) with
    | none => return none
    | some t =>
      match (← handleOf t) with
      | some h => return some (h, t)
      | none => return none

def resultType (c : Call) : L Nat := do return (← deviceTy c.node).getD 0

def extInst (t instruction_ : Nat) (operands : List Nat) : L Nat := do
  let g ← glslId
  instruction Op.extInst t ([g, instruction_] ++ operands)

def glslCall (c : Call) (instruction_ : Nat) : L Nat := do
  let t ← resultType c
  extInst t instruction_ c.args.toList

def floatRemainder (c : Call) : L Nat := do
  let t ← resultType c
  let id ← instruction Op.fRem t [c.arg 0, c.arg 1]
  if !(← get).contract then emitSec secAnnotations Op.decorate [id, Enum.decNoContraction]
  return id

def underControlOrDivergent : L Bool := do
  let d := (((← body).flags / 8) % 2 == 1)
  return (← underControl) || d

def refuseIfDivergent (what : String) : L Unit := do
  if (← underControlOrDivergent) then refuse s!"{what} under data-dependent control"

def unaryBit (c : Call) (op : Nat) : L Nat := do
  refuseIfDivergent "a screen-space derivative"
  let t ← resultType c
  instruction op t [c.arg 0]

def firstLeadingBit (c : Call) : L Nat := do
  let signed := (← classOf c.node) == cSigned
  glslCall c (if signed then 74 else 75)

def bitFieldRange (offset count : Nat) : L (Nat × Nat) := do
  let uint ← uintTy
  let width ← uintConst 32
  let co ← extInst uint 38 [offset, width]
  let room ← instruction Op.iSub uint [width, co]
  let cc ← extInst uint 38 [count, room]
  return (co, cc)

def extractBits (c : Call) : L Nat := do
  let t ← resultType c
  let (offset, count) ← bitFieldRange (c.arg 1) (c.arg 2)
  let signed := (← classOf c.node) == cSigned
  instruction (if signed then Op.bitFieldSExtract else Op.bitFieldUExtract) t [c.arg 0, offset, count]

def insertBits (c : Call) : L Nat := do
  let t ← resultType c
  let (offset, count) ← bitFieldRange (c.arg 2) (c.arg 3)
  instruction Op.bitFieldInsert t [c.arg 0, c.arg 1, offset, count]

def dotProduct (c : Call) : L Nat := do
  let t ← resultType c
  instruction Op.dot t [c.arg 0, c.arg 1]

def matrixOp (c : Call) (op : Nat) : L Nat := do
  let t ← resultType c
  instruction op t c.args.toList

def laneType (a : Arena) (t : Nat) : Option Nat :=
  let u := underlying a t
  let vector := (a[u]?).any fun x => x.isVector
  let lane := ((a[u]?).bind fun x => x.members[0]?).map fun m => underlying a m.ty
  if vector then lane else some u

def laneClass (node : Nat) : L Nat := do
  let a ← arenaOf
  match (← tyOfE node) with
  | some t => match laneType a t with
    | some s => classOfTy s
    | none => pure cOther
  | none => pure cOther

def splatValue (c : Call) (t value : Nat) : L Nat := do
  let a ← arenaOf
  let lanes := match (← tyOfE c.node) with | some x => (a[x]?).map (·.members.size) |>.getD 0 | none => 0
  instruction Op.compositeConstruct t (List.replicate lanes value)

def mixValues (c : Call) : L Nat := do
  let t ← resultType c
  let tt ← match c.child 2 with | some ch => deviceTy ch | none => pure none
  let tv ← if tt == some t then pure (c.arg 2) else splatValue c t (c.arg 2)
  extInst t 46 [c.arg 0, c.arg 1, tv]

def clampValues (c : Call) : L Nat := do
  let t ← resultType c
  let cls ← laneClass c.node
  let i := if cls == cFloat then 43 else if cls == cUnsigned then 44 else 45
  extInst t i c.args.toList

/-! ### Storage -/

def elementPtr (buffer : Nat) (elementType : Option Nat) (index : Nat) : L Nat := do
  let laid ← match elementType with | some e => do pure ((← laidOut e).map (·.1)) | none => pure none
  let pointer ← declare Op.typePointer 0 [Enum.scStorageBuffer, laid.getD 0]
  let zeroC ← uintConst 0
  instruction Op.accessChain pointer [buffer, zeroC, index]

def inBuffer (buffer index : Nat) : L Nat := do
  let uint ← uintTy
  let length ← instruction Op.arrayLength uint [buffer, 0]
  instruction Op.uLessThan (← boolTy) [index, length]

def storageElement (c : Call) : L (Option Nat) := do
  let found ← handleOfChild (c.child 0)
  let ok := match found with | some (h, _) => h.kind == rStorage && h.count == 0 | none => false
  if !ok then refuse "a storage operation whose first argument is not a storage resource"
  match found with
  | some (_, t) => if ok then return argument (← arenaOf) t 0 else return none
  | none => return none

def storageLoad (c : Call) : L Nat := do
  let et ← storageElement c
  let t ← resultType c
  let fallback ← nullOf t
  let buffer := c.arg 0
  let index := c.arg 1
  let inside ← inBuffer buffer index
  guarded inside (some t) fallback do
    let p ← elementPtr buffer et index
    readElement p et Enum.scStorageBuffer

def storageStore (c : Call) : L Nat := do
  let et ← storageElement c
  let buffer := c.arg 0
  let index := c.arg 1
  let value := c.arg 2
  let when_ := c.arg 3
  let inside ← inBuffer buffer index
  let condition ← andOf inside when_
  guarded condition none 0 do
    let p ← elementPtr buffer et index
    writeElement p et Enum.scStorageBuffer value
    return 0

def storageLength (c : Call) : L Nat := do
  let _ ← storageElement c
  let uint ← uintTy
  instruction Op.arrayLength uint [c.arg 0, 0]

def lengthOfValue (c : Call) : L Nat := do
  let value ← match c.child 0 with | some ch => do pure ((← laneClass ch) == cFloat) | none => pure false
  if value then glslCall c 66 else storageLength c

def atomicOperands (kind : Nat) : L (Nat × Nat) := do
  let scope := if kind == rWorkgroup then Enum.scopeWorkgroup else Enum.scopeDevice
  return (← uintConst scope, ← uintConst Enum.semNone)

def signedForm (op cls : Nat) : Nat :=
  if cls == cSigned && op == Op.atomicUMin then Op.atomicSMin
  else if cls == cSigned && op == Op.atomicUMax then Op.atomicSMax else op

def atomicElement (_ : Call) (et : Option Nat) : L Nat := do
  let cls ← match et with | some t => classOfTy t | none => pure cOther
  if !(cls == cSigned || cls == cUnsigned) then refuse "an atomic on an element that is not an integer"
  let wide ← match et with
    | some t => do pure (match (← laidOut t) with | some (_, size, _) => size == 8 | none => false)
    | none => pure false
  if wide then require Enum.capInt64Atomics
  return cls

def storageAtomic (c : Call) (op : Nat) : L Nat := do
  let et ← storageElement c
  let cls ← atomicElement c et
  let t ← resultType c
  let fallback ← nullOf t
  let buffer := c.arg 0
  let index := c.arg 1
  let value := c.arg 2
  let when_ := c.arg 3
  let inside ← inBuffer buffer index
  let condition ← andOf inside when_
  let (scope, semantics) ← atomicOperands rStorage
  guarded condition (some t) fallback do
    let p ← elementPtr buffer et index
    instruction (signedForm op cls) t [p, scope, semantics, value]

def storageCompareExchange (c : Call) : L Nat := do
  let et ← storageElement c
  let _ ← atomicElement c et
  let t ← resultType c
  let fallback ← nullOf t
  let buffer := c.arg 0
  let index := c.arg 1
  let compare := c.arg 2
  let value := c.arg 3
  let when_ := c.arg 4
  let inside ← inBuffer buffer index
  let condition ← andOf inside when_
  let (scope, semantics) ← atomicOperands rStorage
  guarded condition (some t) fallback do
    let p ← elementPtr buffer et index
    instruction Op.atomicCompareExchange t [p, scope, semantics, semantics, value, compare]

def storageAtomicLoad (c : Call) : L Nat := do
  let et ← storageElement c
  let _ ← atomicElement c et
  let t ← resultType c
  let fallback ← nullOf t
  let buffer := c.arg 0
  let index := c.arg 1
  let inside ← inBuffer buffer index
  let (scope, semantics) ← atomicOperands rStorage
  guarded inside (some t) fallback do
    let p ← elementPtr buffer et index
    instruction Op.atomicLoad t [p, scope, semantics]

def storageAtomicStore (c : Call) : L Nat := do
  let et ← storageElement c
  let _ ← atomicElement c et
  let buffer := c.arg 0
  let index := c.arg 1
  let value := c.arg 2
  let when_ := c.arg 3
  let inside ← inBuffer buffer index
  let condition ← andOf inside when_
  let (scope, semantics) ← atomicOperands rStorage
  guarded condition none 0 do
    let p ← elementPtr buffer et index
    emitF Op.atomicStore [p, scope, semantics, value]
    return 0

/-! ### Workgroup memory -/

def groupElement (c : Call) : L (Option Nat × Nat) := do
  let found ← handleOfChild (c.child 0)
  let ok := match found with | some (h, _) => h.kind == rWorkgroup | none => false
  if !ok then refuse "a workgroup operation whose first argument is not a workgroup resource"
  let a ← arenaOf
  let array := match found with
    | some (h, t) => if h.kind == rWorkgroup then ((a[underlying a t]?).bind fun (x : KType) => x.members[0]?).map (fun (m : KMember) => m.ty) else none
    | none => none
  let entry : Option KType := array.bind fun x => a[underlying a x]?
  return (entry.bind (·.target), (entry.map (fun (e : KType) => e.length)).getD 0)

def groupPointer (memory : Nat) (et : Option Nat) (index : Nat) : L Nat := do
  let value ← match et with | some t => do pure ((← ty t).getD 0) | none => pure 0
  let pointer ← declare Op.typePointer 0 [Enum.scWorkgroup, value]
  instruction Op.accessChain pointer [memory, index]

def inGroup (length index : Nat) : L Nat := do
  let bound ← uintConst length
  instruction Op.uLessThan (← boolTy) [index, bound]

def judgeBarrier (node : Nat) : L Unit := do
  let _ := node
  let stepped := (((← body).flags / 4) % 2 == 1)
  if stepped then refuse "a barrier in a body reached through a domain operation's step"
  refuseIfDivergent "a workgroup barrier"
  if !(← get).isCompute then refuse "a barrier in a vertex or fragment kernel"

def emitBarrier (memory : Nat) : L Nat := do
  let execution ← uintConst Enum.scopeWorkgroup
  let scope ← uintConst (if memory == Enum.semUniformMemory then Enum.scopeDevice else Enum.scopeWorkgroup)
  let semantics ← uintConst (Enum.semAcquireRelease + memory)
  emitF Op.controlBarrier [execution, scope, semantics]
  return 0

def barrier (c : Call) (memory : Nat) : L Nat := do
  judgeBarrier c.node
  emitBarrier memory

def groupLoad (c : Call) : L Nat := do
  let (et, length) ← groupElement c
  let t ← resultType c
  let fallback ← nullOf t
  let memory := c.arg 0
  let index := c.arg 1
  let inside ← inGroup length index
  guarded inside (some t) fallback do
    let p ← groupPointer memory et index
    instruction Op.load t [p]

def groupUniformLoad (c : Call) : L Nat := do
  let (et, length) ← groupElement c
  let t ← resultType c
  let fallback ← nullOf t
  let memory := c.arg 0
  let index := c.arg 1
  judgeBarrier c.node
  let _ ← emitBarrier Enum.semWorkgroupMemory
  let inside ← inGroup length index
  let value ← guarded inside (some t) fallback do
    let p ← groupPointer memory et index
    instruction Op.load t [p]
  let _ ← emitBarrier Enum.semWorkgroupMemory
  return value

def groupStore (c : Call) : L Nat := do
  let (et, length) ← groupElement c
  let memory := c.arg 0
  let index := c.arg 1
  let value := c.arg 2
  let when_ := c.arg 3
  let inside ← inGroup length index
  let condition ← andOf inside when_
  guarded condition none 0 do
    let p ← groupPointer memory et index
    emitF Op.store [p, value]
    return 0

def groupAtomic (c : Call) (op : Nat) : L Nat := do
  let (et, length) ← groupElement c
  let cls ← atomicElement c et
  let t ← resultType c
  let fallback ← nullOf t
  let memory := c.arg 0
  let index := c.arg 1
  let value := c.arg 2
  let when_ := c.arg 3
  let inside ← inGroup length index
  let condition ← andOf inside when_
  let (scope, semantics) ← atomicOperands rWorkgroup
  guarded condition (some t) fallback do
    let p ← groupPointer memory et index
    instruction (signedForm op cls) t [p, scope, semantics, value]

/-! ### Images and samplers -/

def imageOf (c : Call) (n : Nat) : L (Nat × Option (Handle × Nat)) := do
  let found ← handleOfChild (c.child n)
  let pointee := match found with | some (h, _) => h.pointee | none => 0
  let pointer := c.arg n
  let loaded ← instruction Op.load pointee [pointer]
  let s ← get
  if s.nonuniform.contains pointer || (s.bindingArrays && !s.globals.contains pointer) then
    emitSec secAnnotations Op.decorate [loaded, Enum.decNonUniform]
  return (loaded, found)

def sampledScalar (found : Option (Handle × Nat)) : L Nat := do
  match found with
  | some (_, t) =>
    match argument (← arenaOf) t 0 with
    | some s => return (← ty s).getD 0
    | none => return 0
  | none => return 0

def intVector (values : List Nat) : L Nat := do
  let i ← intTy
  let t ← vectorTy i values.length
  instruction Op.compositeConstruct t values

def clampCoordinates (coordinates : List Nat) (extents inside : Nat) : L (List Nat × Nat) := do
  let int ← intTy
  let boolean ← boolTy
  let zeroC ← intConst 0
  let mut clamped : List Nat := []
  let mut all := inside
  let mut k := 0
  for x in coordinates do
    let extent ← instruction Op.compositeExtract int [extents, k]
    let low ← instruction Op.sGreaterThanEqual boolean [x, zeroC]
    let high ← instruction Op.sLessThan boolean [x, extent]
    let ok ← instruction Op.logicalAnd boolean [low, high]
    clamped := clamped ++ [← instruction Op.select int [ok, x, zeroC]]
    all ← instruction Op.logicalAnd boolean [all, ok]
    k := k + 1
  return (clamped, all)

def texelRecord (c : Call) (fetched scalar : Nat) (inside : Option Nat) : L Nat := do
  let t ← resultType c
  let zeroC ← nullOf scalar
  let mut parts : List Nat := []
  for k in [0:4] do
    let part ← instruction Op.compositeExtract scalar [fetched, k]
    match inside with
    | some i => parts := parts ++ [← instruction Op.select scalar [i, part, zeroC]]
    | none => parts := parts ++ [part]
  instruction Op.compositeConstruct t parts

def texel (c : Call) (dims : Nat) (depth : Bool) : L Nat := do
  require Enum.capImageQuery
  let (loaded, found) ← imageOf c 0
  let scalar ← if depth then floatTy else sampledScalar found
  let int ← intTy
  let boolean ← boolTy
  let level0 := c.arg (dims + 1)
  let levels ← instruction Op.imageQueryLevels int [loaded]
  let zeroC ← intConst 0
  let low ← instruction Op.sGreaterThanEqual boolean [level0, zeroC]
  let high ← instruction Op.sLessThan boolean [level0, levels]
  let levelOk ← instruction Op.logicalAnd boolean [low, high]
  let level ← instruction Op.select int [levelOk, level0, zeroC]
  let extentType ← vectorTy int dims
  let extents ← instruction Op.imageQuerySizeLod extentType [loaded, level]
  let coordinates := (List.range dims).map fun k => c.arg (k + 1)
  let (clamped, inside) ← clampCoordinates coordinates extents levelOk
  let coordinate ← intVector clamped
  let vec4 ← vectorTy scalar 4
  let fetched ← instruction Op.imageFetch vec4 [loaded, coordinate, Enum.imgLod, level]
  if depth then
    let first ← instruction Op.compositeExtract scalar [fetched, 0]
    let none_ ← nullOf scalar
    instruction Op.select scalar [inside, first, none_]
  else texelRecord c fetched scalar (some inside)

def extentRecord (c : Call) (extents dims : Nat) : L Nat := do
  let uint ← uintTy
  let t ← resultType c
  let mut parts : List Nat := []
  for k in [0:dims] do parts := parts ++ [← instruction Op.compositeExtract uint [extents, k]]
  instruction Op.compositeConstruct t parts

def sizeOp (c : Call) (dims : Nat) : L Nat := do
  require Enum.capImageQuery
  let (loaded, _) ← imageOf c 0
  let int ← intTy
  let boolean ← boolTy
  let level0 := c.arg 1
  let levels ← instruction Op.imageQueryLevels int [loaded]
  let zeroC ← intConst 0
  let low ← instruction Op.sGreaterThanEqual boolean [level0, zeroC]
  let high ← instruction Op.sLessThan boolean [level0, levels]
  let ok ← instruction Op.logicalAnd boolean [low, high]
  let level ← instruction Op.select int [ok, level0, zeroC]
  let uint ← uintTy
  let t ← vectorTy uint dims
  let extents ← instruction Op.imageQuerySizeLod t [loaded, level]
  extentRecord c extents dims

def levelsOp (c : Call) : L Nat := do
  require Enum.capImageQuery
  let (loaded, _) ← imageOf c 0
  let uint ← uintTy
  instruction Op.imageQueryLevels uint [loaded]

def imageSize (c : Call) (dims : Nat) : L Nat := do
  require Enum.capImageQuery
  let (loaded, _) ← imageOf c 0
  let uint ← uintTy
  let t ← vectorTy uint dims
  let extents ← instruction Op.imageQuerySize t [loaded]
  extentRecord c extents dims

def imageCoordinates (c : Call) (loaded dims : Nat) : L (Nat × Nat) := do
  require Enum.capImageQuery
  let int ← intTy
  let t ← vectorTy int dims
  let extents ← instruction Op.imageQuerySize t [loaded]
  let coordinates := (List.range dims).map fun k => c.arg (k + 1)
  let boolean ← boolTy
  let yes ← declare Op.constantTrue 1 [boolean]
  let (clamped, inside) ← clampCoordinates coordinates extents yes
  return (← intVector clamped, inside)

def imageLoad (c : Call) (dims : Nat) : L Nat := do
  let (loaded, found) ← imageOf c 0
  let scalar ← sampledScalar found
  let (coordinate, inside) ← imageCoordinates c loaded dims
  let vec4 ← vectorTy scalar 4
  let read ← instruction Op.imageRead vec4 [loaded, coordinate]
  texelRecord c read scalar (some inside)

def imageStore (c : Call) (dims : Nat) : L Nat := do
  let (loaded, found) ← imageOf c 0
  let scalar ← sampledScalar found
  let (coordinate, inside) ← imageCoordinates c loaded dims
  let texelV := c.arg (dims + 1)
  let when_ := c.arg (dims + 2)
  let mut parts : List Nat := []
  for k in [0:4] do parts := parts ++ [← instruction Op.compositeExtract scalar [texelV, k]]
  let vec4 ← vectorTy scalar 4
  let value ← instruction Op.compositeConstruct vec4 parts
  let condition ← andOf inside when_
  guarded condition none 0 do
    emitF Op.imageWrite [loaded, coordinate, value]
    return 0

def sampledImage (c : Call) : L Nat := do
  let (texture, found) ← imageOf c 0
  let (sampler, _) ← imageOf c 1
  let imageType := match found with | some (h, _) => h.pointee | none => 0
  let t ← declare Op.typeSampledImage 0 [imageType]
  let made ← instruction Op.sampledImage t [texture, sampler]
  let s ← get
  if s.nonuniform.contains (c.arg 0) || (s.bindingArrays && !s.globals.contains (c.arg 0)) then
    emitSec secAnnotations Op.decorate [made, Enum.decNonUniform]
  return made

def floatCoordinates (c : Call) (from_ n : Nat) (layer : Option Nat) : L Nat := do
  let float ← floatTy
  let mut parts : List Nat := []
  for k in [from_:from_ + n] do
    let value := c.arg k
    if layer == some k then parts := parts ++ [← instruction Op.convertSToF float [value]]
    else parts := parts ++ [value]
  let t ← vectorTy float n
  instruction Op.compositeConstruct t parts

def sampleLevel (c : Call) (dims : Nat) (arrayed : Bool) : L Nat := do
  let image ← sampledImage c
  let layer := if arrayed then some (2 + dims - 1) else none
  let coordinate ← floatCoordinates c 2 dims layer
  let float ← floatTy
  let vec4 ← vectorTy float 4
  let level := c.arg (2 + dims)
  let value ← instruction Op.imageSampleExplicitLod vec4 [image, coordinate, Enum.imgLod, level]
  texelRecord c value float none

def sampleImplicit (c : Call) : L Nat := do
  if !(← get).isFragment then refuse "sample outside a fragment kernel"
  refuseIfDivergent "an implicit-level sample"
  let image ← sampledImage c
  let coordinate ← floatCoordinates c 2 2 none
  let float ← floatTy
  let vec4 ← vectorTy float 4
  let value ← instruction Op.imageSampleImplicitLod vec4 [image, coordinate]
  texelRecord c value float none

def sampleGrad (c : Call) (dims : Nat) : L Nat := do
  let image ← sampledImage c
  let coordinate ← floatCoordinates c 2 dims none
  let ddx ← floatCoordinates c (2 + dims) dims none
  let ddy ← floatCoordinates c (2 + 2 * dims) dims none
  let float ← floatTy
  let vec4 ← vectorTy float 4
  let value ← instruction Op.imageSampleExplicitLod vec4 [image, coordinate, Enum.imgGrad, ddx, ddy]
  texelRecord c value float none

def derivative (c : Call) (op : Nat) : L Nat := do
  if !(← get).isFragment then refuse "a derivative outside a fragment kernel"
  let t ← resultType c
  instruction op t [c.arg 0]

def discardOp (c : Call) : L Nat := do
  if !(← get).isFragment then refuse "discard outside a fragment kernel"
  discardWhen (c.arg 0)
  return 0

def gatherOp (c : Call) : L Nat := do
  let component ← match c.child 4 with
    | some k => do
      let kk ← kindE k
      let iv ← immE k
      pure (if kk == 2 then some iv else none)
    | none => pure none
  let channel := match component with | some k => k ≥ 0 && k < 4 | none => false
  if !channel then refuse "gather's component is not an integer literal from 0 to 3"
  let image ← sampledImage c
  let coordinate ← floatCoordinates c 2 2 none
  let float ← floatTy
  let vec4 ← vectorTy float 4
  let value ← instruction Op.imageGather vec4 [image, coordinate, c.arg 4]
  texelRecord c value float none

def sampleCompare (c : Call) : L Nat := do
  let image ← sampledImage c
  let coordinate ← floatCoordinates c 2 2 none
  let float ← floatTy
  let zeroC ← constant float 0
  instruction Op.imageSampleDrefExplicitLod float [image, coordinate, c.arg 4, Enum.imgLod, zeroC]

def textureAt (c : Call) : L Nat := do
  let found ← handleOfChild (c.child 0)
  let ok := match found with | some (h, _) => h.count > 0 | none => false
  if !ok then refuse "texture_at whose first argument is not a fixed array of resources"
  let elementType ← tyOfE c.node
  let element ← match elementType with | some t => handleOf t | none => pure none
  let pointerType := match element with | some h => h.pointer | none => 0
  let count := match found with | some (h, _) => h.count | none => 1
  let uint ← uintTy
  let boolean ← boolTy
  let last ← uintConst (count - 1)
  let index := c.arg 1
  let inside ← instruction Op.uLessThanEqual boolean [index, last]
  let clamped ← instruction Op.select uint [inside, index, last]
  emitSec secAnnotations Op.decorate [clamped, Enum.decNonUniform]
  let pointer ← instruction Op.accessChain pointerType [c.arg 0, clamped]
  emitSec secAnnotations Op.decorate [pointer, Enum.decNonUniform]
  modify fun s => { s with nonuniform := s.nonuniform.insert pointer }
  return pointer

/-! ### march -/

def boundFunction (name : Option String) : L Nat := do
  let f ← match name with | some n => calleeOfName n | none => pure none
  if f.isNone then refuse "a march step or predicate this build cannot resolve to exactly one Nyn body"
  return f.getD 0

def arityOf (f : Nat) : L Nat := do return ((← get).arities[f]?).getD 0

def callFunction (t function state : Nat) (env : List (Nat × Nat)) : L Nat := do
  let (target, passed) ← callTarget function env
  instruction Op.functionCall t ([target, state] ++ passed)

def marchOp (c : Call) : L Nat := do
  if c.children.size < 3 then refuse "march takes its state and count after its callee"
  let site := (← ex c.node).site.march
  if site.isNone then refuse "a march whose specialised body the build does not show calling exactly one step and one predicate"
  let step ← boundFunction (site.map (·.1))
  let predicate ← boundFunction (site.map (·.2))
  let stepArity := (← arityOf step) - 1
  let predicateArity := (← arityOf predicate) - 1
  let mut captured : List (Nat × Nat) := []
  for (v, ch) in (c.args.toList.zip c.children.toList).drop 3 do
    if !(← isResourceTyped ch) then captured := captured ++ [(v, ← handing ch)]
  let stepEnv := captured.take (min stepArity captured.length)
  let rest := captured.drop (min stepArity captured.length)
  let predicateEnv := rest.take (min predicateArity rest.length)
  let t ← resultType c
  let boolean ← boolTy
  let plan : Marched := { initial := c.arg 1, count := c.arg 2, accumulator := t }
  marchedLoop plan (fun state => callFunction t step state stepEnv) (fun state => callFunction boolean predicate state predicateEnv)

/-! ### The table -/

def deviceOperation (name : String) (c : Call) : L (Option Nat) := do
  let r (x : L Nat) : L (Option Nat) := do return some (← x)
  match name with
  | "atomic_add" => r (storageAtomic c Op.atomicIAdd)
  | "atomic_and" => r (storageAtomic c Op.atomicAnd)
  | "atomic_compare_exchange" => r (storageCompareExchange c)
  | "atomic_exchange" => r (storageAtomic c Op.atomicExchange)
  | "atomic_load" => r (storageAtomicLoad c)
  | "atomic_max" => r (storageAtomic c Op.atomicUMax)
  | "atomic_min" => r (storageAtomic c Op.atomicUMin)
  | "atomic_or" => r (storageAtomic c Op.atomicOr)
  | "atomic_store" => r (storageAtomicStore c)
  | "atomic_sub" => r (storageAtomic c Op.atomicISub)
  | "atomic_xor" => r (storageAtomic c Op.atomicXor)
  | "barrier" => r (barrier c Enum.semWorkgroupMemory)
  | "depth_texel" => r (texel c 2 true)
  | "gather" => r (gatherOp c)
  | "group_atomic_add" => r (groupAtomic c Op.atomicIAdd)
  | "group_atomic_and" => r (groupAtomic c Op.atomicAnd)
  | "group_atomic_exchange" => r (groupAtomic c Op.atomicExchange)
  | "group_atomic_max" => r (groupAtomic c Op.atomicUMax)
  | "group_atomic_min" => r (groupAtomic c Op.atomicUMin)
  | "group_atomic_or" => r (groupAtomic c Op.atomicOr)
  | "group_atomic_sub" => r (groupAtomic c Op.atomicISub)
  | "group_atomic_xor" => r (groupAtomic c Op.atomicXor)
  | "group_load" => r (groupLoad c)
  | "group_store" => r (groupStore c)
  | "group_uniform_load" => r (groupUniformLoad c)
  | "image_load" => r (imageLoad c 2)
  | "image_load_3d" | "image_load_array" => r (imageLoad c 3)
  | "image_size" => r (imageSize c 2)
  | "image_size_3d" | "image_size_array" => r (imageSize c 3)
  | "image_store" => r (imageStore c 2)
  | "image_store_3d" | "image_store_array" => r (imageStore c 3)
  | "length" => r (lengthOfValue c)
  | "levels" => r (levelsOp c)
  | "load" => r (storageLoad c)
  | "march" => r (marchOp c)
  | "sample" => r (sampleImplicit c)
  | "sample_3d_level" | "sample_cube_level" => r (sampleLevel c 3 false)
  | "sample_array_level" => r (sampleLevel c 3 true)
  | "sample_compare_level" => r (sampleCompare c)
  | "sample_level" => r (sampleLevel c 2 false)
  | "size" => r (sizeOp c 2)
  | "size_3d" | "size_array" => r (sizeOp c 3)
  | "storage_barrier" => r (barrier c Enum.semUniformMemory)
  | "store" => r (storageStore c)
  | "texel" => r (texel c 2 false)
  | "texel_3d" | "texel_array" => r (texel c 3 false)
  | "texture_at" => r (textureAt c)
  | "texture_barrier" => r (barrier c Enum.semImageMemory)
  | "discard" => r (discardOp c)
  | "dpdx" => r (derivative c Op.dPdx)
  | "dpdy" => r (derivative c Op.dPdy)
  | "fwidth" => r (derivative c Op.fwidth)
  | "sample_3d_grad" => r (sampleGrad c 3)
  | "sample_grad" => r (sampleGrad c 2)
  | "acos" => r (glslCall c 17)
  | "asin" => r (glslCall c 16)
  | "atan" => r (glslCall c 18)
  | "atan2" => r (glslCall c 25)
  | "ceil" => r (glslCall c 9)
  | "cos" => r (glslCall c 14)
  | "cosh" => r (glslCall c 20)
  | "sinh" => r (glslCall c 19)
  | "exp" => r (glslCall c 27)
  | "exp2" => r (glslCall c 29)
  | "fma" => r (glslCall c 50)
  | "frem" => r (floatRemainder c)
  | "inverse_sqrt" => r (glslCall c 32)
  | "log" => r (glslCall c 28)
  | "log2" => r (glslCall c 30)
  | "pow" => r (glslCall c 26)
  | "round" => r (glslCall c 2)
  | "sign" => r (glslCall c 6)
  | "sin" => r (glslCall c 13)
  | "tan" => r (glslCall c 15)
  | "trunc" => r (glslCall c 3)
  | "count_ones" => r (unaryBit c Op.bitCount)
  | "extract_bits" => r (extractBits c)
  | "first_leading_bit" => r (firstLeadingBit c)
  | "first_trailing_bit" => r (glslCall c 73)
  | "insert_bits" => r (insertBits c)
  | "reverse_bits" => r (unaryBit c Op.bitReverse)
  | "dot" => r (dotProduct c)
  | "cross" => r (glslCall c 68)
  | "distance" => r (glslCall c 67)
  | "normalize" => r (glslCall c 69)
  | "reflect" => r (glslCall c 71)
  | "mix" => r (mixValues c)
  | "smoothstep" => r (glslCall c 49)
  | "step" => r (glslCall c 48)
  | "clamp" => r (clampValues c)
  | "min_u32" => r (glslCall c 38)
  | "max_u32" => r (glslCall c 41)
  | "min_i32" => r (glslCall c 39)
  | "max_i32" => r (glslCall c 42)
  | "mul_mv" => r (matrixOp c Op.matrixTimesVector)
  | "mul_vm" => r (matrixOp c Op.vectorTimesMatrix)
  | "mul_mm" => r (matrixOp c Op.matrixTimesMatrix)
  | "transpose" => r (matrixOp c Op.transpose)
  | "pack4x8unorm" => r (glslCall c 55)
  | "pack4x8snorm" => r (glslCall c 54)
  | "pack2x16unorm" => r (glslCall c 57)
  | "pack2x16snorm" => r (glslCall c 56)
  | "pack2x16float" => r (glslCall c 58)
  | "unpack4x8unorm" => r (glslCall c 64)
  | "unpack4x8snorm" => r (glslCall c 63)
  | "unpack2x16unorm" => r (glslCall c 61)
  | "unpack2x16snorm" => r (glslCall c 60)
  | "unpack2x16float" => r (glslCall c 62)
  | _ => return none

/-- Arity of an operation by name (`march` is variadic: `none`). -/
def operationArity (name : String) : Option Nat :=
  match name with
  | "barrier" | "storage_barrier" | "texture_barrier" => some 0
  | "image_size" | "image_size_3d" | "image_size_array" | "length" | "levels" | "discard" | "dpdx" | "dpdy" | "fwidth"
  | "acos" | "asin" | "atan" | "ceil" | "cos" | "cosh" | "sinh" | "exp" | "exp2" | "inverse_sqrt" | "log" | "log2"
  | "round" | "sign" | "sin" | "tan" | "trunc" | "count_ones" | "first_leading_bit" | "first_trailing_bit"
  | "reverse_bits" | "normalize" | "transpose" | "pack4x8unorm" | "pack4x8snorm" | "pack2x16unorm" | "pack2x16snorm"
  | "pack2x16float" | "unpack4x8unorm" | "unpack4x8snorm" | "unpack2x16unorm" | "unpack2x16snorm"
  | "unpack2x16float" => some 1
  | "atomic_load" | "group_load" | "group_uniform_load" | "load" | "size" | "size_3d" | "size_array" | "texture_at"
  | "atan2" | "frem" | "pow" | "dot" | "cross" | "distance" | "reflect" | "step" | "min_u32" | "max_u32"
  | "min_i32" | "max_i32" | "mul_mv" | "mul_vm" | "mul_mm" => some 2
  | "image_load" | "fma" | "extract_bits" | "mix" | "smoothstep" | "clamp" => some 3
  | "atomic_add" | "atomic_and" | "atomic_exchange" | "atomic_max" | "atomic_min" | "atomic_or" | "atomic_store"
  | "atomic_sub" | "atomic_xor" | "depth_texel" | "group_atomic_add" | "group_atomic_and" | "group_atomic_exchange"
  | "group_atomic_max" | "group_atomic_min" | "group_atomic_or" | "group_atomic_sub" | "group_atomic_xor"
  | "group_store" | "image_load_3d" | "image_load_array" | "sample" | "store" | "texel" | "insert_bits" => some 4
  | "atomic_compare_exchange" | "gather" | "image_store" | "sample_compare_level" | "sample_level" | "texel_3d"
  | "texel_array" => some 5
  | "image_store_3d" | "image_store_array" | "sample_3d_level" | "sample_array_level" | "sample_cube_level" => some 6
  | "sample_grad" => some 8
  | "sample_3d_grad" => some 11
  | _ => none

def deviceCall (node : Nat) (spelled : String) (values : Array Nat) : L Nat := do
  let name := (spelled.trimAscii.toString.dropWhile (· == '.')).toString
  let children ← childrenE node
  let variadic := name == "march"
  let arity := operationArity name
  let known := variadic || arity.isSome
  let from_ := if variadic then 0 else children.size - min children.size (arity.getD 0)
  let fits := known && (variadic || children.size > arity.getD 0)
  if !fits then refuse s!"a device operation the back end does not lower with this many arguments: {name}"
  let call : Call := { node := node, args := values.extract from_ values.size, children := children.extract from_ children.size }
  if fits then
    match (← deviceOperation name call) with
    | some v => return v
    | none => unported s!"device operation {name}"; return 0
  else return 0

end Spv
end NynPlugin
