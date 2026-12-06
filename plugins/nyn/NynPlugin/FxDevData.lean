import NynPlugin.FxGpuDevice
/-!
# `NynPlugin.FxDevData`: the data of nyn's device family, as Noema definitions (WG-6397)

The device family (`executors/effect/nyn_effect_device_*.h`) refuses or answers every command by the
bytes of its payload and the tables of its session.  This module is the vocabulary of that logic: the
refusal record (`nyn_dv_error`), the phase and reason numbers, the byte cursor (`nyn_dv_cur`), the
resource, layout, pipeline and bind-group rows of a session, and the little-endian word writers the
replies and the machine plans are made of.

Written in the subset the ingest accepts (`Nat`, `Bool`, `Option`, `Prod`, `Array`, structures, plain
structural recursion), so the C backend compiles the definitions as they are.  A byte string is an
`Array Nat` of values below 256.
-/
namespace NynPlugin.FxDev

open NynPlugin.FxGpu

/-! ## Phases, reasons, refusals -/

def phLoad : Nat := 0
def phResources : Nat := 1
def phPipelines : Nat := 2
def phRun : Nat := 3
def phReadback : Nat := 4
def phClose : Nat := 5
def phPresent : Nat := 6

def rBadPath : Nat := 1
def rBadMagic : Nat := 2
def rBadVersion : Nat := 3
def rTruncated : Nat := 4
def rSpvMissing : Nat := 5
def rSpvHash : Nat := 6
def rUnsupportedFormat : Nat := 7
def rUnsupportedFeature : Nat := 8
def rUnknownResource : Nat := 9
def rUnknownPipeline : Nat := 10
def rUnknownGroup : Nat := 11
def rBadOpcode : Nat := 12
def rBadState : Nat := 13
def rRange : Nat := 14
def rLayout : Nat := 15
def rTooLarge : Nat := 16
def rUnknownSession : Nat := 17
def rDeviceLost : Nat := 18
def rVulkan : Nat := 19
def rUnsupportedOpcode : Nat := 20
def rBadDynamic : Nat := 21
def rOutOfMemory : Nat := 22

/-- `nyn_dv_reason_category`: the failure category of a reason (`nyn_effect_failure`). -/
def reasonCategory (r : Nat) : Nat :=
  if r = 1 || r = 5 || r = 9 || r = 10 || r = 11 || r = 17 || r = 23 then 5
  else if r = 2 || r = 3 || r = 4 || r = 6 || r = 12 || r = 13 || r = 14 || r = 15 || r = 16 || r = 21 then 7
  else if r = 7 || r = 8 || r = 20 || r = 24 then 3
  else if r = 18 then 10
  else if r = 19 then 11
  else if r = 22 then 8
  else 0

/-- One refusal: the words of a `DS_FAILED` but the session. -/
structure Err where
  phase : Nat
  reason : Nat
  index : Nat
  native : Nat

def errOf (phase reason index : Nat) : Err := { phase := phase, reason := reason, index := index, native := 0 }

/-! ## Little-endian words -/

def pushLe (acc : Array Nat) (x : Nat) : Nat → Array Nat
  | 0 => acc
  | k + 1 => pushLe (acc.push (x % 256)) (x / 256) k

def put8 (acc : Array Nat) (x : Nat) : Array Nat := pushLe acc x 1
def put16 (acc : Array Nat) (x : Nat) : Array Nat := pushLe acc x 2
def put32 (acc : Array Nat) (x : Nat) : Array Nat := pushLe acc x 4
def put64 (acc : Array Nat) (x : Nat) : Array Nat := pushLe acc x 8

def appendArr (acc : Array Nat) (b : Array Nat) (i : Nat) : Nat → Array Nat
  | 0 => acc
  | n + 1 => appendArr (acc.push (b.getD i 0)) b (i + 1) n

/-! ## The byte cursor (`nyn_dv_cur`): a read past the end gives 0 and sticks -/

structure Cur where
  b : Array Nat
  pos : Nat
  bad : Bool

def curOf (b : Array Nat) : Cur := { b := b, pos := 0, bad := false }

def curTake (c : Cur) (n : Nat) : Cur :=
  if c.bad || c.pos + n > c.b.size then { c with bad := true } else { c with pos := c.pos + n }

def curLe (c : Cur) (n : Nat) : Nat × Cur :=
  if c.bad || c.pos + n > c.b.size then (0, { c with bad := true })
  else (le c.b c.pos n, { c with pos := c.pos + n })

def curRemain (c : Cur) : Nat := c.b.size - c.pos

