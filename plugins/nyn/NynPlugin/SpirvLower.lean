import NynPlugin.SpirvDevice
/-!
# `NynPlugin.SpirvLower`: calls, functions, entry points and the module (WG-6399)

The last of nyn's lowering as Noema definitions (`spv_emit.rs` calls, functions and the kernel build,
`spv_compute.rs` and `spv_stages.rs` entry points): the step dispatcher over the worklist, the calls, the
emission of one function and of the specialisations of handle-taking callees, the compute, vertex, graphics
fragment and pixel fragment entry points, the capabilities, and `lowerKernel`, which turns one dumped kernel
into one module.  Ids are allocated in nyn's order: blocks and handles, then one id per body, then the entry,
then the bodies, then the specialisations.
-/
namespace NynPlugin
namespace Spv
open Codegen.Spirv

/-! ## Calls -/

def ordinaryCall (node : Nat) (callee : Option Nat) (args : Array Nat) : L Nat := do
  let children ← childrenE node
  let mut handed : List (Nat × Nat) := []
  for (v, c) in (args.toList.zip children.toList).drop 1 do
    if !(← isResourceTyped c) then handed := handed ++ [(v, ← handing c)]
  let (target, passed) ← callTarget (callee.getD 0) handed
  let words := target :: passed
  let a ← arenaOf
  let isVoid := match (← tyOfE node) with | some t => primitiveOf a t == some pVoid | none => false
  if isVoid then
    let empty ← voidTy
    instruction Op.functionCall empty words
  else produce node Op.functionCall words

def callExit (task : Task) : L Unit := do
  let node := task.node
  let args ← takeNode node
  let e ← ex node
  let b ← body
  let s ← get
  let byName : Option Nat := e.name.bind fun n => (b.calls.find? (·.1 == n)).bind fun p => s.ids[p.2]?
  let callee : Option Nat := match e.site.callee with
    | some idx => (s.ids[idx]?).orElse fun _ => byName
    | none => byName
  let operation : Option String := match e.site.op with
    | some o => some o
    | none => e.name.bind fun n => (b.ops.find? (·.1 == n)).map (·.2)
  if callee.isNone && operation.isNone then refuse "a call this build cannot resolve to exactly one Nyn body"
  let id ← match operation with
    | some spelled => deviceCall node spelled args
    | none => ordinaryCall node callee args
  pushV id

/-! ## The step dispatcher -/

def dispatchStep (t : Task) : L Unit :=
  match t.step with
  | 1 => constantStep t
  | 2 => localStep t
  | 3 => enterStep t
  | 4 => nothingStep t
  | 5 => binaryExit t
  | 6 => unaryExit t
  | 7 => convertExit t
  | 8 => selectExit t
  | 9 => fieldExit t
  | 10 => aggregateExit t
  | 11 => passExit t
  | 12 => callExit t
  | 13 => letExit t
  | 14 => blockExit t
  | 15 => discardExit t
  | 18 => totalExit t
  | 19 => domainEnter t
  | 20 => domainExit t
  | 21 => accessEnter t
  | 22 => uniformExit t
  | 23 => referenceStep t
  | 24 => loadExit t
  | 25 => updateExit t
  | 26 => ifEnter t
  | 27 => ifBranch t
  | 28 => ifThen t
  | 29 => ifElse t
  | 30 => shortEnter t
  | 31 => shortBranch t
  | 32 => shortEnd t
  | 33 => matchEnter t
  | 34 => matchBranch t
  | 35 => matchArm t
  | 36 => loopEnter t
  | 37 => loopHead t
  | 38 => loopEnd t
  | 39 => recurEnter t
  | 40 => recurExit t
  | _ => refuseStep t

def stepBudget : Nat := 1048576

def drive : L Unit := do
  for _ in [0:stepBudget] do
    let s ← get
    match s.stack with
    | [] => break
    | t :: rest =>
      set { s with stack := rest }
      dispatchStep t
  if !(← get).stack.isEmpty then refuse "a kernel body did not finish lowering within its work budget"

