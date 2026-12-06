import NynPlugin.FxGpuSubOps
/-!
# `NynPlugin.FxGpuSubBodies`: the graphics-submission handlers, codes 3 to 17, 19 to 28, 49 to 52, 73 (WG-6398)

One body per operation of `executors/effect/nyn_effects.c` (the line of each is in its comment).  A body is
a step function: `body a base k` is what the handler does next once `k` of its own actions have been
answered (their records are `base`, `base + 1`, ...).  It answers a call to perform, or the end.  The
checks, their order, the structures handed to Vulkan, and the words answered are nyn's, line for line; the
session around a body (the instance, the loader, the validation messenger and its counters) is
`FxGpuSubmit`.
-/
namespace NynPlugin.FxGpu.Sub

/-! ## The slots of `noema_fx_vk.c` -/

def sAcquireNextImage : Nat := 0
def sAllocateCommandBuffers : Nat := 1
def sAllocateMemory : Nat := 3
def sBeginCommandBuffer : Nat := 4
def sBindBufferMemory : Nat := 5
def sBindImageMemory : Nat := 6
def sCmdBlitImage : Nat := 14
def sCmdClearColorImage : Nat := 15
def sCmdCopyBuffer : Nat := 16
def sCmdCopyBufferToImage : Nat := 17
def sCmdCopyImageToBuffer : Nat := 18
def sCmdPipelineBarrier : Nat := 25
def sCreateBuffer : Nat := 30
def sCreateCommandPool : Nat := 31
def sCreateFence : Nat := 37
def sCreateImage : Nat := 39
def sCreateSwapchain : Nat := 47
def sCreateWin32Surface : Nat := 48
def sEndCommandBuffer : Nat := 62
def sEnumeratePhysicalDevices : Nat := 63
def sFlushMappedMemoryRanges : Nat := 64
def sFreeMemory : Nat := 65
def sGetBufferMemoryRequirements : Nat := 66
def sGetImageMemoryRequirements : Nat := 68
def sGetPhysicalDeviceMemoryProperties : Nat := 72
def sGetQueueFamilyProperties : Nat := 74
def sSurfaceCapabilities : Nat := 75
def sSurfaceFormats : Nat := 76
def sSurfacePresentModes : Nat := 77
def sSurfaceSupport : Nat := 78
def sGetSwapchainImages : Nat := 81
def sMapMemory : Nat := 83
def sQueuePresent : Nat := 84
def sQueueSubmit : Nat := 85
def sUnmapMemory : Nat := 86
def sWaitForFences : Nat := 88

def two32 : Nat := 4294967296
def two64m : Nat := pow2 64 - 1

def u32of (w : Nat) : Nat := w % two32
def b2n (b : Bool) : Nat := if b then 1 else 0

/-- Whether the probe record `i` answered present. -/
def probed (a : Array Nat) (base i : Nat) : Bool := rd8 a (base + i) 0 ≠ 0

/-! ## The physical device an index names (`nyn_vk_physical_at`, 2634) -/

inductive Ph where
  | call : List Nat → Ph
  | fail : Nat → Ph
  | ok : Nat → Ph

/-- Three stages from `k0`: count, list, then the device.  A count or list answer that is not `VK_SUCCESS` but
is in the `none` category (`VK_INCOMPLETE`) leaves the device unset and the caller carries on with it, as
nyn does; the missing list call is then a probe of nothing, so that the records stay in step.  The loop reads at most 16 devices. -/
def physAt (a : Array Nat) (base k0 k idx : Nat) : Ph :=
  let inst := hv a 0
  if k = k0 then
    Ph.call (encCall (Call.mk sEnumeratePhysicalDevices [sc inst, ou 0, sc 0] [] [4] []))
  else if k = k0 + 1 then
    let st := rd32 a (base + k0) 0
    let avail := rd32 a (base + k0) 4
    if st ≠ 0 then (if catOf st = fNone then Ph.call (opProbe []) else Ph.fail (catOf st))
    else if idx ≥ avail then Ph.fail fNotFound
    else
      let w := if avail > 16 then 16 else avail
      Ph.call (encCall (Call.mk sEnumeratePhysicalDevices [sc inst, bl 0, ou 0] [(1, p4 w)] [128] []))
  else if rd32 a (base + k0) 0 ≠ 0 then Ph.ok 0
  else
    let st := rd32 a (base + k0 + 1) 0
    let written := rd32 a (base + k0 + 1) 132
    let dev := rd64 a (base + k0 + 1) (4 + 8 * (idx % 16))
    if st ≠ 0 && st ≠ 5 then (if catOf st = fNone then Ph.ok 0 else Ph.fail (catOf st))
    else if idx ≥ written || dev = 0 then Ph.fail fNotFound
    else Ph.ok dev

