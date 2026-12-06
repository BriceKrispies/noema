import NynPlugin.FxGpuWire
/-!
# `NynPlugin.FxGpuGraph`: the render graph's parser (WG-6309, G1)

The pure parser of nyn's render graph (`nyn_effect_graph.h`, `nyn_graph_parse` and what it calls,
lines 440 to 1066), as Noema definitions.  A graph payload is a header, resource records
(declarations and releases), upload records and pass records, all `u64` words (`nyn_effects.h`,
"Render graph").  The parser accepts or refuses the whole payload: a refusal names the first check
that failed, by the same identifier nyn's `NYN_GRAPH_NO` records (`""` means accepted), and the
decoded graph is the one nyn's parser fills.

nyn's parser reads two facts of the device the graph names: the largest storage range and the largest
image side (`Dev`).  A device that is not open has none to judge by, and the parse does not bound the
record against it (nyn's own comment).  Everything else is a function of the payload bytes.

A by-reference upload (`NYN_GRAPH_UPLOAD_REF`) names bytes in the program's own memory by address;
only the address is part of the payload.  The parser here checks a by-reference pipeline blob against
`refBlob`, the bytes the caller read from that address.
-/
namespace NynPlugin.FxGpu

/-- The device facts the parser reads (`nyn_gpu_table[i].storage_range` and `.image_dimension`), or none. -/
structure Dev where
  open_ : Bool
  range : Nat
  dim : Nat

/-- The word `i` of the record p byte offset `p`. -/
def pw (b : Array Nat) (p : Nat) (i : Nat) : Nat := word b (p + 8 * i)

/-- The first failing check's identifier, or `""`. -/
def pick : List (Bool × String) → String
  | [] => ""
  | (c, w) :: rest => if c then w else pick rest

def firstOf (a b : String) : String := if a = "" then b else a

/-- Whether `n` bytes from `off` are all zero. -/
def zeroBytes (b : Array Nat) (off : Nat) : Nat → Bool
  | 0 => true
  | n + 1 => b.getD off 0 = 0 && zeroBytes b (off + 1) n

def eqList : List Nat → List Nat → Bool
  | [], ys => ys.isEmpty
  | x :: xs, ys =>
    match ys with
    | [] => false
    | y :: ys2 => x = y && eqList xs ys2

def memList (x : Nat) : List Nat → Bool
  | [] => false
  | y :: ys => x = y || memList x ys

def pad8 (n : Nat) : Nat := (n + 7) / 8 * 8

/-- Handle word of binding `i` of a dispatch or draw record (`NYN_GRAPH_HANDLE_WORD`). -/
def handleWord (i : Nat) : Nat := if i < 8 then 6 + i else 58 + (i - 8)
/-- Access word of binding `i` (`NYN_GRAPH_ACCESS_WORD`). -/
def accessWord (i : Nat) : Nat := if i < 8 then 14 + i else 62 + (i - 8)

/-- The push-constant fields: the count, a multiple of four no larger than the block, and zero bytes
beyond it (`nyn_graph_parse_push`). -/
def pushWhy (b : Array Nat) (p : Nat) : String :=
  let count := pw b p 23
  if count > 128 || count % 4 ≠ 0 then "push_count"
  else if !(zeroBytes b (p + 192 + count) (128 - count)) then "push_tail"
  else ""

/-- The bindings of a dispatch or a draw record, one word p a time (`nyn_graph_parse_bindings`). -/
def bindingsLoop (b : Array Nat) (p : Nat) (draw : Bool) (count : Nat) : Nat → Nat → String
  | 0, _ => ""
  | n + 1, w =>
    let h := pw b p (handleWord w)
    let a := pw b p (accessWord w)
    let nothing := draw && h = 0 && a = 0
    if w < count && !nothing && (h = 0 || a < 1 || a > 3) then "binding_handle_access"
    else if w ≥ count && (h ≠ 0 || a ≠ 0) then "binding_unused_nonzero"
    else bindingsLoop b p draw count n (w + 1)

/-- The binding count as nyn stores it: the low 32 bits of the word. -/
def bindingCount (b : Array Nat) (p : Nat) : Nat := pw b p 5 % two32

def bindingsWhy (b : Array Nat) (p : Nat) (draw : Bool) : String :=
  let count := bindingCount b p
  if count > 12 then "binding_count" else bindingsLoop b p draw count 12 0

/-- A draw record, as `nyn_graph_parse_draw` leaves it in the pass. -/
structure Draw where
  pipeline : Nat
  colour : Nat
  colourTarget : Nat
  resolve : Nat
  depthTarget : Nat
  vertex : Nat
  index : Nat
  indexCount : Nat
  instanceCount : Nat
  firstIndex : Nat
  firstInstance : Nat
  pulled : Bool
  indirect : Bool
  indirectBuffer : Nat
  indirectOffset : Nat
  bindingCount : Nat
  loadOps : Nat
  handles : List Nat
  access : List Nat
  pushBytes : Nat
  push : List Nat
  view : List Nat
  scissor : List Nat

/-- The draw fields of the record p `p` (`nyn_graph_parse_draw`, the assignments). -/
def decodeDraw (b : Array Nat) (p : Nat) : Draw :=
  let form := pw b p 2
  let indirect : Bool := decide (form = 2)
  { pipeline := pw b p 1
    colour := pw b p 42
    colourTarget := pw b p 40
    resolve := pw b p 57
    depthTarget := pw b p 41
    vertex := pw b p 43
    index := pw b p 44
    indexCount := pw b p 45
    instanceCount := if indirect then 0 else pw b p 46
    firstIndex := if indirect then 0 else pw b p 47
    firstInstance := pw b p 3
    pulled := decide (form = 1)
    indirect := indirect
    indirectBuffer := if indirect then pw b p 46 else 0
    indirectOffset := if indirect then pw b p 47 else 0
    bindingCount := bindingCount b p
    loadOps := pw b p 48 % two32
    handles := (List.range 12).map (fun w => pw b p (handleWord w))
    access := (List.range 12).map (fun w => pw b p (accessWord w))
    pushBytes := pw b p 23 % two32
    push := slice b (p + 192) 128
    view := (List.range 4).map (fun w => pw b p (49 + w))
    scissor := (List.range 4).map (fun w => pw b p (53 + w)) }

/-- The indirect form's words (`nyn_graph_parse_indirect`). -/
def indirectWhy (b : Array Nat) (p : Nat) : String :=
  let buffer := pw b p 46
  let offset := pw b p 47
  pick [(pw b p 44 = 0, "indirect_index"), (buffer = 0, "indirect_buffer"),
        (pw b p 3 ≠ 0, "indirect_first_instance"),
        (offset > 4294967295 || offset % 4 ≠ 0, "indirect_offset"),
        (pw b p 45 > 4294967295, "indirect_count")]

/-- Whether any of the four viewport or scissor words exceeds 32 bits. -/
def viewBad (b : Array Nat) (p : Nat) : Nat → Bool
  | 0 => false
  | n + 1 => pw b p (49 + n) > 4294967295 || pw b p (53 + n) > 4294967295 || viewBad b p n

/-- The fields a draw record carries for its group's draw (`nyn_graph_parse_draw`). -/
def drawWhy (b : Array Nat) (p : Nat) : String :=
  let d := decodeDraw b p
  let form := pw b p 2
  let early := firstOf (bindingsWhy b p true)
    (if pw b p 48 > 3 then "draw_load_ops" else "")
  if early ≠ "" then early
  else
    let formWhy := if form = 2 then indirectWhy b p else if form ≠ 0 && form ≠ 1 then "draw_form" else ""
    if formWhy ≠ "" then formWhy
    else if d.pipeline = 0 || d.colour / two32 ≠ 0 || (d.colourTarget = 0 && d.depthTarget = 0)
        || d.vertex = 0 || (!d.pulled && d.index = 0) || (d.pulled && d.index ≠ 0)
        || (!d.indirect && d.indexCount = 0) || d.indexCount > 4294967295
        || (!d.indirect && d.instanceCount = 0) || d.instanceCount > 4294967295
        || d.firstIndex > 4294967295 || d.firstInstance > 4294967295 then "draw_fields"
    else firstOf (pushWhy b p) (if viewBad b p 4 then "draw_view_scissor" else "")

/-- Whether a draw of a group shares the group's head in every word the group must share
(`nyn_graph_same_group`). -/
def sameGroup (h p : Draw) : Bool :=
  h.colourTarget = p.colourTarget && h.depthTarget = p.depthTarget && h.colour = p.colour
  && h.loadOps = p.loadOps && h.vertex = p.vertex && h.index = p.index && h.pulled = p.pulled
  && h.indirect = p.indirect && h.indirectBuffer = p.indirectBuffer
  && h.bindingCount = p.bindingCount && eqList h.handles p.handles && eqList h.access p.access
  && h.pushBytes = p.pushBytes && eqList h.push p.push

/-- One DRAW_EXTRA record against its group's head (`nyn_graph_parse_extra`). -/
def extraWhy (b : Array Nat) (p : Nat) (head : Draw) : String :=
  if pw b p 0 ≠ 3 || pw b p 4 ≠ 0 || pw b p 22 ≠ 0 then "extra_header"
  else if pw b p 57 ≠ 0 then "extra_resolve"
  else firstOf (drawWhy b p) (if sameGroup head (decodeDraw b p) then "" else "extra_group")

/-- One pass record's kind-specific checks (`nyn_graph_parse_pass`, before `after`). -/
def passKindWhy (b : Array Nat) (p : Nat) : String :=
  let kind := pw b p 0
  if kind = 2 then
    if !(zeroWords b p 3 22) || !(zeroWords b p 23 66) then "clear_reserved_words"
    else if pw b p 1 = 0 || pw b p 2 / two32 ≠ 0 then "clear_fields"
    else ""
  else if kind = 4 then
    if !(zeroWords b p 4 22) || !(zeroWords b p 23 66) then "copy_reserved_words"
    else if pw b p 1 = 0 || pw b p 2 = 0 || pw b p 1 = pw b p 2 then "copy_fields"
    else ""
  else if kind = 0 then
    if !(zeroWords b p 40 58) then "dispatch_reserved_words"
    else if pw b p 1 = 0 then "dispatch_pipeline"
    else if pw b p 2 > 65535 || pw b p 3 > 65535 || pw b p 4 > 65535 then "dispatch_groups"
    else
      let bw := bindingsWhy b p false
      if bw ≠ "" then bw
      else if bindingCount b p > 8 then "dispatch_bindings"
      else pushWhy b p
  else if kind = 1 then
    if pw b p 4 > 7 then "draw_extra_count" else drawWhy b p
  else "pass_kind"

/-- One pass record, in full (`nyn_graph_parse_pass`): the record p `p` is pass number `index`. -/
def passWhy (b : Array Nat) (p index : Nat) : String :=
  let w := passKindWhy b p
  if w ≠ "" then w
  else if pw b p 22 ≥ pow2 index then "pass_after"
  else ""

/-- The handles a binding list reads, and writes, in order (`nyn_graph_derive_bindings`). -/
def bindReads : List Nat → List Nat → List Nat
  | [], _ => []
  | h :: hs, acc =>
    match acc with
    | [] => []
    | a :: as_ => (if a % 2 = 1 then [h] else []) ++ bindReads hs as_

def bindWrites : List Nat → List Nat → List Nat
  | [], _ => []
  | h :: hs, acc =>
    match acc with
    | [] => []
    | a :: as_ => (if (a / 2) % 2 = 1 then [h] else []) ++ bindWrites hs as_

def headOr0 : List Nat → Nat
  | [] => 0
  | x :: _ => x

def nonZero (x : Nat) : List Nat := if x ≠ 0 then [x] else []

/-- The handles pass `p` reads, derived from its record (`nyn_graph_derive`). -/
def passReads (b : Array Nat) (p : Nat) : List Nat :=
  let kind := pw b p 0
  if kind = 2 then []
  else if kind = 4 then [pw b p 1]
  else
    let n := if bindingCount b p > 12 then 12 else bindingCount b p
    let hs := (List.range n).map (fun w => pw b p (handleWord w))
    let ac := (List.range n).map (fun w => pw b p (accessWord w))
    if kind = 1 then
      let d := decodeDraw b p
      ([d.vertex] ++ (if d.pulled then [] else [d.index]) ++ (if d.indirect then [d.indirectBuffer] else []))
        ++ bindReads hs ac
    else bindReads hs ac

/-- The handles pass `p` writes. -/
def passWrites (b : Array Nat) (p : Nat) : List Nat :=
  let kind := pw b p 0
  if kind = 2 then [pw b p 1]
  else if kind = 4 then [pw b p 2]
  else
    let n := if bindingCount b p > 12 then 12 else bindingCount b p
    let hs := (List.range n).map (fun w => pw b p (handleWord w))
    let ac := (List.range n).map (fun w => pw b p (accessWord w))
    if kind = 1 then
      let d := decodeDraw b p
      nonZero d.resolve ++ nonZero d.colourTarget ++ nonZero d.depthTarget ++ bindWrites hs ac
    else bindWrites hs ac

/-! ## Header and resources -/

/-- A declared resource (`nyn_graph_resource`). -/
structure Res where
  handle : Nat
  kind : Nat
  resident : Bool
  w0 : Nat
  w1 : Nat
  w2 : Nat
  w3 : Nat

def headerWhy (b : Array Nat) (len : Nat) : String :=
  let records := word b 32 % two32
  if len < 64 then "header_short"
  else if word b 8 ≠ 1 && word b 8 ≠ 4 then "header_samples"
  else if word b 16 > 2 then "header_copy_out"
  else if records > 48 then "header_records"
  else if word b 24 % two32 > 48 then "header_uploads"
  else if word b 40 % two32 = 0 || word b 40 % two32 > 16 then "header_passes"
  else if (word b 48 = 0 && word b 56 ≠ 0) || (word b 48 ≠ 0 && word b 56 = 0) then "header_present"
  else if len < 8 * (8 + 6 * records) then "header_length"
  else ""

/-- Byte offset of resource record `i`. -/
def recAt (i : Nat) : Nat := 8 * (8 + 6 * i)

/-- Whether an earlier record (below `index`) has the handle. -/
def recRepeat (b : Array Nat) (handle : Nat) : Nat → Bool
  | 0 => false
  | n + 1 => word b (recAt n) = handle || recRepeat b handle n

def recordKind (b : Array Nat) (i : Nat) : Nat := word b (recAt i + 8) % 256
def recordFlags (b : Array Nat) (i : Nat) : Nat := word b (recAt i + 8) / 256 * 256

/-- One resource record's checks (`nyn_graph_parse_header`'s loop body). -/
def recordWhy (b : Array Nat) (i : Nat) : String :=
  let p := recAt i
  let handle := word b p
  let kind := recordKind b i
  let flags := recordFlags b i
  if handle = 0 then "resource_handle_zero"
  else if recRepeat b handle i then "resource_handle_repeat"
  else if kind = 3 then
    if flags ≠ 0 || !(zeroWords b p 2 6) then "release_fields" else ""
  else if kind > 2 || (flags ≠ 0 && flags ≠ 256) then "resource_kind_flags"
  else if kind = 2 && !(zeroWords b p 2 6) then "pipeline_decl_words"
  else if kind = 0 && !(zeroWords b p 4 6) then "buffer_decl_words"
  else ""

