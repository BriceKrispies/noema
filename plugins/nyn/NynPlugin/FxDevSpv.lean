import NynPlugin.FxDevTables
/-!
# `NynPlugin.FxDevSpv`: the shader side of nyn's device family (WG-6397)

The SPIR-V scan, the `manifest.json` reader, the manifest-against-layout agreement, the shader
preparation of `DS_DEFINE` and the feature derivation, as Noema definitions (ingest subset: `Nat`,
`Bool`, `Option`, `Prod`, `Array`, structures, structural recursion on a counter).  A byte string is an
`Array Nat` of values below 256.  Mirrors `nyn_effect_device_data.h` (`nyn_dv_spv_scan_words`, the
`nyn_dv_json_*` reader, `nyn_dv_manifest_*`) and `nyn_effect_device_make.h` (`nyn_dv_manifest_agrees`,
`nyn_dv_prepare_shaders`, `nyn_dv_derive_features`).

No bit operations are used: a feature mask is a `Nat` whose bit `id` is `2^id`; `orMask` is the
bitwise or by digit recursion.
-/
namespace NynPlugin.FxDev

open NynPlugin.FxGpu

/-! ## The feature table (`NYN_DV_FEATURES`, in enum order) -/

def fidRobustBuffer : Nat := 0
def fidImageCubeArray : Nat := 1
def fidIndependentBlend : Nat := 2
def fidSampleRateShading : Nat := 3
def fidMultiDrawIndirect : Nat := 4
def fidDrawIndirectFirstInstance : Nat := 5
def fidDepthClamp : Nat := 6
def fidDepthBiasClamp : Nat := 7
def fidSamplerAnisotropy : Nat := 8
def fidVertexStoresAtomics : Nat := 9
def fidFragmentStoresAtomics : Nat := 10
def fidImageGatherExtended : Nat := 11
def fidStorageImageExtendedFormats : Nat := 12
def fidStorageImageReadWithoutFormat : Nat := 13
def fidStorageImageWriteWithoutFormat : Nat := 14
def fidUniformBufferArrayDynamic : Nat := 15
def fidSampledImageArrayDynamic : Nat := 16
def fidStorageBufferArrayDynamic : Nat := 17
def fidStorageImageArrayDynamic : Nat := 18
def fidClipDistance : Nat := 19
def fidCullDistance : Nat := 20
def fidShaderFloat64 : Nat := 21
def fidShaderInt64 : Nat := 22
def fidShaderInt16 : Nat := 23
def fidStorageBuffer16Bit : Nat := 24
def fidUniformStorageBuffer16Bit : Nat := 25
def fidStoragePushConstant16Bit : Nat := 26
def fidStorageInputOutput16Bit : Nat := 27
def fidVariablePointersStorageBuffer : Nat := 28
def fidVariablePointers : Nat := 29
def fidShaderDrawParameters : Nat := 30
def fidStorageBuffer8Bit : Nat := 31
def fidUniformStorageBuffer8Bit : Nat := 32
def fidStoragePushConstant8Bit : Nat := 33
def fidShaderBufferInt64Atomics : Nat := 34
def fidShaderFloat16 : Nat := 35
def fidShaderInt8 : Nat := 36
def fidUniformBufferArrayNonUniform : Nat := 37
def fidSampledImageArrayNonUniform : Nat := 38
def fidStorageBufferArrayNonUniform : Nat := 39
def fidStorageImageArrayNonUniform : Nat := 40
def fidDescriptorBindingPartiallyBound : Nat := 41
def fidRuntimeDescriptorArray : Nat := 42
def fidSeparateDepthStencilLayouts : Nat := 43
def fidVulkanMemoryModel : Nat := 44
def fidDemoteToHelperInvocation : Nat := 45
def fidDynamicRendering : Nat := 46
def fidRobustBufferAccess2 : Nat := 47
def fidRobustImageAccess2 : Nat := 48
def kFiles : Array Nat := #[102, 105, 108, 101, 115]
def kFile : Array Nat := #[102, 105, 108, 101]
def kStage : Array Nat := #[115, 116, 97, 103, 101]
def kBindings : Array Nat := #[98, 105, 110, 100, 105, 110, 103, 115]
def kGroup : Array Nat := #[103, 114, 111, 117, 112]
def kBinding : Array Nat := #[98, 105, 110, 100, 105, 110, 103]
def kArrayCount : Array Nat := #[97, 114, 114, 97, 121, 95, 99, 111, 117, 110, 116]
def kSpirvSet : Array Nat := #[115, 112, 105, 114, 118, 95, 115, 101, 116]
def kSpirvBinding : Array Nat := #[115, 112, 105, 114, 118, 95, 98, 105, 110, 100, 105, 110, 103]
def kKind : Array Nat := #[107, 105, 110, 100]
def kAccess : Array Nat := #[97, 99, 99, 101, 115, 115]
def kCompiler : Array Nat := #[99, 111, 109, 112, 105, 108, 101, 114]
def kNyn : Array Nat := #[110, 121, 110]
def kUniform : Array Nat := #[117, 110, 105, 102, 111, 114, 109]
def kStorageBuffer : Array Nat := #[115, 116, 111, 114, 97, 103, 101, 32, 98, 117, 102, 102, 101, 114]
def kSampledTexture : Array Nat := #[115, 97, 109, 112, 108, 101, 100, 32, 116, 101, 120, 116, 117, 114, 101]
def kStorageTexture : Array Nat := #[115, 116, 111, 114, 97, 103, 101, 32, 116, 101, 120, 116, 117, 114, 101]
def kRead : Array Nat := #[114, 101, 97, 100]
def kWrite : Array Nat := #[119, 114, 105, 116, 101]
def kReadWrite : Array Nat := #[114, 101, 97, 100, 95, 119, 114, 105, 116, 101]
def kCompute : Array Nat := #[99, 111, 109, 112, 117, 116, 101]
def kVertex : Array Nat := #[118, 101, 114, 116, 101, 120]
def kFragment : Array Nat := #[102, 114, 97, 103, 109, 101, 110, 116]

