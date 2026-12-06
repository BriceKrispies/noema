import NynPlugin.FxGpuSubBodies
/-!
# `NynPlugin.FxGpuSubmit`: the session around a graphics-submission handler, and the entry (WG-6398)

Every handler of nyn's graphics-submission codes opens a *session* first (`nyn_vk_session_begin`, 2514):
the instance out of the first payload word, the loader module, and, when the request names a severity, a
debug messenger whose callback counts what the validation layer says; it closes the session (destroys the
messenger) and reports the counters.  That sequence is one definition here, around the body of the code
(`FxGpuSubBodies`).

`submit code a` is the step function (see `FxGpuSubOps` for the input and the actions): the answer is the
next action, in bytes.
-/
namespace NynPlugin.FxGpu.Sub

def sCreateMessenger : Nat := 33
def sDestroyMessenger : Nat := 51

/-- The body of a code. -/
def body (code : Nat) (a : Array Nat) (base k : Nat) : Step :=
  if code = 3 then bMemoryTypes a base k
  else if code = 4 then bCreateImage a base k
  else if code = 5 then bCreateBuffer a base k
  else if code = 6 then bBindMemory a base k true
  else if code = 7 then bBindMemory a base k false
  else if code = 8 then bCreateCommandPool a base k
  else if code = 9 then bAllocateCommandBuffer a base k
  else if code = 10 then bBegin a base k
  else if code = 11 then bColorBarrier a base k
  else if code = 12 then bClear a base k
  else if code = 13 then bCopyImageToBuffer a base k
  else if code = 14 then bEnd a base k
  else if code = 15 then bCreateFence a base k
  else if code = 16 then bQueueSubmit a base k
  else if code = 17 then bWaitForFence a base k
  else if code = 19 then bCreateSurface a base k
  else if code = 20 then bSurfaceSupport a base k
  else if code = 21 then bSurfaceCaps a base k false
  else if code = 22 then bSurfaceCaps a base k true
  else if code = 23 then bSurfaceList a base k true
  else if code = 24 then bSurfaceList a base k false
  else if code = 25 then bCreateSwapchain a base k
  else if code = 26 then bSwapchainImages a base k
  else if code = 27 then bAcquire a base k
  else if code = 28 then bQueuePresent a base k
  else if code = 49 then bWriteMemory a base k
  else if code = 50 then bDepthBarrier a base k
  else if code = 51 then bCopyBuffer a base k
  else if code = 52 then bCopyBufferToImage a base k
  else if code = 73 then bBlit a base k
  else failTo fUnsupported

/-- Where the validation severity and types are found: `(packed, word)`.  Codes 3 to 17 spend two whole
payload words on the pair (`nyn_vk_session_open`), codes 19 on pack it into two 16-bit lanes of one word
(`nyn_vk_session_open_packed`). -/
def sessionWord (code : Nat) : Nat × Nat :=
  if code = 3 then (0, 4) else if code = 4 then (0, 6) else if code = 5 then (0, 5)
  else if code = 6 || code = 7 then (0, 6) else if code = 8 then (0, 5) else if code = 9 then (0, 4)
  else if code = 10 then (0, 3) else if code = 11 || code = 12 || code = 13 then (0, 6)
  else if code = 14 then (0, 2) else if code = 15 || code = 16 || code = 17 then (0, 4)
  else if code = 19 || code = 20 then (1, 4) else if code = 21 || code = 22 then (1, 3)
  else if code = 23 || code = 24 then (1, 4) else if code = 25 then (1, 7)
  else if code = 26 then (1, 5) else if code = 27 then (1, 6) else if code = 28 then (1, 5)
  else (1, 7)

/-- The answer's shape: the payload words before the four counters, and how the destination slot is
written (0 never, 1 always, 2 only for a nonzero handle) and from which payload word. -/
def shape (code : Nat) : Nat × Nat × Nat :=
  if code = 3 then (2, 0, 0) else if code = 4 then (4, 1, 5) else if code = 5 then (4, 1, 4)
  else if code = 6 || code = 7 then (1, 1, 5) else if code = 8 then (1, 1, 4)
  else if code = 9 then (1, 1, 3) else if code = 15 then (1, 1, 3) else if code = 19 then (1, 1, 3)
  else if code = 21 || code = 23 || code = 24 then (4, 0, 0) else if code = 22 then (3, 0, 0)
  else if code = 25 then (1, 2, 3) else if code = 26 then (2, 1, 4) else if code = 27 then (2, 0, 0)
  else (1, 0, 0)

