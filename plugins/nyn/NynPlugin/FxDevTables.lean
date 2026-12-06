import NynPlugin.FxDevData
/-!
# `NynPlugin.FxDevTables`: the three tables of a program-defined session (WG-6397)

`nyn_dv_parse_resources`, `nyn_dv_parse_pipelines` and `nyn_dv_parse_groups` as Noema definitions: the
bytes of `resources.bin`, `pipelines.bin` and `bindgroups.bin` (as `DS_DEFINE` hands them over) become
the rows of `Tables`, or the first refusal nyn gives, with its phase, reason and index.  The checks and
their order are nyn's; so is the sticky `bad` flag of the cursor.
-/
namespace NynPlugin.FxDev

open NynPlugin.FxGpu

/-- The outcome of a table parse: the first refusal, and the rows read so far. -/
structure Parsed where
  err : Option Err
  t : Tables

/-- A parse step in flight: the refusal so far, the cursor and the tables. -/
structure Step where
  err : Option Err
  c : Cur
  t : Tables

def stepErr (c : Cur) (t : Tables) (phase reason index : Nat) : Step :=
  { err := some (errOf phase reason index), c := c, t := t }

def stepOk (c : Cur) (t : Tables) : Step := { err := none, c := c, t := t }

/-! ## resources.bin -/

/-- One buffer record and its checks (`nyn_dv_parse_resources`, the buffer loop, defined session). -/
def bufRecord (resCount : Nat) (c0 : Cur) (t : Tables) : Step :=
  let r1 := curLe c0 4
  let r2 := curLe r1.2 4
  let r3 := curLe r2.2 8
  let r4 := curLe r3.2 8
  let r5 := curLe r4.2 8
  let r6 := curLe r5.2 4
  let r7 := curLe r6.2 4
  let sl := curStr r7.2
  let c := sl.2
  let b : Buf := { id := r1.1, usage := r2.1, size := r3.1, blobOff := r4.1, blobLen := r5.1,
                   owner := r6.1, flags := r7.1 }
  if c.bad then stepErr c t phResources rTruncated b.id
  else if b.id = 0 || b.id ≥ resCount || t.resKind.getD b.id 0 ≠ 0 then
    stepErr c t phResources rUnknownResource b.id
  else if b.size = 0 || b.blobLen > b.size || (b.blobLen ≠ 0 && b.blobLen ≠ b.size) then
    stepErr c t phResources rRange b.id
  else
    stepOk c { t with bufs := t.bufs.push b, resKind := t.resKind.setIfInBounds b.id 1,
                      resIndex := t.resIndex.setIfInBounds b.id t.bufs.size }

def bufLoop (resCount : Nat) : Nat → Cur → Tables → Step
  | 0, c, t => stepOk c t
  | n + 1, c, t =>
    let s := bufRecord resCount c t
    match s.err with
    | some _ => s
    | none => bufLoop resCount n s.c s.t

/-- One texture record and its checks. -/
def texRecord (resCount : Nat) (c0 : Cur) (t : Tables) : Step :=
  let r1 := curLe c0 4
  let r2 := curLe r1.2 4
  let r3 := curLe r2.2 4
  let r4 := curLe r3.2 4
  let r5 := curLe r4.2 4
  let r6 := curLe r5.2 4
  let r7 := curLe r6.2 2
  let r8 := curLe r7.2 1
  let r9 := curLe r8.2 1
  let r10 := curLe r9.2 4
  let r11 := curLe r10.2 2
  let r12 := curLe r11.2 2
  let r13 := curLe r12.2 4
  let r14 := curLe r13.2 8
  let r15 := curLe r14.2 8
  let sl := curStr r15.2
  let c := sl.2
  let id := r1.1
  let fmt := formatRow r7.1
  let vfOk := r11.1 = 0 || (formatRow r11.1).isSome
  if c.bad then stepErr c t phResources rTruncated id
  else if id = 0 || id ≥ resCount || t.resKind.getD id 0 ≠ 0 then
    stepErr c t phResources rUnknownResource id
  else if fmt.isNone || r10.1 ≠ 1 || r8.1 = 0 || r8.1 > 2 || !vfOk then
    stepErr c t phResources rUnsupportedFormat id
  else if r3.1 = 0 || r4.1 = 0 || r5.1 = 0 || r6.1 = 0 || r6.1 > 32 then
    stepErr c t phResources rRange id
  else
    let f := fmt.getD (0, 0, 0)
    let x : Tex := { id := id, usage := r2.1, width := r3.1, height := r4.1, depthOrLayers := r5.1,
                     mips := r6.1, format := r7.1, dimension := r8.1, kind := r9.1, viewFormat := r11.1,
                     flags := r13.1, blobOff := r14.1, blobLen := r15.1, bytes := f.1, vkFormat := f.2.2,
                     aspect := if f.2.1 ≠ 0 then 2 else 1 }
    if x.blobLen ≠ 0 && x.blobLen ≠ texBlobBytes x then stepErr c t phResources rRange id
    else
      stepOk c { t with texs := t.texs.push x, resKind := t.resKind.setIfInBounds id 2,
                        resIndex := t.resIndex.setIfInBounds id t.texs.size }

