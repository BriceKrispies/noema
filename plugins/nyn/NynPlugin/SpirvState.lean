import Std.Data.HashMap
import Std.Data.HashSet
import Codegen.Spirv
import NynPlugin.SpirvKir
import NynPlugin.SpirvArena
/-!
# `NynPlugin.SpirvState`: the lowering's state, the module-level declarations (WG-6399)

nyn's SPIR-V lowering (`modules/nyn-lowering/src/spv_*.rs`) as Noema definitions, part one: the state both
halves of the lowering share (the module under construction, the type table, the resources, the specialised
functions, the structured-control frames), the monad that threads it, and everything that declares a type,
a resource or an entry point.  Ids are allocated in exactly nyn's order, because the bytes depend on it.

The lowering is written as a state monad over one record rather than in the ingestible list-and-Nat subset
of the core emitter: it is the plugin's port of an imperative walk, and the byte comparison against nyn's
modules is its check.  A form the port does not lower is `unported`; a refusal nyn makes itself is `refused`;
a kernel with either has no module.
-/
namespace NynPlugin
namespace Spv
open Codegen.Spirv

/-- Value classes of nyn's operator tables. -/
def cFloat : Nat := 0
def cSigned : Nat := 1
def cUnsigned : Nat := 2
def cMask : Nat := 3
def cOther : Nat := 4

def classOfPrim (p : Option Nat) : Nat :=
  match p with
  | some 0 => cMask
  | some 3 => cSigned
  | some 4 => cSigned
  | some 9 => cUnsigned
  | some 10 => cUnsigned
  | some 14 => cFloat
  | _ => cOther

structure Task where
  step : Nat
  node : Nat

structure Frame where
  isLoop : Bool := false
  merge : Nat := 0
  ty : Option Nat := none
  preds : Array (Nat × Nat) := #[]
  direct : Bool := false
  labels : Array Nat := #[]
  bodies : Array Nat := #[]
  next : Nat := 0
  latch : Nat := 0
  header : Nat := 0
  variables : Array (Nat × Nat) := #[]
  recurs : Array (Array Nat × Nat) := #[]
  uniform : Bool := false
  uniformVars : Array Nat := #[]
  deriving Inhabited

structure Handle where
  pointee : Nat
  pointer : Nat
  cls : Nat
  kind : Nat
  count : Nat

structure Block where
  var : Nat
  layout : Layout
  cls : Nat

structure LS where
  arena : Arena
  kernel : KKernel
  m : SMod
  contract : Bool
  types : Std.HashMap Nat Nat
  glsl : Option Nat
  resources : Array (Option Block)
  payloads : Array Nat
  handles : Std.HashMap Nat Handle
  laid : Std.HashMap Nat (Nat × Nat × Nat)
  caps : List Nat
  entryVars : Std.HashMap Nat Nat
  arities : Std.HashMap Nat Nat
  isCompute : Bool
  isFragment : Bool
  nonuniform : Std.HashSet Nat
  globals : Std.HashSet Nat
  bindingArrays : Bool
  instances : List ((Nat × List Nat) × Nat)
  pending : List (Nat × List Nat × Nat)
  ids : Array Nat
  refused : List String
  unported : List String
  cur : Nat
  stack : List Task
  values : Array Nat
  homes : Array Nat
  variables : Array (Option Nat)
  resLocals : Array (Option Nat)
  block : Nat
  frames : Array Frame
  terminated : Bool

abbrev L := StateM LS

def refuse (msg : String) : L Unit := modify fun s => { s with refused := msg :: s.refused }
def unported (msg : String) : L Unit := modify fun s => { s with unported := msg :: s.unported }

def newId : L Nat := modifyGet fun s => let (i, m) := s.m.fresh; (i, { s with m := m })
def emitSec (sec op : Nat) (ops : List Nat) : L Unit := modify fun s => { s with m := s.m.emit sec op ops }
def emitF (op : Nat) (ops : List Nat) : L Unit := emitSec secFunctions op ops
def declare (op rt : Nat) (ops : List Nat) : L Nat :=
  modifyGet fun s => let (i, m) := s.m.declare op rt ops; (i, { s with m := m })
def setVersion (v : Nat) : L Unit := modify fun s => { s with m := s.m.setVersion v }