/-- Run `physAt` for stage `k` and continue with `rest phys j` once the device is known (`j` counts the
stages after it). -/
def withPhys (a : Array Nat) (base k0 k idx : Nat) (rest : Nat → Nat → Step) : Step :=
  match physAt a base k0 (if k < k0 + 2 then k else k0 + 2) idx with
  | Ph.call op => Step.call op
  | Ph.fail f => failTo f
  | Ph.ok p => rest p (k - (k0 + 2))

/-! ## Code 3: memory_types (2737) -/

def bitsOfTypes (a : Array Nat) (idx bits required count : Nat) : Nat → Nat
  | 0 => 0
  | f + 1 =>
    let t := count - (f + 1)
    let flags := rd32 a idx (8 + 8 * t)
    (if t < 32 && bitOf bits t = 1 && band 32 flags required = required then pow2 t else 0)
      + bitsOfTypes a idx bits required count f

def bMemoryTypes (a : Array Nat) (base k : Nat) : Step :=
  let idx := u32of (rq a 1)
  if k = 0 then probeStep [sGetPhysicalDeviceMemoryProperties, sEnumeratePhysicalDevices]
  else if !(probed a base 0) then failNF
  else
    withPhys a base 1 k idx fun p j =>
      if j = 0 then
        doCall (Call.mk sGetPhysicalDeviceMemoryProperties [sc p, ou 0] [] [520] [])
      else
        let count := rd32 a (base + 3) 4
        let cnt := if count > 32 then 32 else count
        let acc := bitsOfTypes a (base + 3) (rq a 2) (u32of (rq a 3)) cnt cnt
        fin fNone 1 0 [count, acc] 0

/-! ## Codes 4 and 5: create_image_2d (2847), create_buffer (2898) -/

def imageInfo (shape extent usage : Nat) : List Nat :=
  let format := u32of shape
  let flags := if format = 37 && band 32 usage 16 ≠ 0 then 8 else 0
  p4 14 ++ zeroN 4 ++ zeroN 8 ++ p4 flags ++ p4 1 ++ p4 format ++ p4 (lane32 extent 0)
    ++ p4 (lane32 extent 1) ++ p4 1 ++ p4 (lane8 shape 40 + 1) ++ p4 (lane8 shape 48 + 1)
    ++ p4 (lane8 shape 56 + 1) ++ p4 (lane8 shape 32) ++ p4 usage ++ p4 0 ++ p4 0 ++ zeroN 4
    ++ zeroN 8 ++ p4 0 ++ zeroN 4

def bufferInfo (size usage : Nat) : List Nat :=
  p4 12 ++ zeroN 4 ++ zeroN 8 ++ p4 0 ++ zeroN 4 ++ p8 size ++ p4 usage ++ p4 0 ++ p4 0 ++ zeroN 4
    ++ zeroN 8

/-- The resource tail shared by both: the create call, then the memory requirements. -/
def bResource (a : Array Nat) (base k : Nat) (createSlot reqSlot : Nat) (info : List Nat) : Step :=
  let dev := hv a 1
  if k = 0 then probeStep [createSlot, reqSlot]
  else if !(probed a base 0) then failNF
  else if k = 1 then
    doCall (Call.mk createSlot [sc dev, bl 0, sc 0, ou 0] [(0, info)] [8] [])
  else
    let st := rd32 a (base + 1) 0
    let h := rd64 a (base + 1) 4
    if st ≠ 0 || h = 0 then fin (createFailure st h) 1 st [] 0
    else if k = 2 then doCall (Call.mk reqSlot [sc dev, sc h, ou 0] [] [24] [])
    else fin fNone 1 0 [1, rd64 a (base + 2) 4, rd64 a (base + 2) 12, rd32 a (base + 2) 20] h

def bCreateImage (a : Array Nat) (base k : Nat) : Step :=
  let shape := rq a 2
  let samples := lane8 shape 56 + 1
  if hv a 1 = 0 then failNF
  else if lane8 shape 32 > 1 || (samples ≠ 1 && samples ≠ 4) then failRej
  else bResource a base k sCreateImage sGetImageMemoryRequirements (imageInfo shape (rq a 3) (u32of (rq a 4)))

