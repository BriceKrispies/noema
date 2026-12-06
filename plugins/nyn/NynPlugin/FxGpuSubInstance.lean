import NynPlugin.FxGpuSubBodies
/-!
# `NynPlugin.FxGpuSubInstance`: codes 1 and 2, create_instance and create_device (WG-6398)

`executors/effect/nyn_effects.c` 1439 (`nyn_effect_vulkan_create_instance`) and 1771 to 2182 (the device
handler).  Neither runs the session of the other codes: the instance handler creates the instance and
chains its messenger into the creation (a watched instance is destroyed before the call ends), the device
handler borrows the instance, watches it through a removable messenger, enumerates, probes features and
builds the pNext chain of the device's creation.  The structures handed to Vulkan are built here, byte for
byte; the C driver only marshals.
-/
namespace NynPlugin.FxGpu.Sub

def layerNames : List (List Nat) :=
  [[86, 75, 95, 76, 65, 89, 69, 82, 95, 75, 72, 82, 79, 78, 79, 83, 95, 118, 97, 108, 105, 100, 97, 116, 105, 111, 110]]

def instanceExtNames : List (List Nat) :=
  [[86, 75, 95, 69, 88, 84, 95, 100, 101, 98, 117, 103, 95, 117, 116, 105, 108, 115],
   [86, 75, 95, 75, 72, 82, 95, 115, 117, 114, 102, 97, 99, 101],
   [86, 75, 95, 75, 72, 82, 95, 119, 105, 110, 51, 50, 95, 115, 117, 114, 102, 97, 99, 101],
   [86, 75, 95, 75, 72, 82, 95, 103, 101, 116, 95, 115, 117, 114, 102, 97, 99, 101, 95, 99, 97, 112, 97, 98, 105, 108, 105, 116, 105, 101, 115, 50],
   [86, 75, 95, 69, 88, 84, 95, 115, 117, 114, 102, 97, 99, 101, 95, 109, 97, 105, 110, 116, 101, 110, 97, 110, 99, 101, 49]]

def deviceExtNames : List (List Nat) :=
  [[86, 75, 95, 75, 72, 82, 95, 115, 119, 97, 112, 99, 104, 97, 105, 110],
   [86, 75, 95, 75, 72, 82, 95, 100, 121, 110, 97, 109, 105, 99, 95, 114, 101, 110, 100, 101, 114, 105, 110, 103],
   [86, 75, 95, 69, 88, 84, 95, 115, 119, 97, 112, 99, 104, 97, 105, 110, 95, 109, 97, 105, 110, 116, 101, 110, 97, 110, 99, 101, 49]]

def sCreateInstance : Nat := 41
def sDestroyInstance : Nat := 55
def sCreateDevice : Nat := 36
def sDestroyDevice : Nat := 52
def sGetDeviceQueue : Nat := 67
def sGetFeatures : Nat := 70
/-- `vkGetPhysicalDeviceFeatures2`, resolved through the instance: a slot outside the loader's table. -/
def sGetFeatures2 : Nat := 89
def sDestroyMessengerSlot : Nat := 51
def sCreateMessenger : Nat := 33
def sGetInstanceProcAddr : Nat := 69

/-- The 64-bit pattern of a signed 32-bit status. -/
def sx64 (status : Nat) : Nat :=
  if status ≥ 2147483648 then (two64m - (4294967296 - status)) + 1 else status

def w8s : List Nat → List Nat
  | [] => []
  | x :: r => p8 x ++ w8s r

def putBytes : List (Nat × Nat) → List Nat
  | [] => []
  | (s, h) :: r => p8 s ++ p8 h ++ putBytes r

def takeN : Nat → List Nat → List Nat
  | 0, _ => []
  | _ + 1, [] => []
  | n + 1, x :: r => x :: takeN n r

def dropN : Nat → List Nat → List Nat
  | 0, xs => xs
  | _ + 1, [] => []
  | n + 1, _ :: r => dropN n r

/-- The end: failure, `native_known`, `native_code`, the words, the handle puts. -/
def encRaw (failure known status : Nat) (words : List Nat) (puts : List (Nat × Nat)) : List Nat :=
  [0, failure, known, words.length] ++ p8 (sx64 status) ++ w8s words ++ [puts.length] ++ putBytes puts