def recordsWhy (b : Array Nat) : Nat → Nat → String
  | 0, _ => ""
  | n + 1, i =>
    let w := recordWhy b i
    if w ≠ "" then w else recordsWhy b n (i + 1)

def resOf (b : Array Nat) (i : Nat) : Res :=
  let p := recAt i
  { handle := word b p, kind := recordKind b i, resident := recordFlags b i ≠ 0,
    w0 := word b (p + 16), w1 := word b (p + 24), w2 := word b (p + 32), w3 := word b (p + 40) }

/-- The declarations among the first `n` records, in order. -/
def resources (b : Array Nat) : Nat → List Res
  | 0 => []
  | n + 1 => resources b n ++ (if recordKind b n ≠ 3 then [resOf b n] else [])

/-- The release handles among the first `n` records, in order. -/
def releases (b : Array Nat) : Nat → List Nat
  | 0 => []
  | n + 1 => releases b n ++ (if recordKind b n = 3 then [word b (recAt n)] else [])

def findRes : List Res → Nat → Option Res
  | [], _ => none
  | r :: rs, h => if r.handle = h then some r else findRes rs h

/-! ## Image uploads -/

/-- The bytes one texel of a colour `VkFormat` takes, or zero (`nyn_gres_texel_bytes`). -/
def texelBytes (vk : Nat) : Nat :=
  if vk = 37 || vk = 43 || vk = 100 then 4 else if vk = 97 then 8 else if vk = 16 then 2
  else if vk = 9 then 1 else 0