/-- A `str`: `u32` length then bytes; the bytes, or none when the cursor ran out. -/
def curStr (c : Cur) : Option (Array Nat) × Cur :=
  let r := curLe c 4
  let n := r.1
  let c1 := r.2
  if c1.bad || c1.pos + n > c1.b.size then (none, { c1 with bad := true })
  else (some (appendArr #[] c1.b c1.pos n), { c1 with pos := c1.pos + n })

/-! ## The preamble of a table file -/

/-- The 8 magic bytes of `NMRRES01` and the other table files. -/
def magicRes : Array Nat := #[78, 77, 82, 82, 69, 83, 48, 49]
def magicPip : Array Nat := #[78, 77, 82, 80, 73, 80, 48, 49]
def magicGrp : Array Nat := #[78, 77, 82, 66, 71, 80, 48, 49]

def sameBytes (b : Array Nat) (p0 : Nat) (m : Array Nat) : Nat → Bool
  | 0 => true
  | k + 1 => b.getD (p0 + (m.size - (k + 1))) 256 = m.getD (m.size - (k + 1)) 257 && sameBytes b p0 m k

/-- `nyn_dv_preamble`: magic then version 1; the refusal, or the cursor after the preamble. -/
def preamble (c : Cur) (m : Array Nat) (phase : Nat) : Option Err × Cur :=
  if c.bad || c.pos + 8 > c.b.size then (some (errOf phase rTruncated 0), { c with bad := true })
  else if !(sameBytes c.b c.pos m m.size) then (some (errOf phase rBadMagic 0), c)
  else
    let r := curLe { c with pos := c.pos + 8 } 4
    if r.2.bad then (some (errOf phase rTruncated 0), r.2)
    else if r.1 ≠ 1 then (some (errOf phase rBadVersion 0), r.2)
    else (none, r.2)

/-! ## Session rows -/

structure Buf where
  id : Nat
  usage : Nat
  size : Nat
  blobOff : Nat
  blobLen : Nat
  owner : Nat
  flags : Nat

structure Tex where
  id : Nat
  usage : Nat
  width : Nat
  height : Nat
  depthOrLayers : Nat
  mips : Nat
  format : Nat
  dimension : Nat
  kind : Nat
  viewFormat : Nat
  flags : Nat
  blobOff : Nat
  blobLen : Nat
  bytes : Nat
  vkFormat : Nat
  aspect : Nat

/-- A sampler; `lodMin` and `lodMax` are the `f32` bit patterns. -/
structure Smp where
  id : Nat
  a0 : Nat
  a1 : Nat
  a2 : Nat
  mag : Nat
  min : Nat
  mip : Nat
  compare : Nat
  aniso : Nat
  border : Nat
  lodMin : Nat
  lodMax : Nat

structure BglEntry where
  binding : Nat
  visibility : Nat
  kind : Nat
  dynamicOffset : Nat
  viewDimension : Nat
  sampleType : Nat
  samplerType : Nat
  storageAccess : Nat
  storageFormat : Nat
  arrayCount : Nat
  minBindingSize : Nat
  rank : Nat

structure Bgl where
  id : Nat
  entries : Array BglEntry
  dynamicCount : Nat

structure Playout where
  id : Nat
  sets : Array Nat
  immediateSize : Nat

structure Target where
  format : Nat
  writeMask : Nat
  blendEnable : Nat
  colorSrc : Nat
  colorDst : Nat
  colorOp : Nat
  alphaSrc : Nat
  alphaDst : Nat
  alphaOp : Nat

/-- A pipeline; the stage names are the bytes of the `.spv` file names (empty: no such stage), the
floats the `f32` bit patterns. -/
structure Pipe where
  id : Nat
  kind : Nat
  layout : Nat
  spv0 : Array Nat
  spv1 : Array Nat
  topology : Nat
  stripIndexFormat : Nat
  frontFace : Nat
  cullMode : Nat
  unclippedDepth : Nat
  conservative : Nat
  dsPresent : Nat
  depthWrite : Nat
  depthCompare : Nat
  dsFormat : Nat
  biasConstant : Nat
  biasSlope : Nat
  biasClamp : Nat
  sampleCount : Nat
  sampleMask : Nat
  alphaToCoverage : Nat
  vertexBufferCount : Nat
  targets : Array Target

structure PgEl where
  id : Nat
  offset : Nat
  size : Nat
  format : Nat
  dimension : Nat
  aspect : Nat
  baseMip : Nat
  mipCount : Nat
  baseLayer : Nat
  layerCount : Nat

structure PgEntry where
  binding : Nat
  kind : Nat
  elements : Array PgEl

structure Pg where
  id : Nat
  bglId : Nat
  entries : Array PgEntry

/-- The tables of a session. `resKind`/`resIndex` are indexed by resource id (kind 1 buffer, 2 texture). -/
structure Tables where
  bufs : Array Buf
  texs : Array Tex
  smps : Array Smp
  resKind : Array Nat
  resIndex : Array Nat
  bgls : Array Bgl
  layouts : Array Playout
  pipes : Array Pipe
  groups : Array Pg

def noTables : Tables :=
  { bufs := #[], texs := #[], smps := #[], resKind := #[0], resIndex := #[0], bgls := #[], layouts := #[],
    pipes := #[], groups := #[] }

def max1 (n : Nat) : Nat := if n > 0 then n else 1

def bufOf (t : Tables) (id : Nat) : Option Buf :=
  if id ≥ 1 && id < t.resKind.size && t.resKind.getD id 0 = 1 then t.bufs[t.resIndex.getD id 0]? else none

def texOf (t : Tables) (id : Nat) : Option Tex :=
  if id ≥ 1 && id < t.resKind.size && t.resKind.getD id 0 = 2 then t.texs[t.resIndex.getD id 0]? else none

/-- `nyn_dv_mip_extent`: width, height and depth of a mip. -/
def mipExtent (x : Tex) (mip : Nat) : Nat × Nat × Nat :=
  (max1 (x.width / pow2 mip), max1 (x.height / pow2 mip),
   if x.dimension = 2 then max1 (x.depthOrLayers / pow2 mip) else 1)

/-- `nyn_dv_layers_of`. -/
def layersOf (x : Tex) : Nat := if x.dimension = 1 then x.depthOrLayers else 1

def mipBytesSum (x : Tex) : Nat → Nat → Nat
  | 0, _ => 0
  | k + 1, m =>
    let e := mipExtent x m
    e.1 * e.2.1 * e.2.2 * x.bytes + mipBytesSum x k (m + 1)

/-- `nyn_dv_texture_blob_bytes`. -/
def texBlobBytes (x : Tex) : Nat := mipBytesSum x x.mips 0 * layersOf x

/-- `nyn_dv_fits`. -/
def fits (offset size limit : Nat) : Bool := offset ≤ limit && size ≤ limit - offset

end NynPlugin.FxDev