def padStr (s : List Nat) : List Nat := s ++ zeroN (64 - s.length)

/-- The names that the bits of `bits` select, from bit `i` on. -/
def pickNames (bits : Nat) : Nat → List (List Nat) → List (List Nat)
  | _, [] => []
  | i, t :: r => (if bitOf bits i = 1 then [padStr t] else []) ++ pickNames bits (i + 1) r

/-- Fixups pointing slot `k` of the pointer array in blob `arr` at blob `first + k`. -/
def ptrFix (arr first : Nat) : Nat → List (Nat × Nat × Nat × Nat)
  | 0 => []
  | n + 1 => ptrFix arr first n ++ [(arr, 8 * n, 1, first + n)]

def blobsOf : List (List Nat) → List (Nat × List Nat)
  | [] => []
  | x :: r => (0, x) :: blobsOf r

def nth : List Nat → Nat → Nat
  | [], _ => 0
  | x :: _, 0 => x
  | _ :: r, n + 1 => nth r n

def tallyWords4 (a : Array Nat) (idx : Nat) : List Nat :=
  [rd64 a idx 0, rd64 a idx 8, rd64 a idx 16, rd64 a idx 24]

/-! ## Code 1: create_instance -/

def instAnswer (a : Array Nat) (failure known status created retained : Nat) (t : List Nat)
    (handle : Nat) : List Nat :=
  let t4 := if t.length = 4 then t else [0, 0, 0, 0]
  encRaw failure known status
    [created, nth t4 3, nth t4 0, nth t4 1, nth t4 2, retained] [(rq a 5, handle)]

/-- An answer before `vkCreateInstance` is reached: the failure and a zero in the slot, no words. -/
def instEarly (a : Array Nat) (f : Nat) : List Nat := encRaw f 0 0 [] [(rq a 5, 0)]

def instCreate (a : Array Nat) (w : Bool) (lnames enames : List (List Nat)) : List Nat :=
  let lc := lnames.length
  let ec := enames.length
  let sev := u32of (rq a 3)
  let info := p4 1 ++ zeroN 4 ++ zeroN 8 ++ p4 0 ++ zeroN 4 ++ zeroN 8 ++ p4 lc ++ zeroN 4 ++ zeroN 8
    ++ p4 ec ++ zeroN 4 ++ zeroN 8
  let app := p4 0 ++ zeroN 4 ++ zeroN 8 ++ zeroN 8 ++ p4 0 ++ zeroN 4 ++ zeroN 8 ++ p4 0
    ++ p4 (u32of (rq a 2))
  let msg := p4 1000128004 ++ zeroN 4 ++ zeroN 8 ++ p4 0 ++ p4 sev ++ p4 (u32of (rq a 4)) ++ zeroN 4
    ++ zeroN 8 ++ zeroN 8
  let blobs := [(0, info), (0, app), (0, msg), (0, zeroN (8 * lc + 8)), (0, zeroN (8 * ec + 8))]
    ++ blobsOf lnames ++ blobsOf enames
  let fix := (if w then [(0, 8, 1, 2), (2, 32, 3, 0), (2, 40, 4, 0)] else []) ++ [(0, 24, 1, 1)]
    ++ (if lc > 0 then [(0, 40, 1, 3)] else []) ++ (if ec > 0 then [(0, 56, 1, 4)] else [])
    ++ ptrFix 3 5 lc ++ ptrFix 4 (5 + lc) ec
  encCall (Call.mk sCreateInstance [bl 0, sc 0, ou 0] blobs [8] fix)

def runInstance (a : Array Nat) : List Nat :=
  let n := recCount a
  let lbits := rq a 0
  let ebits := rq a 1
  let w := decide (u32of (rq a 3) ≠ 0)
  let lnames := pickNames lbits 0 layerNames
  let enames := pickNames ebits 0 instanceExtNames
  let c := if w then 3 else 2
  if lbits / 2 ≠ 0 || ebits / 32 ≠ 0 then instEarly a fUnsupported
  else if n = 0 then opModule
  else if rd8 a 0 0 = 0 then instEarly a fNotFound
  else if n = 1 then opProbe [sCreateInstance, sDestroyInstance]
  else if rd8 a 1 0 = 0 then instEarly a fNotFound
  else if w && n = 2 then opTallyReset
  else if n = c then instCreate a w lnames enames
  else
    let st := rd32 a c 0
    let inst := rd64 a c 4
    let created := b2n (decide (inst ≠ 0))
    let kept := if w then 0 else inst
    let fin := fun (t : List Nat) =>
      instAnswer a (catOf st) 1 st created (b2n (decide (kept ≠ 0))) t kept
    if !w then fin []
    else if inst ≠ 0 && n = c + 1 then encCall (Call.mk sDestroyInstance [sc inst, sc 0] [] [] [])
    else if n = (if inst ≠ 0 then c + 2 else c + 1) then opTallyRead
    else fin (tallyWords4 a (n - 1))

