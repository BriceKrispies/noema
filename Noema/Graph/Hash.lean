import Noema.Graph.Canon
import Noema.Graph.FastBytes
/-!
# Content identity

Pure SHA-256 (FIPS 180-4) over bytes, and the content identifiers built from it.

**Hashing assumption.**  A `ContentId` is an *index*, never evidence of equality:
the authority on whether two objects are equal is comparison of their canonical
encodings (`sameContent`, `sameContent_iff`), which is injective
(`Noema.Canon.encObject_injective`).  SHA-256 is assumed collision resistant only
for the purposes of fast lookup and deduplication; a hash collision is detected
(and harmless) because candidates are confirmed with `sameContent`.

The implementation is a direct transcription of the standard on `ByteArray` /
`Array UInt32`; its correctness is checked against the NIST test vectors at
compile time (`#guard`), not proved.
-/
namespace Noema.Hash
open Noema.Canon

/-- Round constants: first 32 bits of the fractional parts of the cube roots of
the first 64 primes. -/
def K : Array UInt32 := #[
  0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
  0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
  0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
  0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
  0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
  0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
  0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
  0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2]

/-- Initial hash value. -/
def H0 : Array UInt32 :=
  #[0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19]

def rotr (x : UInt32) (n : UInt32) : UInt32 := (x >>> n) ||| (x <<< (32 - n))

/-- The eight working registers (or, between blocks, the hash state `H`). -/
structure Regs where
  a : UInt32
  b : UInt32
  c : UInt32
  d : UInt32
  e : UInt32
  f : UInt32
  g : UInt32
  h : UInt32

/-- Initial hash value `H0` as registers. -/
def initRegs : Regs := ⟨0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
  0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19⟩

