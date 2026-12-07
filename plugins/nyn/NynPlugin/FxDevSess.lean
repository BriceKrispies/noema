import NynPlugin.FxDevRun
import NynPlugin.FxDevSpv
import NynPlugin.FxDevDispatch
/-!
# `NynPlugin.FxDevSess`: the sessions and the commands of the device family (WG-6397)

The handlers of `nyn_effect_device_stream.h` (OPEN, DEFINE, WRITE_OWNED, WRITE_TEXTURE_OWNED, RUN_STREAM,
READBACK, READBACK_FILE, CLOSE) and the front of `nyn_program_device` (payload gate, flush of pending writes),
over `Sess`, the session table, as pure definitions.  A command is answered by `Out`: the reply when no
machine work is needed, else the machine plan (`docs/design/p8-runtime-port.md`, the device family section)
with the reply to give when it succeeds; `devFinish` turns a failed plan into the failure reply and the new
session table.  The C glue only moves bytes: payload, files and host memory in, plan and reply out.
-/
namespace NynPlugin.FxDev

open NynPlugin.FxGpu

structure One where
  id : Nat
  w : Nat
  h : Nat
  stage : Nat
  usable : Nat
  pending : Nat
  spv : Array Nat
  t : Tables
  gs : Array Ginfo

structure Sess where
  next : Nat
  live : Array One