/-- The `VkFormat` of a wire format code (`nyn_gres_format`), or zero. -/
def vkFormatOf (code : Nat) : Nat :=
  if code = 1 then 37 else if code = 2 then 43 else if code = 3 then 126 else if code = 4 then 107
  else if code = 5 then 100 else if code = 6 then 97 else if code = 7 then 16 else if code = 8 then 9
  else 0

/-- The usage of an image mask's low word, or zero when empty or unknown (`nyn_gres_image_usage`). -/
def imageUsage (mask : Nat) : Nat := if mask = 0 || mask / 64 ≠ 0 then 0 else mask

/-- How many mip levels an image of the larger side `largest` may have: `most`. -/
def mostLevels (largest : Nat) : Nat → Nat → Nat
  | 0, most => most
  | n + 1, most => if most < 16 && pow2 most ≤ largest then mostLevels largest n (most + 1) else most

/-- The mask of an image record, parsed: its usage, levels, layers and samples, or none
(`nyn_gres_image_shape`). -/
def imageShape (mask width height : Nat) : Option (Nat × Nat × Nat × Nat) :=
  let largest := (if width > height then width else height) % two32
  let most := mostLevels largest 16 1
  let usage := imageUsage (mask % two32)
  let levels := (mask / two32) % 256 + 1
  let layers := (mask / 1099511627776) % 256 + 1
  let samples := (mask / 281474976710656) % 256 + 1
  let plain : Bool := decide (samples = 1)
  let four := samples = 4 && levels = 1 && layers = 1 && andNot 64 usage 52 = 0
    && band 64 usage 48 ≠ 0
  if mask / 72057594037927936 ≠ 0 then none
  else if usage ≠ 0 && levels ≤ most && layers ≤ 256 && (plain || four) then
    some (usage, levels, layers, samples)
  else none