/-- `status` as the 64-bit pattern of the signed 32-bit value (`native_code`). -/
def signExt64 (status : Nat) : Nat :=
  if status ≥ 2147483648 then (two64m - (4294967296 - status)) + 1 else status

def takeN : Nat → List Nat → List Nat
  | 0, _ => []
  | _ + 1, [] => []
  | n + 1, x :: r => x :: takeN n r

def padTo (xs : List Nat) (n : Nat) : List Nat := takeN n xs ++ zeroN (n - xs.length)

def words8 : List Nat → List Nat
  | [] => []
  | x :: r => p8 x ++ words8 r

def tallyOf (a : Array Nat) (idx : Nat) : List Nat :=
  [rd64 a idx 0, rd64 a idx 8, rd64 a idx 16, rd64 a idx 24]

/-- The final answer: tag 0, failure, known, word count, `native_code`, the words, the handle puts. -/
def encDone (code : Nat) (a : Array Nat) (d : Done) (tally : List Nat) : List Nat :=
  let sh := shape code
  let nw := sh.1
  let mode := sh.2.1
  let slot := rq a sh.2.2
  let words := padTo d.words nw ++ (if tally.length = 4 then tally else [0, 0, 0, 0])
  let puts := if mode = 0 then [] else if mode = 1 || d.handle ≠ 0 then [(slot, d.handle)] else []
  let putBytes := (match puts with
    | [] => []
    | (s, h) :: _ => p8 s ++ p8 h)
  [0, d.failure, d.known, nw + 4] ++ p8 (signExt64 d.status) ++ words8 words
    ++ [puts.length] ++ putBytes

def earlyAnswer (code : Nat) (a : Array Nat) (f : Nat) : List Nat :=
  encDone code a (Done.mk f 0 0 [] 0) []

/-- Run the body from its record `base`, then close the session. -/
def drive (code : Nat) (a : Array Nat) (base : Nat) (w : Bool) (m n k : Nat) : Nat → List Nat
  | 0 => earlyAnswer code a fFaulted
  | f + 1 =>
    match body code a base k with
    | Step.call op => if base + k = n then op else drive code a base w m n (k + 1) f
    | Step.done d =>
      let closed := n - (base + k)
      if !w then encDone code a d []
      else if closed = 0 then encCall (Call.mk sDestroyMessenger [sc (hv a 0), sc m, sc 0] [] [] [])
      else if closed = 1 then opTallyRead
      else encDone code a d (tallyOf a (base + k + 1))

/-- The next action of the handler of `code`. -/
def runStep (code : Nat) (a : Array Nat) : List Nat :=
  let n := recCount a
  let inst := hv a 0
  let sw := sessionWord code
  let word := rq a sw.2
  let sev := if sw.1 = 1 then lane16 word 0 else u32of word
  let ty := if sw.1 = 1 then lane16 word 1 else u32of (rq a (sw.2 + 1))
  let w := decide (sev ≠ 0)
  if n = 0 then (if inst = 0 then earlyAnswer code a fNotFound else opModule)
  else if rd8 a 0 0 = 0 then earlyAnswer code a fNotFound
  else if !w then drive code a 1 false 0 n 0 16
  else if n = 1 then opProbe [69]
  else if n = 2 then (if rd8 a 1 0 = 0 then earlyAnswer code a fUnsupported else opIProc inst 0)
  else if n = 3 then (if rd8 a 2 0 = 0 then earlyAnswer code a fUnsupported else opIProc inst 1)
  else if n = 4 then (if rd8 a 3 0 = 0 then earlyAnswer code a fUnsupported else opTallyReset)
  else if n = 5 then
    encCall (Call.mk sCreateMessenger [sc inst, bl 0, sc 0, ou 0]
      [(0, p4 1000128004 ++ zeroN 4 ++ zeroN 8 ++ p4 0 ++ p4 sev ++ p4 ty ++ zeroN 4 ++ zeroN 8 ++ zeroN 8)]
      [8] [(0, 32, 3, 0), (0, 40, 4, 0)])
  else
    let st := rd32 a 5 0
    let m := rd64 a 5 4
    if st ≠ 0 || m = 0 then earlyAnswer code a fUnsupported
    else drive code a 6 true m n 0 16

/-- The entry: the next action, as an array of bytes. -/
def submit (code : Nat) (a : Array Nat) : Array Nat := (runStep code a).toArray

end NynPlugin.FxGpu.Sub
