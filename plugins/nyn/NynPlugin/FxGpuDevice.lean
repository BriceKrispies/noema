import NynPlugin.FxGpuRender
import NynPlugin.FxGpuGraph
/-!
# `NynPlugin.FxGpuDevice`: the pure parts of nyn's device family, as Noema definitions (WG-6309, G1)

The device family (`executors/effect/nyn_effect_device_*.h`) is mostly Vulkan work; its pure parts are
here: the payload length each command needs (`nyn_dv_payload_need`), the closed format table
(`nyn_dv_format_of`), SHA-256 (`nyn_dv_sha256`) and the SPIR-V scan with its capability table
(`nyn_dv_spv_scan_words`).  Written in the ingest subset, compiled by the Noema C backend.
-/
namespace NynPlugin.FxGpu

/-- `nyn_dv_payload_need`: the payload bytes a command kind needs at least, or `2 ^ 32 - 1`. -/
def payloadNeed (kind : Nat) : Nat :=
  if kind = 1 then 8 else if kind = 2 then 16 else if kind = 3 then 8 else if kind = 4 then 40
  else if kind = 5 then 24 else if kind = 6 then 40 else if kind = 7 then 8 else if kind = 20 then 24
  else if kind = 27 then 40 else if kind = 28 then 40 else if kind = 44 then 32
  else if kind = 21 then 32 else if kind = 22 then 8 else if kind = 23 then 8
  else if kind = 24 then 28 else if kind = 25 then 16 else if kind = 26 then 8
  else if kind = 36 then 16 else if kind = 37 then 40 else if kind = 38 then 64
  else if kind = 39 then 40 else if kind = 41 then 16 else 4294967295

/-- `nyn_dv_format_of`: bytes a texel, depth flag and `VkFormat` of a format code, or none. -/
def formatRow (code : Nat) : Option (Nat × Nat × Nat) :=
  if code = 1 then some (1, 0, 9) else if code = 2 then some (2, 0, 16)
  else if code = 3 then some (4, 0, 37) else if code = 4 then some (4, 0, 43)
  else if code = 5 then some (4, 0, 44) else if code = 6 then some (4, 0, 50)
  else if code = 7 then some (2, 0, 70) else if code = 8 then some (4, 0, 77)
  else if code = 9 then some (4, 0, 100) else if code = 10 then some (4, 0, 98)
  else if code = 11 then some (8, 0, 97) else if code = 12 then some (4, 1, 126)
  else none

/-! ## SHA-256 -/

def two32m : Nat := 4294967296
def not32 (x : Nat) : Nat := two32m - 1 - x
def and32 (a b : Nat) : Nat := band 32 a b
def xor32 (a b : Nat) : Nat := bxor 32 a b
def rotr32 (x k : Nat) : Nat := x / pow2 k + (x % pow2 k) * pow2 (32 - k)
def shr32 (x k : Nat) : Nat := x / pow2 k
def add32 (a b : Nat) : Nat := (a + b) % two32m

def shaK : Array Nat := #[1116352408, 1899447441, 3049323471, 3921009573, 961987163, 1508970993, 2453635748, 2870763221, 3624381080, 310598401, 607225278, 1426881987, 1925078388, 2162078206, 2614888103, 3248222580, 3835390401, 4022224774, 264347078, 604807628, 770255983, 1249150122, 1555081692, 1996064986, 2554220882, 2821834349, 2952996808, 3210313671, 3336571891, 3584528711, 113926993, 338241895, 666307205, 773529912, 1294757372, 1396182291, 1695183700, 1986661051, 2177026350, 2456956037, 2730485921, 2820302411, 3259730800, 3345764771, 3516065817, 3600352804, 4094571909, 275423344, 430227734, 506948616, 659060556, 883997877, 958139571, 1322822218, 1537002063, 1747873779, 1955562222, 2024104815, 2227730452, 2361852424, 2428436474, 2756734187, 3204031479, 3329325298]