/-- The bytes of an image's texels, every level of every layer (`nyn_gres_texel_total`), in 64-bit
arithmetic. -/
def texelLevels (texel width height : Nat) : Nat → Nat → Nat
  | 0, _ => 0
  | n + 1, level =>
    let lw := if width / pow2 level = 0 then 1 else width / pow2 level
    let lh := if height / pow2 level = 0 then 1 else height / pow2 level
    (lw * lh % two64 * texel % two64 + texelLevels texel width height n (level + 1)) % two64

def texelTotal (vk width height levels layers : Nat) : Nat :=
  if texelBytes vk = 0 then 0 else texelLevels (texelBytes vk) width height levels 0 * layers % two64

/-- Whether an image declaration takes an upload of `bytes` texels (`nyn_graph_image_texels_ok`). -/
def imageTexelsWhy (r : Res) (bytes dim : Nat) : String :=
  match imageShape r.w3 r.w1 r.w2 with
  | none => "image_shape"
  | some (usage, levels, layers, _) =>
    if r.w1 = 0 || r.w2 = 0 || r.w1 > dim || r.w2 > dim || band 64 usage 2 = 0 then "image_shape"
    else if texelTotal (vkFormatOf r.w0) r.w1 r.w2 levels layers ≠ bytes then "image_texel_bytes"
    else ""