/-- The arena, read-only. -/
def arenaOf : L Arena := do return (← get).arena

def litStr (t : String) : List Nat := literalBytes (t.toUTF8.data.toList.map UInt8.toNat)

def lo32 (v : Int) : Nat := (v % 4294967296).toNat
def hi32 (v : Int) : Nat := lo32 (v / 4294967296)

def voidTy : L Nat := declare Op.typeVoid 0 []
def boolTy : L Nat := declare Op.typeBool 0 []
def uintTy : L Nat := declare Op.typeInt 0 [32, 0]
def intTy : L Nat := declare Op.typeInt 0 [32, 1]
def floatTy : L Nat := declare Op.typeFloat 0 [32]
def constant (ty bits : Nat) : L Nat := declare Op.constant 1 [ty, bits]
def uintConst (v : Nat) : L Nat := do constant (← uintTy) v
def pointerFn (t : Nat) : L Nat := declare Op.typePointer 0 [Enum.scFunction, t]

def require (c : Nat) : L Unit :=
  modify fun s => if s.caps.contains c then s else { s with caps := (c :: s.caps).mergeSort (· ≤ ·) }

/-- An instruction with a result: `ty`, a fresh id, then `operands`. -/
def instruction (op ty : Nat) (operands : List Nat) : L Nat := do
  let id ← newId
  emitF op (ty :: id :: operands)
  return id

def glslId : L Nat := do
  match (← get).glsl with
  | some g => return g
  | none =>
    let id ← newId
    emitSec secImports Op.extInstImport (id :: litStr "GLSL.std.450")
    modify fun s => { s with glsl := some id }
    return id

/-! ## Types -/

def scalarOf (u : Nat) : L (Option Nat) := do
  let a ← arenaOf
  let code := primitiveOf a u
  if code == some pU64 || code == some pI64 then require Enum.capInt64
  match code with
  | some 0 => return some (← declare Op.typeBool 0 [])
  | some 3 => return some (← declare Op.typeInt 0 [32, 1])
  | some 4 => return some (← declare Op.typeInt 0 [64, 1])
  | some 9 => return some (← declare Op.typeInt 0 [32, 0])
  | some 10 => return some (← declare Op.typeInt 0 [64, 0])
  | some 14 => return some (← declare Op.typeFloat 0 [32])
  | _ => return none

def typeOfKnown (u : Nat) : L (Option Nat) := do return (← get).types[u]?

def arrayType (c : Nat) : L (Option Nat) := do
  let a ← arenaOf
  match a[c]? with
  | none => return none
  | some t =>
    match t.target with
    | none => return none
    | some tg =>
      let element := underlying a tg
      if t.length == 0 || t.length ≥ 4294967296 then return none
      let eid ← match (← typeOfKnown element) with
        | some k => pure (some k)
        | none => scalarOf element
      match eid with
      | none => return none
      | some e =>
        let uint ← uintTy
        let count ← constant uint t.length
        return some (← declare Op.typeArray 0 [e, count])

def recordType (c : Nat) : L (Option Nat) := do
  let a ← arenaOf
  let t := (a[c]?.getD default)
  let vector := t.isVector
  let matrix := (matrixColumns a c).isSome
  let members := t.members.toList.map fun m => underlying a m.ty
  let scalarMembers := members.all fun m => !isRecord a m
  let mut ids : List (Option Nat) := []
  for m in members do
    let nested ← do
      let k ← typeOfKnown m
      pure (if isComposite a m then k else none)
    let r ← match nested with
      | some n => pure (some n)
      | none => scalarOf m
    ids := ids ++ [r]
  let complete := ids.all Option.isSome && !ids.isEmpty
  let words := ids.filterMap (fun x => x)
  let lanes := [words.headD 0, words.length]
  let lane := if matrix then Op.typeMatrix else Op.typeVector
  let op := if vector || matrix then lane else Op.typeStruct
  let operands := if vector || matrix then lanes else words
  let shaped := if vector then scalarMembers else true
  if complete && shaped then return some (← declare op 0 operands) else return none

def compositeType (c : Nat) : L (Option Nat) := do
  let a ← arenaOf
  if kindOf a c == kArray then arrayType c else recordType c