/-- The 16 big-endian words of the block at byte offset `off` of `m`. -/
def blockWords (m : Array Nat) (off : Nat) : List Nat :=
  (List.range 16).map fun t =>
    m.getD (off + 4 * t) 0 * 16777216 + m.getD (off + 4 * t + 1) 0 * 65536
      + m.getD (off + 4 * t + 2) 0 * 256 + m.getD (off + 4 * t + 3) 0

/-- The message schedule: `w` holds words `0 .. n - 1`, grown to 64. -/
def schedule (w : Array Nat) : Nat → Array Nat
  | 0 => w
  | f + 1 =>
    if w.size ≥ 64 then w
    else
      let t := w.size
      let w15 := w.getD (t - 15) 0
      let w2 := w.getD (t - 2) 0
      let s0 := xor32 (xor32 (rotr32 w15 7) (rotr32 w15 18)) (shr32 w15 3)
      let s1 := xor32 (xor32 (rotr32 w2 17) (rotr32 w2 19)) (shr32 w2 10)
      let v := add32 (add32 (w.getD (t - 16) 0) s0) (add32 (w.getD (t - 7) 0) s1)
      schedule (w.push v) f

/-- The 64 rounds over the state `[a, b, c, d, e, f, g, h]`. -/
def shaRounds (w : Array Nat) (st : Array Nat) : Nat → Array Nat
  | 0 => st
  | k + 1 =>
    let t := 64 - (k + 1)
    let a := st.getD 0 0
    let b := st.getD 1 0
    let c := st.getD 2 0
    let d := st.getD 3 0
    let e := st.getD 4 0
    let f := st.getD 5 0
    let g := st.getD 6 0
    let h := st.getD 7 0
    let s1 := xor32 (xor32 (rotr32 e 6) (rotr32 e 11)) (rotr32 e 25)
    let ch := xor32 (and32 e f) (and32 (not32 e) g)
    let t1 := add32 (add32 (add32 h s1) (add32 ch (shaK.getD t 0))) (w.getD t 0)
    let s0 := xor32 (xor32 (rotr32 a 2) (rotr32 a 13)) (rotr32 a 22)
    let mj := xor32 (xor32 (and32 a b) (and32 a c)) (and32 b c)
    shaRounds w #[add32 t1 (add32 s0 mj), a, b, c, add32 d t1, e, f, g] k

def addState (x y : Array Nat) : Array Nat :=
  ((List.range 8).map fun i => add32 (x.getD i 0) (y.getD i 0)).toArray

/-- The state after the blocks of `m` from byte offset `off`, `n` blocks. -/
def shaBlocks (m : Array Nat) (st : Array Nat) (off : Nat) : Nat → Array Nat
  | 0 => st
  | n + 1 =>
    let w := schedule (blockWords m off).toArray 64
    shaBlocks m (addState st (shaRounds w st 64)) (off + 64) n

def shaInit : Array Nat :=
  #[1779033703, 3144134277, 1013904242, 2773480762, 1359893119, 2600822924, 528734635, 1541459225]

/-- The padded message: the bytes, `0x80`, zeros, and the bit length in 8 big-endian bytes. -/
def shaPad (b : List Nat) : List Nat :=
  let rest := b.length % 64
  let zeros := if rest < 56 then 55 - rest else 119 - rest
  let bits := b.length * 8
  b ++ [128] ++ List.replicate zeros 0 ++ (List.range 8).map (fun i => (bits / pow2 (8 * (7 - i))) % 256)

def hexByteText (n : Nat) : String := hexByte n

def wordHex (x : Nat) : String :=
  String.append (String.append (hexByteText (x / 16777216)) (hexByteText ((x / 65536) % 256)))
    (String.append (hexByteText ((x / 256) % 256)) (hexByteText (x % 256)))

def stateHex (st : Array Nat) : String := String.join ((List.range 8).map fun i => wordHex (st.getD i 0))

/-- `nyn_dv_sha256` of `b`, as 64 hex digits. -/
def sha256Hex (b : List Nat) : String :=
  let m := (shaPad b).toArray
  stateHex (shaBlocks m shaInit 0 (m.size / 64))