/-- Whether a pipeline's bytes are a pipeline blob (`nyn_graph_blob_ok`): the blob's words are read
from `blob` p `off`. -/
def blobWhy (blob : Array Nat) (off bytes : Nat) : String :=
  let vertex := word blob off
  let fragment := word blob (off + 8)
  let kind := word blob (off + 24)
  if bytes < 360 then "blob_short"
  else if vertex = 0 || vertex % 4 ≠ 0 then "blob_vertex_len"
  else if kind = 1 && (fragment = 0 || fragment % 4 ≠ 0) then "blob_fragment_len"
  else if kind = 0 && fragment ≠ 0 then "blob_compute_fragment"
  else if kind ≠ 0 && kind ≠ 1 then "blob_kind"
  else if !(zeroWords blob off 2 3) || !(zeroWords blob off 4 6) then "blob_reserved"
  else if bytes ≠ 360 + pad8 vertex + pad8 fragment then "blob_bytes"
  else ""

/-! ## Uploads -/

/-- One upload record (`nyn_graph_upload`): `data` is the payload offset of its bytes, or the
address a by-reference record names. -/
structure Upl where
  handle : Nat
  kind : Nat
  bytes : Nat
  data : Nat
  isRef : Bool
  write : Bool

structure UpR where
  why : String
  offset : Nat
  ups : List Upl