def texLoop (resCount : Nat) : Nat → Cur → Tables → Step
  | 0, c, t => stepOk c t
  | n + 1, c, t =>
    let s := texRecord resCount c t
    match s.err with
    | some _ => s
    | none => texLoop resCount n s.c s.t

/-- One sampler record and its checks; `index` is its position. -/
def smpRecord (index : Nat) (c0 : Cur) (t : Tables) : Step :=
  let r1 := curLe c0 4
  let r2 := curLe r1.2 1
  let r3 := curLe r2.2 1
  let r4 := curLe r3.2 1
  let r5 := curLe r4.2 1
  let r6 := curLe r5.2 1
  let r7 := curLe r6.2 1
  let r8 := curLe r7.2 1
  let r9 := curLe r8.2 1
  let r10 := curLe r9.2 1
  let c11 := curTake r10.2 3
  let r12 := curLe c11 4
  let r13 := curLe r12.2 4
  let sl := curStr r13.2
  let c := sl.2
  let id := r1.1
  if c.bad then stepErr c t phResources rTruncated id
  else if id ≠ index + 1 then stepErr c t phResources rUnknownResource id
  else if r2.1 > 3 || r3.1 > 3 || r4.1 > 3 || r5.1 > 1 || r6.1 > 1 || r7.1 > 1 || r8.1 > 8
      || r10.1 > 2 || r9.1 = 0 || r9.1 > 16 then
    stepErr c t phResources rUnsupportedFeature id
  else
    stepOk c { t with smps := t.smps.push { id := id, a0 := r2.1, a1 := r3.1, a2 := r4.1, mag := r5.1,
                                             min := r6.1, mip := r7.1, compare := r8.1, aniso := r9.1,
                                             border := r10.1, lodMin := r12.1, lodMax := r13.1 } }

def smpLoop : Nat → Nat → Cur → Tables → Step
  | 0, _, c, t => stepOk c t
  | n + 1, i, c, t =>
    let s := smpRecord i c t
    match s.err with
    | some _ => s
    | none => smpLoop n (i + 1) s.c s.t

/-- `nyn_dv_parse_resources` over the bytes of `resources.bin`. -/
def parseResources (b : Array Nat) : Parsed :=
  let c0 := curOf b
  let p := preamble c0 magicRes phResources
  match p.1 with
  | some e => { err := some e, t := noTables }
  | none =>
    let r1 := curLe p.2 4
    let r2 := curLe r1.2 4
    let r3 := curLe r2.2 4
    let c := r3.2
    let nb := r1.1
    let nt := r2.1
    let ns := r3.1
    if c.bad || nb * 40 + nt * 56 + ns * 24 > curRemain c then
      { err := some (errOf phResources rTruncated 0), t := noTables }
    else
      let resCount := nb + nt + 1
      let t0 : Tables := { noTables with resKind := Array.replicate resCount 0,
                                          resIndex := Array.replicate resCount 0 }
      let s1 := bufLoop resCount nb c t0
      match s1.err with
      | some e => { err := some e, t := s1.t }
      | none =>
        let s2 := texLoop resCount nt s1.c s1.t
        match s2.err with
        | some e => { err := some e, t := s2.t }
        | none =>
          let s3 := smpLoop ns 0 s2.c s2.t
          { err := s3.err, t := s3.t }

/-! ## pipelines.bin -/

def bglEntryRecord (c0 : Cur) : BglEntry × Cur :=
  let r1 := curLe c0 4
  let r2 := curLe r1.2 4
  let r3 := curLe r2.2 1
  let r4 := curLe r3.2 1
  let r5 := curLe r4.2 1
  let r6 := curLe r5.2 1
  let r7 := curLe r6.2 1
  let r8 := curLe r7.2 1
  let r9 := curLe r8.2 2
  let r10 := curLe r9.2 4
  let r11 := curLe r10.2 4
  ({ binding := r1.1, visibility := r2.1, kind := r3.1, dynamicOffset := r4.1, viewDimension := r5.1,
     sampleType := r6.1, samplerType := r7.1, storageAccess := r8.1, storageFormat := r9.1,
     arrayCount := r10.1, minBindingSize := r11.1, rank := 0 }, r11.2)