/-- `NYN_DV_FEATURE_COUNT`. -/
def featureCount : Nat := 48

/-- `1 << id`. -/
def bit (id : Nat) : Nat := pow2 id

/-- Bit `id` of a mask is set. -/
def hasBit (m id : Nat) : Bool := (m / pow2 id) % 2 = 1

/-- `m |= 1 << id`. -/
def orBit (m id : Nat) : Nat := if hasBit m id then m else m + pow2 id

def orMaskGo : Nat → Nat → Nat → Nat
  | 0, _, _ => 0
  | n + 1, a, b => (if a % 2 = 1 || b % 2 = 1 then 1 else 0) + 2 * orMaskGo n (a / 2) (b / 2)

/-- `a | b` for masks below `2^64`. -/
def orMask (a b : Nat) : Nat := orMaskGo 64 a b

/-- `NYN_DV_NO_FEATURE`. -/
def noFeature : Nat := 255

/-- The capability table (`nyn_dv_caps`): the feature a capability requires, `noFeature` when it
requires none, 256 when the capability has no row. -/
def capRow (cap : Nat) : Nat :=
  if cap = 0 then 255
  else if cap = 1 then 255
  else if cap = 9 then 35
  else if cap = 10 then 21
  else if cap = 11 then 22
  else if cap = 12 then 34
  else if cap = 22 then 23
  else if cap = 25 then 11
  else if cap = 28 then 15
  else if cap = 29 then 16
  else if cap = 30 then 17
  else if cap = 31 then 18
  else if cap = 32 then 19
  else if cap = 33 then 20
  else if cap = 34 then 1
  else if cap = 35 then 3
  else if cap = 39 then 36
  else if cap = 43 then 255
  else if cap = 44 then 255
  else if cap = 45 then 1
  else if cap = 46 then 255
  else if cap = 47 then 255
  else if cap = 49 then 12
  else if cap = 50 then 255
  else if cap = 51 then 255
  else if cap = 55 then 13
  else if cap = 56 then 14
  else if cap = 61 then 255
  else if cap = 62 then 255
  else if cap = 63 then 255
  else if cap = 64 then 255
  else if cap = 65 then 255
  else if cap = 66 then 255
  else if cap = 67 then 255
  else if cap = 68 then 255
  else if cap = 4427 then 30
  else if cap = 4433 then 24
  else if cap = 4434 then 25
  else if cap = 4435 then 26
  else if cap = 4436 then 27
  else if cap = 4441 then 28
  else if cap = 4442 then 29
  else if cap = 4448 then 31
  else if cap = 4449 then 32
  else if cap = 4450 then 33
  else if cap = 4466 then 255
  else if cap = 5301 then 255
  else if cap = 5302 then 42
  else if cap = 5306 then 37
  else if cap = 5307 then 38
  else if cap = 5308 then 39
  else if cap = 5309 then 40
  else if cap = 5345 then 44
  else if cap = 5379 then 45
  else 256

/-! ## The SPIR-V scan (`nyn_dv_spv_scan_words`) -/

def spvMagic : Nat := 119734787
def entryNameMax : Nat := 128

structure Scan where
  failed : Bool
  unknownCapability : Bool
  executionModel : Nat
  features : Nat
  entry : Array Nat

structure ScanSt where
  failed : Bool
  unknown : Bool
  model : Nat
  features : Nat
  entry : Array Nat
  named : Bool

/-- The entry point's name: bytes from `base`, at most `room`, stopping at a zero byte or at 127
characters; the name and the index it stopped at. -/
def nameGo (b : Array Nat) (base room : Nat) : Nat → Nat → Array Nat → Array Nat × Nat
  | 0, i, acc => (acc, i)
  | n + 1, i, acc =>
    if i < room && b.getD (base + i) 0 ≠ 0 && i + 1 < entryNameMax then
      nameGo b base room n (i + 1) (acc.push (b.getD (base + i) 0))
    else (acc, i)