def structureType (u : Nat) : L (Option Nat) := do
  let a ← arenaOf
  let deep := tooDeep a u
  let levels := if deep then [] else nesting a u
  for level in levels.reverse do
    for c in level do
      let st ← get
      if !st.types.contains c then
        match (← compositeType c) with
        | some id => modify fun s => { s with types := s.types.insert c id }
        | none => pure ()
  let st ← get
  return if deep then none else st.types[u]?

def resolveScalarType (u : Nat) : L (Option Nat) := do
  let a ← arenaOf
  let handle := isHandle a u
  if handle then return none else scalarOf u

/-- The std140 declaration of one layout node, deepest first (`spv_uniform::declare_types`). -/
def layoutNodeDeclared (tyF : Nat → L (Option Nat)) (layout : Layout) (nd : Nat)
    (types : Std.HashMap Nat Nat) : L (Option Nat) := do
  let k := layout.kind nd
  if k == lRecord then
    let count := (layout.count nd).getD 0
    let members : List (Option (Nat × Nat)) := (List.range count).map fun i =>
      match (layout.member nd i).bind (fun m => types[m]?), layout.memberOffset nd i with
      | some id, some off => some (id, off)
      | _, _ => none
    if members.all Option.isSome && count > 0 then
      let sid ← newId
      emitSec secGlobals Op.typeStruct (sid :: (members.filterMap (fun x => x)).map (·.1))
      let mut i := 0
      for mo in members.filterMap (fun x => x) do
        emitSec secAnnotations Op.memberDecorate [sid, i, Enum.decOffset, mo.2]
        let isMatrix := match layout.member nd i with | some m => holdsMatrix layout 16 m | none => false
        if isMatrix then
          emitSec secAnnotations Op.memberDecorate [sid, i, Enum.decColMajor]
          emitSec secAnnotations Op.memberDecorate [sid, i, Enum.decMatrixStride, 16]
        i := i + 1
      return some sid
    else return none
  else if k == lArray then
    let element := (layout.element nd).bind fun e => types[e]?
    let length := layout.length? nd
    let stride := layout.stride? nd
    match element, length, stride with
    | some e, some len, some st =>
      if len < 4294967296 && st < 4294967296 then
        let uint ← uintTy
        let count ← constant uint len
        let id ← newId
        emitSec secGlobals Op.typeArray [id, e, count]
        emitSec secAnnotations Op.decorate [id, Enum.decArrayStride, st]
        return some id
      else return none
    | _, _, _ => return none
  else
    match layout.typeOf nd with
    | some t => tyF t
    | none => return none

def declareTypesWith (tyF : Nat → L (Option Nat)) (layout : Layout) : L (Option Nat) := do
  let mut types : Std.HashMap Nat Nat := {}
  for k in [0:layout.nodes.size] do
    let nd := layout.nodes.size - 1 - k
    match (← layoutNodeDeclared tyF layout nd types) with
    | some id => types := types.insert nd id
    | none => pure ()
  return types[layout.root]?

def imageFormatOf (a : Arena) (ty : Nat) : Nat :=
  match argument a ty 1 with
  | some f => (a[underlying a f]?).map (·.format) |>.getD 0
  | none => 0

def baseFormats : List Nat := [1, 2, 3, 4, 5, 21, 22, 23, 24, 30, 31, 32, 33]

mutual

def tyF : Nat → Nat → L (Option Nat)
  | 0, _ => pure none
  | f + 1, t => do
    let s ← get
    let a := s.arena
    let referent := referenceOf a (underlying a t)
    let u := match referent with | some (tg, _) => underlying a tg | none => underlying a t
    let made ← match s.types[u]? with
      | some k => pure (some k)
      | none => makeF f u
    if let some id := made then modify fun s => { s with types := s.types.insert u id }
    let exclusive := match referent with | some (_, shared) => !shared | none => false
    match made with
    | some id => if exclusive then return some (← pointerFn id) else return some id
    | none => return none

def makeF : Nat → Nat → L (Option Nat)
  | 0, _ => pure none
  | f + 1, u => do
    let a ← arenaOf
    let handle := isHandle a u
    let pointer ← if handle then (do let h ← handleF f u; pure (h.map (·.pointer))) else pure none
    let void := primitiveOf a u == some pVoid
    let empty ← if void then (do pure (some (← declare Op.typeVoid 0 []))) else pure none
    let isStruct := !handle && isComposite a u
    let strct ← if isStruct then structureType u else pure none
    match pointer with
    | some p => return some p
    | none =>
      match empty with
      | some e => return some e
      | none =>
        match strct with
        | some st => return some st
        | none => if !handle then scalarOf u else pure none

