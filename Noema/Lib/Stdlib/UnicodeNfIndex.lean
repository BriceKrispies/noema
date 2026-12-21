import Std.Data.HashMap
import Std.Data.HashSet
import Noema.Lib.Stdlib.UnicodeTables
/-!
# The normalization index: one byte table for `std.str.nfc`, `nfd` and `is_nfc`

The generated tables of `Noema.Stdlib.UnicodeTables` (hexadecimal text, one record per code point that has a
decomposition, a combining class or a composition) are the source. This module derives from them one table that the
normalization functions read with `bytes.get` at computed offsets: a code point's properties cost two lookups of a
two-stage table instead of a binary search whose every probe parses hexadecimal digits. The derivation is written out
as `Noema/Lib/Stdlib/UnicodeNfData.lean` (`moduleText`, by `tools/unicode-normalization/gen_nf_index.lean`), so the
library holds the table as a string literal and nothing is computed when it is loaded; `Noema.Stdlib.UnicodeNfCheck`
checks at build time that the file is this derivation and that the table read back gives every code point the
properties of the generated tables.

Every byte of the table is a base-128 digit (below `0x80`, so the table is an ASCII string); a field of `k` digits is
read least significant first. Layout:

* stage 1, at `s1Off`: 2 digits per block of `blockSize` code points below `limit`: the block's number;
* stage 2, at `s2Off`: `blockSize` entries of 2 digits per distinct block: the record number of each code point;
* records, at `recOff`, `recW` = 9 bytes each: canonical combining class (2), flags (1: bit 0 *not NFC-inert*, bit 1
  *not NFD-inert*, bit 2 *can combine with a preceding starter*), the index of the full canonical decomposition in the
  decomposition list (2) and its length (1, 0 for none), the index of the code point's pairs as the first character of
  a primary composite in the pair list (2) and their number (1);
* decomposition list, at `decOff`: 3 digits per code point;
* pair list, at `pairOff`: 6 digits per pair, the second character (3) and the composite (3), grouped by first
  character in the order of the generated pair table.

Record 0 is the default (class 0, no flag, no decomposition, no pair): every code point at or above `limit` and every
code point no table names. Hangul syllables and jamo are algorithmic (section 3.12 of the standard): syllables are
NFC-inert but not NFD-inert, and the vowel and trailing jamo combine with a preceding starter.

**Inert code points.** A code point is *NFC-inert* when a normalization boundary lies before it and NFC keeps it: its
class is 0, it combines with no preceding character, and it either has no decomposition or is a primary composite
whose decomposition starts with a starter that combines with no preceding character (UAX #15, NFC_Quick_Check=Yes with
class 0; the last condition excludes the Unicode 16 composites such as U+16D68 = U+16D67 U+16D67, whose first
character combines backwards). It is *NFD-inert* when its class is 0 and it has no canonical decomposition (Hangul
syllables decompose). `std.str.nfc` cuts its input before each NFC-inert character, normalizes only the segments that
hold a character that is not, and copies the rest; `std.str.nfd` does the same with NFD-inert characters.
-/
namespace Noema.Stdlib.UnicodeNfIndex

open UnicodeTables

/-! ## The generated tables, parsed -/

def hexDigit (b : UInt8) : Nat := if b ≤ 0x39 then b.toNat - 0x30 else b.toNat - 0x37

/-- The value of `k` hexadecimal digits at byte `off` of `t`. -/
def hexAt (t : ByteArray) (off k : Nat) : Nat :=
  (List.range k).foldl (fun acc j => acc * 16 + hexDigit (t[off + j]?.getD 0x30)) 0

def decompText : ByteArray := unicodeDecompData.toUTF8
def cccText : ByteArray := unicodeCccData.toUTF8
def pairText : ByteArray := unicodePairData.toUTF8

/-- Every canonical decomposition of the table: the code point and its full decomposition, in table order. -/
def decomps : Array (Nat × Array Nat) :=
  (Array.range decompCount).map fun i =>
    let o := i * decompWidth
    (hexAt decompText o 6, (Array.range (hexAt decompText (o + 6) 1)).map fun j => hexAt decompText (o + 7 + 6 * j) 6)

/-- Every non-zero canonical combining class: the code point and its class. -/
def cccs : Array (Nat × Nat) :=
  (Array.range cccCount).map fun i => (hexAt cccText (i * 8) 6, hexAt cccText (i * 8 + 6) 2)

/-- Every primary composite: first, second, composite, sorted by (first, second). -/
def pairs : Array (Nat × Nat × Nat) :=
  (Array.range pairCount).map fun i =>
    (hexAt pairText (i * 18) 6, hexAt pairText (i * 18 + 6) 6, hexAt pairText (i * 18 + 12) 6)

