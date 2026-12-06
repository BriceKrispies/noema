import NynPlugin.FxGpuWire
/-!
# `NynPlugin.FxGpuRender`: the render family's pure validators (WG-6309, G1)

The pure part of nyn's render family (program family 5, `nyn_effects.c` 6721 to 7170), as Noema
definitions: the pipeline description and its binding entries, the push-constant ranges, the
descriptor type and stage mapping of a binding kind, the attribute word, and the FNV fingerprint of a
pipeline key.  A description is 43 little-endian `u64` words (`NYN_GPU_PIPELINE_WORDS`) given as
bytes; every function reads them as nyn's C does and answers as it does (0 or 1 become `Bool`).

Refusal is the only answer a bad description gets: nothing is repaired or truncated.
-/
namespace NynPlugin.FxGpu

/-- One push-constant range word: its offset, size and stage flags, against the stages allowed
(`nyn_render_range_ok`). -/
def rangeOk (range allowed : Nat) : Bool :=
  let offset := range % 65536
  let size := (range / 65536) % 65536
  let stages := range / two32
  if size = 0 || offset % 4 ≠ 0 || size % 4 ≠ 0 then false
  else if offset + size > 128 then false
  else if stages = 0 || !(subsetOf stages allowed) then false
  else true

/-- Whether two range words overlap (`nyn_render_ranges_overlap`). -/
def rangesOverlap (first second : Nat) : Bool :=
  let firstOffset := first % 65536
  let firstSize := (first / 65536) % 65536
  let secondOffset := second % 65536
  let secondSize := (second / 65536) % 65536
  firstOffset < secondOffset + secondSize && secondOffset < firstOffset + firstSize

/-- The stage bits (`NYN_GPU_STAGE_*`) a pipeline of this kind may name (`nyn_render_stages_allowed`). -/
def stagesAllowed (graphics : Bool) : Nat := if graphics then 3 else 4

/-- The word of binding entry `i` of a description: entries 0 to 7 are words 30 to 37, 8 to 11 are
words 39 to 42 (`NYN_GPU_PIPE_ENTRY_WORD`). -/
def entryWord (i : Nat) : Nat := if i < 8 then 30 + i else 39 + (i - 8)

/-- Whether binding entry `index` of the description `w` is judged and not a repeat of an earlier one,
for the entries below `index` (the inner loop of `nyn_render_bindings_ok`). -/
def entryClash (w : Array Nat) (entry : Nat) : Nat → Bool
  | 0 => false
  | n + 1 =>
    let earlier := wd w (entryWord n)
    ((earlier / 256) % 256 = (entry / 256) % 256 && earlier % 256 = entry % 256) || entryClash w entry n

/-- One binding entry at `index` against the count and the stages allowed. -/
def entryOk (w : Array Nat) (graphics : Bool) (count index : Nat) : Bool :=
  let entry := wd w (entryWord index)
  let set := (entry / 256) % 256
  let kind := (entry / 65536) % 256
  let stages := (entry / 16777216) % 256
  let writable := (entry / 4294967296) % 2
  if index ≥ count then entry = 0
  else if entry / 8589934592 ≠ 0 || set > 1 || kind > 8 || stages = 0
          || !(subsetOf stages (stagesAllowed graphics)) then false
  else if writable ≠ 0 && kind ≠ 0 && kind ≠ 4 then false
  else !(entryClash w entry index)

/-- Entries `index .. 11` all pass. -/
def entriesOk (w : Array Nat) (graphics : Bool) (count : Nat) : Nat → Nat → Bool
  | 0, _ => true
  | n + 1, index => entryOk w graphics count index && entriesOk w graphics count n (index + 1)

/-- The binding entries of a description (words 29 to 37 and 39 to 42): `nyn_render_bindings_ok`. -/
def bindingsOk (w : Array Nat) (graphics : Bool) : Bool :=
  let count := wd w 29
  if count > 12 then false else entriesOk w graphics count 12 0

/-- The word of vertex attribute `slot`: slots 0 to 7 are words 21 to 28, the ninth is word 38
(`nyn_render_attribute_word`). -/
def attributeWord (w : Array Nat) (slot : Nat) : Nat := if slot < 8 then wd w (21 + slot) else wd w 38

/-- Colour formats: slots below `colours` name a format of 32 bits, the rest are zero. -/
def coloursOk (w : Array Nat) (colours : Nat) : Nat → Nat → Bool
  | 0, _ => true
  | n + 1, slot =>
    let format := wd w (6 + slot)
    (if slot < colours then !(format = 0 || format ≥ two32) else format = 0)
    && coloursOk w colours n (slot + 1)

/-- Push-constant ranges: slots below `push` pass `rangeOk`, the rest are zero. -/
def pushOk (w : Array Nat) (push allowed : Nat) : Nat → Nat → Bool
  | 0, _ => true
  | n + 1, slot =>
    let range := wd w (17 + slot)
    (if slot < push then rangeOk range allowed else range = 0) && pushOk w push allowed n (slot + 1)

