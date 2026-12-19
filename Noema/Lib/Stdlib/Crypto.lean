import Noema.Lib.Stdlib.Build
/-!
# The standard library: SHA-256

`std.crypto.sha256 bytes` is the SHA-256 digest (FIPS 180-4) of an array of bytes, as 32 bytes. It is written over
the `u32` operations of the kernel (`add` wraps modulo `2^32`, `shl` drops the high bits, `shr` is logical), so it is
an ordinary definition every target lowers.

- **Padding.** The message of `L` bytes becomes `n = 64 * ((L + 8) / 64 + 1)` bytes: the message, `0x80`, zeros,
  and `8 L` as a 64-bit big-endian number. `std.crypto.sha256_pad` gives that array; each byte is a function of its
  index.
- **Schedule.** `std.crypto.sha256_schedule padded block` is the 64 words of one block: the first 16 read big-endian,
  each later one `σ1(w[t-2]) + w[t-7] + σ0(w[t-15]) + w[t-16]`.
- **Compression.** `std.crypto.sha256_block state padded block`: the 64 rounds over an 8-word state held as an
  array, then the state added in. The digest folds it over the blocks from the initial hash value.

`std.crypto.sha256_hex` gives the digest as 64 lowercase hex digits (Rust's `format!("{:x}", digest)`).
-/
namespace Noema.Stdlib

open Noema Noema.Regex.Dsl

private def w32 (n : Nat) : B := u32B n
private def a32 : Ty := .array .u32
private def a8 : Ty := .array .u8
private def add32 (x y : B) : B := ibin .add .u32 x y
private def xor32 (x y : B) : B := ibin .xor .u32 x y
private def and32 (x y : B) : B := ibin .and .u32 x y
private def shr32 (x : B) (n : Nat) : B := ibin .shr .u32 x (w32 n)
private def rotr (x : B) (n : Nat) : B := ibin .or .u32 (shr32 x n) (ibin .shl .u32 x (w32 (32 - n)))
private def not32 (x : B) : B := primB (.iUn .not .u32) [x]

private def kTable : List Nat :=
  [0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
   0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
   0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
   0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
   0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
   0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
   0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
   0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2]

private def hInit : List Nat :=
  [0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19]

private def arr32 (xs : List Nat) : B := xs.foldl (fun acc x => arrPushB .u32 acc (w32 x)) (arrEmptyB .u32)

/-- The round constants `K`. -/
def sha256KDef : DefDecl := cdef 0 a32 (arr32 kTable)

/-- The padded message (see the module note). -/
def sha256PadDef : DefDecl :=
  gdef 0 [a8] a8 (a1 fun m =>
    letB (arrLenB .u8 m) fun l =>
    letB (mulB (addB (divB (addB l (intB 8)) (intB 64)) (intB 1)) (intB 64)) fun n =>
    callT "std.array.tabulate" [.u8] [n, fnB .int .u8 fun i =>
      iteB (ltB i l) (arrGetB .u8 m i)
        (iteB (eqB i l) (u8B 0x80)
          (iteB (ltB i (subB n (intB 8))) (u8B 0)
            -- byte `i` of the big-endian bit length: (8 L) div 256^(n-1-i) mod 256
            (ofIntB .u8 (modB (divB (mulB l (intB 8)) (callT "std.int.pow" [] [intB 256, subB (subB n (intB 1)) i])) (intB 256)))))])

private def byteAt (p base : B) (k : Nat) : B := iconv .u8 .u32 (arrGetB .u8 p (addB base (intB k)))

/-- The 64 schedule words of block `b` of the padded message `p`. -/
def sha256ScheduleDef : DefDecl :=
  gdef 0 [a8, .int] a32 (a2 fun p b =>
    arrFoldB .int a32 (callT "std.array.range" [] [intB 0, intB 64]) (arrEmptyB .u32)
      (lam2 a32 .int a32 fun w t =>
        arrPushB .u32 w
          (iteB (ltB t (intB 16))
            (letB (addB (mulB b (intB 64)) (mulB t (intB 4))) fun base =>
              ibin .or .u32 (ibin .shl .u32 (byteAt p base 0) (w32 24))
                (ibin .or .u32 (ibin .shl .u32 (byteAt p base 1) (w32 16))
                  (ibin .or .u32 (ibin .shl .u32 (byteAt p base 2) (w32 8)) (byteAt p base 3))))
            (letB (arrGetB .u32 w (subB t (intB 2))) fun x2 =>
              letB (arrGetB .u32 w (subB t (intB 15))) fun x15 =>
              let s1 := xor32 (xor32 (rotr x2 17) (rotr x2 19)) (shr32 x2 10)
              let s0 := xor32 (xor32 (rotr x15 7) (rotr x15 18)) (shr32 x15 3)
              add32 (add32 s1 (arrGetB .u32 w (subB t (intB 7)))) (add32 s0 (arrGetB .u32 w (subB t (intB 16))))))))

/-- One block: the 64 rounds over the state `[a, b, c, d, e, f, g, h]`, then the state added in. -/
def sha256BlockDef : DefDecl :=
  gdef 0 [a32, a8, .int] a32 (a3 fun h0 p b =>
    letB (callT "std.crypto.sha256_schedule" [] [p, b]) fun w =>
    letB (callT "std.crypto.sha256_k" [] []) fun k =>
    letB (arrFoldB .int a32 (callT "std.array.range" [] [intB 0, intB 64]) h0
      (lam2 a32 .int a32 fun s t =>
        let g (i : Nat) : B := arrGetB .u32 s (intB i)
        letB (g 4) fun e =>
        letB (g 0) fun a =>
        letB (add32 (add32 (add32 (g 7) (xor32 (xor32 (rotr e 6) (rotr e 11)) (rotr e 25)))
                (add32 (xor32 (and32 e (g 5)) (and32 (not32 e) (g 6))) (arrGetB .u32 k t)))
                (arrGetB .u32 w t)) fun t1 =>
        letB (add32 (xor32 (xor32 (rotr a 2) (rotr a 13)) (rotr a 22))
                (xor32 (xor32 (and32 a (g 1)) (and32 a (g 2))) (and32 (g 1) (g 2)))) fun t2 =>
        [add32 t1 t2, a, g 1, g 2, add32 (g 3) t1, e, g 5, g 6].foldl (fun acc x => arrPushB .u32 acc x) (arrEmptyB .u32)))
      fun s =>
    callT "std.array.tabulate" [.u32] [intB 8, fnB .int .u32 fun i => add32 (arrGetB .u32 h0 i) (arrGetB .u32 s i)])

/-- `std.crypto.sha256 bytes`: the 32-byte digest. -/
def sha256Def : DefDecl :=
  gdef 0 [a8] a8 (a1 fun m =>
    letB (callT "std.crypto.sha256_pad" [] [m]) fun p =>
    letB (arrFoldB .int a32 (callT "std.array.range" [] [intB 0, divB (arrLenB .u8 p) (intB 64)]) (arr32 hInit)
      (lam2 a32 .int a32 fun h b => callT "std.crypto.sha256_block" [] [h, p, b])) fun h =>
    callT "std.array.tabulate" [.u8] [intB 32, fnB .int .u8 fun i =>
      iconv .u32 .u8 (ibin .shr .u32 (arrGetB .u32 h (divB i (intB 4)))
        (ofIntB .u32 (mulB (subB (intB 3) (modB i (intB 4))) (intB 8))))])

/-- `std.crypto.sha256_hex bytes`: the digest as 64 lowercase hex digits. -/
def sha256HexDef : DefDecl :=
  gdef 0 [a8] .str (a1 fun m =>
    letB (callT "std.crypto.sha256" [] [m]) fun d =>
    callT "std.unicode.encode" [] [callT "std.array.tabulate" [.int] [intB 64, fnB .int .int fun i =>
      letB (toIntB .u8 (arrGetB .u8 d (divB i (intB 2)))) fun byte =>
      letB (iteB (eqB (modB i (intB 2)) (intB 0)) (divB byte (intB 16)) (modB byte (intB 16))) fun nib =>
      iteB (ltB nib (intB 10)) (addB nib (intB 48)) (addB nib (intB 87))]])

def cryptoDefs : List (DefId × DefDecl) :=
  [ ("std.crypto.sha256_k", sha256KDef), ("std.crypto.sha256_pad", sha256PadDef),
    ("std.crypto.sha256_schedule", sha256ScheduleDef), ("std.crypto.sha256_block", sha256BlockDef),
    ("std.crypto.sha256", sha256Def), ("std.crypto.sha256_hex", sha256HexDef) ]

end Noema.Stdlib
