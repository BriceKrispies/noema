import Noema.Lib.Stdlib.Core
/-!
# The standard library: deterministic random draws and BLAKE3 (WG-6706)

There is no random state: a draw is a pure function of a seed and an index, so every value can be recomputed and
every target draws the same bits.

* `std.rand.draw_u64 seed index`: the SplitMix64 finaliser of `seed + index * 0x9E3779B97F4A7C15` (wrapping `u64`
  arithmetic: `z ^= z >> 30; z *= 0xBF58476D1CE4E5B9; z ^= z >> 27; z *= 0x94D049BB133111EB; z ^ (z >> 31)`).
* `std.rand.unit_f64 seed index`: `(draw_u64 >> 11) * 2^-53`, uniform in `[0, 1)` with 53 bits (exact).
* `std.rand.range seed index lo hi`: `lo + draw_u64 rem (hi - lo + 1)` on exact integers, `lo <= hi` (else it
  fails); `std.rand.pick seed index xs`: the element at `range seed index 0 (len xs - 1)`.
* `std.rand.derive context seed key`: a sub-seed, the first 8 bytes (little endian) of the BLAKE3 `derive_key` of
  `context` over the 8 little-endian bytes of `seed` followed by the UTF-8 bytes of `key`;
  `std.rand.derive_indexed context seed key k` is `derive context (derive context seed key) (decimal k)`.
* `std.hash.blake3 bytes`, `std.hash.blake3_keyed key bytes`, `std.hash.blake3_derive_key context bytes`: BLAKE3 with
  a 32-byte output (the hash, keyed-hash and key-derivation modes of the BLAKE3 specification; the key is 32 bytes),
  over inputs of any length (chunks of 1024 bytes, the binary tree of chaining values). `std.hash.blake3_xof bytes n`,
  `std.hash.blake3_keyed_xof key bytes n`, `std.hash.blake3_derive_key_xof context bytes n`: the first `n` bytes of
  the extendable output (root compression counters 0, 1, ...; the first 32 bytes are the default output). `std.str.bytes s`: the UTF-8 bytes of a string.

The compression function is unrolled in the definition (`std.blake3.compress`): seven rounds of eight `G` steps
over sixteen `u32` locals, the message schedule fixed at construction, so it is straight-line `u32` arithmetic on
every target.
-/
namespace Noema.Stdlib

open Noema Noema.Regex.Dsl

/-! ## SplitMix64 -/

def drawDef : DefDecl :=
  gdef 0 [.u64, .u64] .u64 (a2 fun s i =>
    letB (ibin .add .u64 s (ibin .mul .u64 i (u64B 0x9E3779B97F4A7C15))) fun z0 =>
    letB (ibin .mul .u64 (ibin .xor .u64 z0 (ibin .shr .u64 z0 (u64B 30))) (u64B 0xBF58476D1CE4E5B9)) fun z1 =>
    letB (ibin .mul .u64 (ibin .xor .u64 z1 (ibin .shr .u64 z1 (u64B 27))) (u64B 0x94D049BB133111EB)) fun z2 =>
      ibin .xor .u64 z2 (ibin .shr .u64 z2 (u64B 31)))

def drawB (s i : B) : B := callT "std.rand.draw_u64" [] [s, i]

/-- `2^-53`. -/
def twoM53 : UInt64 := 0x3CA0000000000000

def unitDef : DefDecl :=
  gdef 0 [.u64, .u64] .f64 (a2 fun s i =>
    fmul (fofInt (toIntB .u64 (ibin .shr .u64 (drawB s i) (u64B 11)))) (fB twoM53))

def rangeRDef : DefDecl :=
  gdef 0 [.u64, .u64, .int, .int] .int (a4 fun s i lo hi =>
    iteB (ltB hi lo) (failB .int "rand.range: empty range (hi < lo)")
      (addB lo (modB (toIntB .u64 (drawB s i)) (addB (subB hi lo) (intB 1)))))

def pickDef : DefDecl :=
  let T := tv 0
  gdef 1 [.u64, .u64, .array T] T (a3 fun s i xs =>
    arrGetB T xs (callT "std.rand.range" [] [s, i, intB 0, subB (arrLenB T xs) (intB 1)]))