def bCreateBuffer (a : Array Nat) (base k : Nat) : Step :=
  if hv a 1 = 0 then failNF
  else bResource a base k sCreateBuffer sGetBufferMemoryRequirements (bufferInfo (rq a 2) (u32of (rq a 3)))

/-! ## Codes 6 and 7: bind_image_memory (2973), bind_buffer_memory (2989) -/

def bBindMemory (a : Array Nat) (base k : Nat) (isImage : Bool) : Step :=
  let dev := hv a 1
  let subject := hv a 2
  if k = 0 then
    (if dev = 0 || subject = 0 then failNF
     else probeStep [sAllocateMemory, sFreeMemory, sBindImageMemory, sBindBufferMemory])
  else if !(probed a base 0) then failNF
  else if k = 1 then
    doCall (Call.mk sAllocateMemory [sc dev, bl 0, sc 0, ou 0]
      [(0, p4 5 ++ zeroN 4 ++ zeroN 8 ++ p8 (rq a 3) ++ p4 (u32of (rq a 4)) ++ zeroN 4)] [8] [])
  else
    let st := rd32 a (base + 1) 0
    let h := rd64 a (base + 1) 4
    if st ≠ 0 || h = 0 then fin (if st ≠ 0 then catOf st else fExhausted) 1 st [] 0
    else if k = 2 then
      doCall (Call.mk (if isImage then sBindImageMemory else sBindBufferMemory)
        [sc dev, sc subject, sc h, sc 0] [] [] [])
    else
      let st2 := rd32 a (base + 2) 0
      if st2 ≠ 0 then
        (if k = 3 then doCall (Call.mk sFreeMemory [sc dev, sc h, sc 0] [] [] [])
         else fin (catOf st2) 1 st2 [] 0)
      else fin fNone 1 0 [1] h

/-! ## Codes 8 and 9: create_command_pool (3038), allocate_command_buffer (3098) -/

def bCreateCommandPool (a : Array Nat) (base k : Nat) : Step :=
  let dev := hv a 1
  if k = 0 then (if dev = 0 then failNF else probeStep [sCreateCommandPool])
  else if !(probed a base 0) then failNF
  else if k = 1 then
    doCall (Call.mk sCreateCommandPool [sc dev, bl 0, sc 0, ou 0]
      [(0, p4 39 ++ zeroN 4 ++ zeroN 8 ++ p4 (u32of (rq a 3)) ++ p4 (u32of (rq a 2)))] [8] [])
  else
    let st := rd32 a (base + 1) 0
    let h := rd64 a (base + 1) 4
    if st ≠ 0 || h = 0 then fin (createFailure st h) 1 st [] 0 else fin fNone 1 0 [1] h

def bAllocateCommandBuffer (a : Array Nat) (base k : Nat) : Step :=
  let dev := hv a 1
  let pool := hv a 2
  if k = 0 then (if dev = 0 || pool = 0 then failNF else probeStep [sAllocateCommandBuffers])
  else if !(probed a base 0) then failNF
  else if k = 1 then
    doCall (Call.mk sAllocateCommandBuffers [sc dev, bl 0, ou 0]
      [(0, p4 40 ++ zeroN 4 ++ zeroN 8 ++ p8 pool ++ p4 0 ++ p4 1)] [8] [])
  else
    let st := rd32 a (base + 1) 0
    let h := rd64 a (base + 1) 4
    if st ≠ 0 || h = 0 then fin (createFailure st h) 1 st [] 0 else fin fNone 1 0 [1] h

/-! ## Codes 10 and 14: begin_command_buffer (3141), end_command_buffer (3176) -/

def doneOfStatus (a : Array Nat) (idx : Nat) : Step :=
  let st := rd32 a idx 0
  fin (catOf st) 1 st [b2n (st = 0)] 0

def bBegin (a : Array Nat) (base k : Nat) : Step :=
  let buf := hv a 1
  if k = 0 then (if buf = 0 then failNF else probeStep [sBeginCommandBuffer])
  else if !(probed a base 0) then failNF
  else if k = 1 then
    doCall (Call.mk sBeginCommandBuffer [sc buf, bl 0]
      [(0, p4 42 ++ zeroN 4 ++ zeroN 8 ++ p4 (u32of (rq a 2)) ++ zeroN 4 ++ zeroN 8)] [] [])
  else doneOfStatus a (base + 1)