/-- One word-stream step per instruction: `pos` is the word index, `count` the word count. -/
def scanGo (b : Array Nat) (count : Nat) : Nat → Nat → ScanSt → ScanSt
  | 0, _, st => { st with failed := true }
  | n + 1, pos, st =>
    if pos ≥ count then st
    else
      let w := le b (4 * pos) 4
      let opcode := w % 65536
      let length := w / 65536
      if length = 0 || pos + length > count then { st with failed := true }
      else if opcode = 17 && length = 2 then
        let cap := le b (4 * (pos + 1)) 4
        let row := capRow cap
        let st1 :=
          if row = 256 then (if st.unknown then st else { st with unknown := true })
          else if row = noFeature then st
          else { st with features := orBit st.features row }
        scanGo b count n (pos + length) st1
      else if opcode = 15 && !st.named && length ≥ 4 then
        let base := 4 * (pos + 3)
        let room := (length - 3) * 4
        let r := nameGo b base room entryNameMax 0 #[]
        let named := r.2 < room && b.getD (base + r.2) 0 = 0
        scanGo b count n (pos + length)
          { st with model := le b (4 * (pos + 1)) 4, entry := r.1, named := named }
      else scanGo b count n (pos + length) st

/-- `nyn_dv_spv_scan_words` over the bytes of a module (a multiple of 4). `failed` is the function's
return value 1; `unknownCapability` is `unknown_capability != 0`. -/
def spvScan (b : Array Nat) : Scan :=
  let count := b.size / 4
  if count < 5 || le b 0 4 ≠ spvMagic then
    { failed := true, unknownCapability := false, executionModel := 0, features := 0, entry := #[] }
  else
    let st := scanGo b count count 5
      { failed := false, unknown := false, model := 0, features := 0, entry := #[], named := false }
    { failed := st.failed || !st.named, unknownCapability := st.unknown, executionModel := st.model,
      features := st.features, entry := st.entry }

/-! ## The JSON reader (`nyn_dv_json_*`) -/

/-- The reader: the position, and the sticky `bad` flag. -/
structure J where
  p : Nat
  bad : Bool

def jBad (j : J) : J := { j with bad := true }

def isWs (c : Nat) : Bool := c = 32 || c = 10 || c = 13 || c = 9

def arrEq (a b : Array Nat) : Bool := a.size == b.size && sameBytes a 0 b b.size

def cutGo (a : Array Nat) : Nat → Nat → Array Nat → Array Nat
  | 0, _, acc => acc
  | n + 1, i, acc =>
    if i < a.size && a.getD i 0 ≠ 0 then cutGo a n (i + 1) (acc.push (a.getD i 0)) else acc

/-- A C string: the bytes before the first zero. -/
def cutNul (a : Array Nat) : Array Nat := cutGo a a.size 0 #[]

/-- `nyn_dv_json_ws`. -/
def jsWs (t : Array Nat) : Nat → J → J
  | 0, j => j
  | n + 1, j => if j.p < t.size && isWs (t.getD j.p 0) then jsWs t n { j with p := j.p + 1 } else j

/-- `nyn_dv_json_eat`. -/
def jsEat (t : Array Nat) (ch : Nat) (j : J) : Bool × J :=
  let j1 := jsWs t t.size j
  if j1.p < t.size && t.getD j1.p 0 = ch then (true, { j1 with p := j1.p + 1 }) else (false, j1)

def strPush (cap : Nat) (acc : Array Nat) (c : Nat) : Array Nat :=
  if acc.size + 1 < cap then acc.push c else acc

/-- The body of `nyn_dv_json_string`: the position after the string's last character, and the
characters kept (at most `cap - 1`). -/
def strGo (t : Array Nat) (cap : Nat) : Nat → Nat → Array Nat → Nat × Array Nat
  | 0, p, acc => (p, acc)
  | n + 1, p, acc =>
    if p < t.size && t.getD p 0 ≠ 34 then
      let ch := t.getD p 0
      if ch = 92 && p + 1 < t.size then
        let e := t.getD (p + 1) 0
        if e = 117 then
          let p2 := p + 2
          strGo t cap n (if t.size - p2 ≥ 4 then p2 + 4 else t.size) (strPush cap acc 63)
        else
          strGo t cap n (p + 2)
            (strPush cap acc (if e = 110 then 10 else if e = 116 then 9 else if e = 114 then 13 else e))
      else strGo t cap n (p + 1) (strPush cap acc ch)
    else (p, acc)

/-- `nyn_dv_json_string`: a string value, kept to `cap - 1` characters, as a C string. -/
def jsString (t : Array Nat) (cap : Nat) (j : J) : Array Nat × J :=
  let j1 := jsWs t t.size j
  if !(j1.p < t.size && t.getD j1.p 0 = 34) then (#[], jBad j1)
  else
    let r := strGo t cap t.size (j1.p + 1) #[]
    if r.1 ≥ t.size then (cutNul r.2, jBad { j1 with p := r.1 })
    else (cutNul r.2, { j1 with p := r.1 + 1 })

def numGo (t : Array Nat) : Nat → Nat → Nat → Nat × Nat
  | 0, p, v => (p, v)
  | n + 1, p, v =>
    if p < t.size && t.getD p 0 ≥ 48 && t.getD p 0 ≤ 57 then
      let v1 := v * 10 + (t.getD p 0 - 48)
      numGo t n (p + 1) (if v1 > 4294967295 then 4294967295 else v1)
    else (p, v)

/-- `nyn_dv_json_number`. -/
def jsNumber (t : Array Nat) (j : J) : Nat × J :=
  let j1 := jsWs t t.size j
  if !(j1.p < t.size && t.getD j1.p 0 ≥ 48 && t.getD j1.p 0 ≤ 57) then (0, jBad j1)
  else
    let r := numGo t t.size j1.p 0
    (r.2, { j1 with p := r.1 })

def scalarEnd (t : Array Nat) : Nat → Nat → Nat
  | 0, p => p
  | n + 1, p =>
    if p < t.size && t.getD p 0 ≠ 44 && t.getD p 0 ≠ 125 && t.getD p 0 ≠ 93 && !(isWs (t.getD p 0))
    then scalarEnd t n (p + 1) else p

/-- `nyn_dv_json_skip` with the recursion made a loop over an explicit stack of closing characters
(`sp` entries used; at most 32 levels). `v` says a value starts here, else one just ended. -/
def skipGo (t : Array Nat) : Nat → J → Array Nat → Nat → Bool → J
  | 0, j, _, _, _ => jBad j
  | n + 1, j, st, sp, v =>
    if j.bad then j
    else if v then
      let j1 := jsWs t t.size j
      if j1.p ≥ t.size || sp ≥ 32 then jBad j1
      else
        let c := t.getD j1.p 0
        if c = 34 then skipGo t n (jsString t 0 j1).2 st sp false
        else if c = 123 || c = 91 then
          let close := if c = 123 then 125 else 93
          let e := jsEat t close { j1 with p := j1.p + 1 }
          if e.1 then skipGo t n e.2 st sp false
          else if c = 123 then
            let k := jsString t 0 e.2
            let col := jsEat t 58 k.2
            if col.1 then skipGo t n col.2 (st.setIfInBounds sp 125) (sp + 1) true else jBad col.2
          else skipGo t n e.2 (st.setIfInBounds sp 93) (sp + 1) true
        else skipGo t n { j1 with p := scalarEnd t t.size j1.p } st sp false
    else if sp = 0 then j
    else
      let top := st.getD (sp - 1) 0
      let cm := jsEat t 44 j
      if cm.1 then
        if top = 125 then
          let k := jsString t 0 cm.2
          let col := jsEat t 58 k.2
          if col.1 then skipGo t n col.2 st sp true else jBad col.2
        else skipGo t n cm.2 st sp true
      else
        let cl := jsEat t top cm.2
        if cl.1 then skipGo t n cl.2 st (sp - 1) false else jBad cl.2

/-- `nyn_dv_json_skip(json, 1)`. -/
def jsSkip (t : Array Nat) (j : J) : J :=
  skipGo t (4 * t.size + 8) j (Array.replicate 33 0) 0 true

/-! ## The manifest (`nyn_dv_manifest_*`) -/

structure ManifestBinding where
  group : Nat
  spirvSet : Nat
  binding : Nat
  spirvBinding : Nat
  kind : Nat
  arrayCount : Nat
  writable : Nat

structure ManifestFile where
  file : Array Nat
  stage : Array Nat
  bindings : Array ManifestBinding
  overflow : Bool

def manifestBindingsMax : Nat := 128

def noBinding : ManifestBinding :=
  { group := 0, spirvSet := 0, binding := 0, spirvBinding := 0, kind := 0, arrayCount := 1, writable := 0 }

def noManifestFile : ManifestFile := { file := #[], stage := #[], bindings := #[], overflow := false }

/-- `nyn_dv_manifest_kind`. -/
def manifestKind (kind access : Array Nat) : Nat :=
  if arrEq kind kUniform then 0
  else if arrEq kind kStorageBuffer then (if arrEq access kRead then 2 else 1)
  else if arrEq kind kSampledTexture then 3
  else if arrEq kind kStorageTexture then 4
  else 5

structure BSt where
  j : J
  b : ManifestBinding
  kind : Array Nat
  access : Array Nat

/-- The key loop of `nyn_dv_manifest_binding_object` after the opening brace. -/
def bindKeys (t : Array Nat) : Nat → BSt → BSt
  | 0, s => { s with j := jBad s.j }
  | n + 1, s =>
    if s.j.bad then s
    else
      let e := jsEat t 125 s.j
      if e.1 then { s with j := e.2 }
      else
        let k := jsString t 32 e.2
        let col := jsEat t 58 k.2
        if !col.1 then { s with j := jBad col.2 }
        else
          let key := k.1
          let j1 := col.2
          let s1 : BSt :=
            if arrEq key kGroup then
              let r := jsNumber t j1
              { s with j := r.2, b := { s.b with group := r.1 } }
            else if arrEq key kBinding then
              let r := jsNumber t j1
              { s with j := r.2, b := { s.b with binding := r.1 } }
            else if arrEq key kArrayCount then
              let r := jsNumber t j1
              { s with j := r.2, b := { s.b with arrayCount := r.1 } }
            else if arrEq key kSpirvSet then
              let r := jsNumber t j1
              { s with j := r.2, b := { s.b with spirvSet := r.1 } }
            else if arrEq key kSpirvBinding then
              let r := jsNumber t j1
              { s with j := r.2, b := { s.b with spirvBinding := r.1 } }
            else if arrEq key kKind then
              let r := jsString t 32 j1
              { s with j := r.2, kind := r.1 }
            else if arrEq key kAccess then
              let r := jsString t 16 j1
              { s with j := r.2, access := r.1 }
            else { s with j := jsSkip t j1 }
          let c := jsEat t 44 s1.j
          bindKeys t n { s1 with j := c.2 }

/-- `nyn_dv_manifest_binding_object`: one entry of `bindings`. -/
def bindingObject (t : Array Nat) (j : J) (f : ManifestFile) : ManifestFile × J :=
  let e := jsEat t 123 j
  if !e.1 then (f, jBad e.2)
  else
    let s := bindKeys t (t.size + 2) { j := e.2, b := noBinding, kind := #[], access := #[] }
    let b := { s.b with kind := manifestKind s.kind s.access,
                        writable := if arrEq s.access kWrite || arrEq s.access kReadWrite then 1 else 0 }
    if s.j.bad then (f, s.j)
    else if f.bindings.size < manifestBindingsMax then ({ f with bindings := f.bindings.push b }, s.j)
    else ({ f with overflow := true }, s.j)

def bindList (t : Array Nat) : Nat → J → ManifestFile → ManifestFile × J
  | 0, j, f => (f, jBad j)
  | n + 1, j, f =>
    if j.bad then (f, j)
    else
      let e := jsEat t 93 j
      if e.1 then (f, e.2)
      else
        let r := bindingObject t e.2 f
        let c := jsEat t 44 r.2
        bindList t n c.2 r.1

def fileKeys (t : Array Nat) : Nat → J → ManifestFile → ManifestFile × J
  | 0, j, f => (f, jBad j)
  | n + 1, j, f =>
    if j.bad then (f, j)
    else
      let e := jsEat t 125 j
      if e.1 then (f, e.2)
      else
        let k := jsString t 32 e.2
        let col := jsEat t 58 k.2
        if !col.1 then (f, jBad col.2)
        else
          let key := k.1
          let r : ManifestFile × J :=
            if arrEq key kFile then
              let s := jsString t 160 col.2
              ({ f with file := s.1 }, s.2)
            else if arrEq key kStage then
              let s := jsString t 16 col.2
              ({ f with stage := s.1 }, s.2)
            else if arrEq key kBindings then
              let o := jsEat t 91 col.2
              if !o.1 then (f, jBad o.2) else bindList t (t.size + 2) o.2 f
            else (f, jsSkip t col.2)
          let c := jsEat t 44 r.2
          fileKeys t n c.2 r.1

/-- `nyn_dv_manifest_file_object`: one element of `files`. -/
def fileObject (t : Array Nat) (j : J) : ManifestFile × J :=
  let e := jsEat t 123 j
  if !e.1 then (noManifestFile, jBad e.2) else fileKeys t (t.size + 2) e.2 noManifestFile

def filesLoop (t : Array Nat) (name : Array Nat) : Nat → J → Option ManifestFile × J
  | 0, j => (none, jBad j)
  | n + 1, j =>
    if j.bad then (none, j)
    else
      let e := jsEat t 93 j
      if e.1 then (none, e.2)
      else
        let r := fileObject t e.2
        if !r.2.bad && arrEq r.1.file name then (some r.1, r.2)
        else
          let c := jsEat t 44 r.2
          filesLoop t name n c.2

/-- The answer of `nyn_dv_manifest_find`: `bad` is its return value 1 (malformed), `found` the entry. -/
structure Found where
  bad : Bool
  found : Option ManifestFile

def topKeys (t : Array Nat) (name : Array Nat) : Nat → J → Found
  | 0, _ => { bad := true, found := none }
  | n + 1, j =>
    if j.bad then { bad := true, found := none }
    else
      let e := jsEat t 125 j
      if e.1 then { bad := false, found := none }
      else
        let k := jsString t 32 e.2
        let col := jsEat t 58 k.2
        if !col.1 then { bad := true, found := none }
        else if arrEq k.1 kFiles then
          let o := jsEat t 91 col.2
          if !o.1 then { bad := true, found := none }
          else
            let r := filesLoop t name (t.size + 2) o.2
            match r.1 with
            | some f => { bad := false, found := some f }
            | none =>
              let c := jsEat t 44 r.2
              topKeys t name n c.2
        else
          let s := jsSkip t col.2
          let c := jsEat t 44 s
          topKeys t name n c.2

/-- `nyn_dv_manifest_find`, keeping the malformed/not-found distinction. -/
def manifestLookup (text : Array Nat) (name : Array Nat) : Found :=
  let e := jsEat text 123 { p := 0, bad := false }
  if !e.1 then { bad := true, found := none } else topKeys text name (text.size + 2) e.2

/-- The entry whose `file` is `name`; none when malformed or absent. -/
def manifestFind (text : Array Nat) (name : Array Nat) : Option ManifestFile :=
  (manifestLookup text name).found

/-! ### The manifest read once

`manifestFind` parses the files array up to the entry it wants, so a lookup per shader stage reads the
manifest hundreds of times.  `manifestIndex` reads it once and keeps every entry before the first malformed
one, in order; the first entry whose `file` is `name` is what `manifestFind` answers (an entry after a
malformed point is never reached by either). -/

def filesCollect (t : Array Nat) : Nat → J → Array ManifestFile → Array ManifestFile × J
  | 0, j, acc => (acc, jBad j)
  | n + 1, j, acc =>
    if j.bad then (acc, j)
    else
      let e := jsEat t 93 j
      if e.1 then (acc, e.2)
      else
        let r := fileObject t e.2
        if r.2.bad then (acc, r.2)
        else
          let c := jsEat t 44 r.2
          filesCollect t n c.2 (acc.push r.1)

def topCollect (t : Array Nat) : Nat → J → Array ManifestFile → Array ManifestFile
  | 0, _, acc => acc
  | n + 1, j, acc =>
    if j.bad then acc
    else
      let e := jsEat t 125 j
      if e.1 then acc
      else
        let k := jsString t 32 e.2
        let col := jsEat t 58 k.2
        if !col.1 then acc
        else if arrEq k.1 kFiles then
          let o := jsEat t 91 col.2
          if !o.1 then acc
          else
            let r := filesCollect t (t.size + 2) o.2 acc
            let c := jsEat t 44 r.2
            topCollect t n c.2 r.1
        else
          let s := jsSkip t col.2
          let c := jsEat t 44 s
          topCollect t n c.2 acc

/-- Every entry of the manifest's `files`, read once. -/
def manifestIndex (text : Array Nat) : Array ManifestFile :=
  let e := jsEat text 123 { p := 0, bad := false }
  if !e.1 then #[] else topCollect text (text.size + 2) e.2 #[]

def indexFind (idx : Array ManifestFile) (name : Array Nat) : Nat → Nat → Option ManifestFile
  | 0, _ => none
  | n + 1, i =>
    let f := idx.getD i noManifestFile
    if arrEq f.file name then some f else indexFind idx name n (i + 1)

def isNynGo (t : Array Nat) : Nat → J → Bool → Bool
  | 0, _, nyn => nyn
  | n + 1, j, nyn =>
    if j.bad then nyn
    else
      let e := jsEat t 125 j
      if e.1 then nyn
      else
        let k := jsString t 32 e.2
        let col := jsEat t 58 k.2
        if !col.1 then false
        else if arrEq k.1 kCompiler then
          let v := jsString t 16 col.2
          let c := jsEat t 44 v.2
          isNynGo t n c.2 (!v.2.bad && arrEq v.1 kNyn)
        else
          let s := jsSkip t col.2
          let c := jsEat t 44 s
          isNynGo t n c.2 nyn

/-- `nyn_dv_manifest_is_nyn`: the top-level `compiler` is `nyn`. -/
def manifestIsNyn (text : Array Nat) : Bool :=
  let e := jsEat text 123 { p := 0, bad := false }
  if !e.1 then false else isNynGo text (text.size + 2) e.2 false

/-! ## The manifest against the layouts (`nyn_dv_manifest_agrees`) -/

def emptySmp : Smp :=
  { id := 0, a0 := 0, a1 := 0, a2 := 0, mag := 0, min := 0, mip := 0, compare := 0, aniso := 0, border := 0,
    lodMin := 0, lodMax := 0 }

def noLayout : Playout := { id := 0, sets := #[], immediateSize := 0 }
def noBgl : Bgl := { id := 0, entries := #[], dynamicCount := 0 }

/-- The stage flag `ShaderStages` bit of a slot (`nyn_dv_visibility_bit`). -/
def visibilityBit (kind slot : Nat) : Nat := if kind = 0 then 4 else if slot = 0 then 1 else 2

/-- The entries of a layout against one binding; the last entry of the binding's number decides
(`matched` is overwritten by each such entry). -/
def entryGo (es : Array BglEntry) (b : ManifestBinding) (vb : Nat) : Nat → Nat → Bool → Bool
  | 0, _, m => m
  | n + 1, i, m =>
    let item := es.getD i noEntry
    if item.binding ≠ b.binding then entryGo es b vb n (i + 1) m
    else
      let kindOk := item.kind = b.kind || (b.kind = 2 && item.kind = 1)
      entryGo es b vb n (i + 1)
        (kindOk && max1 item.arrayCount = max1 b.arrayCount && (item.visibility / vb) % 2 = 1
          && b.spirvBinding = item.rank)

def agreeGo (t : Tables) (lay : Playout) (vb : Nat) (bs : Array ManifestBinding) : Nat → Nat → Bool
  | 0, _ => true
  | n + 1, i =>
    let b := bs.getD i noBinding
    if b.group ≥ lay.sets.size || b.spirvSet ≠ b.group then false
    else
      let bgl := t.bgls.getD (lay.sets.getD b.group 0) noBgl
      if entryGo bgl.entries b vb bgl.entries.size 0 false then agreeGo t lay vb bs n (i + 1) else false

/-- `nyn_dv_manifest_agrees`: stage name, no overflow, every binding present in its layout. -/
def manifestAgrees (t : Tables) (p : Pipe) (slot : Nat) (f : ManifestFile) : Bool :=
  let want := if p.kind = 0 then kCompute else if slot = 0 then kVertex else kFragment
  if !(arrEq f.stage want) || f.overflow then false
  else agreeGo t (t.layouts.getD p.layout noLayout) (visibilityBit p.kind slot) f.bindings f.bindings.size 0

/-! ## Shader preparation (`nyn_dv_prepare_shaders`) -/

structure Prep where
  err : Option Err
  needed : Nat
  entries : Array (Array Nat)

def prepFail (needed : Nat) (entries : Array (Array Nat)) (reason id : Nat) : Prep :=
  { err := some (errOf phPipelines reason id), needed := needed, entries := entries }

/-- One stage: the refusal (as a reason) or the scan. -/
def prepSlot (t : Tables) (manifest : Array ManifestFile) (p : Pipe) (slot : Nat) (bytes : Array Nat) :
    Nat × Scan :=
  let name := if slot = 0 then p.spv0 else p.spv1
  let noScan : Scan := { failed := false, unknownCapability := false, executionModel := 0, features := 0, entry := #[] }
  match indexFind manifest name manifest.size 0 with
  | none => (rSpvMissing, noScan)
  | some f =>
    if bytes.size = 0 then (rSpvMissing, noScan)
    else if bytes.size % 4 ≠ 0 || bytes.size < 20 then (rTruncated, noScan)
    else
      let sc := spvScan bytes
      if sc.failed then (rTruncated, sc)
      else if sc.unknownCapability then (rUnsupportedFeature, sc)
      else if sc.executionModel ≠ (if p.kind = 0 then 5 else if slot = 0 then 0 else 4)
              || !(manifestAgrees t p slot f) then (rLayout, sc)
      else (0, sc)

/-- Every pipeline in order, slot 0 then slot 1 (graphics only); `spv` holds the file bytes at
`pipeline * 2 + slot`. -/
def prepGo (t : Tables) (manifest : Array ManifestFile) (spv : Array (Array Nat)) : Nat → Nat → Nat → Prep → Prep
  | 0, _, _, st => st
  | n + 1, i, slot, st =>
    let p := t.pipes.getD i emptyPipe
    if i ≥ t.pipes.size then st
    else if slot ≥ (if p.kind = 0 then 1 else 2) then prepGo t manifest spv n (i + 1) 0 st
    else if (if slot = 0 then p.spv0 else p.spv1).size = 0 then prepGo t manifest spv n i (slot + 1) st
    else
      let r := prepSlot t manifest p slot (spv.getD (i * 2 + slot) #[])
      if r.1 ≠ 0 then prepFail st.needed st.entries r.1 p.id
      else
        prepGo t manifest spv n i (slot + 1)
          { err := none, needed := orMask st.needed r.2.features,
            entries := st.entries.setIfInBounds (i * 2 + slot) r.2.entry }

/-- `nyn_dv_prepare_shaders` as a pure function: the first refusal (phase pipelines, the reason of the
failing check, the pipeline id), the union of the capability features, and the entry-point name of each
stage at `pipeline * 2 + slot`. `spv` holds the file bytes of each stage (empty: unreadable). -/
def prepareShaders (t : Tables) (manifest : Array Nat) (spv : Array (Array Nat)) : Prep :=
  prepGo t (manifestIndex manifest) spv (3 * t.pipes.size + 3) 0 0
    { err := none, needed := 0, entries := Array.replicate (t.pipes.size * 2) (#[] : Array Nat) }

/-! ## Feature derivation (`nyn_dv_derive_features`) -/

def bglEntriesGo (es : Array BglEntry) : Nat → Nat → Nat × Nat → Nat × Nat
  | 0, _, r => r
  | n + 1, i, r =>
    let e := es.getD i noEntry
    if e.arrayCount > 0 then
      bglEntriesGo es n (i + 1)
        (orBit r.1 fidDescriptorBindingPartiallyBound,
         orBit (orBit (orBit (orBit (orBit (orBit (orBit (orBit (orBit r.2 fidSampledImageArrayDynamic)
           fidStorageBufferArrayDynamic) fidStorageImageArrayDynamic) fidUniformBufferArrayDynamic)
           fidSampledImageArrayNonUniform) fidStorageBufferArrayNonUniform) fidStorageImageArrayNonUniform)
           fidUniformBufferArrayNonUniform) fidRuntimeDescriptorArray)
    else bglEntriesGo es n (i + 1) r

def bglsGo (bs : Array Bgl) : Nat → Nat → Nat × Nat → Nat × Nat
  | 0, _, r => r
  | n + 1, i, r => bglsGo bs n (i + 1) (bglEntriesGo (bs.getD i noBgl).entries (bs.getD i noBgl).entries.size 0 r)

def smpsGo (ss : Array Smp) : Nat → Nat → Nat → Nat
  | 0, _, needed => needed
  | n + 1, i, needed =>
    smpsGo ss n (i + 1) (if (ss.getD i emptySmp).aniso > 1 then orBit needed fidSamplerAnisotropy else needed)

def atomicsGo (es : Array BglEntry) : Nat → Nat → Nat → Nat
  | 0, _, needed => needed
  | n + 1, i, needed =>
    let e := es.getD i noEntry
    let writes := e.kind = 1 || e.kind = 4
    let n1 := if writes && (e.visibility / 1) % 2 = 1 then orBit needed fidVertexStoresAtomics else needed
    let n2 := if writes && (e.visibility / 2) % 2 = 1 then orBit n1 fidFragmentStoresAtomics else n1
    atomicsGo es n (i + 1) n2

def setsGo (t : Tables) (lay : Playout) : Nat → Nat → Nat → Nat
  | 0, _, needed => needed
  | n + 1, i, needed =>
    let bgl := t.bgls.getD (lay.sets.getD i 0) noBgl
    setsGo t lay n (i + 1) (atomicsGo bgl.entries bgl.entries.size 0 needed)

/-- A pipeline's own needs; compute pipelines need none. -/
def pipeNeeds (t : Tables) (p : Pipe) (needed : Nat) : Nat :=
  if p.kind = 0 then needed
  else
    let a := orBit needed fidDynamicRendering
    let b := if p.dsPresent ≠ 0 then orBit a fidSeparateDepthStencilLayouts else a
    let c := if p.unclippedDepth ≠ 0 then orBit b fidDepthClamp else b
    let d := if p.biasClamp ≠ 0 && p.biasClamp ≠ 2147483648 then orBit c fidDepthBiasClamp else c
    let e := if p.targets.size > 1 then orBit d fidIndependentBlend else d
    let lay := t.layouts.getD p.layout noLayout
    setsGo t lay lay.sets.size 0 e

def pipesGo (t : Tables) : Nat → Nat → Nat → Nat
  | 0, _, needed => needed
  | n + 1, i, needed => pipesGo t n (i + 1) (pipeNeeds t (t.pipes.getD i emptyPipe) needed)

/-- `nyn_dv_derive_features`: `needed` and `soft` after the recorded state's own needs. -/
def deriveFeatures (t : Tables) (needed : Nat) : Nat × Nat :=
  let r := bglsGo t.bgls t.bgls.size 0 (needed, 0)
  let n1 := smpsGo t.smps t.smps.size 0 r.1
  let n2 := pipesGo t t.pipes.size 0 n1
  let s := orBit (orBit (orBit (orBit (orBit r.2 fidMultiDrawIndirect) fidDrawIndirectFirstInstance)
    fidRobustBuffer) fidSeparateDepthStencilLayouts) fidDynamicRendering
  (n2, s)

/-! ## Entry for the ingest check -/

/-- `specProbe` packs `prepareShaders` for the ingest check: `a` is, as little-endian u32 length-prefixed
blocks, the manifest, then `n` shader files (u32 count `n` first), over the tables of a one-pipeline
session built from a compute pipeline named by the next block: layout 0 (no sets), bgls none.  The reply is
`[reason, index, needed, entry bytes...]` (reason 0 when no refusal). -/
def blockAt (a : Array Nat) (pos : Nat) : Array Nat × Nat :=
  let n := le a pos 4
  (appendArr #[] a (pos + 4) n, pos + 4 + n)

def probeSpvs : Nat → Nat → Array Nat → Array (Array Nat) → Array (Array Nat)
  | 0, _, _, acc => acc
  | n + 1, pos, a, acc =>
    let r := blockAt a pos
    probeSpvs n r.2 a (acc.push r.1)

def specProbe (a : Array Nat) : Array Nat :=
  let m := blockAt a 0
  let nm := blockAt a m.2
  let cnt := le a nm.2 4
  let spvs := probeSpvs cnt (nm.2 + 4) a #[]
  let p : Pipe := { emptyPipe with id := 1, kind := 0, layout := 0, spv0 := nm.1, spv1 := #[] }
  let t : Tables := { noTables with pipes := #[p], layouts := #[{ id := 1, sets := #[], immediateSize := 0 }] }
  let r := prepareShaders t m.1 spvs
  let d := deriveFeatures t r.needed
  let head :=
    match r.err with
    | some e => #[e.reason, e.index]
    | none => #[0, 0]
  let e := r.entries.getD 0 #[]
  appendArr (head.push (d.1 % 256)) e 0 e.size

end NynPlugin.FxDev