/-! ## Functions -/

def noBlock : Nat := 1000000000

def mutableVariable (l : KLocal) : L (Option Nat) := do
  match (← ty l.ty) with
  | none => refuse "a mutable local with no device representation"; return none
  | some tt =>
    let p ← pointerFn tt
    let id ← newId
    emitF Op.variableOp [p, id, Enum.scFunction]
    return some id

def functionEmit (fi id : Nat) (vars : List Nat) : L Unit := do
  let s ← get
  let hir := (s.kernel.functions[fi]?.getD default)
  let a := s.arena
  let isEntry := fi == 0
  let result ← ty hir.result
  let isResLocal (p : Nat) : Bool := match hir.locals[p]? with | some l => isResource a l.ty | none => false
  let resParams := hir.params.toList.filter isResLocal
  let named : List (Nat × Option Nat × Nat) := resParams.zipIdx.map fun (p, rank) =>
    let payload := ((hir.locals[p]?).bind fun l => resourcePayload a l.ty).map (underlying a)
    let count := (s.payloads.toList.filter fun k => some k == payload).length
    let byPayload := payload.bind fun t => s.payloads.toList.findIdx? (· == t)
    (p, if isEntry then some rank else byPayload, count)
  if named.any (·.2.2 == 0) then refuse "a resource parameter whose payload is not one of the kernel's"
  if !isEntry && named.any (·.2.2 > 1) then refuse "a resource parameter whose payload is the payload of more than one resource"
  let isHandleP (p : Nat) : Bool := match hir.locals[p]? with | some l => isHandle a l.ty | none => false
  let entryHandle (p : Nat) : Bool := isEntry && isHandleP p
  let handleParams := hir.params.toList.filter fun p => !isEntry && isHandleP p
  let bound := (handleParams.zip vars).filter (·.2 != 0)
  let namedHandle (p : Nat) : Bool := entryHandle p || bound.any (·.1 == p)
  let params := hir.params.toList.filter fun p => !isResLocal p && !namedHandle p
  let mut ptypes : List (Option Nat) := []
  for p in params do
    match hir.locals[p]? with
    | some l => ptypes := ptypes ++ [← ty l.ty]
    | none => ptypes := ptypes ++ [none]
  let isVoid := primitiveOf a hir.result == some pVoid
  let complete := result.isSome && ptypes.all Option.isSome
  if !complete then refuse "a function whose signature has a type with no device representation"
  let ftype ← declare Op.typeFunction 0 (result.getD 0 :: ptypes.map (·.getD 0))
  emitF Op.function [result.getD 0, id, 0, ftype]
  let mut homes : Array Nat := Array.replicate hir.locals.size 0
  for (p, t) in params.zip ptypes do
    let v ← newId
    emitF Op.functionParameter [t.getD 0, v]
    homes := homes.setIfInBounds p v
  for p in hir.params.toList do
    if entryHandle p then homes := homes.setIfInBounds p ((s.entryVars[p]?).getD 0)
  for (p, v) in bound do homes := homes.setIfInBounds p v
  let lb ← newId
  emitF Op.label [lb]
  let mut variables : Array (Option Nat) := #[]
  for l in hir.locals do
    if l.flags % 2 == 1 then variables := variables.push (← mutableVariable l)
    else variables := variables.push none
  for p in hir.params.toList do
    match (variables[p]?).bind (fun x => x), homes[p]? with
    | some v, some h => emitF Op.store [v, h]
    | _, _ => pure ()
  let mut resLocals : Array (Option Nat) := #[]
  for (l, idx) in hir.locals.toList.zipIdx do
    let n := named.find? fun (p, _, _) => p == idx
    resLocals := resLocals.push (n.bind fun (_, blk, _) => if l.flags % 2 == 1 then none else some (blk.getD noBlock))
  modify fun s => { s with cur := fi, stack := [], values := #[], homes := homes, variables := variables,
                           resLocals := resLocals, block := lb, frames := #[], terminated := false }
  match hir.body with
  | some root =>
    let t ← spawn root
    schedule [t]
    drive
  | none => refuse "a function with no body"
  let value := ((← get).values.back?).getD 0
  emitF (if isVoid then Op.returnOp else Op.returnValue) (if isVoid then [] else [value])
  emitF Op.functionEnd []

def takesHandle (a : Arena) (hir : KBody) : Bool :=
  hir.params.toList.any fun p => match hir.locals[p]? with | some l => isHandle a l.ty | none => false

def emitInstances : L Unit := do
  for _ in [0:100000] do
    let s ← get
    match s.pending with
    | [] => break
    | (template, vars, id) :: rest =>
      set { s with pending := rest }
      match s.ids.toList.findIdx? (· == template) with
      | some fi => functionEmit fi id vars
      | none => refuse "a specialisation has no function to emit"

/-! ## Entry points -/

def floatControls : List Nat := litStr "SPV_KHR_float_controls"

def interfaceVariable (cls t : Nat) (builtin : Option Nat) (location : Nat) (flat : Bool) : L Nat := do
  let p ← declare Op.typePointer 0 [cls, t]
  let v ← newId
  emitSec secGlobals Op.variableOp [p, v, cls]
  match builtin with
  | some b => emitSec secAnnotations Op.decorate [v, Enum.decBuiltIn, b]
  | none => emitSec secAnnotations Op.decorate [v, Enum.decLocation, location]
  if flat then emitSec secAnnotations Op.decorate [v, Enum.decFlat]
  return v

def membersOf (a : Arena) (t : Nat) : List Nat :=
  let u := underlying a t
  if isRecord a u then ((a[u]?).map fun x => x.members.toList.map (·.ty)).getD [] else []

def isDeviceVector (a : Arena) (t : Nat) : Bool := ((a[underlying a t]?).map (·.isVector)).getD false

def isF32 (a : Arena) (t : Nat) : Bool := primitiveOf a t == some pF32

def isPosition (a : Arena) (t : Nat) : Bool :=
  let ms := membersOf a t
  isDeviceVector a t && ms.length == 4 && ms.all (isF32 a)

def numeric (p : Option Nat) : Bool := p == some pF32 || p == some pI32 || p == some pU32

def isVarying (a : Arena) (t : Nat) : Bool :=
  let ms := membersOf a t
  let vector := isDeviceVector a t && !ms.isEmpty && ms.all fun m => numeric (primitiveOf a m)
  numeric (primitiveOf a t) || vector

def isInterface (a : Arena) (t : Nat) : Bool :=
  match membersOf a t with
  | [] => false
  | f :: rest => isPosition a f && rest.all (isVarying a)

def isVertexInput (a : Arena) (t : Nat) : Bool :=
  let ms := membersOf a t
  ms.length == 2 && ms.all fun m => primitiveOf a m == some pU32

def isIntegerType (a : Arena) (t : Nat) : Bool :=
  let e := if isDeviceVector a t then (membersOf a t).headD t else t
  primitiveOf a e == some pI32 || primitiveOf a e == some pU32

def interfaceMembers (a : Arena) (t : Nat) : List (Nat × Bool) :=
  let u := underlying a t
  if isRecord a u then ((a[u]?).map fun x => x.members.toList.map fun m => (m.ty, m.flat)).getD [] else []

def isColour (a : Arena) (t : Nat) : Bool :=
  let ms := membersOf a t
  ms.length == 4 && ms.all (isF32 a)

def isLane (a : Arena) (t : Nat) : Bool :=
  let u := underlying a t
  let ms : List Nat := if isRecord a u then ((a[u]?).map fun x => x.members.toList.map fun m => underlying a m.ty).getD [] else []
  let isU32 (x : Nat) : Bool := primitiveOf a x == some pU32
  let isIndex3 (x : Nat) : Bool :=
    let inner : List Nat := if isRecord a x then ((a[x]?).map fun e => e.members.toList.map fun m => underlying a m.ty).getD [] else []
    inner.length == 3 && inner.all isU32
  ms.length == 5 && (ms.take 4).all isIndex3 && (ms.getD 4 0 |> isU32)

def computeEntry (entry : Nat) (lane : Option (Nat × Nat)) (size : Nat × Nat × Nat) : L Nat := do
  setVersion Enum.version13
  let uint ← uintTy
  emitSec secMemoryModel Op.memoryModel [Enum.addressingLogical, Enum.memoryGlsl450]
  let void ← voidTy
  let uvec3 ← declare Op.typeVector 0 [uint, 3]
  let vecInput ← declare Op.typePointer 0 [Enum.scInput, uvec3]
  let uintInput ← declare Op.typePointer 0 [Enum.scInput, uint]
  let fty ← declare Op.typeFunction 0 [void]
  let builtins : List (Nat × Nat) :=
    [(Enum.biGlobalInvocationId, vecInput), (Enum.biLocalInvocationId, vecInput), (Enum.biWorkgroupId, vecInput),
     (Enum.biNumWorkgroups, vecInput), (Enum.biLocalInvocationIndex, uintInput)]
  let mut vars : List Nat := []
  for (b, p) in builtins do
    let v ← newId
    emitSec secGlobals Op.variableOp [p, v, Enum.scInput]
    emitSec secAnnotations Op.decorate [v, Enum.decBuiltIn, b]
    vars := vars ++ [v]
  let main ← newId
  emitSec secEntryPoints Op.entryPoint ([Enum.modelGLCompute, main] ++ litStr "main" ++ vars)
  emitSec secExecutionModes Op.executionMode [main, Enum.modeLocalSize, size.1, size.2.1, size.2.2]
  emitF Op.function [void, main, 0, fty]
  let lb ← newId
  emitF Op.label [lb]
  let mut arguments : List Nat := []
  match lane with
  | some (laneType, index3) =>
    let mut parts : List Nat := []
    for v in vars.take 4 do
      let loaded ← instruction Op.load uvec3 [v]
      let mut comps : List Nat := []
      for c in [0:3] do comps := comps ++ [← instruction Op.compositeExtract uint [loaded, c]]
      parts := parts ++ [← instruction Op.compositeConstruct index3 comps]
    let index ← instruction Op.load uint [vars.getD 4 0]
    arguments := [← instruction Op.compositeConstruct laneType (parts ++ [index])]
  | none => pure ()
  let called ← newId
  emitF Op.functionCall ([void, called, entry] ++ arguments)
  emitF Op.returnOp []
  emitF Op.functionEnd []
  return main

def computeCapabilities (main : Nat) : L Unit := do
  let s ← get
  let extra := s.caps
  let controls := !s.contract
  emitSec secCapabilities Op.capability [Enum.capShader]
  if controls then emitSec secCapabilities Op.capability [Enum.capSignedZeroInfNanPreserve]
  for c in extra do emitSec secCapabilities Op.capability [c]
  if controls then emitSec secExtensions Op.extension floatControls
  if extra.contains Enum.capShaderNonUniform then emitSec secExtensions Op.extension (litStr "SPV_EXT_descriptor_indexing")
  if controls then emitSec secExecutionModes Op.executionMode [main, Enum.modeSignedZeroInfNanPreserve, 32]

def vertexEntry (entry : Nat) (first result : Option Nat) : L Nat := do
  let a ← arenaOf
  setVersion Enum.version13
  let void ← voidTy
  let uint ← uintTy
  let index ← interfaceVariable Enum.scInput uint (some Enum.biVertexIndex) 0 false
  let inst ← interfaceVariable Enum.scInput uint (some Enum.biInstanceIndex) 0 false
  let members := match result with | some r => interfaceMembers a r | none => []
  let mut outputs : List (Nat × Nat) := []
  for ((t, flat), position) in members.zipIdx do
    let spirv := (← ty t).getD 0
    let v ← if position == 0 then interfaceVariable Enum.scOutput spirv (some Enum.biPosition) 0 false
      else interfaceVariable Enum.scOutput spirv none (position - 1) (flat || isIntegerType a t)
    outputs := outputs ++ [(v, spirv)]
  let main ← newId
  let fty ← declare Op.typeFunction 0 [void]
  emitSec secMemoryModel Op.memoryModel [Enum.addressingLogical, Enum.memoryGlsl450]
  emitSec secEntryPoints Op.entryPoint ([Enum.modelVertex, main] ++ litStr "main" ++ [index, inst] ++ outputs.map (·.1))
  emitF Op.function [void, main, 0, fty]
  let lb ← newId
  emitF Op.label [lb]
  let vertexTy ← match first with | some f => do pure ((← ty f).getD 0) | none => pure 0
  let resultTy ← match result with | some r => do pure ((← ty r).getD 0) | none => pure 0
  let vi ← newId
  let ii ← newId
  let vertex ← newId
  emitF Op.load [uint, vi, index]
  emitF Op.load [uint, ii, inst]
  emitF Op.compositeConstruct [vertexTy, vertex, vi, ii]
  let returned ← newId
  emitF Op.functionCall [resultTy, returned, entry, vertex]
  for ((v, spirv), position) in outputs.zipIdx do
    let part ← newId
    emitF Op.compositeExtract [spirv, part, returned, position]
    emitF Op.store [v, part]
  emitF Op.returnOp []
  emitF Op.functionEnd []
  return main

def graphicsFragmentEntry (entry : Nat) (first result : Option Nat) (earlyDepth : Bool) : L Nat := do
  let a ← arenaOf
  setVersion Enum.version13
  let void ← voidTy
  let members := match first with | some f => interfaceMembers a f | none => []
  let mut inputs : List (Nat × Nat) := []
  for ((t, flat), position) in members.zipIdx do
    let spirv := (← ty t).getD 0
    let v ← if position == 0 then interfaceVariable Enum.scInput spirv (some Enum.biFragCoord) 0 false
      else interfaceVariable Enum.scInput spirv none (position - 1) (flat || isIntegerType a t)
    inputs := inputs ++ [(v, spirv)]
  let voidResult := match result with | some r => primitiveOf a r == some pVoid | none => true
  let resultTy ← match result with | some r => do pure ((← ty r).getD 0) | none => pure 0
  let output ← if !voidResult then (do pure (some (← interfaceVariable Enum.scOutput resultTy none 0 false))) else pure none
  let recordTy ← match first with | some f => do pure ((← ty f).getD 0) | none => pure 0
  let main ← newId
  let fty ← declare Op.typeFunction 0 [void]
  emitSec secMemoryModel Op.memoryModel [Enum.addressingLogical, Enum.memoryGlsl450]
  emitSec secEntryPoints Op.entryPoint ([Enum.modelFragment, main] ++ litStr "main" ++ inputs.map (·.1) ++ output.toList)
  emitSec secExecutionModes Op.executionMode [main, Enum.modeOriginUpperLeft]
  if earlyDepth then emitSec secExecutionModes Op.executionMode [main, Enum.modeEarlyFragmentTests]
  emitF Op.function [void, main, 0, fty]
  let lb ← newId
  emitF Op.label [lb]
  let mut loaded : List Nat := []
  for (v, spirv) in inputs do
    let x ← newId
    emitF Op.load [spirv, x, v]
    loaded := loaded ++ [x]
  let record ← newId
  emitF Op.compositeConstruct ([recordTy, record] ++ loaded)
  let returned ← newId
  emitF Op.functionCall [if voidResult then void else resultTy, returned, entry, record]
  match output with
  | some v => emitF Op.store [v, returned]
  | none => pure ()
  emitF Op.returnOp []
  emitF Op.functionEnd []
  return main

def pixelEntry (entry result : Nat) (colour earlyDepth : Bool) : L Unit := do
  emitSec secCapabilities Op.capability [Enum.capShader]
  emitSec secCapabilities Op.capability [Enum.capSignedZeroInfNanPreserve]
  emitSec secExtensions Op.extension floatControls
  emitSec secMemoryModel Op.memoryModel [Enum.addressingLogical, Enum.memoryGlsl450]
  let void ← voidTy
  let float ← floatTy
  let uint ← uintTy
  let vec4 ← declare Op.typeVector 0 [float, 4]
  let input ← declare Op.typePointer 0 [Enum.scInput, vec4]
  let output ← declare Op.typePointer 0 [Enum.scOutput, vec4]
  let fty ← declare Op.typeFunction 0 [void]
  let byte ← constant uint 255
  let scale ← constant float 998277249
  let mut shifts : List Nat := []
  for sh in [0, 8, 16, 24] do shifts := shifts ++ [← constant uint sh]
  let coord ← newId
  let out ← newId
  emitSec secGlobals Op.variableOp [input, coord, Enum.scInput]
  emitSec secGlobals Op.variableOp [output, out, Enum.scOutput]
  emitSec secAnnotations Op.decorate [coord, Enum.decBuiltIn, Enum.biFragCoord]
  emitSec secAnnotations Op.decorate [out, Enum.decLocation, 0]
  let main ← newId
  emitSec secEntryPoints Op.entryPoint ([Enum.modelFragment, main] ++ litStr "main" ++ [coord, out])
  emitSec secExecutionModes Op.executionMode [main, Enum.modeOriginUpperLeft]
  if earlyDepth then emitSec secExecutionModes Op.executionMode [main, Enum.modeEarlyFragmentTests]
  emitSec secExecutionModes Op.executionMode [main, Enum.modeSignedZeroInfNanPreserve, 32]
  emitF Op.function [void, main, 0, fty]
  let lb ← newId
  emitF Op.label [lb]
  let position ← newId
  emitF Op.load [vec4, position, coord]
  let x ← newId
  let y ← newId
  emitF Op.compositeExtract [float, x, position, 0]
  emitF Op.compositeExtract [float, y, position, 1]
  let value ← newId
  emitF Op.functionCall [result, value, entry, x, y]
  let mut members : List Nat := []
  if colour then
    for m in [0:4] do
      let ch ← newId
      emitF Op.compositeExtract [float, ch, value, m]
      members := members ++ [ch]
  let mut bytes : List Nat := []
  if !colour then
    let bits ← newId
    emitF Op.bitcast [uint, bits, value]
    for sh in shifts do
      let moved ← newId
      let masked ← newId
      let level ← newId
      let unit ← newId
      emitF Op.shiftRightLogical [uint, moved, bits, sh]
      emitF Op.bitwiseAnd [uint, masked, moved, byte]
      emitF Op.convertUToF [float, level, masked]
      emitF Op.fMul [float, unit, level, scale]
      emitSec secAnnotations Op.decorate [unit, Enum.decNoContraction]
      bytes := bytes ++ [unit]
  let pixel ← newId
  emitF Op.compositeConstruct ([vec4, pixel] ++ members ++ bytes)
  emitF Op.store [out, pixel]
  emitF Op.returnOp []
  emitF Op.functionEnd []

/-! ## The entry's parameters against its stage -/

structure Params where
  skip : Nat
  laneFirst : Bool
  colour : Bool
  graphics : Bool
  entryFirst : Option Nat
  entryResult : Option Nat
  rest : List (Nat × Nat × Nat)
  resources : List Nat
  blocksAt : List (Nat × Nat × Nat)
  signatureOk : Bool

def maxResources : Nat := 2

def bindsResource (a : Arena) (t : Nat) : Bool := isResource a t || isHandle a t

def parametersOf (a : Arena) (k : KKernel) : Params :=
  let isCompute := k.stage == 1
  let hir := (k.functions[0]?.getD default)
  let localTy (p : Nat) : Option Nat := (hir.locals[p]?).map (·.ty)
  let colour := isColour a hir.result
  let isF32P (p : Nat) : Bool := (localTy p).any fun t => primitiveOf a t == some pF32
  let params := hir.params.toList
  let pixelOk := (primitiveOf a hir.result == some pF32 || colour) && params.length ≥ 2 && (params.take 2).all isF32P
  let first := params.head?.bind localTy
  let laneFirst := first.any (isLane a)
  let graphicsStage := k.stage == 2 || (k.stage == 0 && first.any (isInterface a))
  let skip := if isCompute then (if laneFirst then 1 else 0) else if graphicsStage then 1 else 2
  let rest : List (Nat × Nat × Nat) := (params.zipIdx.drop skip).filterMap fun (p, position) =>
    (localTy p).map fun t => (position, p, t)
  let blocksAt : List (Nat × Nat × Nat) := rest.filterMap fun (position, _, t) =>
    if isResource a t then (resourcePayload a t).map fun pl => (position, t, pl) else none
  let resources := blocksAt.map (·.2.2)
  let fragmentOk := pixelOk && rest.length == resources.length && resources.length ≤ maxResources
  let voidResult := primitiveOf a hir.result == some pVoid
  let computeOk := voidResult && rest.all fun (_, _, t) => bindsResource a t
  let resourcesOk := rest.all fun (_, _, t) => bindsResource a t
  let isVoidR := primitiveOf a hir.result == some pVoid
  let vertex := k.stage == 2 && first.any (isVertexInput a) && isInterface a hir.result
  let fragment := k.stage == 0 && first.any (isInterface a) && (isVoidR || isPosition a hir.result)
  let graphicsOk := resourcesOk && (vertex || fragment)
  let ok := if isCompute then computeOk else if graphicsStage then graphicsOk else fragmentOk
  { skip := skip, laneFirst := laneFirst, colour := colour, graphics := graphicsStage, entryFirst := first,
    entryResult := some hir.result, rest := rest, resources := resources, blocksAt := blocksAt, signatureOk := ok }

def bindingOf (k : KKernel) (skip position : Nat) : Nat × Nat :=
  match (k.bindings[position]?).bind (fun x => x) with
  | some (s, b) => (s, b)
  | none => (0, position - skip)

def takesNoBinding (a : Arena) (t : Nat) : Bool :=
  resourceKindOf a t == some rPush || resourceKindOf a t == some rWorkgroup

/-! ## The module -/

def initial (a : Arena) (k : KKernel) : LS :=
  { arena := a, kernel := k, m := SMod.empty, contract := k.contract, types := {}, glsl := none, resources := #[],
    payloads := #[], handles := {}, laid := {}, caps := [], entryVars := {}, arities := {},
    isCompute := k.stage == 1, isFragment := k.stage == 0, nonuniform := {}, globals := {}, bindingArrays := false,
    instances := [], pending := [], ids := #[], refused := [], unported := [], cur := 0, stack := [], values := #[],
    homes := #[], variables := #[], resLocals := #[], block := 0, frames := #[], terminated := false }

def lowerBody (a : Arena) (k : KKernel) : L (Option Nat) := do
  let hir := (k.functions[0]?.getD default)
  let isCompute := k.stage == 1
  let params := parametersOf a k
  let derived : List (Except String Layout) := params.resources.map (deriveBlock a)
  modify fun s => { s with payloads := (params.resources.map (underlying a)).toArray }
  if !params.signatureOk then refuse "the entry's signature does not fit its stage"
  for d in derived do
    match d with
    | .error m => refuse s!"a resource whose payload has no std140 block: {m}"
    | .ok _ => pure ()
  let pairs := (params.rest.filter fun (_, _, t) => bindsResource a t && !takesNoBinding a t).map fun (pos, _, _) => bindingOf k params.skip pos
  let sorted := pairs.mergeSort (fun x y => x.1 < y.1 || (x.1 == y.1 && x.2 ≤ y.2))
  let rec dup : List (Nat × Nat) → Bool
    | x :: y :: r => x == y || dup (y :: r)
    | _ => false
  if dup sorted then refuse "two resources bound at the same set and binding"
  for (_, _, t) in params.rest do
    if resourceKindOf a t == some rStorage then
      match argument a t 0 with
      | some e => match deriveIn a e 1 with
        | .error m => refuse s!"a storage(T) whose T has no storage layout: {m}"
        | .ok _ => pure ()
      | none => pure ()
  -- declare_blocks
  let mut blocks : Array (Option Block) := #[]
  for (d, (position, t, _)) in derived.zip params.blocksAt do
    let push := resourceKindOf a t == some rPush
    let cls := if push then Enum.scPushConstant else Enum.scUniform
    match d with
    | .ok layout =>
      let (set, binding) := bindingOf k params.skip position
      blocks := blocks.push (some (← declareBlock layout set binding cls))
    | .error _ => blocks := blocks.push none
  modify fun s => { s with resources := blocks }
  -- declare_handles
  for (position, local_, t) in params.rest do
    if isHandle a t then
      let (set, binding) := bindingOf k params.skip position
      let v ← handleVariable t set binding
      if v.isNone then refuse "a resource parameter whose type has no device declaration"
      modify fun s => { s with entryVars := s.entryVars.insert local_ (v.getD 0) }
  -- link_functions
  let mut ids : Array Nat := #[]
  for _ in k.functions do ids := ids.push (← newId)
  let mut arities : Std.HashMap Nat Nat := {}
  for (f, id) in k.functions.toList.zip ids.toList do
    let n := (f.params.toList.filter fun p => !((f.locals[p]?).any fun l => isResource a l.ty)).length
    arities := arities.insert id n
  modify fun s => { s with ids := ids, arities := arities }
  -- entry_main
  let float ← floatTy
  let result ← if params.colour then (do pure ((← ty hir.result).getD float)) else pure float
  let entryId := ids[0]?.getD 0
  let laneTy := if params.laneFirst then (hir.params[0]?).bind fun p => (hir.locals[p]?).map (·.ty) else none
  let laneTypes : Option (Nat × Nat) ← match laneTy with
    | some lt =>
      let index3 := (a[underlying a lt]?).bind fun x => x.members[0]?
      let l ← ty lt
      let i ← match index3 with | some m => ty m.ty | none => pure none
      pure (match l, i with | some x, some y => some (x, y) | _, _ => none)
    | none => pure none
  let early := k.stage == 0 && k.earlyDepth
  let main : Option Nat ←
    if isCompute then (do pure (some (← computeEntry entryId laneTypes k.extent)))
    else if params.graphics then
      (if k.stage == 2 then (do pure (some (← vertexEntry entryId params.entryFirst params.entryResult)))
       else (do pure (some (← graphicsFragmentEntry entryId params.entryFirst params.entryResult early))))
    else pure none
  match main with
  | none => pixelEntry entryId result params.colour early
  | some _ => pure ()
  -- bodies
  let templates := (k.functions.toList.zip ids.toList).zipIdx.filterMap fun ((f, id), idx) =>
    if idx != 0 && takesHandle a f then some id else none
  for (fi, id) in ids.toList.zipIdx.map (fun (id, fi) => (fi, id)) do
    if !templates.contains id then functionEmit fi id []
  emitInstances
  -- capabilities
  match main with
  | some m => computeCapabilities m
  | none => for c in (← get).caps do emitSec secCapabilities Op.capability [c]
  return main

/-- One kernel's module bytes, when nothing was refused or left unported, with the reasons otherwise. -/
def lowerKernel (a : Arena) (k : KKernel) : Option (List Nat) × List String × List String :=
  if k.functions.isEmpty then (none, ["a kernel with no bodies"], [])
  else
    let (_, s) := (lowerBody a k).run (initial a k)
    let bytes := if s.refused.isEmpty && s.unported.isEmpty then s.m.bytes else none
    (bytes, s.refused.reverse, s.unported.reverse)

end Spv
end NynPlugin