def bEnd (a : Array Nat) (base k : Nat) : Step :=
  let buf := hv a 1
  if k = 0 then (if buf = 0 then failNF else probeStep [sEndCommandBuffer])
  else if !(probed a base 0) then failNF
  else if k = 1 then doCall (Call.mk sEndCommandBuffer [sc buf] [] [] [])
  else doneOfStatus a (base + 1)

/-! ## Commands that only record: the shape `probe, one call, done` -/

/-- A recording command: not-found when a handle is missing, then rejected, then one probe, one call, and
`recorded`. -/
def bRecordC (a : Array Nat) (base k : Nat) (nf rej : Bool) (slot : Nat) (c : Call) : Step :=
  if k = 0 then
    (if nf then failNF else if rej then failRej else probeStep [slot])
  else if !(probed a base 0) then failNF
  else if k = 1 then doCall c
  else fin fNone 1 0 [1] 0

/-! ## Codes 11, 12, 13, 50: barriers, clear, copy to buffer (3270, 3326, 3383, nyn_effect_depth.h) -/

def bColorBarrier (a : Array Nat) (base k : Nat) : Step :=
  let buf := hv a 1
  let img := hv a 2
  let layouts := rq a 3
  let acc := rq a 4
  let stages := rq a 5
  let barrier := imageBarrier (lane32 acc 0) (lane32 acc 1) (lane32 layouts 0) (lane32 layouts 1) img
    (subresRange 1 0 1 0 1)
  bRecordC a base k (buf = 0 || img = 0) false sCmdPipelineBarrier
    (Call.mk sCmdPipelineBarrier
      [sc buf, sc (lane32 stages 0), sc (lane32 stages 1), sc 0, sc 0, sc 0, sc 0, sc 0, sc 1, bl 0]
      [(0, barrier)] [] [])

def bClear (a : Array Nat) (base k : Nat) : Step :=
  let buf := hv a 1
  let img := hv a 2
  let colour := p4 (lane32 (rq a 4) 0) ++ p4 (lane32 (rq a 4) 1) ++ p4 (lane32 (rq a 5) 0) ++ p4 (lane32 (rq a 5) 1)
  bRecordC a base k (buf = 0 || img = 0) false sCmdClearColorImage
    (Call.mk sCmdClearColorImage [sc buf, sc img, sc (u32of (rq a 3)), bl 0, sc 1, bl 1]
      [(0, colour), (0, subresRange 1 0 1 0 1)] [] [])

def bCopyImageToBuffer (a : Array Nat) (base k : Nat) : Step :=
  let cb := hv a 1
  let img := hv a 2
  let buf := hv a 3
  let ext := rq a 5
  bRecordC a base k (cb = 0 || img = 0 || buf = 0) false sCmdCopyImageToBuffer
    (Call.mk sCmdCopyImageToBuffer [sc cb, sc img, sc (u32of (rq a 4)), sc buf, sc 1, bl 0]
      [(0, bufferImageCopy 0 1 0 0 1 (lane32 ext 0) (lane32 ext 1))] [] [])

def bDepthBarrier (a : Array Nat) (base k : Nat) : Step :=
  let buf := hv a 1
  let img := hv a 2
  let layouts := rq a 3
  let acc := rq a 4
  let stages := rq a 5
  let range := rq a 6
  let aspect := lane32 range 0
  let barrier := imageBarrier (lane32 acc 0) (lane32 acc 1) (lane32 layouts 0) (lane32 layouts 1) img
    (subresRange aspect (lane8 range 32) (lane8 range 40 + 1) (lane8 range 48) (lane8 range 56 + 1))
  bRecordC a base k (buf = 0 || img = 0) (aspect = 0 || aspect > 15) sCmdPipelineBarrier
    (Call.mk sCmdPipelineBarrier
      [sc buf, sc (lane32 stages 0), sc (lane32 stages 1), sc 0, sc 0, sc 0, sc 0, sc 0, sc 1, bl 0]
      [(0, barrier)] [] [])

/-! ## Code 15: create_fence (3430) -/

def bCreateFence (a : Array Nat) (base k : Nat) : Step :=
  let dev := hv a 1
  if k = 0 then (if dev = 0 then failNF else probeStep [sCreateFence])
  else if !(probed a base 0) then failNF
  else if k = 1 then
    doCall (Call.mk sCreateFence [sc dev, bl 0, sc 0, ou 0]
      [(0, p4 8 ++ zeroN 4 ++ zeroN 8 ++ p4 (u32of (rq a 2)) ++ zeroN 4)] [8] [])
  else
    let st := rd32 a (base + 1) 0
    let h := rd64 a (base + 1) 4
    if st ≠ 0 || h = 0 then fin (createFailure st h) 1 st [] 0 else fin fNone 1 0 [1] h