/-- The range at `slot` does not overlap any of the `fuel` ranges from `other` on. -/
def noOverlapFrom (w : Array Nat) (slot : Nat) : Nat → Nat → Bool
  | 0, _ => true
  | n + 1, other =>
    !(rangesOverlap (wd w (17 + slot)) (wd w (17 + other))) && noOverlapFrom w slot n (other + 1)

/-- No two of the first `push` ranges overlap. -/
def pairsOk (w : Array Nat) (push : Nat) : Nat → Nat → Bool
  | 0, _ => true
  | n + 1, slot =>
    noOverlapFrom w slot (push - (slot + 1)) (slot + 1) && pairsOk w push n (slot + 1)

/-- Attribute words: slots below `attributes` carry a format above the low 32 bits, the rest are zero. -/
def attributesOk (w : Array Nat) (attributes : Nat) : Nat → Nat → Bool
  | 0, _ => true
  | n + 1, slot =>
    let attr := attributeWord w slot
    (if slot < attributes then attr / two32 ≠ 0 else attr = 0)
    && attributesOk w attributes n (slot + 1)

/-- The checks of a description of a known kind (`nyn_render_description_ok` after the kind). -/
def descriptionBody (w : Array Nat) (graphics : Bool) : Bool :=
  let colours := wd w 5
  let push := wd w 4
  let attributes := wd w 16
  let depth := wd w 11
  let depthFormat := wd w 10
  let stride := wd w 15
  let allowed := if graphics then 17 else 32
  if wd w 2 = 0 then false
  else if graphics && wd w 3 = 0 then false
  else if !graphics && wd w 3 ≠ 0 then false
  else if push > 4 || colours > 4 || attributes > 9 then false
  else if depthFormat ≥ two32 || stride ≥ two32 then false
  else if !graphics
          && (colours ≠ 0 || depthFormat ≠ 0 || depth ≠ 0 || attributes ≠ 0 || stride ≠ 0
              || wd w 12 ≠ 0 || wd w 13 ≠ 0 || wd w 14 ≠ 0) then false
  else if graphics
          && ((colours = 0 && depthFormat = 0) || wd w 12 > 10 || wd w 13 > 3 || wd w 14 > 1
              || (depthFormat = 0 && depth ≠ 0) || andNot 64 depth 65283 ≠ 0
              || (depth / 256) % 256 > 7 || (attributes = 0 && stride ≠ 0) || (attributes ≠ 0 && stride = 0)) then false
  else
    coloursOk w colours 4 0 && pushOk w push allowed 4 0 && pairsOk w push push 0
    && attributesOk w attributes 9 0 && bindingsOk w graphics

/-- Whether a description's words obey the table in `nyn_effects.h` (`nyn_render_description_ok`). -/
def descriptionOk (w : Array Nat) : Bool :=
  if wd w 1 = 1 then descriptionBody w true
  else if wd w 1 = 0 then descriptionBody w false
  else false

/-- The `VkDescriptorType` a binding kind takes (`nyn_render_descriptor_type`; kinds 0 to 8). -/
def descriptorType (kind : Nat) : Nat := #[7, 6, 1, 1, 3, 1, 1, 1, 1].getD kind 0

/-- The `VkShaderStageFlags` of a binding entry's wire stage bits (`nyn_render_vk_stages`). -/
def vkStages (stages : Nat) : Nat := bitOf stages 0 * 1 + bitOf stages 1 * 16 + bitOf stages 2 * 32

/-- `a ^ b` over `fuel` bits. -/
def bxor : Nat → Nat → Nat → Nat
  | 0, _, _ => 0
  | f + 1, a, b =>
    if a = 0 && b = 0 then 0
    else (if a % 2 ≠ b % 2 then 1 else 0) + 2 * bxor f (a / 2) (b / 2)

/-- FNV-1a over bytes, folded into `hash` (`nyn_render_hash`): the 64-bit prime and wrapping product. -/
def fnvFold (hash : Nat) : List Nat → Nat
  | [] => hash
  | b :: bs => fnvFold ((bxor 64 hash b * 1099511628211) % two64) bs

def fnvOffset : Nat := 3421674724 * 4294967296 + 2216829733

/-- The little-endian bytes of a word. -/
def wordBytes (v : Nat) : List Nat := (List.range 8).map (fun i => (v / pow2 (8 * i)) % 256)

/-- The bytes of the first `n` words of a payload, as `nyn_gpu_put_word` writes them. -/
def keyBytes (w : Array Nat) : Nat → List Nat
  | 0 => []
  | n + 1 => keyBytes w n ++ wordBytes (wd w n)

/-- The fingerprint of a pipeline key of 43 words (`nyn_render_key_fingerprint`). -/
def keyFingerprint (w : Array Nat) : Nat := fnvFold fnvOffset (keyBytes w 43)

end NynPlugin.FxGpu