/-! ## Code 2: create_device -/

def dvAnswer (a : Array Nat) (failure known status dev queue features : Nat) (t : List Nat) : List Nat :=
  let t4 := if t.length = 4 then t else [0, 0, 0, 0]
  encRaw failure known status
    [b2n (decide (dev ≠ 0)), nth t4 0, nth t4 1, nth t4 2, nth t4 3, features]
    [(rq a 4, dev), (rq a 5, queue)]

/-- Close the watch (if any) after `pos` records, and answer. -/
def dvEnd (a : Array Nat) (n pos watcher failure known status dev queue features : Nat) : List Nat :=
  if watcher = 0 then dvAnswer a failure known status dev queue features []
  else if n = pos then
    encCall (Call.mk sDestroyMessengerSlot [sc (hv a 0), sc watcher, sc 0] [] [] [])
  else if n = pos + 1 then opTallyRead
  else dvAnswer a failure known status dev queue features (tallyWords4 a (pos + 1))

def features2Blob : List Nat := p4 1000059000 ++ zeroN 4 ++ zeroN 8 ++ zeroN 220 ++ zeroN 4

/-- A chain structure: sType, pNext (a fixup), zeros to `size`. -/
def chainBlob (stype size : Nat) : List Nat := p4 stype ++ zeroN 4 ++ zeroN 8 ++ zeroN (size - 16)

/-- `vkGetPhysicalDeviceFeatures2` over a features2 head chained to one structure `chain`; both returned
when `retHead`. -/
def f2Call (a : Array Nat) (phys : Nat) (retHead : Nat) (chain : List Nat) : List Nat :=
  encCall (Call.mk sGetFeatures2 [sc (hv a 0), sc phys, bl 0] [(retHead, features2Blob), (1, chain)] [] [(0, 8, 1, 1)])

def v12Bits (a : Array Nat) (idx : Nat) : Nat :=
  let f := fun (off bit : Nat) => if rd32 a idx (244 + off) = 1 then bit else 0
  f 36 2 + f 52 4 + f 132 8 + f 124 16 + f 128 32 + f 72 64 + f 76 128 + f 80 256

def coreBit (a : Array Nat) (idx i bit : Nat) : Nat := if rd32 a idx (20 + 4 * i) = 1 then bit else 0

def setU32At (xs : List Nat) (i v : Nat) : List Nat := takeN i xs ++ p4 v ++ dropN (i + 4) xs

/-- The enabled-features array after `nyn_vk_device_features` and the core optionals. -/
def enabledFeatures (a : Array Nat) (haveF1 : Bool) (f1 : Nat) (haveF2 : Bool) (f2 : Nat) : List Nat :=
  let z := zeroN 220
  let aniso := if haveF1 && rd32 a f1 80 = 1 then setU32At z 76 1 else z
  let md := if haveF1 && rd32 a f1 40 = 1 && rd32 a f1 44 = 1
    then setU32At (setU32At aniso 36 1) 40 1 else aniso
  let e1 := if haveF2 && rd32 a f2 (20 + 4 * 40) = 1 then setU32At md 160 1 else md
  let e2 := if haveF2 && rd32 a f2 (20 + 4 * 29) = 1 then setU32At e1 116 1 else e1
  let e3 := if haveF2 && rd32 a f2 (20 + 4 * 32) = 1 then setU32At e2 128 1 else e2
  if haveF2 && rd32 a f2 (20 + 4 * 31) = 1 then setU32At e3 124 1 else e3

structure DvPlan where
  phys : Nat
  qf : Nat
  bits : Nat
  demote : Bool
  e12 : Bool
  optional : Nat
  enabled : List Nat

