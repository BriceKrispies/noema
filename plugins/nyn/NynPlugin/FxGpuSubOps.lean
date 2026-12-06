import NynPlugin.FxGpuWire
/-!
# `NynPlugin.FxGpuSubOps`: the vocabulary of the graphics-submission handlers (WG-6398)

nyn's graphics-submission handlers (`executors/effect/nyn_effects.c` 1032 to 4714, `nyn_effect_depth.h`,
`nyn_effect_blit.h`) decide everything in C and call Vulkan in between.  Here every decision is a Noema
definition and the Vulkan calls are *requests*: a handler is a replayable step function.  The C driver
(`plugins/nyn/runtime/noema_fx_submit.c`) calls it with the request, the handle table words the request
names, and the log of what the previous requests answered; it answers the next action, and the driver
performs that action through `codegen/runtime/noema_fx_vk.c` and appends the answer to the log.  The
driver makes no decision: it marshals bytes.

## The input (`a`, an array of bytes)

* bytes 0 to 95: the 96-byte `nyn_effect_request` (payload word `i` at `32 + 8 i`);
* bytes 96 to 159: eight words, the handle table's value for each of the eight payload words
  (`nyn_effect_handle_of`, zero outside the table);
* bytes 160 on: the log, records `len(4) bytes`, one per action performed so far.

## The actions (first byte; the answer is one action)

| tag | action | record appended to the log |
|---|---|---|
| 0 | done: failure, known, words, status, handle puts | none (the call ends) |
| 1 | probe the loader module | `[1]` present or `[0]` |
| 2 | probe commands `n slots(2)...` | `[1]` when every command resolves |
| 3 | probe an instance-resolved command `instance(8) which(1)` | `[1]` or `[0]` |
| 4 | call a command (see `Call`) | `status(4) outs... returned blobs...` |
| 5 | reset the message counters `4 x (severity mask(4), type mask(4))` | `[1]` |
| 6 | read the message counters | `4 x u64`: counters in the order of the masks |
| 7 | copy `dst(8) src(8) n(8)` bytes | `[1]` |

A call is `slot(2) nargs(1) (kind(1) value(8))* nblobs(1) (return(1) len(4) bytes)* nouts(1) len(4)*
nfix(1) (blob(1) off(4) kind(1) index(4))*`.  An argument is a scalar (kind 0), the address of a blob
(1) or of an out buffer (2).  A fixup writes an address into a blob: of a blob (1), of an out buffer (2),
the driver's message callback (3), the driver's message counters (4).
-/
namespace NynPlugin.FxGpu.Sub

/-! ## Bytes -/

def zeroN : Nat → List Nat
  | 0 => []
  | n + 1 => 0 :: zeroN n

def p1 (x : Nat) : List Nat := [x % 256]
def p2 (x : Nat) : List Nat := [x % 256, (x / 256) % 256]
def p4 (x : Nat) : List Nat := [x % 256, (x / 256) % 256, (x / 65536) % 256, (x / 16777216) % 256]
def p8 (x : Nat) : List Nat := p4 (x % 4294967296) ++ p4 (x / 4294967296)

/-- `2 ^ 32 - n`: the 32-bit pattern of `-n`. -/
def neg32 (n : Nat) : Nat := 4294967296 - n

/-- The failure categories of `nyn_effects.h`. -/
def fNone : Nat := 1
def fUnsupported : Nat := 3
def fNotFound : Nat := 5
def fUnavailable : Nat := 6
def fRejected : Nat := 7
def fExhausted : Nat := 8
def fLost : Nat := 10
def fFaulted : Nat := 11

/-- `nyn_vk_category_of`: a `VkResult` (as a 32-bit pattern) in the shared vocabulary. -/
def catOf (s : Nat) : Nat :=
  if s = 0 || s = 5 || s = 1000001003 then fNone
  else if s = 2 || s = 1 then fUnavailable
  else if s = neg32 5 then fUnavailable
  else if s = neg32 1 || s = neg32 2 then fExhausted
  else if s = neg32 3 then fFaulted
  else if s = neg32 6 || s = neg32 7 || s = neg32 9 || s = neg32 8 then fNotFound
  else if s = neg32 4 then fLost
  else if s = neg32 10 then fExhausted
  else if s = neg32 1000001004 then fUnavailable
  else if s = neg32 1000000000 || s = neg32 1000255000 then fLost
  else if s = neg32 1000000001 then fUnavailable
  else fFaulted

/-! ## The request, the handle words and the log -/

/-- Payload word `i` of the request. -/
def rq (a : Array Nat) (i : Nat) : Nat := word a (32 + 8 * i)

/-- The handle table's value for payload word `i` (the word is a slot number). -/
def hv (a : Array Nat) (i : Nat) : Nat := word a (96 + 8 * i)

def lane16 (w k : Nat) : Nat := (w / pow2 (16 * k)) % 65536
def lane32 (w k : Nat) : Nat := (w / pow2 (32 * k)) % 4294967296
def lane8 (w shift : Nat) : Nat := (w / pow2 shift) % 256

def logStart : Nat := 160

/-- The offset of the header of record `n`, scanning from `pos`. -/
def recScan (a : Array Nat) (pos : Nat) : Nat → Nat
  | 0 => pos
  | n + 1 => recScan a (pos + 4 + u32at a pos) n

/-- The number of records from `pos` on (`fuel` bounds the scan). -/
def recCountFrom (a : Array Nat) (pos : Nat) : Nat → Nat
  | 0 => 0
  | f + 1 => if pos + 4 ≤ a.size then 1 + recCountFrom a (pos + 4 + u32at a pos) f else 0

