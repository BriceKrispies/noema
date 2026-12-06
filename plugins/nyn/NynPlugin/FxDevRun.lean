import NynPlugin.FxDevStream
/-!
# `NynPlugin.FxDevRun`: the run executor of the device family (WG-6397)

`nyn_dv_execute` and the `nyn_dv_op_*` handlers of `nyn_effect_device_run.h`, as one pure walk over a
stream: every check nyn makes, in nyn's order and with its reasons, and, in place of the Vulkan calls,
the machine plan (`docs/design/p8-runtime-port.md`, the device family section): `WINDOW_BEGIN`, the
record ops, `WINDOW_END` for each submit window.  The state of the walk is nyn's `nyn_dv_run`: the open
pass, the bound pipeline, the bind groups and their dynamic offsets, the dirty sets, the immediates, the
index buffer, the attachments of the open render pass and the barrier bookkeeping.

A refusal in window k leaves the windows before it in the plan (they were submitted before nyn
refused) and drops window k (recorded, never submitted).
-/
namespace NynPlugin.FxDev

open NynPlugin.FxGpu

structure Dyn where
  binding : Nat
  buffer : Nat
  offset : Nat
  size : Nat

/-- What a bind group keeps beyond its source row: its layout's index and its dynamic entries in binding order. -/
structure Ginfo where
  bgl : Nat
  dyn : Array Dyn

structure Run where
  pass : Nat
  pipe : Nat
  group : Array Nat
  dynN : Array Nat
  dyn : Array (Array Nat)
  dirty : Array Nat
  bound : Nat
  imm : Array Nat
  hasIndex : Bool
  attTex : Array Nat
  attLayout : Array Nat
  workBefore : Bool
  justBarriered : Bool
  idx : Nat
  plan : Array Nat
  err : Option Err