/-! ## The SPIR-V scan -/

/-- The capability table: `capability * 256 + feature id`, feature 255 for no feature. -/
def capRows : Array Nat :=
  #[255, 511, 2339, 2581, 2838, 3106, 5655, 6411, 7183, 7440, 7697, 7954, 8211, 8468, 8705, 8963, 10020, 11263, 11519, 11521, 12031, 12287, 12556, 13055, 13311, 14093, 14350, 15871, 16127, 16383, 16639, 16895, 17151, 17407, 17663, 1133342, 1134872, 1135129, 1135386, 1135643, 1136924, 1137181, 1138719, 1138976, 1139233, 1143551, 1357311, 1357354, 1358373, 1358630, 1358887, 1359144, 1368364, 1377069]

/-- The features of the rows of capability `cap`, added to `mask`; and whether any row exists. -/
def capScan (cap : Nat) : Nat → Nat → Nat → Nat
  | 0, mask, found => mask * 2 + found
  | i + 1, mask, found =>
    let r := capRows.getD (capRows.size - (i + 1)) 0
    if r / 256 = cap then
      capScan cap i (if r % 256 = 255 || bitOf mask (r % 256) = 1 then mask else mask + pow2 (r % 256)) 1
    else capScan cap i mask found

/-- The name bytes of an entry point: from byte offset `off`, `room` bytes, stopping at a zero byte or
after 127 characters. -/
def nameCharsFuel (b : Array Nat) (off room idx : Nat) : Nat → List Nat
  | 0 => []
  | f + 1 =>
    if idx < room && b.getD (off + idx) 0 ≠ 0 && idx + 1 < 128 then
      b.getD (off + idx) 0 :: nameCharsFuel b off room (idx + 1) f
    else []

structure Spv where
  features : Nat
  unknown : Nat
  entry : List Nat
  model : Nat
  named : Nat

/-- The scan state at word `at` with `fuel`; `none` when malformed. -/
def spvLoop (b : Array Nat) (count : Nat) (s : Spv) : Nat → Nat → Option Spv
  | 0, _ => none
  | f + 1, p =>
    if p ≥ count then some s
    else
      let w := u32at b (4 * p)
      let opcode := w % 65536
      let length := w / 65536
      if length = 0 || p + length > count then none
      else if opcode = 17 && length = 2 then
        let cap := u32at b (4 * (p + 1))
        let sc := capScan cap capRows.size s.features 0
        let unk := if sc % 2 = 0 && s.unknown = 0 then cap + 1 else s.unknown
        spvLoop b count (Spv.mk (sc / 2) unk s.entry s.model s.named) f (p + length)
      else if opcode = 15 && s.named = 0 && length ≥ 4 then
        let room := (length - 3) * 4
        let nameAt := 4 * (p + 3)
        let name := nameCharsFuel b nameAt room 0 128
        let idx := name.length
        let ended := if idx < room && b.getD (nameAt + idx) 0 = 0 then 1 else 0
        spvLoop b count (Spv.mk s.features s.unknown name (u32at b (4 * (p + 1))) ended) f (p + length)
      else spvLoop b count s f (p + length)

/-- The scan of the words of `b`: `1` when malformed, else `0:features:unknown:model:entry hex`. -/
def spvScanText (b : Array Nat) : String :=
  let count := b.size / 4
  if count < 5 || u32at b 0 ≠ 119734787 then "1"
  else
    match spvLoop b count (Spv.mk 0 0 [] 0 0) (count + 1) 5 with
    | none => "1"
    | some s =>
      if s.named = 1 then
        String.append "0:" (String.append (Nat.repr s.features) (String.append ":"
          (String.append (Nat.repr s.unknown) (String.append ":" (String.append (Nat.repr s.model)
            (String.append ":" (String.join (s.entry.map hexByteText))))))))
      else "1"

end NynPlugin.FxGpu