def recCount (a : Array Nat) : Nat := recCountFrom a logStart 64

/-- The offset of the data of record `idx` (an absolute record number). -/
def recData (a : Array Nat) (idx : Nat) : Nat := recScan a logStart idx + 4

def rd8 (a : Array Nat) (idx off : Nat) : Nat := a.getD (recData a idx + off) 0
def rd32 (a : Array Nat) (idx off : Nat) : Nat := u32at a (recData a idx + off)
def rd64 (a : Array Nat) (idx off : Nat) : Nat := word a (recData a idx + off)

/-! ## Actions -/

def opModule : List Nat := [1]

def encSlots : List Nat → List Nat
  | [] => []
  | s :: r => p2 s ++ encSlots r

def opProbe (slots : List Nat) : List Nat := [2, slots.length] ++ encSlots slots

def opIProc (inst which : Nat) : List Nat := [3] ++ p8 inst ++ [which]

def opCopy (dst src n : Nat) : List Nat := [7] ++ p8 dst ++ p8 src ++ p8 n

/-- The message counters of nyn (`nyn_vk_message`), as four mask pairs, in the order the answer reports
them: errors, validation errors, validation messages, messages seen. A zero mask matches everything. -/
def opTallyReset : List Nat :=
  [5] ++ p4 4096 ++ p4 0 ++ p4 4096 ++ p4 2 ++ p4 0 ++ p4 2 ++ p4 0 ++ p4 0

def opTallyRead : List Nat := [6]

/-- A call: command slot, arguments `(kind, value)`, blobs `(returned, bytes)`, out buffer sizes, and
fixups `(blob, offset, kind, index)`. -/
structure Call where
  slot : Nat
  args : List (Nat × Nat)
  blobs : List (Nat × List Nat)
  outs : List Nat
  fix : List (Nat × Nat × Nat × Nat)

def encArgs : List (Nat × Nat) → List Nat
  | [] => []
  | (k, v) :: r => (k :: p8 v) ++ encArgs r

def encBlobs : List (Nat × List Nat) → List Nat
  | [] => []
  | (ret, bytes) :: r => (ret :: p4 bytes.length) ++ bytes ++ encBlobs r

def encOuts : List Nat → List Nat
  | [] => []
  | n :: r => p4 n ++ encOuts r

def encFix : List (Nat × Nat × Nat × Nat) → List Nat
  | [] => []
  | (b, off, k, i) :: r => (p1 b ++ p4 off ++ p1 k ++ p4 i) ++ encFix r

def encCall (c : Call) : List Nat :=
  [4] ++ p2 c.slot ++ [c.args.length] ++ encArgs c.args ++ [c.blobs.length] ++ encBlobs c.blobs
    ++ [c.outs.length] ++ encOuts c.outs ++ [c.fix.length] ++ encFix c.fix

/-- A scalar argument, the address of blob `i`, the address of out buffer `i`. -/
def sc (v : Nat) : Nat × Nat := (0, v)
def bl (i : Nat) : Nat × Nat := (1, i)
def ou (i : Nat) : Nat × Nat := (2, i)

/-! ## Results -/

/-- What a body produced: the failure, `native_known`, the `VkResult` (a 32-bit pattern), the payload
words before the message counters, and the handle the destination slot receives. -/
structure Done where
  failure : Nat
  known : Nat
  status : Nat
  words : List Nat
  handle : Nat

/-- The next thing a body wants: a call to perform, or the end. -/
inductive Step where
  | call : List Nat → Step
  | done : Done → Step

def fin (f known status : Nat) (words : List Nat) (handle : Nat) : Step :=
  Step.done (Done.mk f known status words handle)

/-- The end with no command entered: only a failure. -/
def failTo (f : Nat) : Step := fin f 0 0 [] 0

def failNF : Step := failTo fNotFound
def failRej : Step := failTo fRejected

def doCall (c : Call) : Step := Step.call (encCall c)

def probeStep (slots : List Nat) : Step := Step.call (opProbe slots)

/-- `made->status != SUCCESS || handle == 0` after a create: the failure of that. -/
def createFailure (status handle : Nat) : Nat :=
  if status ≠ 0 then catOf status else if handle = 0 then fFaulted else fNone

/-! ## Vulkan structures, as bytes (`nyn_effect_vulkan.h`, Vulkan 64-bit layout) -/

/-- `VkImageSubresourceRange`, the 20 bytes. -/
def subresRange (aspect baseMip levels baseLayer layers : Nat) : List Nat :=
  p4 aspect ++ p4 baseMip ++ p4 levels ++ p4 baseLayer ++ p4 layers

/-- `VkImageMemoryBarrier` (72 bytes). -/
def imageBarrier (srcAccess dstAccess oldLayout newLayout image : Nat) (range : List Nat) : List Nat :=
  p4 45 ++ zeroN 4 ++ zeroN 8 ++ p4 srcAccess ++ p4 dstAccess ++ p4 oldLayout ++ p4 newLayout
    ++ p4 4294967295 ++ p4 4294967295 ++ p8 image ++ range

/-- `VkBufferImageCopy` (56 bytes), offset zero and the given extent. -/
def bufferImageCopy (bufferOffset aspect mip baseLayer layers w h : Nat) : List Nat :=
  p8 bufferOffset ++ p4 0 ++ p4 0 ++ p4 aspect ++ p4 mip ++ p4 baseLayer ++ p4 layers
    ++ p4 0 ++ p4 0 ++ p4 0 ++ p4 w ++ p4 h ++ p4 1

end NynPlugin.FxGpu.Sub