/-! ## Codes 16 and 17: queue_submit (3515), wait_for_fence (3570) -/

def bQueueSubmit (a : Array Nat) (base k : Nat) : Step :=
  let queue := hv a 1
  let cb := hv a 2
  let fence := hv a 3
  if k = 0 then
    (if queue = 0 || cb = 0 then failNF
     else if rq a 3 = rq a 0 then failRej
     else probeStep [sQueueSubmit])
  else if !(probed a base 0) then failNF
  else if k = 1 then
    doCall (Call.mk sQueueSubmit [sc queue, sc 1, bl 0, sc fence]
      [(0, p4 4 ++ zeroN 4 ++ zeroN 8 ++ p4 0 ++ zeroN 4 ++ zeroN 8 ++ zeroN 8 ++ p4 1 ++ zeroN 4
            ++ zeroN 8 ++ p4 0 ++ zeroN 4 ++ zeroN 8), (0, p8 cb)] [] [(0, 48, 1, 1)])
  else doneOfStatus a (base + 1)

def bWaitForFence (a : Array Nat) (base k : Nat) : Step :=
  let dev := hv a 1
  let fence := hv a 2
  if k = 0 then
    (if dev = 0 || fence = 0 then failNF
     else if rq a 2 = rq a 0 then failRej
     else probeStep [sWaitForFences])
  else if !(probed a base 0) then failNF
  else if k = 1 then
    doCall (Call.mk sWaitForFences [sc dev, sc 1, bl 0, sc 1, sc (rq a 3)] [(0, p8 fence)] [] [])
  else doneOfStatus a (base + 1)

/-! ## Code 19: create_win32_surface (3693) -/

def bCreateSurface (a : Array Nat) (base k : Nat) : Step :=
  let window := hv a 1
  let modul := hv a 2
  if k = 0 then (if window = 0 || modul = 0 then failNF else probeStep [sCreateWin32Surface])
  else if !(probed a base 0) then failNF
  else if k = 1 then
    doCall (Call.mk sCreateWin32Surface [sc (hv a 0), bl 0, sc 0, ou 0]
      [(0, p4 1000009000 ++ zeroN 4 ++ zeroN 8 ++ p4 0 ++ zeroN 4 ++ p8 modul ++ p8 window)] [8] [])
  else
    let st := rd32 a (base + 1) 0
    let h := rd64 a (base + 1) 4
    if st ≠ 0 || h = 0 then fin (createFailure st h) 1 st [] 0 else fin fNone 1 0 [1] h

/-! ## Code 20: surface_support (3758) -/

def bSurfaceSupport (a : Array Nat) (base k : Nat) : Step :=
  let surface := hv a 3
  let family := u32of (rq a 2)
  let idx := u32of (rq a 1)
  if k = 0 then
    (if surface = 0 then failNF else probeStep [sSurfaceSupport, sGetQueueFamilyProperties, sEnumeratePhysicalDevices])
  else if !(probed a base 0) then failNF
  else
    withPhys a base 1 k idx fun p j =>
      if j = 0 then
        doCall (Call.mk sGetQueueFamilyProperties [sc p, bl 0, sc 0] [(1, p4 0)] [] [])
      else
        let count := rd32 a (base + 3) 4
        if family ≥ count then failNF
        else if j = 1 then
          doCall (Call.mk sSurfaceSupport [sc p, sc family, sc surface, ou 0] [] [4] [])
        else
          let st := rd32 a (base + 4) 0
          let supported := rd32 a (base + 4) 4
          fin (catOf st) 1 st [b2n (st = 0 && supported ≠ 0)] 0

/-! ## Codes 21 and 22: surface_capabilities (3838), surface_composition (3879) -/

def pack32 (lo hi : Nat) : Nat := lo + hi * two32