def cccMap : Std.HashMap Nat Nat := cccs.foldl (fun m (cp, c) => m.insert cp c) {}

/-- Each decomposed code point: its index in the decomposition list and its decomposition. -/
def decompMap : Std.HashMap Nat (Nat × Array Nat) :=
  (decomps.foldl (fun (m, off) (cp, d) => (m.insert cp (off, d), off + d.size))
    ((({} : Std.HashMap Nat (Nat × Array Nat)), 0) : Std.HashMap Nat (Nat × Array Nat) × Nat)).1

/-- Each first character of a primary composite: the index of its first pair and its number of pairs. -/
def firstMap : Std.HashMap Nat (Nat × Nat) :=
  (pairs.foldl (fun (m, i) (a, _, _) =>
      (m.insert a (match m.get? a with | some (o, n) => (o, n + 1) | none => (i, 1)), i + 1))
    ((({} : Std.HashMap Nat (Nat × Nat)), 0) : Std.HashMap Nat (Nat × Nat) × Nat)).1

def secondSet : Std.HashSet Nat := pairs.foldl (fun s (_, b, _) => s.insert b) {}
def compositeSet : Std.HashSet Nat := pairs.foldl (fun s (_, _, c) => s.insert c) {}

/-! ## Hangul (section 3.12 of the standard) -/

def sBase : Nat := 0xAC00
def sCount : Nat := 11172
def isHangulSyllable (cp : Nat) : Bool := sBase ≤ cp && cp < sBase + sCount
/-- A vowel or trailing jamo: it combines with a preceding leading jamo or LV syllable. -/
def isHangulVT (cp : Nat) : Bool := (0x1161 ≤ cp && cp ≤ 0x1175) || (0x11A8 ≤ cp && cp ≤ 0x11C2)

/-! ## Properties -/

def cccOf (cp : Nat) : Nat := cccMap.getD cp 0
def isSecond (cp : Nat) : Bool := secondSet.contains cp || isHangulVT cp

def nfcInert (cp : Nat) : Bool :=
  cccOf cp == 0 && !isSecond cp &&
    (match decompMap.get? cp with
     | none => true
     | some (_, d) =>
       let f := d.getD 0 0
       compositeSet.contains cp && cccOf f == 0 && !isSecond f)

def nfdInert (cp : Nat) : Bool := cccOf cp == 0 && (decompMap.get? cp).isNone && !isHangulSyllable cp

/-- A record: class, flags, decomposition index and length, pair index and number. -/
structure Rec where
  ccc : Nat
  flags : Nat
  decOff : Nat
  decLen : Nat
  pairOff : Nat
  pairLen : Nat
  deriving BEq, Hashable, Inhabited

def Rec.default : Rec := ⟨0, 0, 0, 0, 0, 0⟩

def recOfCp (cp : Nat) : Rec :=
  let (dOff, dLen) := match decompMap.get? cp with | some (o, d) => (o, d.size) | none => (0, 0)
  let (pOff, pLen) := firstMap.getD cp (0, 0)
  { ccc := cccOf cp,
    flags := (if nfcInert cp then 0 else 1) + (if nfdInert cp then 0 else 2) + (if isSecond cp then 4 else 0),
    decOff := dOff, decLen := dLen, pairOff := pOff, pairLen := pLen }

/-! ## The table -/

def blockSize : Nat := 64
/-- Code points at or above `limit` have the default record (the tables end below U+2FA1E). -/
def limit : Nat := 0x30000
def blockCount : Nat := limit / blockSize

/-- Every code point whose record may differ from the default: the tables' code points and the Hangul ranges. -/
def namedCps : Array Nat :=
  decomps.map (·.1) ++ cccs.map (·.1) ++ pairs.map (·.1) ++ pairs.map (·.2.1) ++
    (Array.range sCount).map (· + sBase) ++ (Array.range 0x15).map (· + 0x1161) ++ (Array.range 0x1B).map (· + 0x11A8)