def deviceCreate (p : DvPlan) : List Nat :=
  let names := pickNames p.bits 0 deviceExtNames
  let ec := names.length
  let dyn := decide (bitOf p.bits 1 = 1)
  let mnt := decide (bitOf p.bits 2 = 1)
  let c0 := 5 + ec
  -- blobs c0: dynamic rendering, c0 + 1: maintenance, c0 + 2: demote, c0 + 3: vulkan 1.2 features
  let p0 := if dyn then c0 else if mnt then c0 + 1 else 0
  let p1 := if p.demote then c0 + 2 else p0
  let top := if p.e12 then c0 + 3 else p1
  let info := p4 3 ++ zeroN 4 ++ zeroN 8 ++ p4 0 ++ p4 1 ++ zeroN 8 ++ p4 0 ++ zeroN 4 ++ zeroN 8
    ++ p4 ec ++ zeroN 4 ++ zeroN 8 ++ zeroN 8
  let queue := p4 2 ++ zeroN 4 ++ zeroN 8 ++ p4 0 ++ p4 p.qf ++ p4 1 ++ zeroN 4 ++ zeroN 8
  let rend := p4 1000044003 ++ zeroN 4 ++ zeroN 8 ++ p4 1 ++ zeroN 4
  let mn := p4 1000275000 ++ zeroN 4 ++ zeroN 8 ++ p4 1 ++ zeroN 4
  let dm := p4 1000276000 ++ zeroN 4 ++ zeroN 8 ++ p4 1 ++ zeroN 4
  let e12 := p4 51 ++ zeroN 4 ++ zeroN 8 ++ zeroN 192
  let blobs := [(0, info), (0, queue), (0, p4 1065353216 ++ zeroN 4), (0, p.enabled),
      (0, zeroN (8 * ec + 8))] ++ blobsOf names ++ [(0, rend), (0, mn), (0, dm), (0, e12)]
  let fix := [(0, 24, 1, 1), (1, 32, 1, 2), (0, 64, 1, 3)]
    ++ (if top ≠ 0 then [(0, 8, 1, top)] else [])
    ++ (if ec > 0 then [(0, 56, 1, 4)] else [])
    ++ ptrFix 4 5 ec
    ++ (if dyn && mnt then [(c0, 8, 1, c0 + 1)] else [])
    ++ (if p.demote && p0 ≠ 0 then [(c0 + 2, 8, 1, p0)] else [])
    ++ (if p.e12 && p1 ≠ 0 then [(c0 + 3, 8, 1, p1)] else [])
  encCall (Call.mk sCreateDevice [sc p.phys, bl 0, sc 0, ou 0] blobs [8] fix)

def dvAfterFam (a : Array Nat) (n bits qf watcher pos3 phys : Nat) : List Nat :=
  let inst := hv a 0
  let mnt := decide (bitOf bits 2 = 1)
  let ending := fun (pos f : Nat) => dvEnd a n pos watcher f 0 0 0 0 0
  if n = pos3 then opIProc inst 2
  else
    let have2 := decide (rd8 a pos3 0 ≠ 0)
    let p4 := pos3 + 1
    if mnt && !have2 then ending p4 fUnsupported
    else if mnt && n = p4 then f2Call a phys 0 (chainBlob 1000275000 24)
    else if mnt && rd32 a p4 20 ≠ 1 then ending (p4 + 1) fUnsupported
    else
      let p5 := p4 + b2n mnt
      if have2 && n = p5 then f2Call a phys 0 (chainBlob 1000276000 24)
      else
        let demote := have2 && decide (rd32 a p5 20 = 1)
        let p6 := p5 + b2n have2
        if n = p6 then opIProc inst 3
        else
          let have1 := decide (rd8 a p6 0 ≠ 0)
          let p7 := p6 + 1
          if have1 && n = p7 then encCall (Call.mk sGetFeatures [sc phys, ou 0] [] [220] [])
          else
            let p8 := p7 + b2n have1
            if have2 && n = p8 then f2Call a phys 1 (chainBlob 51 208)
            else
              let p9 := p8 + b2n have2
              let v12 := if have2 then v12Bits a p8 else 0
              let optional := if have2
                then v12 + coreBit a p8 40 1 + coreBit a p8 29 512 + coreBit a p8 32 1024 + coreBit a p8 31 2048
                else 0
              if n = p9 then
                deviceCreate ⟨phys, qf, bits, demote, decide (v12 ≠ 0), optional,
                  enabledFeatures a have1 p7 have2 p8⟩
              else
                let cst := rd32 a p9 0
                let cdev := rd64 a p9 4
                if cst ≠ 0 || cdev = 0 then
                  dvEnd a n (p9 + 1) watcher (if cst ≠ 0 then catOf cst else fFaulted) 1 cst 0 0 0
                else if n = p9 + 1 then
                  encCall (Call.mk sGetDeviceQueue [sc cdev, sc qf, sc 0, ou 0] [] [8] [])
                else
                  let q := rd64 a (p9 + 1) 4
                  if q = 0 then
                    (if n = p9 + 2 then encCall (Call.mk sDestroyDevice [sc cdev, sc 0] [] [] [])
                     else dvEnd a n (p9 + 3) watcher fFaulted 1 0 0 0 optional)
                  else dvEnd a n (p9 + 2) watcher fNone 1 0 cdev q optional