/-! ## BLAKE3 -/

def blakeIV : List Nat :=
  [0x6A09E667, 0xBB67AE85, 0x3C6EF372, 0xA54FF53A, 0x510E527F, 0x9B05688C, 0x1F83D9AB, 0x5BE0CD19]

def msgPermutation : List Nat := [2, 6, 3, 10, 7, 0, 4, 13, 1, 11, 12, 5, 9, 14, 15, 8]

def flagChunkStart : Nat := 1
def flagChunkEnd : Nat := 2
def flagParent : Nat := 4
def flagRoot : Nat := 8
def flagKeyed : Nat := 16
def flagDeriveContext : Nat := 32
def flagDeriveMaterial : Nat := 64

def add32 (x y : B) : B := ibin .add .u32 x y
def xor32 (x y : B) : B := ibin .xor .u32 x y
def or32 (x y : B) : B := ibin .or .u32 x y
def rotr32 (x : B) (n : Nat) : B := or32 (ibin .shr .u32 x (u32B n)) (ibin .shl .u32 x (u32B (32 - n)))

/-- Bind a value and continue with the state where slot `i` holds it. -/
def setSlot (st : List B) (i : Nat) (v : B) (k : List B → B) : B := letB v fun x => k (st.set i x)

/-- The quarter-round `G` on slots `a b c d` with message words `mx my`. -/
def gStep (st : List B) (a b c d : Nat) (mx my : B) (k : List B → B) : B :=
  let g (i : Nat) (s : List B) := s.getD i unitB
  setSlot st a (add32 (add32 (g a st) (g b st)) mx) fun st =>
  setSlot st d (rotr32 (xor32 (g d st) (g a st)) 16) fun st =>
  setSlot st c (add32 (g c st) (g d st)) fun st =>
  setSlot st b (rotr32 (xor32 (g b st) (g c st)) 12) fun st =>
  setSlot st a (add32 (add32 (g a st) (g b st)) my) fun st =>
  setSlot st d (rotr32 (xor32 (g d st) (g a st)) 8) fun st =>
  setSlot st c (add32 (g c st) (g d st)) fun st =>
  setSlot st b (rotr32 (xor32 (g b st) (g c st)) 7) k

/-- One round over the message words `m` (in schedule order). -/
def roundB (st : List B) (m : List B) (k : List B → B) : B :=
  let w (i : Nat) := m.getD i unitB
  gStep st 0 4 8 12 (w 0) (w 1) fun st =>
  gStep st 1 5 9 13 (w 2) (w 3) fun st =>
  gStep st 2 6 10 14 (w 4) (w 5) fun st =>
  gStep st 3 7 11 15 (w 6) (w 7) fun st =>
  gStep st 0 5 10 15 (w 8) (w 9) fun st =>
  gStep st 1 6 11 12 (w 10) (w 11) fun st =>
  gStep st 2 7 8 13 (w 12) (w 13) fun st =>
  gStep st 3 4 9 14 (w 14) (w 15) k

def permute (m : List B) : List B := msgPermutation.map fun i => m.getD i unitB

def roundsB : Nat → List B → List B → (List B → B) → B
  | 0, st, _, k => k st
  | n + 1, st, m, k => roundB st m fun st => roundsB n st (permute m) k

/-- Bind the elements `0 .. n-1` of a `u32` array to locals. -/
def bindWords (a : B) (n : Nat) (k : List B → B) : B :=
  let rec go : Nat → List B → B
    | 0, acc => k acc.reverse
    | j + 1, acc => letB (arrGetB .u32 a (intB (n - (j + 1)))) fun x => go j (x :: acc)
  go n []

/-- `std.blake3.compress cv block counter blockLen flags`: the sixteen output words. -/
def compressDef : DefDecl :=
  gdef 0 [.array .u32, .array .u32, .u64, .u32, .u32] (.array .u32) (a5 fun cv block ctr blen flags =>
    bindWords cv 8 fun h =>
    bindWords block 16 fun m =>
    let st0 := h ++ (blakeIV.take 4).map u32B ++
      [iconv .u64 .u32 ctr, iconv .u64 .u32 (ibin .shr .u64 ctr (u64B 32)), blen, flags]
    roundsB 7 st0 m fun st =>
      let g (i : Nat) := st.getD i unitB
      arrOfB .u32 ((List.range 8).map (fun i => xor32 (g i) (g (i + 8))) ++
                   (List.range 8).map (fun i => xor32 (g (i + 8)) (h.getD i unitB))))