/-- The record numbers (record 0 the default) and the record of every named code point below `limit`. -/
def interned : Array Rec × Std.HashMap Rec Nat × Array Nat :=
  namedCps.foldl (fun (recs, ids, perCp) cp =>
      if limit ≤ cp then (recs, ids, perCp) else
      let r := recOfCp cp
      match ids.get? r with
      | some k => (recs, ids, perCp.setIfInBounds cp k)
      | none => (recs.push r, ids.insert r recs.size, perCp.setIfInBounds cp recs.size))
    (#[Rec.default], ({} : Std.HashMap Rec Nat).insert Rec.default 0, Array.replicate limit 0)

def records : Array Rec := interned.1
def recordOfCp : Array Nat := interned.2.2

/-- The distinct blocks of stage 2 and the block number of each block of code points. -/
def blocks : Array (Array Nat) × Array Nat :=
  let (bs, _, s1) := (Array.range blockCount).foldl (fun (bs, ids, s1) b =>
      let blk := recordOfCp.extract (b * blockSize) (b * blockSize + blockSize)
      match ids.get? blk with
      | some k => (bs, ids, s1.push k)
      | none => (bs.push blk, ids.insert blk bs.size, s1.push bs.size))
    ((#[], {}, #[]) : Array (Array Nat) × Std.HashMap (Array Nat) Nat × Array Nat)
  (bs, s1)

/-- `v` as `k` base-128 digits, least significant first (every byte of the table is below `0x80`, so the table is an
ASCII string). -/
def pushDigits (k : Nat) (b : ByteArray) (v : Nat) : ByteArray :=
  (List.range k).foldl (fun b j => b.push (UInt8.ofNat (v / 128 ^ j % 128))) b

/-- Digits per field. -/
def idxW : Nat := 2
def cpW : Nat := 3
/-- Bytes per record: class (2), flags (1), decomposition index (2) and length (1), pair index (2) and number (1). -/
def recW : Nat := 9

def s1Off : Nat := 0
def s2Off : Nat := s1Off + idxW * blockCount
def recOff : Nat := s2Off + idxW * blockSize * blocks.1.size
def decOff : Nat := recOff + recW * records.size
def decTotal : Nat := decomps.foldl (fun n d => n + d.2.size) 0
def pairOff : Nat := decOff + cpW * decTotal
def pairW : Nat := 2 * cpW

/-- The table (see the module header for its layout). -/
def data : ByteArray :=
  let b := blocks.2.foldl (pushDigits idxW) ByteArray.empty
  let b := blocks.1.foldl (fun b blk => blk.foldl (pushDigits idxW) b) b
  let b := records.foldl (fun b r =>
    let b := pushDigits 1 (pushDigits 2 b r.ccc) r.flags
    let b := pushDigits 1 (pushDigits idxW b r.decOff) r.decLen
    pushDigits 1 (pushDigits idxW b r.pairOff) r.pairLen) b
  let b := decomps.foldl (fun b d => d.2.foldl (pushDigits cpW) b) b
  pairs.foldl (fun b (_, s, c) => pushDigits cpW (pushDigits cpW b s) c) b

/-! ## The generated module -/

def hex2 (v : Nat) : String :=
  let d (x : Nat) : Char := if x < 10 then Char.ofNat (48 + x) else Char.ofNat (87 + x)
  String.ofList [d (v / 16 % 16), d (v % 16)]

/-- A table byte inside a Lean string literal. -/
def escByte (v : Nat) : String :=
  if v == 34 then "\\\"" else if v == 92 then "\\\\" else if 32 ≤ v && v < 127 then String.singleton (Char.ofNat v)
  else "\\x" ++ hex2 v

/-- The text of `Noema/Lib/Stdlib/UnicodeNfData.lean`: the table as an ASCII string literal (in chunks of 256 bytes)
and its offsets. -/
def moduleText : String :=
  let bytes := data.toList.map UInt8.toNat
  let rec chunks (fuel : Nat) (xs : List Nat) (acc : Array String) : Array String :=
    match fuel, xs with
    | 0, _ => acc
    | _, [] => acc
    | f + 1, _ => chunks f (xs.drop 256) (acc.push ("    \"" ++ String.join ((xs.take 256).map escByte) ++ "\""))
  let body := ",\n".intercalate (chunks (bytes.length / 256 + 1) bytes #[]).toList
  let nat (n : String) (v : Nat) : String := s!"def {n} : Nat := {v}\n"
  "/-!\n# The normalization index (generated)\n\n" ++
  "Generated by `lake env lean --run tools/unicode-normalization/gen_nf_index.lean` from\n" ++
  "`Noema.Stdlib.UnicodeNfIndex` (which derives it from `Noema.Stdlib.UnicodeTables`). Do not edit: regenerate.\n" ++
  "`Noema.Stdlib.UnicodeNfCheck` checks that this file is that derivation. The layout is described in\n" ++
  "`Noema.Stdlib.UnicodeNfIndex`.\n-/\n" ++
  "namespace Noema.Stdlib.UnicodeNfData\n\n" ++
  nat "blockSize" blockSize ++ nat "limit" limit ++ nat "s1Off" s1Off ++ nat "s2Off" s2Off ++ nat "recOff" recOff ++
  nat "recW" recW ++ nat "decOff" decOff ++ nat "pairOff" pairOff ++ nat "size" data.size ++
  "\n/-- The table: an ASCII string, one base-128 digit per byte. -/\ndef text : String :=\n  String.join [\n" ++
  body ++ "]\n\nend Noema.Stdlib.UnicodeNfData\n"

end Noema.Stdlib.UnicodeNfIndex