def noEntry : BglEntry :=
  { binding := 0, visibility := 0, kind := 0, dynamicOffset := 0, viewDimension := 0, sampleType := 0,
    samplerType := 0, storageAccess := 0, storageFormat := 0, arrayCount := 0, minBindingSize := 0, rank := 0 }

/-- The rank of a binding: the number of the first `n` entries with a smaller binding. -/
def rankOf (es : Array BglEntry) (binding : Nat) : Nat → Nat
  | 0 => 0
  | k + 1 => (if (es.getD k noEntry).binding < binding then 1 else 0) + rankOf es binding k

def entryBad (e : BglEntry) : Bool :=
  e.kind > 5 || e.visibility > 7 || e.viewDimension > 5
    || (e.kind = 4 && (formatRow e.storageFormat).isNone && e.storageFormat ≠ 0)

structure EntRes where
  err : Option Nat
  es : Array BglEntry
  c : Cur
  dyn : Nat

def entLoop : Nat → Cur → Array BglEntry → Nat → EntRes
  | 0, c, es, dyn => { err := none, es := es, c := c, dyn := dyn }
  | n + 1, c, es, dyn =>
    let r := bglEntryRecord c
    let e := r.1
    let c1 := r.2
    if c1.bad then { err := some rTruncated, es := es, c := c1, dyn := dyn }
    else if entryBad e then { err := some rUnsupportedFeature, es := es, c := c1, dyn := dyn }
    else entLoop n c1 (es.push e) (dyn + (if e.dynamicOffset ≠ 0 && e.kind ≤ 2 then 1 else 0))

def ranksLoop (es : Array BglEntry) (out : Array BglEntry) : Nat → Array BglEntry
  | 0 => out
  | n + 1 =>
    let i := es.size - (n + 1)
    let e := es.getD i noEntry
    ranksLoop es (out.push { e with rank := rankOf es e.binding es.size }) n

def withRanks (es : Array BglEntry) : Array BglEntry := ranksLoop es #[] es.size

def bglRecord (index : Nat) (c0 : Cur) (t : Tables) : Step :=
  let r1 := curLe c0 4
  let r2 := curLe r1.2 4
  let c := r2.2
  let id := r1.1
  let n := r2.1
  if c.bad || id ≠ index + 1 || n * 24 > curRemain c then
    stepErr c t phPipelines (if c.bad || id = index + 1 then rTruncated else rLayout) id
  else
    let er := entLoop n c #[] 0
    match er.err with
    | some reason => stepErr er.c t phPipelines reason id
    | none =>
      stepOk er.c { t with bgls := t.bgls.push { id := id, entries := withRanks er.es, dynamicCount := er.dyn } }

def bglLoop : Nat → Nat → Cur → Tables → Step
  | 0, _, c, t => stepOk c t
  | n + 1, i, c, t =>
    let s := bglRecord i c t
    match s.err with
    | some _ => s
    | none => bglLoop n (i + 1) s.c s.t

structure SetRes where
  err : Option Nat
  sets : Array Nat
  c : Cur

def setLoop (bglCount : Nat) : Nat → Cur → Array Nat → SetRes
  | 0, c, sets => { err := none, sets := sets, c := c }
  | n + 1, c, sets =>
    let r := curLe c 4
    let bid := r.1
    if bid < 1 || bid > bglCount then
      { err := some (if r.2.bad then rTruncated else rLayout), sets := sets, c := r.2 }
    else setLoop bglCount n r.2 (sets.push (bid - 1))

def layoutRecord (index : Nat) (c0 : Cur) (t : Tables) : Step :=
  let r1 := curLe c0 4
  let r2 := curLe r1.2 4
  let c := r2.2
  let id := r1.1
  let nsets := r2.1
  if c.bad || id ≠ index + 1 then stepErr c t phPipelines (if c.bad then rTruncated else rLayout) id
  else if nsets > 4 then stepErr c t phPipelines rUnsupportedFeature id
  else
    let sr := setLoop t.bgls.size nsets c #[]
    match sr.err with
    | some reason => stepErr sr.c t phPipelines reason id
    | none =>
      let r3 := curLe sr.c 4
      let isz := r3.1
      if r3.2.bad then stepErr r3.2 t phPipelines rTruncated id
      else if isz > 128 || isz % 4 ≠ 0 then stepErr r3.2 t phPipelines rUnsupportedFeature id
      else stepOk r3.2 { t with layouts := t.layouts.push { id := id, sets := sr.sets, immediateSize := isz } }