def bSurfaceCaps (a : Array Nat) (base k : Nat) (composition : Bool) : Step :=
  let surface := hv a 2
  let idx := u32of (rq a 1)
  if k = 0 then (if surface = 0 then failNF else probeStep [sSurfaceCapabilities, sEnumeratePhysicalDevices])
  else if !(probed a base 0) then failNF
  else
    withPhys a base 1 k idx fun p j =>
      if j = 0 then doCall (Call.mk sSurfaceCapabilities [sc p, sc surface, ou 0] [] [52] [])
      else
        let st := rd32 a (base + 3) 0
        if catOf st ≠ fNone then fin (catOf st) 1 st [] 0
        else
          let c := fun off => rd32 a (base + 3) (4 + off)
          if composition then
            fin fNone 1 0 [pack32 (c 40) (c 36), pack32 (c 44) (c 48), c 32] 0
          else
            fin fNone 1 0 [pack32 (c 0) (c 4), pack32 (c 8) (c 12), pack32 (c 16) (c 20), pack32 (c 24) (c 28)] 0

/-! ## Codes 23 and 24: surface_formats (4036), surface_present_modes (4052) -/

/-- `first + s` in 64 bits (the C sum wraps). -/
def add64 (first s : Nat) : Nat :=
  if first > two64m - s then first - (two64m - s) - 1 else first + s

/-- The three entries of a listing from `first`, as words, and how many were returned. -/
def listWords (a : Array Nat) (idx : Nat) (entry : Nat) (first written : Nat) : Nat → List Nat
  | 0 => []
  | f + 1 =>
    let s := 3 - (f + 1)
    let at_ := add64 first s
    (if at_ < written then
       [if entry = 8 then rd64 a idx (4 + 8 * (at_ % 64)) else rd32 a idx (4 + 4 * (at_ % 64))]
     else [0]) ++ listWords a idx entry first written f

def listReturned (first written : Nat) : Nat → Nat
  | 0 => 0
  | f + 1 =>
    let s := 3 - (f + 1)
    (if add64 first s < written then 1 else 0) + listReturned first written f

def bSurfaceList (a : Array Nat) (base k : Nat) (formats : Bool) : Step :=
  let surface := hv a 2
  let idx := u32of (rq a 1)
  let first := rq a 3
  let slot := if formats then sSurfaceFormats else sSurfacePresentModes
  let entry := if formats then 8 else 4
  if k = 0 then (if surface = 0 then failNF else probeStep [slot, sEnumeratePhysicalDevices])
  else if !(probed a base 0) then failNF
  else
    withPhys a base 1 k idx fun p j =>
      if j = 0 then
        doCall (Call.mk slot [sc p, sc surface, bl 0, sc 0] [(1, p4 0)] [] [])
      else
        let st := rd32 a (base + 3) 0
        let avail := rd32 a (base + 3) 4
        if st ≠ 0 then fin (catOf st) 1 st [] 0
        else
          let written := if avail > 64 then 64 else avail
          if j = 1 then
            doCall (Call.mk slot [sc p, sc surface, bl 0, ou 0] [(1, p4 written)] [64 * entry] [])
          else
            let st2 := rd32 a (base + 4) 0
            let written2 := rd32 a (base + 4) (4 + 64 * entry)
            if st2 ≠ 0 && st2 ≠ 5 then fin (catOf st2) 1 st2 [] 0
            else
              let ws := listWords a (base + 4) entry first written2 3
              let returned := listReturned first written2 3
              fin (catOf st2) 1 st2 (pack32 avail returned :: ws) 0

/-! ## Code 25: create_swapchain (4189) -/

def oneBitWithin (v ceiling : Nat) : Bool := v ≠ 0 && band 32 v (v - 1) = 0 && v ≤ ceiling

def bCreateSwapchain (a : Array Nat) (base k : Nat) : Step :=
  let dev := hv a 1
  let surface := hv a 2
  let previous := hv a 3
  let w6 := rq a 6
  let w7 := rq a 7
  let width := lane16 w6 0
  let height := lane16 w6 1
  let images := lane16 w6 2
  let transform := lane16 w6 3
  let alpha := lane16 w7 2
  let spare := lane16 w7 3
  let info := p4 1000001000 ++ zeroN 4 ++ zeroN 8 ++ p4 0 ++ zeroN 4 ++ p8 surface ++ p4 images
    ++ p4 (lane32 (rq a 4) 0) ++ p4 (lane32 (rq a 4) 1) ++ p4 width ++ p4 height ++ p4 1
    ++ p4 (lane32 (rq a 5) 0) ++ p4 0 ++ p4 0 ++ zeroN 4 ++ zeroN 8 ++ p4 transform ++ p4 alpha
    ++ p4 (lane32 (rq a 5) 1) ++ p4 1 ++ p8 previous
  if k = 0 then
    (if dev = 0 || surface = 0 then failNF
     else if spare ≠ 0 then failRej
     else if width = 0 || height = 0 || images = 0 then failRej
     else if !(oneBitWithin transform 256) || !(oneBitWithin alpha 8) then failRej
     else probeStep [sCreateSwapchain])
  else if !(probed a base 0) then failNF
  else if k = 1 then
    doCall (Call.mk sCreateSwapchain [sc dev, bl 0, sc 0, ou 0] [(0, info)] [8] [])
  else
    let st := rd32 a (base + 1) 0
    let h := rd64 a (base + 1) 4
    if st ≠ 0 || h = 0 then fin (createFailure st h) 1 st [] 0 else fin fNone 1 0 [1] h