def handleF : Nat → Nat → L (Option Handle)
  | 0, _ => pure none
  | f + 1, t => do
    let a ← arenaOf
    let u := underlying a t
    match (← get).handles[u]? with
    | some h => return some h
    | none =>
      let made ← makeHandleF f u
      if let some h := made then modify fun s => { s with handles := s.handles.insert u h }
      return made

def makeHandleF : Nat → Nat → L (Option Handle)
  | 0, _ => pure none
  | f + 1, t => do
    let a ← arenaOf
    let arr := bindingArray a t
    let element := match arr with | some (e, _) => e | none => t
    match (← singleHandleF f element) with
    | none => return none
    | some one =>
      let (pointee, count) ← match arr with
        | some (_, count) => do
          let uint ← uintTy
          let length ← constant uint count
          pure (← declare Op.typeArray 0 [one.pointee, length], count)
        | none => pure (one.pointee, 0)
      let pointer ← declare Op.typePointer 0 [one.cls, pointee]
      return some { pointee := pointee, pointer := pointer, cls := one.cls, kind := one.kind, count := count }

def singleHandleF : Nat → Nat → L (Option Handle)
  | 0, _ => pure none
  | f + 1, t => do
    let a ← arenaOf
    match resourceKindOf a t with
    | none => return none
    | some kind =>
      let image := imageShape kind
      let pointee ←
        if kind == rStorage then storageBlockF f t
        else if kind == rWorkgroup then workgroupArrayF f t
        else if kind == rSampler || kind == rSamplerComparison then (do pure (some (← declare Op.typeSampler 0 [])))
        else match image with
          | some shape => imageTypeF f t shape
          | none => pure none
      match pointee with
      | none => return none
      | some pt =>
        let cls := if kind == rStorage then Enum.scStorageBuffer
          else if kind == rWorkgroup then Enum.scWorkgroup else Enum.scUniformConstant
        let pointer ← declare Op.typePointer 0 [cls, pt]
        return some { pointee := pt, pointer := pointer, cls := cls, kind := kind, count := 0 }

def laidOutF : Nat → Nat → L (Option (Nat × Nat × Nat))
  | 0, _ => pure none
  | f + 1, t => do
    let a ← arenaOf
    let u := underlying a t
    match (← get).laid[u]? with
    | some l => return some l
    | none =>
      let made ← (do
        match deriveIn a u 1 with
        | .error _ => pure none
        | .ok layout =>
          match (← declareTypesWith (tyF f) layout) with
          | some root => pure (some (root, layout.size, layout.align))
          | none => pure none)
      if let some l := made then modify fun s => { s with laid := s.laid.insert u l }
      return made

def storageBlockF : Nat → Nat → L (Option Nat)
  | 0, _ => pure none
  | f + 1, t => do
    let a ← arenaOf
    match argument a t 0 with
    | none => return none
    | some element =>
      match (← laidOutF f element) with
      | none => return none
      | some (laid, size, align) =>
        let runtime ← newId
        emitSec secGlobals Op.typeRuntimeArray [runtime, laid]
        emitSec secAnnotations Op.decorate [runtime, Enum.decArrayStride, roundUp size align]
        let block ← newId
        emitSec secGlobals Op.typeStruct [block, runtime]
        emitSec secAnnotations Op.decorate [block, Enum.decBlock]
        emitSec secAnnotations Op.memberDecorate [block, 0, Enum.decOffset, 0]
        let matrix := match deriveIn a element 1 with
          | .ok l => holdsMatrix l 16 l.root
          | .error _ => false
        if matrix then
          emitSec secAnnotations Op.memberDecorate [block, 0, Enum.decColMajor]
          emitSec secAnnotations Op.memberDecorate [block, 0, Enum.decMatrixStride, 16]
        return some block