def dvMain (a : Array Nat) (n bits idx qf p watcher : Nat) : List Nat :=
  let ending := fun (pos f : Nat) => dvEnd a n pos watcher f 0 0 0 0 0
  if n > p && rd32 a p 0 ≠ 0 then ending (p + 1) (catOf (rd32 a p 0))
  else if n > p + 1 && rd32 a (p + 1) 0 ≠ 0 && rd32 a (p + 1) 0 ≠ 5 then ending (p + 2) (catOf (rd32 a (p + 1) 0))
  else
  match physAt a p 0 (if n ≤ p then 0 else 1) idx with
  | Ph.fail f => ending (p + 1) f
  | Ph.ok _ => ending (p + 1) fFaulted
  | Ph.call op =>
    if n ≤ p + 1 then op
    else
      match physAt a p 0 2 idx with
      | Ph.fail f => ending (p + 2) f
      | Ph.call _ => ending (p + 2) fFaulted
      | Ph.ok phys =>
        if n = p + 2 then
          encCall (Call.mk sGetQueueFamilyProperties [sc phys, ou 0, sc 0] [] [4] [])
        else if qf ≥ rd32 a (p + 2) 4 then ending (p + 3) fNotFound
        else dvAfterFam a n bits qf watcher (p + 3) phys

def runDevice (a : Array Nat) : List Nat :=
  let n := recCount a
  let bits := rq a 3
  let inst := hv a 0
  let sev := u32of (rq a 6)
  let w := decide (sev ≠ 0)
  let idx := u32of (rq a 1)
  let qf := u32of (rq a 2)
  let mnt := decide (bitOf bits 2 = 1)
  let early := fun (f : Nat) => dvAnswer a f 0 0 0 0 0 []
  if bits / 8 ≠ 0 || (mnt && bitOf bits 0 = 0) then early fUnsupported
  else if inst = 0 then early fNotFound
  else if n = 0 then opModule
  else if rd8 a 0 0 = 0 then early fNotFound
  else if n = 1 then opProbe [sEnumeratePhysicalDevices, sGetQueueFamilyProperties, sCreateDevice, sDestroyDevice,
      sGetDeviceQueue, sGetInstanceProcAddr]
  else if rd8 a 1 0 = 0 then early fNotFound
  else if w && n = 2 then opIProc inst 0
  else if w && n = 3 then (if rd8 a 2 0 = 0 then early fUnsupported else opIProc inst 1)
  else if w && n = 4 then (if rd8 a 3 0 = 0 then early fUnsupported else opTallyReset)
  else if w && n = 5 then
    encCall (Call.mk sCreateMessenger [sc inst, bl 0, sc 0, ou 0]
      [(0, p4 1000128004 ++ zeroN 4 ++ zeroN 8 ++ p4 0 ++ p4 sev ++ p4 (u32of (rq a 7)) ++ zeroN 4
        ++ zeroN 8 ++ zeroN 8)] [8] [(0, 32, 3, 0), (0, 40, 4, 0)])
  else
    let watcher := if w then rd64 a 5 4 else 0
    if w && (rd32 a 5 0 ≠ 0 || watcher = 0) then early fUnsupported
    else
      let p := if w then 6 else 2
      dvMain a n bits idx qf p watcher

end NynPlugin.FxGpu.Sub
