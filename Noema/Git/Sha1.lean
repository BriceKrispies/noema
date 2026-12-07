import Noema.Graph.Hash
/-!
# SHA-1 (FIPS 180-4), pure (WG-6554)

Git names every object by the SHA-1 of `"<type> <size>\0" ++ content`.  Noema checks each object it reads against
that name, so SHA-1 is needed here as a *check*, never as an identity of Noema's own objects (those use
SHA-256, `Noema.Hash`).  SHA-1 is not collision resistant; the check is "this is the object git names", the
same guarantee git itself gives.

A direct transcription of the standard on `ByteArray`/`UInt32`; correctness is checked against the NIST and
RFC 3174 test vectors at compile time (`#guard`), like `Noema.Hash.sha256`.
-/
namespace Noema.Git

/-- Rotate left. -/
@[inline] def rotl (x : UInt32) (n : UInt32) : UInt32 := (x <<< n) ||| (x >>> (32 - n))

/-- The five working registers (and, between blocks, the hash state). -/
structure Regs where
  a : UInt32
  b : UInt32
  c : UInt32
  d : UInt32
  e : UInt32

def initRegs : Regs := ⟨0x67452301, 0xEFCDAB89, 0x98BADCFE, 0x10325476, 0xC3D2E1F0⟩

/-- Load the 16 big-endian words of the block at `off`, then extend to 80 words. -/
def schedule (data : ByteArray) (off : Nat) : Array UInt32 :=
  let w0 := Id.run do
    let mut w : Array UInt32 := Array.mkEmpty 80
    for t in [0:16] do
      w := w.push (Hash.be32 data (off + 4 * t))
    return w
  Id.run do
    let mut w := w0
    for t in [16:80] do
      let v := (w[t - 3]?.getD 0) ^^^ (w[t - 8]?.getD 0) ^^^ (w[t - 14]?.getD 0) ^^^ (w[t - 16]?.getD 0)
      w := w.push (rotl v 1)
    return w

/-- One round: the nonlinear function and constant depend on the round index `t`. -/
@[inline] def step (r : Regs) (t : Nat) (wt : UInt32) : Regs :=
  let f : UInt32 :=
    if t < 20 then (r.b &&& r.c) ||| ((~~~r.b) &&& r.d)
    else if t < 40 then r.b ^^^ r.c ^^^ r.d
    else if t < 60 then (r.b &&& r.c) ||| (r.b &&& r.d) ||| (r.c &&& r.d)
    else r.b ^^^ r.c ^^^ r.d
  let k : UInt32 :=
    if t < 20 then 0x5A827999 else if t < 40 then 0x6ED9EBA1 else if t < 60 then 0x8F1BBCDC else 0xCA62C1D6
  ⟨rotl r.a 5 + f + r.e + k + wt, r.a, rotl r.b 30, r.c, r.d⟩

/-- Process the 64-byte block of `data` at `off`. -/
def compress (h : Regs) (data : ByteArray) (off : Nat) : Regs :=
  let w := schedule data off
  let r := Id.run do
    let mut r := h
    for t in [0:80] do
      r := step r t (w[t]?.getD 0)
    return r
  ⟨h.a + r.a, h.b + r.b, h.c + r.c, h.d + r.d, h.e + r.e⟩

/-- Compress `n` consecutive blocks of the padded message. -/
def hashBlocks (msg : ByteArray) : Nat → Nat → Regs → Regs
  | 0, _, h => h
  | n + 1, off, h => hashBlocks msg n (off + 64) (compress h msg off)

/-- SHA-1 digest (20 bytes).  The padding is the same as SHA-256's. -/
def sha1 (data : ByteArray) : ByteArray :=
  let msg := Hash.pad data
  let r := hashBlocks msg (msg.size / 64) 0 initRegs
  [r.a, r.b, r.c, r.d, r.e].foldl Hash.pushWordBE ByteArray.empty

/-- Lower-case hexadecimal SHA-1 digest. -/
def sha1Hex (data : ByteArray) : String := Canon.toHex (sha1 data).bytes

-- FIPS 180-4 / RFC 3174 vectors, checked at compile time (no axiom).
#guard sha1Hex "".toUTF8 == "da39a3ee5e6b4b0d3255bfef95601890afd80709"
#guard sha1Hex "abc".toUTF8 == "a9993e364706816aba3e25717850c26c9cd0d89d"
#guard sha1Hex "abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq".toUTF8 ==
  "84983e441c3bd26ebaae4aa1f95129e5e54670f1"
-- git's own object names: the empty blob and `hello\n`
-- the 896-bit NIST vector
#guard sha1Hex ("abcdefghbcdefghicdefghijdefghijkefghijklfghijklmghijklmnhijklmnoijklmnopjklmnopqklmnopqrlmnopqrsmnopqrstnopqrstu".toUTF8) == "a49b2446a02c645bf419f995b67091253a04a259"
#guard sha1Hex ("blob 0".toUTF8 ++ ⟨#[0]⟩) == "e69de29bb2d1d6434b8b29ae775ad8c2e48c5391"
#guard sha1Hex ("blob 6".toUTF8 ++ ⟨#[0]⟩ ++ "hello\n".toUTF8) == "ce013625030ba8dba906f756967f9e9ca394464a"

end Noema.Git