/-- The byte at `i` of `a` as a `u32`, `0` past `limit`. -/
def byteAt (a i limit : B) : B := iteB (ltB i limit) (iconv .u8 .u32 (arrGetB .u8 a i)) (u32B 0)

/-- `std.blake3.words bytes off len`: the sixteen little-endian words of the block at `off` of length `len`
(`<= 64`), zero padded. -/
def wordsDef : DefDecl :=
  gdef 0 [.array .u8, .int, .int] (.array .u32) (a3 fun a off len =>
    letB (addB off len) fun lim =>
    callT "std.array.tabulate" [.u32] [intB 16, fnB .int .u32 fun j =>
      letB (addB off (mulB j (intB 4))) fun p =>
        or32 (or32 (byteAt a p lim) (ibin .shl .u32 (byteAt a (addB p (intB 1)) lim) (u32B 8)))
             (or32 (ibin .shl .u32 (byteAt a (addB p (intB 2)) lim) (u32B 16))
                   (ibin .shl .u32 (byteAt a (addB p (intB 3)) lim) (u32B 24)))])

def flagIf (c : B) (f : Nat) : B := iteB c (u32B f) (u32B 0)

/-- `std.blake3.chunk key input index flags root oc`: the output words of the last block of chunk `index`; when `root`
is set the last block is the root compression and its counter is the output block counter `oc`. -/
def chunkDef : DefDecl :=
  gdef 0 [.array .u32, .array .u8, .int, .u32, .bool, .u64] (.array .u32) (fun xs => match xs with
    | [key, input, idx, flags, root, oc] =>
    letB (mulB idx (intB 1024)) fun start =>
    letB (subB (arrLenB .u8 input) start) fun rest =>
    letB (iteB (ltB rest (intB 1024)) rest (intB 1024)) fun len =>
    letB (iteB (leB len (intB 0)) (intB 1) (divB (addB len (intB 63)) (intB 64))) fun nb =>
    arrFoldB .int (.array .u32) (callT "std.array.range" [] [intB 0, nb])
      (callT "std.array.concat" [.u32] [key, arrMakeB .u32 (intB 8) (u32B 0)])
      (lam2 (.array .u32) .int (.array .u32) fun acc b =>
        letB (eqB b (subB nb (intB 1))) fun last =>
        letB (subB len (mulB b (intB 64))) fun left =>
        letB (iteB (ltB left (intB 64)) left (intB 64)) fun blen =>
          callT "std.blake3.compress" [] [arrSliceB .u32 acc (intB 0) (intB 8),
            callT "std.blake3.words" [] [input, addB start (mulB b (intB 64)), blen],
            iteB (andB last root) oc (ofIntB .u64 idx), ofIntB .u32 blen,
            or32 (or32 flags (flagIf (eqB b (intB 0)) flagChunkStart))
                 (or32 (flagIf last flagChunkEnd) (flagIf (andB last root) flagRoot))])
    | _ => failB .unit "std.arity")

/-- The largest power of two below `n` (`n >= 2`): the chunks of the left subtree. -/
def leftLenGoDef : DefDecl :=
  gdef 0 [.int, .int] .int (a2 fun n p =>
    iteB (ltB (mulB p (intB 2)) n) (callT "std.blake3.left_len_go" [] [n, mulB p (intB 2)]) p)

def leftLenDef : DefDecl :=
  gdef 0 [.int] .int (a1 fun n => callT "std.blake3.left_len_go" [] [n, intB 1])