def uploadFail (w : String) : UpR := { why := w, offset := 0, ups := [] }

def uplHas (ups : List Upl) (h : Nat) : Bool := memList h (ups.map (·.handle))

/-- The upload records, one p a time (`nyn_graph_parse_uploads`). -/
def uploadsLoop (b refBlob : Array Nat) (len : Nat) (dev : Dev) (res : List Res) (rels : List Nat) :
    Nat → Nat → List Upl → UpR
  | 0, offset, acc => { why := "", offset := offset, ups := acc }
  | n + 1, offset, acc =>
    let p := offset
    let handle := word b p
    let flags := word b (p + 8)
    let r := findRes res handle
    let declared := r.isSome
    let kind := match r with | some x => x.kind | none => 0
    let bytes := word b (p + 16)
    let isRef : Bool := decide (flags = 1)
    let cap := if isRef && kind ≠ 2 then (if dev.open_ then dev.range else two64 - 1) else 1048576
    let padded := if isRef then 0 else pad8 bytes
    let imgWhy := match r with
      | some x => if kind = 1 then imageTexelsWhy x bytes (if dev.open_ then dev.dim else two32 - 1) else ""
      | none => ""
    let data := if isRef then word b (p + 24) else p + 24
    let blobW := if kind = 2 then (if isRef then blobWhy refBlob 0 bytes else blobWhy b data bytes) else ""
    let w := pick
      [(len - p < 24, "upload_short"),
       (flags ≠ 0 && flags ≠ 1, "upload_flags"),
       (isRef && len - p < 32, "upload_ref_short"),
       (handle = 0 || (!declared && memList handle rels), "upload_undeclared"),
       (bytes = 0 || bytes > cap, "upload_cap"),
       (imgWhy ≠ "", imgWhy),
       (uplHas acc handle, "upload_repeat"),
       (isRef && data = 0, "upload_ref_null"),
       (!isRef && len - p - 24 < padded, "upload_payload_short"),
       (blobW ≠ "", blobW)]
    if w ≠ "" then uploadFail w
    else
      uploadsLoop b refBlob len dev res rels n (offset + 8 * (if isRef then 4 else 3) + padded)
        (acc ++ [{ handle := handle, kind := kind, bytes := bytes, data := data, isRef := isRef,
                   write := !declared }])

/-- Every declared pipeline carries its blob. -/
def pipelinesHaveBlobs (res : List Res) (ups : List Upl) : Bool :=
  match res with
  | [] => true
  | r :: rs => (r.kind ≠ 2 || uplHas ups r.handle) && pipelinesHaveBlobs rs ups

def uploadsWhy (b refBlob : Array Nat) (len : Nat) (dev : Dev) (res : List Res) (rels : List Nat)
    (count : Nat) (offset : Nat) : UpR :=
  let r := uploadsLoop b refBlob len dev res rels count offset []
  if r.why ≠ "" then r
  else if !(pipelinesHaveBlobs res r.ups) then uploadFail "pipeline_no_blob"
  else r