def layoutLoop : Nat → Nat → Cur → Tables → Step
  | 0, _, c, t => stepOk c t
  | n + 1, i, c, t =>
    let s := layoutRecord i c t
    match s.err with
    | some _ => s
    | none => layoutLoop n (i + 1) s.c s.t

/-- Skips `n` specialization constants: a `str` and a `u64` each. -/
def skipConstants : Nat → Cur → Cur
  | 0, c => c
  | n + 1, c =>
    if c.bad then c
    else
      let s := curStr c
      skipConstants n (curLe s.2 8).2

/-- One stage record: the `.spv` name, then module, entry and variant strings, 4 bytes, the constants. -/
def stageRecord (c0 : Cur) : Array Nat × Cur :=
  let s1 := curStr c0
  let s2 := curStr s1.2
  let s3 := curStr s2.2
  let s4 := curStr s3.2
  let c5 := curTake s4.2 4
  let r6 := curLe c5 4
  (s1.1.getD #[], skipConstants r6.1 r6.2)

def targetRecord (c0 : Cur) : Target × Cur :=
  let r1 := curLe c0 2
  let r2 := curLe r1.2 1
  let r3 := curLe r2.2 1
  let r4 := curLe r3.2 1
  let r5 := curLe r4.2 1
  let r6 := curLe r5.2 1
  let r7 := curLe r6.2 1
  let r8 := curLe r7.2 1
  let r9 := curLe r8.2 1
  ({ format := r1.1, writeMask := r2.1, blendEnable := r3.1, colorSrc := r4.1, colorDst := r5.1,
     colorOp := r6.1, alphaSrc := r7.1, alphaDst := r8.1, alphaOp := r9.1 }, curTake r9.2 6)

def targetBad (x : Target) : Bool :=
  (x.format ≠ 0 && (formatRow x.format).isNone) || x.colorSrc > 12 || x.colorDst > 12 || x.alphaSrc > 12
    || x.alphaDst > 12 || x.colorOp > 4 || x.alphaOp > 4

structure TgtRes where
  err : Option Nat
  ts : Array Target
  c : Cur

def tgtLoop : Nat → Cur → Array Target → TgtRes
  | 0, c, ts => { err := none, ts := ts, c := c }
  | n + 1, c, ts =>
    let r := targetRecord c
    if r.2.bad then { err := some rTruncated, ts := ts, c := r.2 }
    else if targetBad r.1 then { err := some rUnsupportedFormat, ts := ts, c := r.2 }
    else tgtLoop n r.2 (ts.push r.1)

def emptyPipe : Pipe :=
  { id := 0, kind := 0, layout := 0, spv0 := #[], spv1 := #[], topology := 0, stripIndexFormat := 0,
    frontFace := 0, cullMode := 0, unclippedDepth := 0, conservative := 0, dsPresent := 0, depthWrite := 0,
    depthCompare := 0, dsFormat := 0, biasConstant := 0, biasSlope := 0, biasClamp := 0, sampleCount := 0,
    sampleMask := 0, alphaToCoverage := 0, vertexBufferCount := 0, targets := #[] }

/-- The render state of a graphics pipeline, after its stages (`nyn_dv_parse_pipelines`, `kind == 1`). -/
def renderRecord (p : Pipe) (c0 : Cur) (t : Tables) : Step × Pipe :=
  let r1 := curLe c0 1
  let r2 := curLe r1.2 1
  let r3 := curLe r2.2 1
  let r4 := curLe r3.2 1
  let r5 := curLe r4.2 1
  let r6 := curLe r5.2 1
  let c7 := curTake r6.2 2
  let r8 := curLe c7 1
  let r9 := curLe r8.2 1
  let r10 := curLe r9.2 1
  let c11 := curTake r10.2 1
  let r12 := curLe c11 2
  let c13 := curTake r12.2 2
  let c14 := curTake c13 16
  let r15 := curLe c14 4
  let r16 := curLe r15.2 4
  let r17 := curLe r16.2 4
  let r18 := curLe r17.2 4
  let r19 := curLe r18.2 8
  let r20 := curLe r19.2 4
  let r21 := curLe r20.2 4
  let r22 := curLe r21.2 4
  let c := r22.2
  let q : Pipe := { p with topology := r1.1, stripIndexFormat := r2.1, frontFace := r3.1, cullMode := r4.1,
                           unclippedDepth := r5.1, conservative := r6.1, dsPresent := r8.1, depthWrite := r9.1,
                           depthCompare := r10.1, dsFormat := r12.1, biasConstant := r15.1, biasSlope := r16.1,
                           biasClamp := r17.1, sampleCount := r18.1, sampleMask := r19.1,
                           alphaToCoverage := r20.1, vertexBufferCount := r21.1 }
  let ntg := r22.1
  if c.bad || ntg > 8 || ntg * 16 > curRemain c then
    (stepErr c t phPipelines (if c.bad || ntg ≤ 8 then rTruncated else rUnsupportedFeature) p.id, q)
  else
    let tr := tgtLoop ntg c #[]
    match tr.err with
    | some reason => (stepErr tr.c t phPipelines reason p.id, q)
    | none =>
      let q2 := { q with targets := tr.ts }
      if q2.vertexBufferCount ≠ 0 || q2.conservative ≠ 0 then
        (stepErr tr.c t phPipelines rUnsupportedFeature p.id, q2)
      else if q2.sampleCount ≠ 1 || (q2.dsPresent ≠ 0 && (formatRow q2.dsFormat).isNone) then
        (stepErr tr.c t phPipelines rUnsupportedFormat p.id, q2)
      else if q2.topology > 4 || q2.frontFace > 1 || q2.cullMode > 2 || q2.depthCompare > 8 then
        (stepErr tr.c t phPipelines rUnsupportedFeature p.id, q2)
      else (stepOk tr.c t, q2)

def pipeRecord (index : Nat) (c0 : Cur) (t : Tables) : Step :=
  let r1 := curLe c0 4
  let r2 := curLe r1.2 1
  let c3 := curTake r2.2 3
  let r4 := curLe c3 4
  let s5 := curStr r4.2
  let c := s5.2
  let id := r1.1
  let kind := r2.1
  let lay := r4.1
  if c.bad || id ≠ index + 1 then stepErr c t phPipelines (if c.bad then rTruncated else rUnknownPipeline) id
  else if kind > 1 then stepErr c t phPipelines rUnsupportedFeature id
  else if lay = 0 || lay > t.layouts.size then stepErr c t phPipelines rLayout id
  else
    let st0 := stageRecord c
    let st1 := if kind = 0 then (#[], st0.2) else stageRecord st0.2
    let c2 := st1.2
    let p : Pipe := { emptyPipe with id := id, kind := kind, layout := lay - 1, spv0 := st0.1, spv1 := st1.1 }
    if c2.bad then stepErr c2 t phPipelines rTruncated id
    else if p.spv0.size = 0 then stepErr c2 t phPipelines rSpvMissing id
    else if kind = 1 then
      let rr := renderRecord p c2 t
      match rr.1.err with
      | some _ => rr.1
      | none => stepOk rr.1.c { t with pipes := t.pipes.push rr.2 }
    else stepOk c2 { t with pipes := t.pipes.push p }

def pipeLoop : Nat → Nat → Cur → Tables → Step
  | 0, _, c, t => stepOk c t
  | n + 1, i, c, t =>
    let s := pipeRecord i c t
    match s.err with
    | some _ => s
    | none => pipeLoop n (i + 1) s.c s.t

/-- `nyn_dv_parse_pipelines` over the bytes of `pipelines.bin`. -/
def parsePipelines (b : Array Nat) (t0 : Tables) : Parsed :=
  let p := preamble (curOf b) magicPip phPipelines
  match p.1 with
  | some e => { err := some e, t := t0 }
  | none =>
    let r1 := curLe p.2 4
    let r2 := curLe r1.2 4
    let r3 := curLe r2.2 4
    let c := r3.2
    if c.bad || r1.1 * 8 + r2.1 * 12 + r3.1 * 40 > curRemain c then
      { err := some (errOf phPipelines rTruncated 0), t := t0 }
    else
      let s1 := bglLoop r1.1 0 c t0
      match s1.err with
      | some e => { err := some e, t := s1.t }
      | none =>
        let s2 := layoutLoop r2.1 0 s1.c s1.t
        match s2.err with
        | some e => { err := some e, t := s2.t }
        | none =>
          let s3 := pipeLoop r3.1 0 s2.c s2.t
          { err := s3.err, t := s3.t }

/-! ## bindgroups.bin -/

def pgElementRecord (kind : Nat) (c0 : Cur) : PgEl × Cur :=
  let r1 := curLe c0 4
  let c2 := curTake r1.2 4
  let e0 : PgEl := { id := r1.1, offset := 0, size := 0, format := 0, dimension := 0, aspect := 0, baseMip := 0,
                     mipCount := 0, baseLayer := 0, layerCount := 0 }
  if kind = 0 then
    let r3 := curLe c2 8
    let r4 := curLe r3.2 8
    ({ e0 with offset := r3.1, size := r4.1 }, curTake r4.2 16)
  else if kind = 2 then (e0, curTake c2 32)
  else
    let r3 := curLe c2 2
    let r4 := curLe r3.2 1
    let r5 := curLe r4.2 1
    let r6 := curLe r5.2 4
    let r7 := curLe r6.2 4
    let r8 := curLe r7.2 4
    let r9 := curLe r8.2 4
    ({ e0 with format := r3.1, dimension := r4.1, aspect := r5.1, baseMip := r6.1, mipCount := r7.1,
               baseLayer := r8.1, layerCount := r9.1 }, curTake r9.2 12)

def pgElemLoop (kind : Nat) : Nat → Cur → Array PgEl → Array PgEl × Cur
  | 0, c, es => (es, c)
  | n + 1, c, es =>
    let r := pgElementRecord kind c
    if r.2.bad then (es.push r.1, r.2) else pgElemLoop kind n r.2 (es.push r.1)

def pgEntryRecord (gid : Nat) (c0 : Cur) (t : Tables) : Step × PgEntry :=
  let r1 := curLe c0 4
  let r2 := curLe r1.2 1
  let c3 := curTake r2.2 3
  let r4 := curLe c3 4
  let c5 := curTake r4.2 4
  let kind := r2.1
  let n := r4.1
  let e : PgEntry := { binding := r1.1, kind := kind, elements := #[] }
  if c5.bad || kind > 3 || n * 40 > curRemain c5 then
    (stepErr c5 t phResources (if c5.bad || kind ≤ 3 then rTruncated else rUnsupportedFeature) gid, e)
  else
    let er := pgElemLoop kind n c5 #[]
    if er.2.bad then (stepErr er.2 t phResources rTruncated gid, e)
    else (stepOk er.2 t, { e with elements := er.1 })

def pgEntryLoop (gid : Nat) : Nat → Cur → Tables → Array PgEntry → Step × Array PgEntry
  | 0, c, t, es => (stepOk c t, es)
  | n + 1, c, t, es =>
    let r := pgEntryRecord gid c t
    match r.1.err with
    | some _ => (r.1, es)
    | none => pgEntryLoop gid n r.1.c r.1.t (es.push r.2)

def pgRecord (index : Nat) (c0 : Cur) (t : Tables) : Step :=
  let r1 := curLe c0 4
  let r2 := curLe r1.2 4
  let r3 := curLe r2.2 4
  let s4 := curStr r3.2
  let c := s4.2
  let id := r1.1
  let n := r3.1
  if c.bad || id ≠ index + 1 || n * 16 > curRemain c then
    stepErr c t phResources (if c.bad || id = index + 1 then rTruncated else rUnknownGroup) id
  else
    let er := pgEntryLoop id n c t #[]
    match er.1.err with
    | some _ => er.1
    | none => stepOk er.1.c { t with groups := t.groups.push { id := id, bglId := r2.1, entries := er.2 } }

def pgLoop : Nat → Nat → Cur → Tables → Step
  | 0, _, c, t => stepOk c t
  | n + 1, i, c, t =>
    let s := pgRecord i c t
    match s.err with
    | some _ => s
    | none => pgLoop n (i + 1) s.c s.t

/-- `nyn_dv_parse_groups` over the bytes of `bindgroups.bin`. -/
def parseGroups (b : Array Nat) (t0 : Tables) : Parsed :=
  let p := preamble (curOf b) magicGrp phResources
  match p.1 with
  | some e => { err := some e, t := t0 }
  | none =>
    let r1 := curLe p.2 4
    let c := r1.2
    if c.bad || r1.1 * 16 > curRemain c then { err := some (errOf phResources rTruncated 0), t := t0 }
    else
      let s := pgLoop r1.1 0 c t0
      { err := s.err, t := s.t }

end NynPlugin.FxDev