/-! ## Code 26: swapchain_images (4259) -/

def bSwapchainImages (a : Array Nat) (base k : Nat) : Step :=
  let dev := hv a 1
  let swp := hv a 2
  let index := rq a 3
  if k = 0 then (if dev = 0 || swp = 0 then failNF else probeStep [sGetSwapchainImages])
  else if !(probed a base 0) then failNF
  else if k = 1 then
    doCall (Call.mk sGetSwapchainImages [sc dev, sc swp, bl 0, sc 0] [(1, p4 0)] [] [])
  else
    let st := rd32 a (base + 1) 0
    let avail := rd32 a (base + 1) 4
    if st ≠ 0 then fin (catOf st) 1 st [] 0
    else
      let written := if avail > 64 then 64 else avail
      if k = 2 then
        doCall (Call.mk sGetSwapchainImages [sc dev, sc swp, bl 0, ou 0] [(1, p4 written)] [512] [])
      else
        let st2 := rd32 a (base + 2) 0
        let written2 := rd32 a (base + 2) 516
        if st2 ≠ 0 && st2 ≠ 5 then fin (catOf st2) 1 st2 [] 0
        else if index < written2 then
          let h := rd64 a (base + 2) (4 + 8 * (index % 64))
          fin (catOf st2) 1 st2 [avail, b2n (h ≠ 0)] h
        else fin (catOf st2) 1 st2 [avail, 0] 0

/-! ## Codes 27 and 28: acquire_next_image (4353), queue_present (4432) -/

def bAcquire (a : Array Nat) (base k : Nat) : Step :=
  let dev := hv a 1
  let swp := hv a 2
  let sem := hv a 3
  let fence := hv a 4
  if k = 0 then
    (if dev = 0 || swp = 0 then failNF
     else if sem = 0 && fence = 0 then failRej
     else if rq a 3 = rq a 0 || rq a 4 = rq a 0 then failRej
     else probeStep [sAcquireNextImage])
  else if !(probed a base 0) then failNF
  else if k = 1 then
    doCall (Call.mk sAcquireNextImage [sc dev, sc swp, sc (rq a 5), sc sem, sc fence, ou 0] [] [4] [])
  else
    let st := rd32 a (base + 1) 0
    if st = 0 || st = 1000001003 then fin (catOf st) 1 st [1, rd32 a (base + 1) 4] 0
    else fin (catOf st) 1 st [] 0

def bQueuePresent (a : Array Nat) (base k : Nat) : Step :=
  let queue := hv a 1
  let swp := hv a 2
  let sem := hv a 3
  let image := u32of (rq a 4)
  let info := p4 1000001001 ++ zeroN 4 ++ zeroN 8 ++ p4 (b2n (sem ≠ 0)) ++ zeroN 4 ++ zeroN 8 ++ p4 1
    ++ zeroN 4 ++ zeroN 8 ++ zeroN 8 ++ zeroN 8
  let fix := (if sem ≠ 0 then [(0, 24, 1, 1)] else []) ++ [(0, 40, 1, 2), (0, 48, 1, 3)]
  if k = 0 then
    (if queue = 0 || swp = 0 then failNF
     else if rq a 3 = rq a 0 then failRej
     else probeStep [sQueuePresent])
  else if !(probed a base 0) then failNF
  else if k = 1 then
    doCall (Call.mk sQueuePresent [sc queue, bl 0] [(0, info), (0, p8 sem), (0, p8 swp), (0, p4 image)] [] fix)
  else
    let st := rd32 a (base + 1) 0
    fin (catOf st) 1 st [b2n (st = 0 || st = 1000001003)] 0