/-! ## The whole payload -/

/-- The DRAW_EXTRA records of a group, one p a time: `fuel` records left, `k` the next one. -/
def extrasWhy (b : Array Nat) (p : Nat) (head : Draw) : Nat → Nat → String
  | 0, _ => ""
  | n + 1, k => firstOf (extraWhy b (p + 528 * (k + 1)) head) (extrasWhy b p head n (k + 1))

/-- The pass records from `offset`: `index` is the next pass, `fuel` the passes left; the answer is the
identifier of the first refusal, or `""`, and the offset after the last pass. -/
def passesLoop (b : Array Nat) (len samples : Nat) : Nat → Nat → Nat → String × Nat
  | 0, _, offset => ("", offset)
  | n + 1, index, offset =>
    let p := offset
    let isDraw : Bool := decide (pw b p 0 = 1)
    let extra := if len - p ≥ 528 && isDraw then pw b p 4 else 0
    let loadOps := if isDraw then pw b p 48 % two32 else 0
    let w := firstOf
      (pick [(len - p < 528, "pass_short"), (isDraw && extra > 7, "pass_extra_count"),
             (len - p < 528 * (1 + extra), "pass_group_short")])
      (firstOf (passWhy b p index)
        (firstOf (if extra = 0 || extra > 7 then "" else extrasWhy b p (decodeDraw b p) extra 0)
          (if samples = 4 && loadOps ≠ 0 then "msaa_load" else "")))
    if w ≠ "" then (w, offset)
    else passesLoop b len samples n (index + 1) (offset + 528 * (1 + extra))

/-! ## The parsed graph, as text

The decoded graph is compared with nyn's as text: `graphDump` prints every field of the parsed graph
that the parser fills, in one line, in the order and the form that `plugins/nyn/harness/gpu_ref.c`
prints from nyn's `nyn_graph_parsed`.  Fields are joined by `:`, list elements by `,` (`-` for an
empty list), top-level groups by a space. -/

def joinWith (sep : String) : List String → String
  | [] => ""
  | x :: xs => if xs.isEmpty then x else String.append (String.append x sep) (joinWith sep xs)

def lst (xs : List Nat) : String := if xs.isEmpty then "-" else joinWith "," (xs.map (fun x => Nat.repr x))

def nat (n : Nat) : String := Nat.repr n
def flag (b : Bool) : String := if b then "1" else "0"