/-- Byte `i` of `data` as a `UInt32`, indexed with a proof (no `.data` projection,
which would copy the whole array on every access).  Out-of-range reads give `0`;
they never occur for padded blocks. -/
@[inline] def byteAt (data : ByteArray) (i : Nat) : UInt32 :=
  if h : i < data.size then (data[i]'h).toUInt32 else 0

/-- Big-endian 32-bit word starting at byte `i`. -/
@[inline] def be32 (data : ByteArray) (i : Nat) : UInt32 :=
  (byteAt data i <<< 24) ||| (byteAt data (i + 1) <<< 16) ||| (byteAt data (i + 2) <<< 8)
    ||| byteAt data (i + 3)

/-- Append the 16 big-endian words of the block at `off` (`t` is the next index). -/
def loadWords (data : ByteArray) (off : Nat) : Nat → Nat → Array UInt32 → Array UInt32
  | 0, _, w => w
  | n + 1, t, w => loadWords data off n (t + 1) (w.push (be32 data (off + 4 * t)))

@[inline] private def extendAt (t : Nat) (w : Array UInt32) : Array UInt32 :=
  let x := w[t - 15]?.getD 0
  let y := w[t - 2]?.getD 0
  let s0 := rotr x 7 ^^^ rotr x 18 ^^^ (x >>> 3)
  let s1 := rotr y 17 ^^^ rotr y 19 ^^^ (y >>> 10)
  w.push ((w[t - 16]?.getD 0) + s0 + (w[t - 7]?.getD 0) + s1)

/-- Extend the message schedule from 16 to 64 words (`t` is the next index). -/
def expandWords : Nat → Nat → Array UInt32 → Array UInt32
  | 0, _, w => w
  | n + 1, t, w => expandWords n (t + 1) (extendAt t w)

/-- One round of the compression function with round constant plus schedule word `kw`. -/
@[inline] def sha256Step (r : Regs) (kw : UInt32) : Regs :=
  let s1 := rotr r.e 6 ^^^ rotr r.e 11 ^^^ rotr r.e 25
  let ch := (r.e &&& r.f) ^^^ ((~~~r.e) &&& r.g)
  let t1 := r.h + s1 + ch + kw
  let s0 := rotr r.a 2 ^^^ rotr r.a 13 ^^^ rotr r.a 22
  let maj := (r.a &&& r.b) ^^^ (r.a &&& r.c) ^^^ (r.b &&& r.c)
  let t2 := s0 + maj
  ⟨t1 + t2, r.a, r.b, r.c, r.d + t1, r.e, r.f, r.g⟩

/-- Run `n` rounds starting at round index `t`. -/
def sha256Rounds (w : Array UInt32) : Nat → Nat → Regs → Regs
  | 0, _, r => r
  | n + 1, t, r => sha256Rounds w n (t + 1) (sha256Step r ((K[t]?.getD 0) + (w[t]?.getD 0)))

/-- Process the 64-byte block of `data` starting at `off`. -/
def compress (h : Regs) (data : ByteArray) (off : Nat) : Regs :=
  let w := expandWords 48 16 (loadWords data off 16 0 #[])
  let r := sha256Rounds w 64 0 h
  ⟨h.a + r.a, h.b + r.b, h.c + r.c, h.d + r.d, h.e + r.e, h.f + r.f, h.g + r.g, h.h + r.h⟩

@[inline] private def stepAt (w : Array UInt32) (i : Nat) (s : Regs) : Regs :=
  sha256Step s ((K[i]?.getD 0) + (w[i]?.getD 0))

/-- Group eight successive rounds so the compiler can keep the intermediate
registers local. The schedule, round count and constants are unchanged. -/
@[inline] private def runEight (w : Array UInt32) (t : Nat) (r : Regs) : Regs :=
  let s := stepAt w (t + 3) (stepAt w (t + 2) (stepAt w (t + 1) (stepAt w t r)))
  stepAt w (t + 7) (stepAt w (t + 6) (stepAt w (t + 5) (stepAt w (t + 4) s)))

private def groupedRounds (w : Array UInt32) : Nat → Nat → Regs → Regs
  | 0, _, r => r
  | n + 1, t, r => groupedRounds w n (t + 8) (runEight w t r)

private theorem groupedRounds_eq (w : Array UInt32) (n t : Nat) (r : Regs) :
    sha256Rounds w (8 * n) t r = groupedRounds w n t r := by
  induction n generalizing t r with
  | zero => rfl
  | succ n ih =>
    rw [Nat.mul_succ, groupedRounds, ← ih]
    rfl

/-- Fill consecutive groups with fixed schedule indices. -/
@[inline] private def extendEight (t : Nat) (w : Array UInt32) : Array UInt32 :=
  w |> extendAt t |> extendAt (t+1) |> extendAt (t+2) |> extendAt (t+3)
    |> extendAt (t+4) |> extendAt (t+5) |> extendAt (t+6) |> extendAt (t+7)

private def schedule (w : Array UInt32) : Array UInt32 :=
  w |> extendEight 16 |> extendEight 24 |> extendEight 32
    |> extendEight 40 |> extendEight 48 |> extendEight 56

private theorem schedule_eq (w : Array UInt32) : expandWords 48 16 w = schedule w := by
  have eight (i n : Nat) (a : Array UInt32) :
      expandWords (n + 8) i a = expandWords n (i + 8) (extendEight i a) := by
    simp only [expandWords, extendEight]
    <;> rfl
  unfold schedule
  rw [eight 16 40, eight 24 32, eight 32 24, eight 40 16, eight 48 8, eight 56 0]
  rfl

/-- Expose constant indices to the native compiler, keeping the same grouped rounds. -/
private def fixedRounds (w : Array UInt32) (h : Regs) : Regs :=
  h |> runEight w 0 |> runEight w 8 |> runEight w 16 |> runEight w 24
    |> runEight w 32 |> runEight w 40 |> runEight w 48 |> runEight w 56

private theorem fixedRounds_eq (w : Array UInt32) (h : Regs) :
    fixedRounds w h = groupedRounds w 8 0 h := by rfl

/-- Preallocate the schedule, then use fixed indices for all 64 rounds.
The original round-by-round specification remains the reference. -/
def blockPass (h : Regs) (data : ByteArray) (off : Nat) : Regs :=
  let w := schedule (loadWords data off 16 0 (Array.mkEmpty 64))
  let r := fixedRounds w h
  ⟨h.a + r.a, h.b + r.b, h.c + r.c, h.d + r.d, h.e + r.e, h.f + r.f, h.g + r.g, h.h + r.h⟩

@[csimp] theorem compress_eq_blockPass : @compress = @blockPass := by
  funext h data off
  simp only [compress, blockPass, fixedRounds_eq, ← groupedRounds_eq, schedule_eq]
  <;> rfl

/-- Compress `n` consecutive blocks of the padded message `msg` from offset `off`. -/
def hashBlocks (msg : ByteArray) : Nat → Nat → Regs → Regs
  | 0, _, h => h
  | n + 1, off, h => hashBlocks msg n (off + 64) (compress h msg off)

/-- Message padding: `0x80`, zeros up to 56 mod 64, then the bit length as 64-bit big endian. -/
def pad (data : ByteArray) : ByteArray := Id.run do
  let len := data.size
  let mut out := data.push 0x80
  for _ in [0:(55 + 64 - len % 64) % 64] do
    out := out.push 0
  let bits := len * 8
  for i in [0:8] do
    out := out.push (UInt8.ofNat (bits / 2 ^ (8 * (7 - i)) % 256))
  return out

/-- Big-endian bytes of the eight hash words. -/
def pushWordBE (out : ByteArray) (x : UInt32) : ByteArray :=
  out.push (x >>> 24).toUInt8 |>.push (x >>> 16).toUInt8 |>.push (x >>> 8).toUInt8
    |>.push x.toUInt8

def digestOf (r : Regs) : ByteArray :=
  let ws : List UInt32 := [r.a, r.b, r.c, r.d, r.e, r.f, r.g, r.h]
  ws.foldl pushWordBE ByteArray.empty

/-- SHA-256 digest (32 bytes).  Linear in the input length: the message is padded once,
then each 64-byte block is compressed in place (no per-byte copies). -/
def sha256 (data : ByteArray) : ByteArray :=
  let msg := pad data
  digestOf (hashBlocks msg (msg.size / 64) 0 initRegs)

/-! ### Bounded, proof-carrying prefix reuse

Only complete blocks may be shared. A candidate must supply the exact bytes
of those blocks. No digest, length, or transaction metadata can substitute
for their comparison. Padding is computed from the new byte string. -/

private theorem byteAt_prefix (msg : ByteArray) (stop i : Nat)
    (hi : i < stop) (hs : stop ≤ msg.size) :
    byteAt (msg.extract 0 stop) i = byteAt msg i := by
  have h : i < (msg.extract 0 stop).size := by
    rw [ByteArray.size_extract]; omega
  simp only [byteAt, h, Nat.lt_of_lt_of_le hi hs, ↓reduceDIte, ByteArray.getElem_extract, Nat.zero_add]

private theorem word_prefix (msg : ByteArray) (stop i : Nat)
    (hi : i + 4 ≤ stop) (hs : stop ≤ msg.size) :
    be32 (msg.extract 0 stop) i = be32 msg i := by
  unfold be32
  rw [byteAt_prefix msg stop i (by omega) hs, byteAt_prefix msg stop (i+1) (by omega) hs,
    byteAt_prefix msg stop (i+2) (by omega) hs, byteAt_prefix msg stop (i+3) (by omega) hs]

private theorem load_prefix (msg : ByteArray) (stop off n t : Nat) (w : Array UInt32)
    (hi : off + 4 * (t + n) ≤ stop) (hs : stop ≤ msg.size) :
    loadWords (msg.extract 0 stop) off n t w = loadWords msg off n t w := by
  induction n generalizing t w with
  | zero => rfl
  | succ n ih =>
    rw [loadWords, loadWords, word_prefix msg stop (off + 4*t) (by omega) hs]
    exact ih (t+1) _ (by omega)

private theorem blocks_prefix (msg : ByteArray) (stop n off : Nat) (h : Regs)
    (hi : off + 64*n ≤ stop) (hs : stop ≤ msg.size) :
    hashBlocks (msg.extract 0 stop) n off h = hashBlocks msg n off h := by
  induction n generalizing off h with
  | zero => rfl
  | succ n ih =>
    have he : compress h (msg.extract 0 stop) off = compress h msg off := by
      unfold compress
      rw [load_prefix msg stop off 16 0 #[] (by omega) hs]
    rw [hashBlocks, hashBlocks, he]
    exact ih (off+64) _ (by omega)

private theorem blocks_split (msg : ByteArray) (n m off : Nat) (h : Regs) :
    hashBlocks msg (m + n) off h =
      hashBlocks msg m (off + 64*n) (hashBlocks msg n off h) := by
  induction n generalizing off h with
  | zero => rfl
  | succ n ih =>
    rw [Nat.add_succ, hashBlocks, ih, hashBlocks]
    rw [show off + 64*(n+1) = off + 64 + 64*n by omega]

/-- The state at a complete-block boundary is a theorem about the stored
bytes. This is an in-memory value, never a trusted field of a database. -/
structure Checkpoint where
  bytes : ByteArray
  state : Thunk Regs
  exactState : state.get = hashBlocks bytes (bytes.size / 64) 0 initRegs

private def fromBytes (b : ByteArray) : Checkpoint :=
  ⟨b, Thunk.mk fun _ => hashBlocks b (b.size / 64) 0 initRegs, rfl⟩

private def capture (b : ByteArray) (old : Option Checkpoint) : Checkpoint :=
  match old with
  | none => fromBytes b
  | some c => if c.bytes = b then c else fromBytes b

private theorem capture_eq (b : ByteArray) (old : Option Checkpoint) :
    capture b old = fromBytes b := by
  cases old with
  | none => rfl
  | some c =>
    rcases c with ⟨bytes, state, exactState⟩
    have hs : state = Thunk.mk (fun _ => hashBlocks bytes (bytes.size / 64) 0 initRegs) :=
      Thunk.ext exactState
    subst hs
    by_cases h : bytes = b
    · subst bytes; simp [capture, fromBytes]
    · simp [capture, h]

/-- Retain at most 16 KiB per revision. An unchanged prefix shares the
checkpoint itself. A length change anywhere is still reflected by padding. -/
private def prefixBlocks (msg : ByteArray) := min 256 (msg.size / 128)

def checkpoint (data : ByteArray) : Checkpoint :=
  let msg := pad data
  fromBytes (msg.extract 0 (64 * prefixBlocks msg))

/-- Compare a bounded sample while building a listing, sharing the lazy state
when possible. No candidate has to run its hash to participate. -/
def remember (data : ByteArray) (old : Option Checkpoint) :
    { q : Checkpoint // q = checkpoint data } :=
  let msg := pad data
  ⟨capture (msg.extract 0 (64 * prefixBlocks msg)) old, capture_eq ..⟩

def resume (data : ByteArray) (old : Option Checkpoint) : ByteArray × Checkpoint :=
  let msg := pad data
  let k := prefixBlocks msg
  let saved := capture (msg.extract 0 (64*k)) old
  (digestOf (hashBlocks msg (msg.size / 64 - k) (64*k) saved.state.get), saved)

/-- Resumption preserves both the digest and the canonical checkpoint for
every new input and every prior candidate, even across unrelated inputs. -/
theorem resume_eq (data : ByteArray) (old : Option Checkpoint) :
    resume data old = (sha256 data, checkpoint data) := by
  unfold resume checkpoint sha256
  simp only [capture_eq]
  generalize pad data = msg
  let k := prefixBlocks msg
  have hk : k ≤ msg.size / 64 := Nat.le_trans (Nat.min_le_right 256 (msg.size / 128)) (by omega)
  have hb : 64*k ≤ msg.size := by omega
  have hs : (msg.extract 0 (64*k)).size / 64 = k := by
    rw [ByteArray.size_extract]; omega
  change (digestOf (hashBlocks msg (msg.size / 64 - k) (64*k)
    (hashBlocks (msg.extract 0 (64*k)) ((msg.extract 0 (64*k)).size / 64) 0 initRegs)), _) = _
  rw [hs, blocks_prefix msg (64*k) k 0 initRegs (by omega) hb]
  have he := blocks_split msg k (msg.size / 64 - k) 0 initRegs
  rw [Nat.sub_add_cancel hk, Nat.zero_add] at he
  rw [he]

/-- SHA-256 on lists of bytes. -/
def sha256Bytes (l : List UInt8) : List UInt8 := (sha256 ⟨⟨l⟩⟩).data.toList

/-- Lower-case hexadecimal SHA-256 digest of a byte string. -/
def sha256Hex (l : List UInt8) : String := toHex (sha256Bytes l)

-- NIST FIPS 180-4 / CAVS test vectors (checked at compile time; adds no axiom).
#guard sha256Hex "".toUTF8.data.toList ==
  "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
#guard sha256Hex "abc".toUTF8.data.toList ==
  "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
#guard sha256Hex "abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq".toUTF8.data.toList ==
  "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1"

-- The digest is opaque to definitional unfolding in proofs: comparing content ids
-- (`contentIdOf`, `snapshotId`) must not evaluate the compression function.  Evaluation
-- (`#eval`, compiled code, the `#guard`s above) is unaffected.
attribute [irreducible] sha256

/-! ### Content identifiers -/

/-- Content identity of a semantic object: the SHA-256 of its canonical encoding, in hex. -/
structure ContentId where
  hex : String
  deriving DecidableEq, Repr, Inhabited

instance : Ord ContentId := ⟨fun a b => compare a.hex b.hex⟩
instance : LT ContentId := ⟨fun a b => a.hex < b.hex⟩
instance : DecidableRel (α := ContentId) (· < ·) := fun a b => inferInstanceAs (Decidable (a.hex < b.hex))

def contentIdOf (o : SemObject) : ContentId := ⟨sha256Hex (encObject o)⟩

/-! ### The same digests of byte arrays (WG-6436)

The canonical encoding is specified on lists (`Noema.Canon.Bytes`) and computed on byte arrays
(`Noema.Fast.encObjectBA`, equal byte for byte by `Noema.Fast.encObjectBA_bytes`).  The digest of a list is
the digest of the array of the same bytes (`sha256Hex_eq`, by definition), so a content id is the digest of
the object's encoding as an array: `contentIdOf_eq_ofBA`, installed as the compiled code of `contentIdOf`
(`@[csimp]`), which therefore never builds the list. -/

/-- Lower-case hexadecimal SHA-256 digest of a byte array. -/
def sha256HexBA (b : ByteArray) : String := toHex (sha256 b).bytes

theorem sha256Hex_eq (l : List UInt8) : sha256Hex l = sha256HexBA ⟨⟨l⟩⟩ := rfl

/-- The byte array of a list of bytes. -/
theorem ofList_bytes (l : List UInt8) : (⟨⟨l⟩⟩ : ByteArray).bytes = l := by
  simp [ByteArray.bytes]

theorem ba_eq_ofList (b : ByteArray) : b = ⟨⟨b.bytes⟩⟩ := by
  cases b with | mk a => cases a; rfl

/-- `contentIdOf`, from the object's encoding as a byte array. -/
def contentIdOfBA (o : SemObject) : ContentId := ⟨sha256HexBA (Fast.encObjectBA o)⟩

theorem contentIdOf_eq_ofBA (o : SemObject) : contentIdOf o = contentIdOfBA o := by
  have h : Fast.encObjectBA o = ⟨⟨encObject o⟩⟩ := by
    rw [ba_eq_ofList (Fast.encObjectBA o), Fast.encObjectBA_bytes]
  simp only [contentIdOf, contentIdOfBA, h, sha256Hex_eq]

@[csimp] theorem contentIdOf_eq_contentIdOfBA : @contentIdOf = @contentIdOfBA := by
  funext o; exact contentIdOf_eq_ofBA o

/-- Identity of a whole snapshot: the hash of the canonical encoding of its
`(ObjId, ContentId-hex)` pairs sorted by object id.  It hashes the *identifiers
and content ids* of the entries, not the contents of objects they reference, so
reference cycles between objects are harmless.  Like every `ContentId` it is an
index; equality of snapshots is `encSnapshot` equality. -/
def snapshotId (s : Snapshot) : ContentId :=
  let pairs := s.entries.map fun p => (p.1, (contentIdOf p.2).hex)
  let sorted := pairs.mergeSort fun a b => decide (a.1 ≤ b.1)
  ⟨sha256Hex (encList (fun p : String × String => encStr p.1 ++ encStr p.2) sorted)⟩

/-- The snapshot id from the entries' object ids and their content ids (given, not recomputed): the
cost of a commit or a load must not hash every object of the snapshot again (WG-6431). -/
def snapshotIdOfCids (ids : List ObjId) (cs : List ContentId) : ContentId :=
  let pairs := ids.zip (cs.map ContentId.hex)
  let sorted := pairs.mergeSort fun a b => decide (a.1 ≤ b.1)
  ⟨sha256Hex (encList (fun p : String × String => encStr p.1 ++ encStr p.2) sorted)⟩

/-- `snapshotId` is `snapshotIdOfCids` of the entries' ids and content ids. -/
theorem snapshotIdOfCids_eq (s : Snapshot) :
    snapshotIdOfCids (s.entries.map Prod.fst) (s.entries.map fun e => contentIdOf e.2) = snapshotId s := by
  unfold snapshotIdOfCids snapshotId
  have : (s.entries.map Prod.fst).zip ((s.entries.map fun e => contentIdOf e.2).map ContentId.hex) =
      s.entries.map fun p => (p.1, (contentIdOf p.2).hex) := by
    induction s.entries with
    | nil => rfl
    | cons e es ih => simp_all
  rw [this]

/-! ### The snapshot id from byte arrays (WG-6473)

`snapshotIdOfCids` is linear in the snapshot, and its encoding is most of that cost when built as a list of
bytes (a cell per byte).  Its compiled code (`@[csimp]`) builds the same bytes in one array, and does not sort
a listing that is already in order (a snapshot's entries are). -/

theorem encNat_eq_pVar (n : Nat) : Canon.encNat n = DataVal.pVar n [] := by
  induction n using Nat.strongRecOn with
  | _ n ih =>
    rw [Canon.encNat, DataVal.pVar]
    by_cases h : n < 128
    · simp [h]
    · simp only [h, ↓reduceIte]
      rw [ih (n / 128) (by omega)]

theorem encStr_eq_pStr (s : String) : Canon.encStr s = DataVal.pStr s [] := by
  simp only [Canon.encStr, DataVal.pStr, List.append_nil, encNat_eq_pVar]
  rw [DataVal.pVar_acc s.toUTF8.size s.toUTF8.data.toList]

/-- The pairs of a listing, appended to `acc` as two strings each. -/
def pairsBA : List (String × String) → ByteArray → ByteArray
  | [], acc => acc
  | p :: ps, acc => pairsBA ps (Fast.pStrBA p.2 (Fast.pStrBA p.1 acc))

theorem pairsBA_bytes : ∀ (l : List (String × String)) (acc : ByteArray),
    (pairsBA l acc).bytes = acc.bytes ++ l.flatMap (fun p : String × String => Canon.encStr p.1 ++ Canon.encStr p.2)
  | [], acc => by simp [pairsBA]
  | p :: ps, acc => by
    simp only [pairsBA, pairsBA_bytes ps, Fast.pStrBA_bytes, List.flatMap_cons, encStr_eq_pStr,
      List.append_assoc]

/-- The digest of a sorted listing of (identity, content id) pairs. -/
def snapshotIdOfSortedBA (sorted : List (String × String)) : ContentId :=
  ⟨sha256HexBA (pairsBA sorted (Fast.pVarBA sorted.length ByteArray.empty))⟩

/-- `snapshotIdOfCids`, with the listing in one byte array and no sort when it is already in order. -/
def snapshotIdOfCidsBA (ids : List ObjId) (cs : List ContentId) : ContentId :=
  let pairs := ids.zip (cs.map ContentId.hex)
  if SortedL pairs then snapshotIdOfSortedBA pairs
  else snapshotIdOfSortedBA (pairs.mergeSort fun a b => decide (a.1 ≤ b.1))

theorem snapshotIdOfSortedBA_eq (sorted : List (String × String)) :
    snapshotIdOfSortedBA sorted =
      ⟨sha256Hex (encList (fun p : String × String => Canon.encStr p.1 ++ Canon.encStr p.2) sorted)⟩ := by
  have h : pairsBA sorted (Fast.pVarBA sorted.length ByteArray.empty) =
      ⟨⟨encList (fun p : String × String => Canon.encStr p.1 ++ Canon.encStr p.2) sorted⟩⟩ := by
    rw [ba_eq_ofList (pairsBA sorted _), pairsBA_bytes, Fast.pVarBA_bytes]
    simp [ByteArray.bytes, encList, encNat_eq_pVar]
  simp only [snapshotIdOfSortedBA, h, sha256Hex_eq]

theorem snapshotIdOfCids_eq_ofBA (ids : List ObjId) (cs : List ContentId) :
    snapshotIdOfCids ids cs = snapshotIdOfCidsBA ids cs := by
  unfold snapshotIdOfCids snapshotIdOfCidsBA
  by_cases h : SortedL (ids.zip (cs.map ContentId.hex))
  · simp only [h, ↓reduceIte]
    have hp : List.Pairwise (fun a b : String × String => decide (a.1 ≤ b.1) = true)
        (ids.zip (cs.map ContentId.hex)) := by
      have h' : List.Pairwise (· < ·) ((ids.zip (cs.map ContentId.hex)).map Prod.fst) := h
      rw [List.pairwise_map] at h'
      exact h'.imp fun hab => by simpa using Std.le_of_lt hab
    rw [List.mergeSort_of_pairwise hp, snapshotIdOfSortedBA_eq]
  · simp only [h, ↓reduceIte, snapshotIdOfSortedBA_eq]

@[csimp] theorem snapshotIdOfCids_eq_snapshotIdOfCidsBA : @snapshotIdOfCids = @snapshotIdOfCidsBA := by
  funext ids cs; exact snapshotIdOfCids_eq_ofBA ids cs

/-- Content equality is decided on canonical encodings, not on hashes. -/
def sameContent (a b : SemObject) : Bool := encObject a == encObject b

/-- `sameContent`, comparing the encodings as byte arrays. -/
def sameContentBA (a b : SemObject) : Bool := Fast.encObjectBA a == Fast.encObjectBA b

theorem sameContent_eq_ofBA (a b : SemObject) : sameContent a b = sameContentBA a b := by
  have key : ∀ x y : ByteArray, (x == y) = (x.bytes == y.bytes) := by
    intro x y
    apply Bool.eq_iff_iff.2
    simp only [beq_iff_eq]
    exact ⟨fun h => by rw [h], ByteArray.bytes_inj⟩
  rw [sameContentBA, key, Fast.encObjectBA_bytes, Fast.encObjectBA_bytes]
  rfl

@[csimp] theorem sameContent_eq_sameContentBA : @sameContent = @sameContentBA := by
  funext a b; exact sameContent_eq_ofBA a b

theorem sameContent_iff (a b : SemObject) : sameContent a b = true ↔ a = b := by
  constructor
  · intro h
    exact encObject_injective (by simpa [sameContent] using h)
  · intro h
    subst h
    simp [sameContent]

/-- Snapshot equality, likewise decided on encodings. -/
def sameSnapshot (a b : Snapshot) : Bool := encSnapshot a == encSnapshot b

theorem sameSnapshot_iff (a b : Snapshot) : sameSnapshot a b = true ↔ a = b := by
  constructor
  · intro h
    exact encSnapshot_injective (by simpa [sameSnapshot] using h)
  · intro h
    subst h
    simp [sameSnapshot]

/-- Equal objects have equal content ids (the converse needs collision resistance
and is deliberately not claimed). -/
theorem contentIdOf_congr {a b : SemObject} (h : a = b) : contentIdOf a = contentIdOf b := by
  subst h; rfl

end Noema.Hash