def workgroupArrayF : Nat → Nat → L (Option Nat)
  | 0, _ => pure none
  | f + 1, t => do
    let a ← arenaOf
    let array := ((a[underlying a t]?).bind fun x => x.members[0]?).map (·.ty)
    match array.bind (fun x => a[underlying a x]?) with
    | none => return none
    | some entry =>
      match entry.target with
      | none => return none
      | some element =>
        match (← tyF f element) with
        | none => return none
        | some et =>
          let uint ← uintTy
          let length ← constant uint entry.length
          if entry.length > 0 then return some (← declare Op.typeArray 0 [et, length]) else return none

def imageTypeF : Nat → Nat → (Nat × Nat × Nat × Nat) → L (Option Nat)
  | 0, _, _ => pure none
  | f + 1, t, (dim, depth, arrayed, sampled) => do
    let a ← arenaOf
    match argument a t 0 with
    | none => return none
    | some sc =>
      match (← tyF f sc) with
      | none => return none
      | some scalar =>
        let storage := sampled == 2
        let format := if storage then imageFormatOf a t else 0
        let extended := storage && !baseFormats.contains format
        if extended then require Enum.capStorageImageExtendedFormats
        if !storage || format != 0 then
          return some (← declare Op.typeImage 0 [scalar, dim, depth, arrayed, 0, sampled, format])
        else return none

end

def ty (t : Nat) : L (Option Nat) := tyF 24 t
def handleOf (t : Nat) : L (Option Handle) := handleF 24 t
def laidOut (t : Nat) : L (Option (Nat × Nat × Nat)) := laidOutF 24 t

def declareTypes (layout : Layout) : L (Option Nat) := declareTypesWith ty layout

def declareBlock (layout : Layout) (set binding cls : Nat) : L Block := do
  let root := (← declareTypes layout).getD 0
  emitSec secAnnotations Op.decorate [root, Enum.decBlock]
  let pointer ← declare Op.typePointer 0 [cls, root]
  let vr ← newId
  emitSec secGlobals Op.variableOp [pointer, vr, cls]
  if cls != Enum.scPushConstant then
    emitSec secAnnotations Op.decorate [vr, Enum.decDescriptorSet, set]
    emitSec secAnnotations Op.decorate [vr, Enum.decBinding, binding]
  return { var := vr, layout := layout, cls := cls }

def handleVariable (t set binding : Nat) : L (Option Nat) := do
  match (← handleOf t) with
  | none => return none
  | some h =>
    let vr ← newId
    emitSec secGlobals Op.variableOp [h.pointer, vr, h.cls]
    modify fun s => { s with globals := s.globals.insert vr, bindingArrays := s.bindingArrays || h.count > 0 }
    if h.kind != rWorkgroup then
      emitSec secAnnotations Op.decorate [vr, Enum.decDescriptorSet, set]
      emitSec secAnnotations Op.decorate [vr, Enum.decBinding, binding]
    if h.count > 0 then
      require Enum.capShaderNonUniform
      let storage := match imageShape h.kind with | some (_, _, _, sm) => sm == 2 | none => false
      require (if storage then Enum.capStorageImageArrayNonUniformIndexing else Enum.capSampledImageArrayNonUniformIndexing)
      require (if storage then Enum.capStorageImageArrayDynamicIndexing else Enum.capSampledImageArrayDynamicIndexing)
    return some vr

/-- `Compute::instance`: the id a call to `function` with these (value, handing) arguments targets, and the
values still passed.  A handle argument naming a module variable specialises the callee. -/
def instanceOf (function : Nat) (args : List (Nat × Nat)) : L (Nat × List Nat) := do
  let s ← get
  let named (v h : Nat) : Bool := h != 0 && s.globals.contains v
  let variables : List Nat := (args.filter fun x => x.2 != 0).map fun (v, h) => if named v h then v else 0
  let passed : List Nat := (args.filter fun (v, h) => !named v h).map (·.1)
  let specialise := !variables.isEmpty && function != 0
  let key := (function, variables)
  let known := (s.instances.find? fun (k, _) => k == key).map (·.2)
  let id ← match known with
    | some id => pure id
    | none => do
      let id ← newId
      if specialise then
        modify fun s => { s with pending := (function, variables, id) :: s.pending,
                                  instances := (key, id) :: s.instances }
      pure id
  return ((if specialise then id else function), passed)

end Spv
end NynPlugin