def hexDigit (n : Nat) : String := if n < 10 then Nat.repr n else (#["a", "b", "c", "d", "e", "f"].getD (n - 10) "?")
def hexByte (n : Nat) : String := String.append (hexDigit (n / 16)) (hexDigit (n % 16))
def hexOf (xs : List Nat) : String := String.join (xs.map hexByte)

def extraText (d : Draw) : String :=
  joinWith "/" [nat d.pipeline, nat d.indexCount, nat d.instanceCount, nat d.firstIndex,
    nat d.firstInstance, nat d.indirectOffset, lst d.view, lst d.scissor]

def extrasText (b : Array Nat) (p : Nat) : Nat → Nat → List String
  | 0, _ => []
  | n + 1, k => extraText (decodeDraw b (p + 528 * (k + 1))) :: extrasText b p n (k + 1)

/-- One pass, by its kind. -/
def passText (b : Array Nat) (p : Nat) : String :=
  let kind := pw b p 0
  let after := nat (pw b p 22)
  let tail := [after, lst (passReads b p), lst (passWrites b p)]
  if kind = 2 then joinWith ":" (["C", nat (pw b p 1), nat (pw b p 2)] ++ tail)
  else if kind = 4 then joinWith ":" (["Y", nat (pw b p 1), nat (pw b p 2), nat (pw b p 3)] ++ tail)
  else if kind = 0 then
    let d := decodeDraw b p
    joinWith ":" (["D", nat (pw b p 1), nat (pw b p 2), nat (pw b p 3), nat (pw b p 4),
      nat d.bindingCount, lst d.handles, lst d.access, nat d.pushBytes, hexOf d.push] ++ tail)
  else
    let d := decodeDraw b p
    joinWith ":" (["W", nat d.pipeline, nat d.colour, nat d.colourTarget, nat d.resolve,
      nat d.depthTarget, nat d.vertex, nat d.index, nat d.indexCount, nat d.instanceCount,
      nat d.firstIndex, nat d.firstInstance, flag d.pulled, flag d.indirect, nat d.indirectBuffer,
      nat d.indirectOffset, nat d.bindingCount, lst d.handles, lst d.access, nat d.loadOps,
      nat d.pushBytes, hexOf d.push, lst d.view, lst d.scissor, nat (pw b p 4 % two32),
      joinWith "|" (extrasText b p (pw b p 4 % two32) 0)] ++ tail)

def resText (r : Res) : String :=
  joinWith ":" [nat r.handle, nat r.kind, flag r.resident, nat r.w0, nat r.w1, nat r.w2, nat r.w3]

def uplText (u : Upl) : String :=
  joinWith ":" [nat u.handle, nat u.kind, nat u.bytes, flag u.write, (if u.isRef then "ref" else "in"), nat u.data]

/-- The pass records' texts, the next `fuel` passes from `offset`. -/
def passTexts (b : Array Nat) : Nat → Nat → List String
  | 0, _ => []
  | n + 1, offset =>
    let extra := if pw b offset 0 = 1 then pw b offset 4 else 0
    passText b offset :: passTexts b n (offset + 528 * (1 + extra))

/-- The offset of the last pass record among `fuel` passes from `offset`. -/
def lastPassAt (b : Array Nat) : Nat → Nat → Nat
  | 0, offset => offset
  | n + 1, offset =>
    let extra := if pw b offset 0 = 1 then pw b offset 4 else 0
    if n = 0 then offset else lastPassAt b n (offset + 528 * (1 + extra))

/-- The parse of a payload (`nyn_graph_parse`) as text: `no <why>` for a refusal, else the decoded graph.
`refBlob` holds the bytes of a by-reference pipeline blob. -/
def graphDumpOk (b refBlob : Array Nat) (len : Nat) (dev : Dev) : String :=
  let records := word b 32 % two32
  let uploadCount := word b 24 % two32
  let passCount := word b 40 % two32
  let res := resources b records
  let rels := releases b records
  let hw := firstOf (headerWhy b len) (recordsWhy b records 0)
  let up := uploadsWhy b refBlob len dev res rels uploadCount (recAt records)
  let ps := passesLoop b len (word b 8) passCount 0 up.offset
  let lastAt := lastPassAt b passCount up.offset
  let copyOut := word b 16
  let lastWrites := passWrites b lastAt
  let w := pick [(hw ≠ "", hw), (len < recAt records, "resources_short"), (up.why ≠ "", up.why),
                 (ps.1 ≠ "", ps.1), (ps.2 ≠ len, "payload_trailing"),
                 (copyOut ≠ 0 && lastWrites.isEmpty, "copy_out_no_write")]
  if w ≠ "" then String.append "no " w
  else
    joinWith " " (
      [joinWith ":" ["H", nat (word b 0), nat (word b 8), nat copyOut, nat uploadCount, nat records,
         nat passCount, nat (word b 48), nat (word b 56)],
       String.append "R " (if res.isEmpty then "-" else joinWith "," (res.map resText)),
       String.append "L " (lst rels),
       String.append "U " (if up.ups.isEmpty then "-" else joinWith "," (up.ups.map uplText))]
      ++ (passTexts b passCount up.offset)
      ++ [String.append "T " (nat (if copyOut ≠ 0 then headOr0 lastWrites else 0))])

/-- The dump of a graph, or `no <why>`.  The header is judged first, alone: every count the rest
reads is bounded by then (the evaluation is strict, so a count of 2 ^ 32 - 1 would otherwise be
walked). -/
def graphDump (b refBlob : Array Nat) (len : Nat) (dev : Dev) : String :=
  let h := headerWhy b len
  if h ≠ "" then String.append "no " h else graphDumpOk b refBlob len dev

end NynPlugin.FxGpu