def freshRun : Run :=
  { pass := 0, pipe := 0, group := #[0, 0, 0, 0], dynN := #[0, 0, 0, 0], dyn := #[#[], #[], #[], #[]],
    dirty := #[0, 0, 0, 0], bound := 0, imm := Array.replicate 128 0, hasIndex := false, attTex := #[],
    attLayout := #[], workBefore := false, justBarriered := false, idx := 0, plan := #[], err := none }

def refuse (r : Run) (reason : Nat) : Run := { r with err := some (errOf phRun reason r.idx) }

/-- Appends one machine op. -/
def emit (r : Run) (code : Nat) (args : Array Nat) : Run :=
  let head := (((r.plan.push code).push phRun).push r.idx).push args.size
  { r with plan := appendArr head args 0 args.size }

def resetPass (r : Run) (pass : Nat) : Run :=
  { r with pass := pass, pipe := 0, group := #[0, 0, 0, 0], dynN := #[0, 0, 0, 0], dirty := #[0, 0, 0, 0],
           bound := 0, imm := Array.replicate 128 0, hasIndex := false, attTex := #[], attLayout := #[] }

/-- `nyn_dv_before_work`: one full barrier after the previous work, unless one just ran. -/
def beforeWork (r : Run) : Run :=
  let r1 := if r.workBefore && !r.justBarriered then emit r 47 #[0] else r
  { r1 with workBefore := true, justBarriered := false }

/-- What the machine reads as a resource: the resource id itself (`noema_dv_buffer_of` and `noema_dv_texture_of` index
their `res` table by id), not the position in the buffer or texture table. -/
def bufIdx (_t : Tables) (id : Nat) : Nat := id

/-- `nyn_dv_region` (the checks of a texel copy region): the refusal reason, or 0. -/
def regionCheck (x : Tex) (mip ox oy oz sx sy sz aspect : Nat) : Nat :=
  if mip ≥ x.mips then rRange
  else if aspect > 1 || (aspect = 1 && x.aspect ≠ 2) then rUnsupportedFormat
  else
    let e := mipExtent x mip
    if !(fits ox sx e.1) || !(fits oy sy e.2.1) then rRange
    else if x.dimension = 2 then (if fits oz sz e.2.2 then 0 else rRange)
    else if fits oz sz x.depthOrLayers then 0 else rRange

/-- `nyn_dv_layout_span`. -/
def layoutSpan (bpr rpi sx sy sz bytes : Nat) : Nat :=
  let rowBytes := sx * bytes
  let rowStride := if bpr ≠ 0 then bpr else rowBytes
  let imageRows := if rpi ≠ 0 then rpi else sy
  (((sz - 1) * imageRows + (sy - 1)) * rowStride) + rowBytes

def alignUp16 (n : Nat) : Nat := ((n + 15) / 16) * 16

/-! ## Work commands -/

def opWriteBuffer (t : Tables) (r : Run) (b : Array Nat) (body len : Nat) : Run :=
  if len < 32 then refuse r rTruncated
  else
    match bufOf t (le b body 4) with
    | none => refuse r rUnknownResource
    | some bf =>
      let off := le b (body + 8) 8
      let blobOff := le b (body + 16) 8
      let size := le b (body + 24) 8
      if !(fits off size bf.size) then refuse r rRange
      else if size = 0 then r
      else emit (beforeWork r) 40 #[bufIdx t bf.id, off, blobOff, size]

def opWriteTexture (t : Tables) (r : Run) (b : Array Nat) (body len : Nat) : Run :=
  if len < 68 then refuse r rTruncated
  else
    match texOf t (le b body 4) with
    | none => refuse r rUnknownResource
    | some x =>
      let mip := le b (body + 4) 4
      let ox := le b (body + 8) 4
      let oy := le b (body + 12) 4
      let oz := le b (body + 16) 4
      let sx := le b (body + 20) 4
      let sy := le b (body + 24) 4
      let sz := le b (body + 28) 4
      let aspect := le b (body + 32) 1
      let blobOff := le b (body + 36) 8
      let blobLen := le b (body + 44) 8
      let dataOff := le b (body + 52) 8
      let bpr := le b (body + 60) 4
      let rpi := le b (body + 64) 4
      let rc := regionCheck x mip ox oy oz sx sy sz aspect
      if rc ≠ 0 then refuse r rc
      else if sx = 0 || sy = 0 || sz = 0 then r
      else
        let rowBytes := sx * x.bytes
        let rowStride := if bpr ≠ 0 then bpr else rowBytes
        let imageRows := if rpi ≠ 0 then rpi else sy
        if rowStride < rowBytes || imageRows < sy then refuse r rRange
        else
          let span := layoutSpan bpr rpi sx sy sz x.bytes
          if dataOff > blobLen || span > blobLen - dataOff then refuse r rRange
          else emit (beforeWork r) 41 #[bufIdx t x.id, mip, ox, oy, oz, sx, sy, sz, aspect, bpr, rpi, blobOff + dataOff, span]

def opCopyB2B (t : Tables) (r : Run) (b : Array Nat) (body len : Nat) : Run :=
  if len < 32 then refuse r rTruncated
  else
    match bufOf t (le b body 4) with
    | none => refuse r rUnknownResource
    | some s =>
      match bufOf t (le b (body + 4) 4) with
      | none => refuse r rUnknownResource
      | some d =>
        let so := le b (body + 8) 8
        let dofs := le b (body + 16) 8
        let size := le b (body + 24) 8
        if !(fits so size s.size) || !(fits dofs size d.size) then refuse r rRange
        else if size = 0 then r
        else emit (beforeWork r) 42 #[bufIdx t s.id, bufIdx t d.id, so, dofs, size]

def opCopyBT (t : Tables) (r : Run) (b : Array Nat) (body len : Nat) (toImage : Nat) : Run :=
  if len < 56 then refuse r rTruncated
  else
    match bufOf t (le b body 4) with
    | none => refuse r rUnknownResource
    | some bf =>
     match texOf t (le b (body + 4) 4) with
     | none => refuse r rUnknownResource
     | some x =>
      let off := le b (body + 8) 8
      let bpr := le b (body + 16) 4
      let rpi := le b (body + 20) 4
      let mip := le b (body + 24) 4
      let ox := le b (body + 28) 4
      let oy := le b (body + 32) 4
      let oz := le b (body + 36) 4
      let sx := le b (body + 40) 4
      let sy := le b (body + 44) 4
      let sz := le b (body + 48) 4
      let aspect := le b (body + 52) 1
      let rc := regionCheck x mip ox oy oz sx sy sz aspect
      if rc ≠ 0 then refuse r rc
      else if sx = 0 || sy = 0 || sz = 0 then r
      else if !(fits off (layoutSpan bpr rpi sx sy sz x.bytes) bf.size) || (bpr ≠ 0 && bpr < sx * x.bytes)
          || (rpi ≠ 0 && rpi < sy) then refuse r rRange
      else if bpr % x.bytes ≠ 0 || off % (if x.bytes > 4 then 4 else x.bytes) ≠ 0 then refuse r rBadState
      else emit (beforeWork r) 43 #[toImage, bufIdx t bf.id, bufIdx t x.id, off, bpr, rpi, mip, ox, oy, oz, sx, sy, sz, aspect]

def opCopyT2T (t : Tables) (r : Run) (b : Array Nat) (body len : Nat) : Run :=
  if len < 56 then refuse r rTruncated
  else
    match texOf t (le b body 4) with
    | none => refuse r rUnknownResource
    | some s =>
     match texOf t (le b (body + 20) 4) with
     | none => refuse r rUnknownResource
     | some d =>
      let smip := le b (body + 4) 4
      let dmip := le b (body + 24) 4
      let sox := le b (body + 8) 4
      let soy := le b (body + 12) 4
      let soz := le b (body + 16) 4
      let dox := le b (body + 28) 4
      let doy := le b (body + 32) 4
      let doz := le b (body + 36) 4
      let sx := le b (body + 40) 4
      let sy := le b (body + 44) 4
      let sz := le b (body + 48) 4
      if s.dimension ≠ d.dimension || s.format ≠ d.format then refuse r rBadState
      else
        let rc1 := regionCheck s smip sox soy soz sx sy sz (le b (body + 52) 1)
        if rc1 ≠ 0 then refuse r rc1
        else
          let rc2 := regionCheck d dmip dox doy doz sx sy sz (le b (body + 53) 1)
          if rc2 ≠ 0 then refuse r rc2
          else if sx = 0 || sy = 0 || sz = 0 then r
          else emit (beforeWork r) 44 #[bufIdx t s.id, bufIdx t d.id, smip, dmip, sox, soy, soz, dox, doy, doz, sx, sy, sz, le b (body + 52) 1, le b (body + 53) 1]

def opClearBuffer (t : Tables) (r : Run) (b : Array Nat) (body len : Nat) : Run :=
  if len < 24 then refuse r rTruncated
  else
    match bufOf t (le b body 4) with
    | none => refuse r rUnknownResource
    | some bf =>
      let off := le b (body + 8) 8
      let size := le b (body + 16) 8
      if !(fits off size bf.size) || off % 4 ≠ 0 || size % 4 ≠ 0 then refuse r rRange
      else if size = 0 then r
      else emit (beforeWork r) 45 #[bufIdx t bf.id, off, size]

def opClearTexture (t : Tables) (r : Run) (b : Array Nat) (body len : Nat) : Run :=
  if len < 24 then refuse r rTruncated
  else
    match texOf t (le b body 4) with
    | none => refuse r rUnknownResource
    | some x =>
      let aspect := le b (body + 4) 1
      if aspect > 1 || (aspect = 1 && x.aspect ≠ 2) then refuse r rUnsupportedFormat
      else
        let bm := le b (body + 8) 4
        let lc := le b (body + 12) 4
        let bl := le b (body + 16) 4
        let ly := le b (body + 20) 4
        if !(fits bm lc x.mips) || !(fits bl ly (layersOf x)) then refuse r rRange
        else if lc = 0 || ly = 0 then r
        else emit (beforeWork r) 46 #[bufIdx t x.id, bm, lc, bl, ly]

/-! ## Passes -/

/-- `nyn_dv_attach`: adds a texture to the pass's attachment list once. -/
def hasAtt (a : Array Nat) (x : Nat) : Nat → Bool
  | 0 => false
  | n + 1 => a.getD (a.size - (n + 1)) 0 = x || hasAtt a x n

def attach (r : Run) (tex layout : Nat) : Run :=
  if hasAtt r.attTex tex r.attTex.size then r
  else { r with attTex := r.attTex.push tex, attLayout := r.attLayout.push layout }

def attachAll (r : Run) (texs : Array Nat) : Nat → Run
  | 0 => r
  | n + 1 => attachAll (attach r (texs.getD (texs.size - (n + 1)) 0) 2) texs n

/-- `nyn_dv_attachments_move`: one barrier moving every attachment between general and its layout. -/
def moveLoop (r : Run) (toAtt : Bool) (acc : Array Nat) : Nat → Array Nat
  | 0 => acc
  | n + 1 =>
    let i := r.attTex.size - (n + 1)
    let tex := r.attTex.getD i 0
    let lay := r.attLayout.getD i 0
    moveLoop r toAtt (if toAtt then ((acc.push tex).push 1).push lay else ((acc.push tex).push lay).push 1) n

def attachmentsMove (r : Run) (toAtt : Bool) : Run :=
  let args := moveLoop r toAtt (#[r.attTex.size]) r.attTex.size
  { (emit r 47 args) with workBefore := true, justBarriered := true }

/-- A double (low and high 32 bits) as the bit pattern of the nearest single, ties to even: nyn's `(float)value` of a
colour clear. -/
def f64ToF32 (lo hi : Nat) : Nat :=
  let sign := (hi / 2147483648) * 2147483648
  let e := (hi / 1048576) % 2048
  let mhi := hi % 1048576
  if e = 2047 then (if mhi = 0 && lo = 0 then sign + 2139095040 else sign + 2143289344)
  else if e = 0 then sign
  else if e ≥ 1151 then sign + 2139095040
  else if e ≥ 897 then
    let mant := mhi * 8 + lo / 536870912
    let rem := lo % 536870912
    let up := if rem > 268435456 || (rem = 268435456 && mant % 2 = 1) then 1 else 0
    sign + (e - 896) * 8388608 + mant + up
  else
    let s := 926 - e
    if s > 54 then sign
    else
      let full := (1048576 + mhi) * 4294967296 + lo
      let d := pow2 s
      let mant := full / d
      let rem := full % d
      let up := if rem > d / 2 || (rem = d / 2 && mant % 2 = 1) then 1 else 0
      sign + mant + up

/-- The words of one colour slot of `R_BEGIN_RENDERING`, or the failure. -/
structure Slot where
  err : Option Err
  words : Array Nat
  tex : Nat
  w : Nat
  h : Nat
  layers : Nat
  present : Bool

def absentSlot : Array Nat := #[0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]

def colorSlot (t : Tables) (b : Array Nat) (rec : Nat) (idx : Nat) : Slot :=
  let id := le b rec 4
  if id = 0 then { err := none, words := absentSlot, tex := 0, w := 0, h := 0, layers := 0, present := false }
  else
    match texOf t id with
    | none => { err := some (errOf phRun rUnknownResource idx), words := absentSlot, tex := 0, w := 0, h := 0, layers := 0, present := false }
    | some x =>
      let load := le b (rec + 4) 1
      let store := le b (rec + 5) 1
      let fmt := le b (rec + 8) 2
      let dim := le b (rec + 10) 1
      let asp := le b (rec + 11) 1
      let bm := le b (rec + 12) 4
      let mc := le b (rec + 16) 4
      let bl := le b (rec + 20) 4
      let lc := le b (rec + 24) 4
      { err := none, tex := bufIdx t x.id, w := max1 (x.width / pow2 bm), h := max1 (x.height / pow2 bm), layers := lc, present := true,
        words := #[bufIdx t x.id, fmt, dim, asp, bm, mc, bl, lc, (if load = 0 then 1 else 0), (if store = 0 then 0 else 1),
                   f64ToF32 (le b (rec + 32) 4) (le b (rec + 36) 4), f64ToF32 (le b (rec + 40) 4) (le b (rec + 44) 4),
                   f64ToF32 (le b (rec + 48) 4) (le b (rec + 52) 4), f64ToF32 (le b (rec + 56) 4) (le b (rec + 60) 4)] }

def colorSlots (t : Tables) (b : Array Nat) (rec0 idx : Nat) : Nat → Nat → Array Nat → Array Nat → Array Nat → Option Err × (Array Nat × Array Nat × Array Nat)
  | 0, _, words, texs, dims => (none, (words, texs, dims))
  | n + 1, i, words, texs, dims =>
    let s := colorSlot t b (rec0 + 64 * i) idx
    match s.err with
    | some e => (some e, (words, texs, dims))
    | none =>
      colorSlots t b rec0 idx n (i + 1) (appendArr words s.words 0 s.words.size)
        (if s.present then texs.push s.tex else texs) (if s.present then dims.push s.w |>.push s.h |>.push s.layers else dims)

def firstDims (dims : Array Nat) : Array Nat := if dims.size ≥ 3 then #[dims.getD 0 0, dims.getD 1 0, dims.getD 2 0] else #[]

def opBeginRender (t : Tables) (r : Run) (b : Array Nat) (body len : Nat) : Run :=
  if r.pass ≠ 0 || len < 4 then refuse r (if r.pass ≠ 0 then rBadState else rTruncated)
  else
    let cc := le b body 1
    let hd := le b (body + 1) 1
    if cc > 8 || hd > 1 then refuse r rUnsupportedFeature
    else if 4 + cc * 64 + (if hd ≠ 0 then 48 else 0) > len then refuse r rTruncated
    else
      let r0 := resetPass r 2
      let cs := colorSlots t b (body + 4) r.idx cc 0 #[] #[] #[]
      match cs.1 with
      | some e => { r0 with err := some e }
      | none =>
        let words := cs.2.1
        let texs := cs.2.2.1
        let dims := cs.2.2.2
        let drec := body + 4 + cc * 64
        -- the depth record
        let dres : Option Err × (Array Nat × Array Nat × Nat) :=
          if hd = 0 then (none, (#[], #[], 0))
          else
            match texOf t (le b drec 4) with
            | none => (some (errOf phRun rUnknownResource r.idx), (#[], #[], 0))
            | some x =>
              if x.aspect ≠ 2 then (some (errOf phRun rUnsupportedFormat r.idx), (#[], #[], 0))
              else
                let ro := le b (drec + 6) 1
                let bm := le b (drec + 12) 4
                (none, (#[bufIdx t x.id, le b (drec + 8) 2, le b (drec + 10) 1, le b (drec + 11) 1, bm, le b (drec + 16) 4,
                          le b (drec + 20) 4, le b (drec + 24) 4, (if le b (drec + 4) 1 = 0 then 1 else 0),
                          (if le b (drec + 5) 1 = 0 then 0 else 1), ro, le b (drec + 32) 4],
                        #[max1 (x.width / pow2 bm), max1 (x.height / pow2 bm), le b (drec + 24) 4],
                        (if ro ≠ 0 then 1000241001 else 1000241000)))
        match dres.1 with
        | some e => { r0 with err := some e }
        | none =>
          let dw := dres.2.1
          let ddims := dres.2.2.1
          let dlay := dres.2.2.2
          let first := if dims.size ≥ 3 then firstDims dims else ddims
          if first.size < 3 then refuse r0 rBadState
          else
            let r1 := attachAll r0 texs texs.size
            let r2 := if hd ≠ 0 then attach r1 (dw.getD 0 0) dlay else r1
            let r3 := attachmentsMove r2 true
            emit r3 48 ((appendArr (appendArr #[0, cc, hd, first.getD 0 0, first.getD 1 0, first.getD 2 0] words 0 words.size) dw 0 dw.size))

def opEndRender (r : Run) : Run :=
  if r.pass ≠ 2 then refuse r rBadState
  else
    let r1 := emit r 49 #[]
    let r2 := attachmentsMove r1 false
    { r2 with attTex := #[], attLayout := #[], pass := 0 }

/-! ## Pass state -/

def entryEq (x y : BglEntry) : Bool :=
  x.binding == y.binding && x.visibility == y.visibility && x.kind == y.kind && x.dynamicOffset == y.dynamicOffset
    && x.viewDimension == y.viewDimension && x.sampleType == y.sampleType && x.samplerType == y.samplerType
    && x.storageAccess == y.storageAccess && x.storageFormat == y.storageFormat && x.arrayCount == y.arrayCount
    && x.minBindingSize == y.minBindingSize

def bglEqLoop (xs ys : Array BglEntry) : Nat → Bool
  | 0 => true
  | n + 1 =>
    let i := xs.size - (n + 1)
    entryEq (xs.getD i noEntry) (ys.getD i noEntry) && bglEqLoop xs ys n

/-- `nyn_dv_bgl_equal`. -/
def bglEq (a b2 : Bgl) : Bool :=
  a.entries.size == b2.entries.size && bglEqLoop a.entries b2.entries a.entries.size

/-- `memcpy(imm + off, src, size)` of `nyn_dv_op_set_immediates`. -/
def immCopy (imm src : Array Nat) (from_ off : Nat) : Nat → Array Nat
  | 0 => imm
  | n + 1 => immCopy (imm.setIfInBounds off (src.getD from_ 0)) src (from_ + 1) (off + 1) n

def setAt (a : Array Nat) (i v : Nat) : Array Nat := a.setIfInBounds i v

def opSetPipeline (t : Tables) (r : Run) (b : Array Nat) (body len : Nat) : Run :=
  if len < 4 then refuse r rTruncated
  else
    let id := le b body 4
    if id = 0 || id > t.pipes.size then refuse r rUnknownPipeline
    else
      let p := t.pipes.getD (id - 1) emptyPipe
      if r.pass = 0 || (if p.kind == 0 then r.pass ≠ 1 else r.pass = 1) then refuse r rBadState
      else
        let lay := t.layouts.getD p.layout { id := 0, sets := #[], immediateSize := 0 }
        let r1 := emit r 50 #[p.kind, id]
        let r2 := if r1.bound ≠ p.layout + 1 then { r1 with dirty := #[1, 1, 1, 1], bound := p.layout + 1 } else r1
        let r3 := { r2 with pipe := id }
        if lay.immediateSize > 0 then emit r3 52 (appendArr #[p.layout, 0, lay.immediateSize] r3.imm 0 lay.immediateSize) else r3

def dynLoop (g : Ginfo) (t : Tables) (b : Array Nat) (body : Nat) : Nat → Nat → Array Nat → Option (Array Nat)
  | 0, _, acc => some acc
  | n + 1, i, acc =>
    let off := le b (body + 12 + 4 * i) 4
    match g.dyn[i]? with
    | none => none
    | some d =>
      let bsize := (t.bufs.getD d.buffer { id := 0, usage := 0, size := 0, blobOff := 0, blobLen := 0, owner := 0, flags := 0 }).size
      if fits (d.offset + off) d.size bsize then dynLoop g t b body n (i + 1) (acc.push off) else none

def opSetBindGroup (t : Tables) (gs : Array Ginfo) (r : Run) (b : Array Nat) (body len : Nat) : Run :=
  if len < 12 then refuse r rTruncated
  else
    let set := le b body 4
    let id := le b (body + 4) 4
    let count := le b (body + 8) 4
    if r.pass = 0 || set ≥ 4 then refuse r rBadState
    else if id = 0 || id > gs.size then refuse r rUnknownGroup
    else
      let g := gs.getD (id - 1) { bgl := 0, dyn := #[] }
      if count > 16 || count ≠ g.dyn.size || count * 4 > len - 12 then refuse r rBadDynamic
      else
        match dynLoop g t b body count 0 #[] with
        | none => refuse r rBadDynamic
        | some offs =>
          { r with group := setAt r.group set id, dynN := setAt r.dynN set count,
                   dyn := r.dyn.setIfInBounds set offs, dirty := setAt r.dirty set 1 }

def opSetImmediates (t : Tables) (r : Run) (b : Array Nat) (body len : Nat) : Run :=
  if len < 8 then refuse r rTruncated
  else
    let off := le b body 4
    let size := le b (body + 4) 4
    if r.pass = 0 then refuse r rBadState
    else if off % 4 ≠ 0 || size % 4 ≠ 0 || !(fits off size 128) || size > len - 8 then refuse r rRange
    else
      let imm := immCopy r.imm b (body + 8) off size
      let r1 := { r with imm := imm }
      if r1.pipe ≠ 0 && size > 0 then
        let p := t.pipes.getD (r1.pipe - 1) emptyPipe
        let lay := t.layouts.getD p.layout { id := 0, sets := #[], immediateSize := 0 }
        if !(fits off size lay.immediateSize) then refuse r1 rRange
        else emit r1 52 (appendArr #[p.layout, off, size] imm off size)
      else r1

def opSetIndex (t : Tables) (r : Run) (b : Array Nat) (body len : Nat) : Run :=
  if len < 24 then refuse r rTruncated
  else
    let fmt := le b (body + 4) 1
    if r.pass ≠ 2 || fmt > 1 then refuse r rBadState
    else
      match bufOf t (le b body 4) with
      | none => refuse r rUnknownResource
      | some bf =>
        let off := le b (body + 8) 8
        let size := le b (body + 16) 8
        if !(fits off size bf.size) then refuse r rRange
        else { (emit r 53 #[bufIdx t bf.id, off, fmt]) with hasIndex := true }

/-- `nyn_dv_prepare_work`: the checks of every dispatch and draw, then the descriptor sets that changed are bound. -/
def groupsOk (t : Tables) (gs : Array Ginfo) (r : Run) (lay : Playout) : Nat → Bool
  | 0 => true
  | n + 1 =>
    let set := lay.sets.size - (n + 1)
    let lb := lay.sets.getD set 0
    let lbgl := t.bgls.getD lb { id := 0, entries := #[], dynamicCount := 0 }
    if lbgl.entries.size == 0 then groupsOk t gs r lay n
    else
      let gid := r.group.getD set 0
      if gid == 0 then false
      else
        let g := gs.getD (gid - 1) { bgl := 0, dyn := #[] }
        bglEq (t.bgls.getD g.bgl { id := 0, entries := #[], dynamicCount := 0 }) lbgl && groupsOk t gs r lay n

def bindSets (t : Tables) (gs : Array Ginfo) (r : Run) (lay : Playout) (point layoutIdx : Nat) : Nat → Run
  | 0 => r
  | n + 1 =>
    let set := lay.sets.size - (n + 1)
    let lbgl := t.bgls.getD (lay.sets.getD set 0) { id := 0, entries := #[], dynamicCount := 0 }
    if lbgl.entries.size == 0 || r.dirty.getD set 0 == 0 then bindSets t gs r lay point layoutIdx n
    else
      let offs := r.dyn.getD set #[]
      let r1 := emit r 51 (appendArr #[point, layoutIdx, set, r.group.getD set 0, r.dynN.getD set 0] offs 0 offs.size)
      bindSets t gs r1 lay point layoutIdx n

def clearDirty (d : Array Nat) (count : Nat) : Nat → Array Nat
  | 0 => d
  | n + 1 => clearDirty (d.setIfInBounds (count - (n + 1)) 0) count n

def prepareWork (t : Tables) (gs : Array Ginfo) (r : Run) (pass : Nat) : Run :=
  if r.pass ≠ pass || r.pipe = 0 then refuse r rBadState
  else
    let p := t.pipes.getD (r.pipe - 1) emptyPipe
    let lay := t.layouts.getD p.layout { id := 0, sets := #[], immediateSize := 0 }
    if !(groupsOk t gs r lay lay.sets.size) then refuse r rBadState
    else
      let r1 := bindSets t gs r lay (if pass = 1 then 1 else 0) p.layout lay.sets.size
      { r1 with dirty := clearDirty r1.dirty lay.sets.size lay.sets.size }

def opDispatch (t : Tables) (gs : Array Ginfo) (r : Run) (b : Array Nat) (body len : Nat) (indirect : Bool) : Run :=
  if len < (if indirect then 16 else 12) then refuse r rTruncated
  else
    let r1 := prepareWork t gs r 1
    match r1.err with
    | some _ => r1
    | none =>
      if indirect then
        match bufOf t (le b body 4) with
        | none => refuse r1 rUnknownResource
        | some bf =>
          let off := le b (body + 8) 8
          if !(fits off 12 bf.size) || off % 4 ≠ 0 then refuse r1 rRange
          else emit (beforeWork r1) 55 #[bufIdx t bf.id, off]
      else emit (beforeWork r1) 54 #[le b body 4, le b (body + 4) 4, le b (body + 8) 4]

def opDraw (t : Tables) (gs : Array Ginfo) (r : Run) (b : Array Nat) (opcode body len : Nat) : Run :=
  let indexed := opcode == 81 || opcode == 83
  let indirect := if opcode ≥ 82 then true else false
  let need := if indirect then 16 else (if indexed then 20 else 16)
  if len < need then refuse r rTruncated
  else
    let r1 := prepareWork t gs r 2
    match r1.err with
    | some _ => r1
    | none =>
      if indexed && !r1.hasIndex then refuse r1 rBadState
      else if indirect then
        match bufOf t (le b body 4) with
        | none => refuse r1 rUnknownResource
        | some bf =>
          let off := le b (body + 8) 8
          let extent := if indexed then 20 else 16
          if !(fits off extent bf.size) || off % 4 ≠ 0 then refuse r1 rRange
          else emit r1 57 #[(if indexed then 1 else 0), bufIdx t bf.id, off]
      else
        emit r1 56 #[(if indexed then 1 else 0), le b body 4, le b (body + 4) 4, le b (body + 8) 4, le b (body + 12) 4,
                     (if indexed then le b (body + 16) 4 else 0)]

/-! ## One record, one window, one stream -/

/-- `nyn_dv_exec`: the record at `pos` (header at `pos`, body at `pos + 8`). -/
def execRecord (t : Tables) (gs : Array Ginfo) (r : Run) (b : Array Nat) (pos : Nat) : Run :=
  let op := le b pos 2
  let len := le b (pos + 4) 4
  let body := pos + 8
  let outside := r.pass == 0
  let bad := refuse r rBadState
  if op = 1 then (if outside then opWriteBuffer t r b body len else bad)
  else if op = 2 then (if outside then opWriteTexture t r b body len else bad)
  else if op = 16 then (if outside then opCopyB2B t r b body len else bad)
  else if op = 17 then (if outside then opCopyBT t r b body len 1 else bad)
  else if op = 18 then (if outside then opCopyBT t r b body len 0 else bad)
  else if op = 19 then (if outside then opCopyT2T t r b body len else bad)
  else if op = 20 then (if outside then opClearBuffer t r b body len else bad)
  else if op = 21 then (if outside then opClearTexture t r b body len else bad)
  else if op = 32 then (if outside then resetPass r 1 else bad)
  else if op = 33 then (if r.pass = 1 then { r with pass := 0 } else bad)
  else if op = 34 then opBeginRender t r b body len
  else if op = 35 then opEndRender r
  else if op = 48 then opSetPipeline t r b body len
  else if op = 49 then opSetBindGroup t gs r b body len
  else if op = 50 then opSetImmediates t r b body len
  else if op = 54 then opSetIndex t r b body len
  else if op = 64 then opDispatch t gs r b body len false
  else if op = 65 then opDispatch t gs r b body len true
  else if op = 80 || op = 81 || op = 82 || op = 83 then opDraw t gs r b op body len
  else if op = 96 then (if outside then r else bad)
  else if op = 97 then r
  else refuse r (opcodeClass op)

/-- Staging bytes the write records of `[pos, end)` need (`nyn_dv_window_staging`) and the position of the window's end. -/
structure Win where
  end_ : Nat
  recs : Nat
  staging : Nat

def winLoop (t : Tables) (b : Array Nat) (limit : Nat) : Nat → Nat → Nat → Nat → Win
  | 0, pos, recs, st => { end_ := pos, recs := recs, staging := st }
  | f + 1, pos, recs, st =>
    if pos ≥ limit then { end_ := pos, recs := recs, staging := st }
    else
      let op := le b pos 2
      let len := le b (pos + 4) 4
      let body := pos + 8
      let add :=
        if op = 1 && len ≥ 32 then alignUp16 (le b (body + 24) 8) + 16
        else if op = 2 then
          (if len < 68 then 0
           else
             match texOf t (le b body 4) with
             | none => 0
             | some x =>
               let sx := le b (body + 20) 4
               let sy := le b (body + 24) 4
               let sz := le b (body + 28) 4
               if sx = 0 || sy = 0 || sz = 0 then 0
               else alignUp16 (layoutSpan (le b (body + 60) 4) (le b (body + 64) 4) sx sy sz x.bytes) + 16)
        else 0
      let nextPos := pos + 8 + len
      if op = 96 then { end_ := nextPos, recs := recs + 1, staging := st + add }
      else winLoop t b limit f nextPos (recs + 1) (st + add)

/-- Runs the records of a window; the first refusal stops it. -/
def recLoop (t : Tables) (gs : Array Ginfo) (b : Array Nat) : Nat → Nat → Nat → Run → Run
  | 0, _, _, r => r
  | n + 1, idx, pos, r =>
    match r.err with
    | some _ => r
    | none =>
      recLoop t gs b n (idx + 1) (pos + 8 + le b (pos + 4) 4) (execRecord t gs { r with idx := idx } b pos)

structure RunOut where
  err : Option Err
  plan : Array Nat
  records : Nat
  windows : Nat

def windowsLoop (t : Tables) (gs : Array Ginfo) (b : Array Nat) : Nat → Nat → Nat → Nat → Array Nat → RunOut
  | 0, _, idx, w, plan => { err := none, plan := plan, records := idx, windows := w }
  | f + 1, pos, idx, w, plan =>
    if pos ≥ b.size then { err := none, plan := plan, records := idx, windows := w }
    else
      let win := winLoop t b b.size (b.size + 1) pos 0 0
      let r1 := emit { freshRun with idx := idx } 30 #[win.staging]
      let r2 := recLoop t gs b win.recs idx pos r1
      match r2.err with
      | some e => { err := some e, plan := plan, records := idx, windows := w }
      | none =>
        let r3 := emit { r2 with idx := idx + win.recs } 31 #[]
        windowsLoop t gs b f win.end_ (idx + win.recs) (w + 1) (appendArr plan r3.plan 0 r3.plan.size)

/-- `nyn_dv_run_stream` for a validated stream: the plan of every window, or the first refusal with the
windows before it. -/
def runStream (t : Tables) (gs : Array Ginfo) (b : Array Nat) : RunOut :=
  windowsLoop t gs b (b.size + 1) 0 0 0 #[]

end NynPlugin.FxDev