/-! ## Codes 49, 51, 52: write_memory (4536), copy_buffer (4608), copy_buffer_to_color_image (4687) -/

def bWriteMemory (a : Array Nat) (base k : Nat) : Step :=
  let dev := hv a 1
  let memory := hv a 2
  let offset := rq a 3
  let length := rq a 4
  let source := hv a 5
  let allocated := rq a 6
  if k = 0 then
    (if dev = 0 || memory = 0 || source = 0 then failNF
     else if length = 0 || offset > allocated || length > allocated - offset then failRej
     else probeStep [sMapMemory, sUnmapMemory, sFlushMappedMemoryRanges])
  else if !(probed a base 0) then failNF
  else if k = 1 then
    doCall (Call.mk sMapMemory [sc dev, sc memory, sc 0, sc two64m, sc 0, ou 0] [] [8] [])
  else
    let st := rd32 a (base + 1) 0
    let addr := rd64 a (base + 1) 4
    if st ≠ 0 || addr = 0 then fin (if st ≠ 0 then catOf st else fUnavailable) 1 st [] 0
    else if k = 2 then Step.call (opCopy (addr + offset) source length)
    else if k = 3 then
      doCall (Call.mk sFlushMappedMemoryRanges [sc dev, sc 1, bl 0]
        [(0, p4 6 ++ zeroN 4 ++ zeroN 8 ++ p8 memory ++ p8 0 ++ p8 two64m)] [] [])
    else if k = 4 then doCall (Call.mk sUnmapMemory [sc dev, sc memory] [] [] [])
    else fin fNone 1 0 [length] 0

def bCopyBuffer (a : Array Nat) (base k : Nat) : Step :=
  let cb := hv a 1
  let src := hv a 2
  let dst := hv a 3
  let size := rq a 6
  bRecordC a base k (cb = 0 || src = 0 || dst = 0) (size = 0) sCmdCopyBuffer
    (Call.mk sCmdCopyBuffer [sc cb, sc src, sc dst, sc 1, bl 0] [(0, p8 (rq a 4) ++ p8 (rq a 5) ++ p8 size)] [] [])

def bCopyBufferToImage (a : Array Nat) (base k : Nat) : Step :=
  let cb := hv a 1
  let src := hv a 2
  let img := hv a 3
  let ext := rq a 5
  let w := lane32 ext 0
  let h := lane32 ext 1
  let w6 := rq a 6
  bRecordC a base k (cb = 0 || src = 0 || img = 0) (w = 0 || h = 0 || w6 / pow2 48 ≠ 0) sCmdCopyBufferToImage
    (Call.mk sCmdCopyBufferToImage [sc cb, sc src, sc img, sc (lane32 w6 0), sc 1, bl 0]
      [(0, bufferImageCopy (rq a 4) 1 (lane8 w6 32) (lane8 w6 40) 1 w h)] [] [])

/-! ## Code 73: cmd_blit_color_image (nyn_effect_blit.h) -/

def blitRegion (sw sh dw dh : Nat) : List Nat :=
  p4 1 ++ p4 0 ++ p4 0 ++ p4 1 ++ p4 0 ++ p4 0 ++ p4 0 ++ p4 sw ++ p4 sh ++ p4 1
    ++ p4 1 ++ p4 0 ++ p4 0 ++ p4 1 ++ p4 0 ++ p4 0 ++ p4 0 ++ p4 dw ++ p4 dh ++ p4 1

def bBlit (a : Array Nat) (base k : Nat) : Step :=
  let cb := hv a 1
  let src := hv a 2
  let dst := hv a 3
  let sw := lane32 (rq a 5) 0
  let sh := lane32 (rq a 5) 1
  let dw := lane32 (rq a 6) 0
  let dh := lane32 (rq a 6) 1
  let filter := lane16 (rq a 7) 2
  bRecordC a base k (cb = 0 || src = 0 || dst = 0)
    (rq a 2 = rq a 3 || sw = 0 || sh = 0 || dw = 0 || dh = 0
      || sw > 32767 || sh > 32767 || dw > 32767 || dh > 32767
      || filter > 1 || lane16 (rq a 7) 3 ≠ 0) sCmdBlitImage
    (Call.mk sCmdBlitImage [sc cb, sc src, sc (lane32 (rq a 4) 0), sc dst, sc (lane32 (rq a 4) 1), sc 1, bl 0, sc filter]
      [(0, blitRegion sw sh dw dh)] [] [])

end NynPlugin.FxGpu.Sub