/-- `std.blake3.node key input flags lo hi root oc`: the output words of the subtree of chunks `lo .. hi-1` (`oc` is the
output block counter of the root compression). -/
def nodeDef : DefDecl :=
  gdef 0 [.array .u32, .array .u8, .u32, .int, .int, .bool, .u64] (.array .u32) (fun xs => match xs with
    | [key, input, flags, lo, hi, root, oc] =>
      iteB (eqB (subB hi lo) (intB 1)) (callT "std.blake3.chunk" [] [key, input, lo, flags, root, oc])
        (letB (addB lo (callT "std.blake3.left_len" [] [subB hi lo])) fun mid =>
          callT "std.blake3.compress" [] [key,
            callT "std.array.concat" [.u32] [
              arrSliceB .u32 (callT "std.blake3.node" [] [key, input, flags, lo, mid, falseB, oc]) (intB 0) (intB 8),
              arrSliceB .u32 (callT "std.blake3.node" [] [key, input, flags, mid, hi, falseB, oc]) (intB 0) (intB 8)],
            iteB root oc (u64B 0), u32B 64, or32 (or32 flags (u32B flagParent)) (flagIf root flagRoot)])
    | _ => failB .unit "std.arity")

/-- `std.blake3.root_at key flags input oc`: the sixteen root output words of output block `oc`. -/
def rootAtDef : DefDecl :=
  gdef 0 [.array .u32, .u32, .array .u8, .u64] (.array .u32) (a4 fun key flags input oc =>
    letB (arrLenB .u8 input) fun n =>
    letB (iteB (leB n (intB 0)) (intB 1) (divB (addB n (intB 1023)) (intB 1024))) fun chunks =>
      callT "std.blake3.node" [] [key, input, flags, intB 0, chunks, trueB, oc])

/-- `std.blake3.root key flags input`: the root output words (the first eight are the 32-byte output). -/
def rootDef : DefDecl :=
  gdef 0 [.array .u32, .u32, .array .u8] (.array .u32) (a3 fun key flags input =>
    callT "std.blake3.root_at" [] [key, flags, input, u64B 0])

/-- `std.blake3.xof key flags input n`: the first `n` bytes of the extendable output (block `k` of 64 bytes is the root
compression with counter `k`). -/
def xofDef : DefDecl :=
  gdef 0 [.array .u32, .u32, .array .u8, .int] (.array .u8) (a4 fun key flags input n =>
    iteB (ltB n (intB 0)) (failB (.array .u8) "std.hash.negative_length")
      (arrSliceB .u8
        (arrFoldB .int (.array .u8) (callT "std.array.range" [] [intB 0, divB (addB n (intB 63)) (intB 64)])
          (arrEmptyB .u8)
          (lam2 (.array .u8) .int (.array .u8) fun acc k =>
            callT "std.array.concat" [.u8] [acc,
              callT "std.blake3.out" [] [callT "std.blake3.root_at" [] [key, flags, input, ofIntB .u64 k], intB 64]]))
        (intB 0) n))

/-- `std.blake3.out words n`: the first `n` bytes (`n <= 64`) of the words, little endian. -/
def outDef : DefDecl :=
  gdef 0 [.array .u32, .int] (.array .u8) (a2 fun w n =>
    callT "std.array.tabulate" [.u8] [n, fnB .int .u8 fun i =>
      iconv .u32 .u8 (ibin .shr .u32 (arrGetB .u32 w (divB i (intB 4))) (ofIntB .u32 (mulB (modB i (intB 4)) (intB 8))))])

def ivB : B := arrOfB .u32 (blakeIV.map u32B)

/-- The words of a 32-byte key; any other length fails. -/
def keyWordsB (key : B) : B :=
  iteB (eqB (arrLenB .u8 key) (intB 32))
    (arrSliceB .u32 (callT "std.blake3.words" [] [key, intB 0, intB 32]) (intB 0) (intB 8))
    (failB (.array .u32) "std.hash.key_length")

/-- The key of a derivation context: the first eight words of the context hashed in the context mode. -/
def contextKeyB (ctx : B) : B :=
  arrSliceB .u32 (callT "std.blake3.root" [] [ivB, u32B flagDeriveContext, callT "std.str.bytes" [] [ctx]]) (intB 0) (intB 8)

/-- `std.hash.blake3 input`: the 32-byte BLAKE3 hash. -/
def hashDef : DefDecl :=
  gdef 0 [.array .u8] (.array .u8) (a1 fun input =>
    callT "std.blake3.out" [] [callT "std.blake3.root" [] [ivB, u32B 0, input], intB 32])

