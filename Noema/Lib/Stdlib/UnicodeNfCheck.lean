import Noema.Lib.Stdlib.UnicodeNfIndex
import Noema.Lib.Stdlib.UnicodeNfData
/-!
# Checks of the normalization index (build time)

* `Noema/Lib/Stdlib/UnicodeNfData.lean` (generated) is exactly the derivation `Noema.Stdlib.UnicodeNfIndex` makes of the
  generated tables: the same bytes and the same offsets.
* Read back the way `std.unicode.nf_rec` and its field readers read it, the table gives every code point below the
  table's limit (and the first code points above it) the combining class, the full canonical decomposition, the pairs
  as a first character and the flags that the generated tables give it, so no value was cut by its field width.
* The thresholds `std.str.nfc` and `std.str.nfd` test before reading the table hold: every code point below U+0300 is
  NFC-inert and every one below U+00C0 NFD-inert (so a UTF-8 lead byte below `0xCC`, resp. `0xC3`, starts an inert
  character), and no code point below U+0300 combines with a preceding character (`compose_step` looks up only above).
-/
namespace Noema.Stdlib.UnicodeNfCheck

open Noema.Stdlib.UnicodeNfIndex

def bytes : ByteArray := UnicodeNfData.text.toUTF8

def rdN (off k : Nat) : Nat :=
  (List.range k).foldr (fun j acc => (bytes[off + j]?.getD 0).toNat + 128 * acc) 0

def recAt (cp : Nat) : Nat :=
  if UnicodeNfData.limit ≤ cp then UnicodeNfData.recOff else
  let blk := rdN (UnicodeNfData.s1Off + 2 * (cp / UnicodeNfData.blockSize)) 2
  UnicodeNfData.recOff + UnicodeNfData.recW *
    rdN (UnicodeNfData.s2Off + 2 * (blk * UnicodeNfData.blockSize + cp % UnicodeNfData.blockSize)) 2

def decompAt (r : Nat) : Array Nat :=
  (Array.range (rdN (r + 5) 1)).map fun j => rdN (UnicodeNfData.decOff + 3 * (rdN (r + 3) 2 + j)) 3

def pairsAt (r : Nat) : Array (Nat × Nat) :=
  (Array.range (rdN (r + 8) 1)).map fun j =>
    let i := UnicodeNfData.pairOff + 6 * (rdN (r + 6) 2 + j)
    (rdN i 3, rdN (i + 3) 3)

/-- The pairs of the generated table whose first character is `cp`, in table order. -/
def pairsOf : Std.HashMap Nat (Array (Nat × Nat)) :=
  pairs.foldl (fun m (a, b, c) => m.insert a ((m.getD a #[]).push (b, c))) {}

def flagsOf (cp : Nat) : Nat :=
  (if nfcInert cp then 0 else 1) + (if nfdInert cp then 0 else 2) + (if isSecond cp then 4 else 0)

/-- The table read back agrees with the generated tables at `cp`. -/
def agrees (cp : Nat) : Bool :=
  let r := recAt cp
  rdN r 2 == cccOf cp && rdN (r + 2) 1 == flagsOf cp &&
    decompAt r == ((decompMap.get? cp).map (·.2)).getD #[] && pairsAt r == pairsOf.getD cp #[]

#guard bytes == data
#guard UnicodeNfData.size == data.size && UnicodeNfData.blockSize == blockSize && UnicodeNfData.limit == limit &&
  UnicodeNfData.s1Off == s1Off && UnicodeNfData.s2Off == s2Off && UnicodeNfData.recOff == recOff &&
  UnicodeNfData.recW == recW && UnicodeNfData.decOff == decOff && UnicodeNfData.pairOff == pairOff
#guard (List.range (limit + 0x100)).all agrees
#guard (List.range 0x300).all nfcInert && (List.range 0xC0).all nfdInert && (List.range 0x300).all (!isSecond ·)
-- The Unicode 16 composites whose decomposition starts with a character that combines backwards are not inert.
#guard !nfcInert 0x16D68 && !nfcInert 0x16121 && nfcInert 0xE9 && !nfcInert 0x301 && !nfcInert 0x1161 &&
  nfcInert 0xAC00 && !nfdInert 0xAC00 && !nfdInert 0xE9 && nfdInert 0x1100

end Noema.Stdlib.UnicodeNfCheck