def devInit (_u : Nat) : Sess := { next := 1, live := #[] }

/-- What a command answers: `reply` now (`[kind, payload bytes]`, `ops` empty), or the machine `ops` for
session `sid` with `tail`, the reply to give when they succeed.  `mode` 1: the machine's bytes follow the
tail's payload (READBACK); 2: the machine's value is word 3 of the tail's payload (the GPU time of a run);
3: the machine's value is word 1 (the object count of a close). -/
structure Out where
  sess : Sess
  reply : Array Nat
  ops : Array Nat
  tail : Array Nat
  mode : Nat
  sid : Nat

def noOne : One :=
  { id := 0, w := 0, h := 0, stage := 0, usable := 0, pending := 0, spv := #[], t := noTables, gs := #[] }

def findLoop (live : Array One) (id : Nat) : Nat → Nat → Option Nat
  | 0, _ => none
  | n + 1, i => if (live.getD i noOne).id = id then some i else findLoop live id n (i + 1)

def findOne (s : Sess) (id : Nat) : Option Nat := findLoop s.live id s.live.size 0

def removeLoop (live acc : Array One) (id : Nat) : Nat → Nat → Array One
  | 0, _ => acc
  | n + 1, i =>
    let o := live.getD i noOne
    removeLoop live (if o.id = id then acc else acc.push o) id n (i + 1)

def removeOne (s : Sess) (id : Nat) : Sess := { s with live := removeLoop s.live #[] id s.live.size 0 }

def putOne (s : Sess) (i : Nat) (o : One) : Sess := { s with live := s.live.setIfInBounds i o }

/-! ## Words and replies -/

def wordsLoop (acc ws : Array Nat) : Nat → Nat → Array Nat
  | 0, _ => acc
  | n + 1, i => wordsLoop (put64 acc (ws.getD i 0)) ws n (i + 1)

/-- A reply of `u64` words: `[kind, payload bytes]`. -/
def wordsReply (kind : Nat) (ws : Array Nat) : Array Nat := wordsLoop #[kind] ws ws.size 0

def failedReply (e : Err) (sid : Nat) : Array Nat := appendArr #[18] (failedWords e sid) 0 48

def answer (s : Sess) (reply : Array Nat) : Out :=
  { sess := s, reply := reply, ops := #[], tail := #[], mode := 0, sid := 0 }

def refused (s : Sess) (phase reason sid index : Nat) : Out :=
  answer s (failedReply (errOf phase reason index) sid)

def failedOut (s : Sess) (e : Err) (sid : Nat) : Out := answer s (failedReply e sid)

def withPlan (s : Sess) (sid : Nat) (ops tail : Array Nat) (mode : Nat) : Out :=
  { sess := s, reply := #[], ops := ops, tail := tail, mode := mode, sid := sid }

/-- Appends one machine op `[code, phase, index, n, args]`. -/
def opOf (code phase index : Nat) (args : Array Nat) : Array Nat :=
  appendArr (#[code, phase, index, args.size]) args 0 args.size

/-! ## Table images (the machine's creation ops) -/

def imgBufs (bs : Array Buf) (acc : Array Nat) : Nat → Nat → Array Nat
  | 0, _ => acc
  | n + 1, i =>
    let b := bs.getD i { id := 0, usage := 0, size := 0, blobOff := 0, blobLen := 0, owner := 0, flags := 0 }
    imgBufs bs (appendArr acc #[b.id, b.usage, b.size, b.blobOff, b.blobLen, b.owner, b.flags] 0 7) n (i + 1)

def imgTexs (ts : Array Tex) (acc : Array Nat) : Nat → Nat → Array Nat
  | 0, _ => acc
  | n + 1, i =>
    let x := ts.getD i { id := 0, usage := 0, width := 0, height := 0, depthOrLayers := 0, mips := 0, format := 0,
                         dimension := 0, kind := 0, viewFormat := 0, flags := 0, blobOff := 0, blobLen := 0,
                         bytes := 0, vkFormat := 0, aspect := 0 }
    imgTexs ts (appendArr acc #[x.id, x.usage, x.width, x.height, x.depthOrLayers, x.mips, x.format, x.dimension, x.kind,
                                x.viewFormat, x.flags, x.blobOff, x.blobLen, x.bytes, x.vkFormat, x.aspect] 0 16) n (i + 1)

def imgSmps (ss : Array Smp) (acc : Array Nat) : Nat → Nat → Array Nat
  | 0, _ => acc
  | n + 1, i =>
    let x := ss.getD i emptySmp
    imgSmps ss (appendArr acc #[x.id, x.a0, x.a1, x.a2, x.mag, x.min, x.mip, x.compare, x.aniso, x.border, x.lodMin, x.lodMax] 0 12) n (i + 1)

def imgEntries (es : Array BglEntry) (acc : Array Nat) : Nat → Nat → Array Nat
  | 0, _ => acc
  | n + 1, i =>
    let x := es.getD i noEntry
    imgEntries es (appendArr acc #[x.binding, x.visibility, x.kind, x.dynamicOffset, x.viewDimension, x.sampleType,
                                   x.samplerType, x.storageAccess, x.storageFormat, x.arrayCount, x.minBindingSize, x.rank] 0 12) n (i + 1)

def imgBgls (bs : Array Bgl) (acc : Array Nat) : Nat → Nat → Array Nat
  | 0, _ => acc
  | n + 1, i =>
    let x := bs.getD i noBgl
    imgBgls bs ((imgEntries x.entries (appendArr acc #[x.id, x.entries.size] 0 2) x.entries.size 0).push x.dynamicCount) n (i + 1)

def imgLayouts (ls : Array Playout) (acc : Array Nat) : Nat → Nat → Array Nat
  | 0, _ => acc
  | n + 1, i =>
    let x := ls.getD i noLayout
    imgLayouts ls ((appendArr (appendArr acc #[x.id, x.sets.size] 0 2) x.sets 0 x.sets.size).push x.immediateSize) n (i + 1)

def imgTargets (ts : Array Target) (acc : Array Nat) : Nat → Nat → Array Nat
  | 0, _ => acc
  | n + 1, i =>
    let x := ts.getD i { format := 0, writeMask := 0, blendEnable := 0, colorSrc := 0, colorDst := 0, colorOp := 0,
                         alphaSrc := 0, alphaDst := 0, alphaOp := 0 }
    imgTargets ts (appendArr acc #[x.format, x.writeMask, x.blendEnable, x.colorSrc, x.colorDst, x.colorOp,
                                   x.alphaSrc, x.alphaDst, x.alphaOp] 0 9) n (i + 1)

def imgPipes (ps : Array Pipe) (acc : Array Nat) : Nat → Nat → Array Nat
  | 0, _ => acc
  | n + 1, i =>
    let x := ps.getD i emptyPipe
    let a1 := appendArr (appendArr (appendArr acc #[x.id, x.kind, x.layout, x.spv0.size] 0 4) x.spv0 0 x.spv0.size)
                #[x.spv1.size] 0 1
    let a2 := appendArr (appendArr a1 x.spv1 0 x.spv1.size)
                #[x.topology, x.stripIndexFormat, x.frontFace, x.cullMode, x.unclippedDepth, x.conservative, x.dsPresent,
                  x.depthWrite, x.depthCompare, x.dsFormat, x.biasConstant, x.biasSlope, x.biasClamp, x.sampleCount,
                  x.sampleMask % 4294967296, x.alphaToCoverage, x.vertexBufferCount, x.targets.size] 0 18
    imgPipes ps (imgTargets x.targets a2 x.targets.size 0) n (i + 1)

/-- The entry-point names of the stages in pipeline table order, as `noema_dv_op_create_pipelines` reads them: for each
pipeline a length then that many bytes for its first stage slot, and for a render pipeline (kind not 0) the same for its
second. `es` holds one array per `pipeline * 2 + slot`. No count word: the pipeline count came first. -/
def imgNames (ps : Array Pipe) (es : Array (Array Nat)) (acc : Array Nat) : Nat → Nat → Array Nat
  | 0, _ => acc
  | n + 1, i =>
    let p := ps.getD i emptyPipe
    let e0 := es.getD (i * 2) #[]
    let a1 := appendArr (acc.push e0.size) e0 0 e0.size
    if p.kind = 0 then imgNames ps es a1 n (i + 1)
    else
      let e1 := es.getD (i * 2 + 1) #[]
      imgNames ps es (appendArr (a1.push e1.size) e1 0 e1.size) n (i + 1)

def imgEls (es : Array PgEl) (acc : Array Nat) : Nat → Nat → Array Nat
  | 0, _ => acc
  | n + 1, i =>
    let x := es.getD i { id := 0, offset := 0, size := 0, format := 0, dimension := 0, aspect := 0, baseMip := 0,
                         mipCount := 0, baseLayer := 0, layerCount := 0 }
    imgEls es (appendArr acc #[x.id, x.offset, x.size, x.format, x.dimension, x.aspect, x.baseMip, x.mipCount, x.baseLayer, x.layerCount] 0 10) n (i + 1)

def imgPgEntries (es : Array PgEntry) (acc : Array Nat) : Nat → Nat → Array Nat
  | 0, _ => acc
  | n + 1, i =>
    let x := es.getD i { binding := 0, kind := 0, elements := #[] }
    imgPgEntries es (imgEls x.elements (appendArr acc #[x.binding, x.kind, x.elements.size] 0 3) x.elements.size 0) n (i + 1)

def imgGroups (gs : Array Pg) (acc : Array Nat) : Nat → Nat → Array Nat
  | 0, _ => acc
  | n + 1, i =>
    let x := gs.getD i { id := 0, bglId := 0, entries := #[] }
    imgGroups gs (imgPgEntries x.entries (appendArr acc #[x.id, x.bglId, x.entries.size] 0 3) x.entries.size 0) n (i + 1)

/-! ## Bind groups: the checks of `nyn_dv_create_groups` and `nyn_dv_group_write` -/

def insertDyn (ds : Array Dyn) (d : Dyn) : Nat → Array Dyn
  | 0 => ds.push d
  | n + 1 =>
    let i := ds.size - (n + 1)
    if (ds.getD i d).binding > d.binding then ds.push d else insertDyn ds d n

def entryOfBinding (bgl : Bgl) (binding : Nat) : Nat → Option BglEntry
  | 0 => none
  | n + 1 =>
    let e := bgl.entries.getD (bgl.entries.size - (n + 1)) noEntry
    if e.binding = binding then some e else entryOfBinding bgl binding n

structure Gres where
  err : Option Err
  g : Ginfo

def imageEls (t : Tables) (le_ : BglEntry) (en : PgEntry) (dyn : Array Dyn) : Nat → Nat → Option Err × Array Dyn
  | 0, _ => (none, dyn)
  | n + 1, i =>
    let el := en.elements.getD i { id := 0, offset := 0, size := 0, format := 0, dimension := 0, aspect := 0,
                                   baseMip := 0, mipCount := 0, baseLayer := 0, layerCount := 0 }
    if le_.kind = 5 then
      if el.id = 0 || el.id > t.smps.size then (some (errOf phResources rUnknownResource el.id), dyn)
      else imageEls t le_ en dyn n (i + 1)
    else
      match texOf t el.id with
      | none => (some (errOf phResources rUnknownResource el.id), dyn)
      | some _ => imageEls t le_ en dyn n (i + 1)

/-- One entry of a bind group against its layout entry; the new dynamic list, or the refusal. -/
def groupEntry (t : Tables) (src : Pg) (en : PgEntry) (le_ : BglEntry) (dyn : Array Dyn) : Option Err × Array Dyn :=
  let bufferKind := if le_.kind ≤ 2 then true else false
  let expect := if le_.kind ≤ 2 then 0 else if le_.kind = 5 then 2 else if le_.arrayCount > 0 then 3 else 1
  let kindOk := en.kind = expect || (expect = 3 && en.kind = 1) || (expect = 1 && en.kind = 3)
  let count := en.elements.size
  if !kindOk || count = 0 || count > max1 le_.arrayCount then (some (errOf phResources rLayout src.id), dyn)
  else if bufferKind then
    let el := en.elements.getD 0 { id := 0, offset := 0, size := 0, format := 0, dimension := 0, aspect := 0,
                                   baseMip := 0, mipCount := 0, baseLayer := 0, layerCount := 0 }
    match bufOf t el.id with
    | none => (some (errOf phResources rUnknownResource el.id), dyn)
    | some bf =>
      if el.size = 0 || el.offset > bf.size || el.size > bf.size - el.offset then (some (errOf phResources rRange el.id), dyn)
      else if le_.dynamicOffset ≠ 0 then
        (none, insertDyn dyn { binding := le_.binding, buffer := t.resIndex.getD el.id 0, offset := el.offset, size := el.size } dyn.size)
      else (none, dyn)
  else
    imageEls t le_ en dyn en.elements.size 0

def groupLoop (t : Tables) (src : Pg) (bgl : Bgl) (dyn : Array Dyn) : Nat → Nat → Option Err × Array Dyn
  | 0, _ => (none, dyn)
  | n + 1, i =>
    let en := src.entries.getD i { binding := 0, kind := 0, elements := #[] }
    match entryOfBinding bgl en.binding bgl.entries.size with
    | none => (some (errOf phResources rLayout src.id), dyn)
    | some le_ =>
      let r := groupEntry t src en le_ dyn
      match r.1 with
      | some e => (some e, dyn)
      | none => groupLoop t src bgl r.2 n (i + 1)

def checkGroup (t : Tables) (src : Pg) : Gres :=
  if src.bglId < 1 || src.bglId > t.bgls.size then { err := some (errOf phResources rLayout src.id), g := { bgl := 0, dyn := #[] } }
  else
    let bgl := t.bgls.getD (src.bglId - 1) noBgl
    let r := groupLoop t src bgl #[] src.entries.size 0
    match r.1 with
    | some e => { err := some e, g := { bgl := 0, dyn := #[] } }
    | none =>
      if r.2.size ≠ bgl.dynamicCount then { err := some (errOf phResources rLayout src.id), g := { bgl := 0, dyn := #[] } }
      else { err := none, g := { bgl := src.bglId - 1, dyn := r.2 } }

def groupsLoop (t : Tables) : Nat → Nat → Array Ginfo → Option Err × Array Ginfo
  | 0, _, acc => (none, acc)
  | n + 1, i, acc =>
    let g := checkGroup t (t.groups.getD i { id := 0, bglId := 0, entries := #[] })
    match g.err with
    | some e => (some e, acc)
    | none => groupsLoop t n (i + 1) (acc.push g.g)

/-! ## The pipeline-stage paths and files a command needs -/

def joinPath (dir name : Array Nat) : Array Nat :=
  let sep := dir.size > 0 && dir.getD (dir.size - 1) 0 ≠ 47 && dir.getD (dir.size - 1) 0 ≠ 92
  appendArr (appendArr (if sep then dir.push 47 else dir) name 0 name.size) #[] 0 0

def fileRequest (path : Array Nat) : Array Nat := appendArr #[1, path.size] path 0 path.size

def stageRequests (spvDir : Array Nat) (ps : Array Pipe) (acc : Array Nat) : Nat → Nat → Array Nat
  | 0, _ => acc
  | n + 1, i =>
    let p := ps.getD i emptyPipe
    let r0 := if p.spv0.size = 0 then acc.push 0 else appendArr acc (fileRequest (joinPath spvDir p.spv0)) 0 (2 + (joinPath spvDir p.spv0).size)
    let r1 := if p.kind = 0 || p.spv1.size = 0 then r0.push 0 else appendArr r0 (fileRequest (joinPath spvDir p.spv1)) 0 (2 + (joinPath spvDir p.spv1).size)
    stageRequests spvDir ps r1 n (i + 1)

/-- The files after the first `skip` of an array of files. -/
def dropFiles (fs : Array (Array Nat)) (skip : Nat) (acc : Array (Array Nat)) : Nat → Array (Array Nat)
  | 0 => acc
  | n + 1 => dropFiles fs skip (acc.push (fs.getD (skip + (fs.size - skip - (n + 1))) #[])) n

/-- The requests for files the command still needs, given those already read (`devPrepare`). -/
def devPrepare (s : Sess) (kind : Nat) (p : Array Nat) (files : Array (Array Nat)) : Array Nat :=
  if kind = 37 && p.size = 40 then
    let id := le p 0 8
    let table := le p 8 4
    let addr := le p 24 8
    let len := le p 32 8
    if files.size = 0 then (if len > 0 && addr ≠ 0 then #[2, addr, len] else #[0])
    else if files.size = 1 && table = 2 then
      match findOne s id with
      | none => #[]
      | some i =>
        let o := s.live.getD i noOne
        let parsed := parsePipelines (files.getD 0 #[]) o.t
        match parsed.err with
        | some _ => #[]
        | none =>
          let manifest := fileRequest (joinPath o.spv #[109, 97, 110, 105, 102, 101, 115, 116, 46, 106, 115, 111, 110])
          stageRequests o.spv parsed.t.pipes manifest parsed.t.pipes.size 0
    else #[]
  else if kind = 28 && p.size = 40 && files.size = 0 then
    let addr := le p 24 8
    let len := le p 32 8
    if len > 0 && addr ≠ 0 then #[2, addr, len] else #[0]
  else #[]

/-! ## Commands -/

def mkSub (id : Nat) : Out → Out := fun o => { o with sid := id }

/-- `nyn_dv_drop` after a refusal of a define: the session goes, the machine closes what it made. -/
def dropOut (s : Sess) (id phase : Nat) (e : Err) : Out :=
  withPlan (removeOne s id) id (opOf 4 phase 0 #[]) (failedReply e id) 0

def doOpen (s : Sess) (p : Array Nat) : Out :=
  let c0 := curOf p
  let rw := curLe c0 4
  let rh := curLe rw.2 4
  let rs := curStr rh.2
  let rb := curStr rs.2
  let flags := if !rb.2.bad && curRemain rb.2 ≥ 4 then (curLe rb.2 4).1 else 0
  match rs.1 with
  | none => refused s phLoad rTruncated 0 0
  | some spv =>
   match rb.1 with
   | none => refused s phLoad rTruncated 0 0
   | some blobs =>
    if rb.2.bad then refused s phLoad rTruncated 0 0
    else if spv.size = 0 then refused s phLoad rBadPath 0 0
    else if s.live.size ≥ 4 then refused s phLoad rOutOfMemory 0 0
    else if flags % 2 = 1 then refused s phLoad rUnsupportedFeature 0 0
    else
      let w := rw.1
      let h := rh.1
      let ops := opOf 1 phLoad 0 (appendArr (appendArr (appendArr #[w, h, flags, spv.size] spv 0 spv.size) #[blobs.size] 0 1) blobs 0 blobs.size)
      let one : One := { id := s.next, w := w, h := h, stage := 0, usable := 1, pending := 0, spv := spv, t := noTables, gs := #[] }
      let s2 : Sess := { next := s.next + 1, live := s.live.push one }
      withPlan s2 s.next ops (wordsReply 11 #[s.next, 0, 0, 0, 0, w + h * 4294967296, 0, 0, 0]) 0

def noBuf : Buf := { id := 0, usage := 0, size := 0, blobOff := 0, blobLen := 0, owner := 0, flags := 0 }

def noTex : Tex :=
  { id := 0, usage := 0, width := 0, height := 0, depthOrLayers := 0, mips := 0, format := 0, dimension := 0, kind := 0,
    viewFormat := 0, flags := 0, blobOff := 0, blobLen := 0, bytes := 0, vkFormat := 0, aspect := 0 }

def zeroBuf (b : Buf) : Buf := { b with blobOff := 0, blobLen := 0 }
def zeroTex (x : Tex) : Tex := { x with blobOff := 0, blobLen := 0 }

def zeroBlobsBufs (bs : Array Buf) : Nat → Array Buf
  | 0 => bs
  | n + 1 =>
    let i := bs.size - (n + 1)
    zeroBlobsBufs (bs.setIfInBounds i (zeroBuf (bs.getD i noBuf))) n

def zeroBlobsTexs (ts : Array Tex) : Nat → Array Tex
  | 0 => ts
  | n + 1 =>
    let i := ts.size - (n + 1)
    zeroBlobsTexs (ts.setIfInBounds i (zeroTex (ts.getD i noTex))) n

def pushChecks (ls : Array Playout) (acc : Array Nat) : Nat → Nat → Array Nat
  | 0, _ => acc
  | n + 1, i =>
    let l := ls.getD i noLayout
    pushChecks ls (if l.immediateSize > 0 then appendArr acc (opOf 3 phPipelines l.id #[l.immediateSize]) 0 5 else acc) n (i + 1)

def doDefine (s : Sess) (p : Array Nat) (files : Array (Array Nat)) : Out :=
  let id := le p 0 8
  let table := le p 8 4
  let addr := le p 24 8
  let len := le p 32 8
  let phase := if table = 2 then phPipelines else phResources
  if p.size ≠ 40 || (len > 0 && addr = 0) then refused s phase rTruncated id 0
  else
    match findOne s id with
    | none => refused s phase rUnknownSession id 0
    | some i =>
      let o := s.live.getD i noOne
      if table < 1 || table > 3 then refused s phase rUnsupportedFeature id table
      else if o.stage ≠ table - 1 then refused s phase rBadState id table
      else
        let block := files.getD 0 #[]
        if table = 1 then
          let pr := parseResources block
          match pr.err with
          | some e => dropOut s id phResources e
          | none =>
            let t1 := { pr.t with bufs := zeroBlobsBufs pr.t.bufs pr.t.bufs.size, texs := zeroBlobsTexs pr.t.texs pr.t.texs.size }
            let needed := (deriveFeatures t1 0).1
            let ops2 := opOf 2 phResources 0 #[needed]
            let img := imgSmps t1.smps ((imgTexs t1.texs ((imgBufs t1.bufs #[t1.bufs.size] t1.bufs.size 0).push t1.texs.size) t1.texs.size 0).push t1.smps.size) t1.smps.size 0
            let all := appendArr ops2 (opOf 10 phResources 0 img) 0 (4 + img.size)
            withPlan (putOne s i { o with t := t1, stage := 1 }) id all
              (wordsReply 40 #[id, 1, t1.bufs.size, t1.texs.size, t1.smps.size]) 0
        else if table = 2 then
          let parsed := parsePipelines block o.t
          let manifest := files.getD 1 #[]
          match parsed.err with
          | some e => dropOut s id phPipelines e
          | none =>
            if manifest.size = 0 then dropOut s id phPipelines (errOf phPipelines rSpvMissing 0)
            else
              let prep := prepareShaders parsed.t manifest (dropFiles files 2 #[] (files.size - 2))
              match prep.err with
              | some e => dropOut s id phPipelines e
              | none =>
                let t2 := parsed.t
                let needed := (deriveFeatures t2 prep.needed).1
                let pushes := pushChecks t2.layouts #[] t2.layouts.size 0
                let a1 := appendArr pushes (opOf 2 phPipelines 0 #[needed]) 0 5
                let lay := imgLayouts t2.layouts ((imgBgls t2.bgls #[t2.bgls.size] t2.bgls.size 0).push t2.layouts.size) t2.layouts.size 0
                let a2 := appendArr a1 (opOf 11 phPipelines 0 lay) 0 (4 + lay.size)
                let pip := imgNames t2.pipes prep.entries (imgPipes t2.pipes #[t2.pipes.size] t2.pipes.size 0) t2.pipes.size 0
                let a3 := appendArr a2 (opOf 12 phPipelines 0 pip) 0 (4 + pip.size)
                withPlan (putOne s i { o with t := t2, stage := 2 }) id a3
                  (wordsReply 40 #[id, 2, t2.bgls.size, t2.layouts.size, t2.pipes.size]) 0
        else
          let parsed := parseGroups block o.t
          match parsed.err with
          | some e => dropOut s id phResources e
          | none =>
            let gr := groupsLoop parsed.t parsed.t.groups.size 0 #[]
            match gr.1 with
            | some e => dropOut s id phResources e
            | none =>
              let img := imgGroups parsed.t.groups #[parsed.t.groups.size] parsed.t.groups.size 0
              withPlan (putOne s i { o with t := parsed.t, stage := 3, gs := gr.2 }) id (opOf 13 phResources 0 img)
                (wordsReply 40 #[id, 3, parsed.t.groups.size, 0, 0]) 0

def doWriteOwned (s : Sess) (p : Array Nat) : Out :=
  let id := le p 0 8
  let addr := le p 24 8
  let len := le p 32 8
  if p.size ≠ 40 || (len > 0 && addr = 0) then refused s phRun rTruncated id 0
  else
    match findOne s id with
    | none => refused s phRun rUnknownSession id 0
    | some i =>
      let o := s.live.getD i noOne
      let res := le p 8 4
      let off := le p 16 8
      match bufOf o.t res with
      | b =>
        if o.usable = 0 then refused s phRun rBadState id res
        else
          match b with
          | none => refused s phRun rUnknownResource id res
          | some bf =>
            if !(fits off len bf.size) then refused s phRun rRange id res
            else
              let reply := wordsReply 30 #[id, res, off, len]
              if len > 0 then
                withPlan (putOne s i { o with pending := 1 }) id (opOf 20 phRun res #[bufIdx o.t bf.id, off, addr, len]) reply 0
              else answer s reply

def doWriteTexture (s : Sess) (p : Array Nat) : Out :=
  let id := le p 0 8
  let addr := le p 48 8
  let len := le p 56 8
  if p.size ≠ 64 || (len > 0 && addr = 0) then refused s phRun rTruncated id 0
  else
    match findOne s id with
    | none => refused s phRun rUnknownSession id 0
    | some i =>
      let o := s.live.getD i noOne
      let tid := le p 8 4
      match texOf o.t tid with
      | tx =>
        if o.usable = 0 then refused s phRun rBadState id tid
        else
          match tx with
          | none => refused s phRun rUnknownResource id tid
          | some x =>
            let mip := le p 12 4
            let ox := le p 16 4
            let oy := le p 20 4
            let oz := le p 24 4
            let sx := le p 28 4
            let sy := le p 32 4
            let sz := le p 36 4
            let bpr := le p 40 4
            let rpi := le p 44 4
            let aspect := if x.aspect = 2 then 1 else 0
            let nz := !(sx = 0 || sy = 0 || sz = 0)
            let span := if nz then layoutSpan bpr rpi sx sy sz x.bytes else 0
            if nz && span > len then refused s phRun rRange id tid
            else
              let rc := regionCheck x mip ox oy oz sx sy sz aspect
              if rc ≠ 0 then refused s phRun rc id tid
              else if nz && ((if bpr ≠ 0 then bpr else sx * x.bytes) < sx * x.bytes || (if rpi ≠ 0 then rpi else sy) < sy) then
                refused s phRun rRange id tid
              else
                withPlan s id (opOf 21 phRun tid #[bufIdx o.t x.id, mip, ox, oy, oz, sx, sy, sz, bpr, rpi, addr, len, span])
                  (wordsReply 30 #[id, tid, 0, span]) 0

def doRunStream (s : Sess) (p : Array Nat) (files : Array (Array Nat)) : Out :=
  let id := le p 0 8
  let addr := le p 24 8
  let len := le p 32 8
  if p.size ≠ 40 || (len > 0 && addr = 0) then refused s phRun rTruncated id 0
  else
    match findOne s id with
    | none => refused s phRun rUnknownSession id 0
    | some i =>
      let o := s.live.getD i noOne
      if o.stage ≠ 3 then refused s phRun rBadState id 0
      else
        let block := files.getD 0 #[]
        let sc := scanStream block
        match sc.err with
        | some e => failedOut s e id
        | none =>
          if o.usable = 0 then refused s phRun rBadState id 0
          else if openAtEnd sc.ops false sc.ops.size then refused s phRun rBadState id sc.count
          else
            let r := runStream o.t o.gs block
            match r.err with
            | some e =>
              let s2 := putOne s i { o with usable := 0 }
              if r.plan.size = 0 then failedOut s2 e id
              else withPlan s2 id r.plan (failedReply e id) 0
            | none =>
              if r.plan.size = 0 then answer s (wordsReply 12 #[id, r.records, r.windows, 0])
              else withPlan s id r.plan (wordsReply 12 #[id, r.records, r.windows, 0]) 2

def doReadback (s : Sess) (p : Array Nat) (room : Nat) : Out :=
  let id := le p 0 8
  match findOne s id with
  | none => refused s phReadback rUnknownSession id 0
  | some i =>
    let o := s.live.getD i noOne
    let res := le p 8 4
    let aspect := le p 12 4
    let mip := le p 16 4
    let layer := le p 20 4
    let sub := subresourceBytes o.t res aspect mip layer
    match sub.2 with
    | some e => failedOut s e id
    | none =>
      let w := window (le p 24 8) (le p 32 8) sub.1 res
      match w.2 with
      | some e => failedOut s e id
      | none =>
        let from_ := w.1.1
        let to := w.1.2
        if to - from_ > 1048576 || room < 32 + (to - from_) then refused s phReadback rTooLarge id res
        else
          let header := wordsLoop #[14] #[id, res, from_, to - from_] 4 0
          if to = from_ then answer s header
          else withPlan s id (opOf 60 phReadback res #[res, aspect, mip, layer, from_, to]) header 1

def doReadbackFile (s : Sess) (p : Array Nat) : Out :=
  let id := le p 0 8
  let res := le p 8 4
  match findOne s id with
  | none => refused s phReadback rUnknownSession id 0
  | some i =>
    let o := s.live.getD i noOne
    let aspect := le p 12 4
    let mip := le p 16 4
    let layer := le p 20 4
    let sub := subresourceBytes o.t res aspect mip layer
    match sub.2 with
    | some e => failedOut s e id
    | none =>
      let path := appendArr #[] p 24 (p.size - 24)
      withPlan s id (opOf 61 phReadback res (appendArr #[res, aspect, mip, layer, path.size] path 0 path.size))
        (wordsReply 15 #[id, res, sub.1]) 0

def doClose (s : Sess) (p : Array Nat) : Out :=
  let id := le p 0 8
  match findOne s id with
  | none => refused s phClose rUnknownSession id 0
  | some _ => withPlan (removeOne s id) id (opOf 4 phClose 0 #[]) (wordsReply 17 #[id, 0]) 3

/-- Pending writes are flushed before every command but WRITE and WRITE_OWNED (`nyn_dv_flush_writes`). -/
def flushWrap (s : Sess) (kind id : Nat) (out : Out) : Out :=
  if !(flushesFirst kind) then out
  else
    match findOne s id with
    | none => out
    | some i =>
      if (s.live.getD i noOne).pending = 0 then out
      else
        let cleared :=
          match findOne out.sess id with
          | none => out.sess
          | some j => putOne out.sess j { (out.sess.live.getD j noOne) with pending := 0 }
        let flush := opOf 5 phRun 0 #[]
        if out.ops.size = 0 then
          { sess := cleared, reply := #[], ops := flush, tail := out.reply, mode := 0, sid := id }
        else { out with sess := cleared, ops := appendArr flush out.ops 0 out.ops.size, sid := id }

def inScope (kind : Nat) : Bool :=
  kind = 4 || kind = 5 || kind = 7 || kind = 27 || kind = 28 || kind = 36 || kind = 37 || kind = 38

/-- One command: the kind and its payload bytes, the files and host memory `devPrepare` asked for, and the
room left in the reply queue. -/
def devStep (s : Sess) (kind : Nat) (p : Array Nat) (files : Array (Array Nat)) (room : Nat) : Out :=
  if !(inScope kind) then answer s #[4294967295]
  else if gate kind p.size = 2 then refused s (shortPhase kind) rTruncated 0 0
  else if kind = 36 then doOpen s p
  else
    let id := le p 0 8
    flushWrap s kind id
      (if kind = 37 then doDefine s p files
       else if kind = 27 then doWriteOwned s p
       else if kind = 38 then doWriteTexture s p
       else if kind = 28 then doRunStream s p files
       else if kind = 4 then doReadback s p room
       else if kind = 5 then doReadbackFile s p
       else doClose s p)

/-- A plan that failed at op `opCode` with the machine's phase, reason, index and native code; `s` is the table
before the command.  Gives the failure reply and the table to keep (nyn's own consequences of the failure). -/
def devFinish (s : Sess) (kind : Nat) (p : Array Nat) (opCode phase reason index native : Nat) : Out :=
  let id := le p 0 8
  let e : Err := { phase := phase, reason := reason, index := index, native := native }
  if opCode = 5 then
    match findOne s id with
    | none => failedOut s e id
    | some i => failedOut (putOne s i { (s.live.getD i noOne) with pending := 0 }) e id
  else if kind = 36 then
    withPlan s s.next (opOf 4 phase 0 #[]) (failedReply e 0) 0
  else if kind = 37 then dropOut s id phase e
  else if kind = 28 then
    match findOne s id with
    | none => failedOut s e id
    | some i => failedOut (putOne s i { (s.live.getD i noOne) with usable := 0 }) e id
  else if kind = 27 then
    match findOne s id with
    | none => failedOut s e id
    | some i => failedOut (putOne s i { (s.live.getD i noOne) with pending := 0 }) e id
  else failedOut s e id

end NynPlugin.FxDev