/-- `std.hash.blake3_keyed key input`: the 32-byte keyed hash (`key` is 32 bytes). -/
def keyedDef : DefDecl :=
  gdef 0 [.array .u8, .array .u8] (.array .u8) (a2 fun key input =>
    callT "std.blake3.out" [] [callT "std.blake3.root" [] [keyWordsB key, u32B flagKeyed, input], intB 32])

/-- `std.hash.blake3_derive_key context material`: the 32-byte derived key. -/
def deriveKeyDef : DefDecl :=
  gdef 0 [.str, .array .u8] (.array .u8) (a2 fun ctx material =>
    callT "std.blake3.out" [] [callT "std.blake3.root" [] [contextKeyB ctx, u32B flagDeriveMaterial, material], intB 32])

/-- The extendable-output forms: the first `n` bytes of the output (the first 32 are the default outputs). -/
def hashXofDef : DefDecl :=
  gdef 0 [.array .u8, .int] (.array .u8) (a2 fun input n =>
    callT "std.blake3.xof" [] [ivB, u32B 0, input, n])
def keyedXofDef : DefDecl :=
  gdef 0 [.array .u8, .array .u8, .int] (.array .u8) (a3 fun key input n =>
    callT "std.blake3.xof" [] [keyWordsB key, u32B flagKeyed, input, n])
def deriveKeyXofDef : DefDecl :=
  gdef 0 [.str, .array .u8, .int] (.array .u8) (a3 fun ctx material n =>
    callT "std.blake3.xof" [] [contextKeyB ctx, u32B flagDeriveMaterial, material, n])

def strBytesDef : DefDecl :=
  gdef 0 [.str] (.array .u8) (a1 fun s =>
    callT "std.array.tabulate" [.u8] [primB .strByteLen [s], fnB .int .u8 fun i => primB .strByteAt [s, i]])

/-- The eight little-endian bytes of a `u64`. -/
def le8B (x : B) : B :=
  callT "std.array.tabulate" [.u8] [intB 8, fnB .int .u8 fun i =>
    iconv .u64 .u8 (ibin .shr .u64 x (ofIntB .u64 (mulB i (intB 8))))]

def deriveDef : DefDecl :=
  gdef 0 [.str, .u64, .str] .u64 (a3 fun ctx seed key =>
    letB (callT "std.blake3.root" [] [contextKeyB ctx, u32B flagDeriveMaterial,
        callT "std.array.concat" [.u8] [le8B seed, callT "std.str.bytes" [] [key]]]) fun w =>
      ibin .or .u64 (iconv .u32 .u64 (arrGetB .u32 w (intB 0)))
        (ibin .shl .u64 (iconv .u32 .u64 (arrGetB .u32 w (intB 1))) (u64B 32)))

def deriveIndexedDef : DefDecl :=
  gdef 0 [.str, .u64, .str, .u64] .u64 (a4 fun ctx seed key k =>
    callT "std.rand.derive" [] [ctx, callT "std.rand.derive" [] [ctx, seed, key], primB .strOfInt [toIntB .u64 k]])

def randDefs : List (DefId × DefDecl) :=
  [ ("std.rand.draw_u64", drawDef), ("std.rand.unit_f64", unitDef), ("std.rand.range", rangeRDef),
    ("std.rand.pick", pickDef), ("std.rand.derive", deriveDef), ("std.rand.derive_indexed", deriveIndexedDef),
    ("std.blake3.compress", compressDef), ("std.blake3.words", wordsDef), ("std.blake3.chunk", chunkDef),
    ("std.blake3.left_len_go", leftLenGoDef), ("std.blake3.left_len", leftLenDef), ("std.blake3.node", nodeDef), ("std.blake3.root", rootDef),
    ("std.blake3.root_at", rootAtDef), ("std.blake3.xof", xofDef), ("std.blake3.out", outDef),
    ("std.hash.blake3", hashDef), ("std.hash.blake3_keyed", keyedDef), ("std.hash.blake3_derive_key", deriveKeyDef),
    ("std.hash.blake3_xof", hashXofDef), ("std.hash.blake3_keyed_xof", keyedXofDef),
    ("std.hash.blake3_derive_key_xof", deriveKeyXofDef),
    ("std.str.bytes", strBytesDef) ]

end Noema.Stdlib
