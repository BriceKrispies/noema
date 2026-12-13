import Noema.Lib.Stdlib.Core
/-!
# The standard library: text predicates and ASCII text functions (WG-6706)

Definitions over the kernel's string primitives (`str.byteLen`, `str.byteAt`, `str.slice`, `str.length`, `str.append`,
`char.ofU32`, `char.toU32`). Offsets are UTF-8 byte offsets, as in the kernel; a string is always valid UTF-8, so
decoding needs no error path.

* characters: `std.char.code`, `std.char.is_whitespace` (the Unicode `White_Space` property, as Rust's
  `char::is_whitespace`), `is_control` (general category `Cc`, as Rust's `char::is_control`), `is_ascii`,
  `is_ascii_digit`, `is_ascii_alpha`, `is_ascii_alnum`, `is_ascii_upper`, `is_ascii_lower`, `is_ascii_printable`
  (`0x20 ..= 0x7E`);
* strings: `std.str.chars`, `char_len` (code points), `char_at`, `utf8_width`, `all_chars`, `any_chars`,
  `has_control`, `is_ascii`, `is_printable_ascii`, `trim`, `trim_start`, `trim_end` (`White_Space`, as Rust's
  `str::trim`), `lower_ascii`, `upper_ascii`, `prefix_bytes`, `prefix_chars`, `starts_with`, `ends_with`, `find`
  (the byte offset of the first occurrence, or `-1`), `contains`;
* `std.str.is_nfc` answers only for an ASCII string (always in NFC); any other string fails with
  `std.str.is_nfc: non-ASCII text needs the Unicode normalization tables (not provided)`, so it never answers wrongly.
-/
namespace Noema.Stdlib

open Noema Noema.Regex.Dsl

def byteAtI (s i : B) : B := toIntB .u8 (primB .strByteAt [s, i])
def byteLenB (s : B) : B := primB .strByteLen [s]
def sliceB (s off n : B) : B := primB .strSlice [s, off, n]
def appendB (a b : B) : B := primB .strAppend [a, b]
def codeB (c : B) : B := toIntB .u32 (primB .charToU32 [c])
def inRange (x : B) (lo hi : Int) : B := andB (leB (intB lo) x) (leB x (intB hi))

/-- The byte length of the UTF-8 sequence that starts at byte `i`. -/
def utf8WidthDef : DefDecl :=
  gdef 0 [.str, .int] .int (a2 fun s i =>
    letB (byteAtI s i) fun b0 =>
      iteB (ltB b0 (intB 0x80)) (intB 1) (iteB (ltB b0 (intB 0xE0)) (intB 2) (iteB (ltB b0 (intB 0xF0)) (intB 3) (intB 4))))

/-- The character whose encoding starts at byte `i`. -/
def charAtDef : DefDecl :=
  gdef 0 [.str, .int] .char (a2 fun s i =>
    let cont (k : Nat) : B := subB (byteAtI s (addB i (intB k))) (intB 0x80)
    letB (byteAtI s i) fun b0 =>
    letB (iteB (ltB b0 (intB 0x80)) b0
      (iteB (ltB b0 (intB 0xE0)) (addB (mulB (subB b0 (intB 0xC0)) (intB 64)) (cont 1))
        (iteB (ltB b0 (intB 0xF0))
          (addB (addB (mulB (subB b0 (intB 0xE0)) (intB 4096)) (mulB (cont 1) (intB 64))) (cont 2))
          (addB (addB (addB (mulB (subB b0 (intB 0xF0)) (intB 262144)) (mulB (cont 1) (intB 4096)))
            (mulB (cont 2) (intB 64))) (cont 3))))) fun code =>
    primB .charOfU32 [ofIntB .u32 code])

def charAt (s i : B) : B := callT "std.str.char_at" [] [s, i]
def width (s i : B) : B := callT "std.utf8.width" [] [s, i]

/-- `std.str.chars s`: the characters in order (`chars_from s i acc` appends those from byte `i` on). -/
def charsFromDef : DefDecl :=
  gdef 0 [.str, .int, .array .char] (.array .char) (a3 fun s i acc =>
    iteB (leB (byteLenB s) i) acc
      (callT "std.str.chars_from" [] [s, addB i (width s i), arrPushB .char acc (charAt s i)]))
def charsDef : DefDecl :=
  gdef 0 [.str] (.array .char) (a1 fun s => callT "std.str.chars_from" [] [s, intB 0, arrEmptyB .char])

/-- `all_chars s p`: every character satisfies `p`. -/
def allCharsGoDef : DefDecl :=
  gdef 0 [.str, .arrow .char [] .bool, .int] .bool (a3 fun s p i =>
    iteB (leB (byteLenB s) i) trueB
      (iteB (appB p (charAt s i)) (callT "std.str.all_chars_go" [] [s, p, addB i (width s i)]) falseB))

def allCharsDef : DefDecl :=
  gdef 0 [.str, .arrow .char [] .bool] .bool (a2 fun s p => callT "std.str.all_chars_go" [] [s, p, intB 0])

def anyCharsGoDef : DefDecl :=
  gdef 0 [.str, .arrow .char [] .bool, .int] .bool (a3 fun s p i =>
    iteB (leB (byteLenB s) i) falseB
      (iteB (appB p (charAt s i)) trueB (callT "std.str.any_chars_go" [] [s, p, addB i (width s i)])))

def anyCharsDef : DefDecl :=
  gdef 0 [.str, .arrow .char [] .bool] .bool (a2 fun s p => callT "std.str.any_chars_go" [] [s, p, intB 0])

def charPred (body : B → B) : DefDecl := gdef 0 [.char] .bool (a1 fun c => letB (codeB c) body)

/-- Unicode `White_Space`: U+0009..U+000D, U+0020, U+0085, U+00A0, U+1680, U+2000..U+200A, U+2028, U+2029,
U+202F, U+205F, U+3000. -/
def isWhitespaceDef : DefDecl := charPred fun c =>
  orB (inRange c 0x09 0x0D) (orB (eqB c (intB 0x20)) (orB (eqB c (intB 0x85)) (orB (eqB c (intB 0xA0))
    (orB (eqB c (intB 0x1680)) (orB (inRange c 0x2000 0x200A) (orB (inRange c 0x2028 0x2029)
      (orB (eqB c (intB 0x202F)) (orB (eqB c (intB 0x205F)) (eqB c (intB 0x3000))))))))))

/-- General category `Cc`: U+0000..U+001F and U+007F..U+009F. -/
def isControlDef : DefDecl := charPred fun c => orB (inRange c 0 0x1F) (inRange c 0x7F 0x9F)
def isAsciiDef : DefDecl := charPred fun c => ltB c (intB 0x80)
def isDigitDef : DefDecl := charPred fun c => inRange c 0x30 0x39
def isUpperDef : DefDecl := charPred fun c => inRange c 0x41 0x5A
def isLowerDef : DefDecl := charPred fun c => inRange c 0x61 0x7A
def isAlphaDef : DefDecl := charPred fun c => orB (inRange c 0x41 0x5A) (inRange c 0x61 0x7A)
def isAlnumDef : DefDecl := charPred fun c => orB (inRange c 0x30 0x39) (orB (inRange c 0x41 0x5A) (inRange c 0x61 0x7A))
def isPrintableDef : DefDecl := charPred fun c => inRange c 0x20 0x7E
def codeDef : DefDecl := gdef 0 [.char] .int (a1 codeB)

def strPredAll (pred : DefId) : DefDecl := gdef 0 [.str] .bool (a1 fun s => callT "std.str.all_chars" [] [s, refT pred []])
def strPredAny (pred : DefId) : DefDecl := gdef 0 [.str] .bool (a1 fun s => callT "std.str.any_chars" [] [s, refT pred []])

def isWs (s i : B) : B := callT "std.char.is_whitespace" [] [charAt s i]

/-- The byte offset of the first character that is not white space (the byte length if there is none). -/
def wsStartDef : DefDecl :=
  gdef 0 [.str, .int] .int (a2 fun s i =>
    iteB (leB (byteLenB s) i) i (iteB (isWs s i) (callT "std.str.ws_start" [] [s, addB i (width s i)]) i))

/-- The byte offset just after the last character that is not white space, scanning from `i` with `last` the end
found so far. -/
def wsEndDef : DefDecl :=
  gdef 0 [.str, .int, .int] .int (a3 fun s i last =>
    iteB (leB (byteLenB s) i) last
      (letB (addB i (width s i)) fun nxt =>
        callT "std.str.ws_end" [] [s, nxt, iteB (isWs s i) last nxt]))

def trimStartDef : DefDecl := gdef 0 [.str] .str (a1 fun s =>
  letB (callT "std.str.ws_start" [] [s, intB 0]) fun a => sliceB s a (subB (byteLenB s) a))
def trimEndDef : DefDecl := gdef 0 [.str] .str (a1 fun s =>
  sliceB s (intB 0) (callT "std.str.ws_end" [] [s, intB 0, intB 0]))
def trimDef : DefDecl := gdef 0 [.str] .str (a1 fun s =>
  letB (callT "std.str.ws_start" [] [s, intB 0]) fun a =>
  letB (callT "std.str.ws_end" [] [s, a, a]) fun e => sliceB s a (subB e a))

/-- ASCII case mapping: each letter in `lo ..= lo+25` becomes the letter of `table` at the same index; every other
character is kept. -/
def caseMapDef (self : DefId) (lo : Int) (table : String) : DefDecl :=
  gdef 0 [.str, .int, .str] .str (a3 fun s i acc =>
    iteB (leB (byteLenB s) i) acc
      (letB (byteAtI s i) fun b =>
      letB (width s i) fun w =>
        callT self [] [s, addB i w,
          appendB acc (iteB (inRange b lo (lo + 25)) (sliceB (strB table) (subB b (intB lo)) (intB 1)) (sliceB s i w))]))

def lowerAsciiDef : DefDecl := gdef 0 [.str] .str (a1 fun s => callT "std.str.lower_ascii_from" [] [s, intB 0, strB ""])
def upperAsciiDef : DefDecl := gdef 0 [.str] .str (a1 fun s => callT "std.str.upper_ascii_from" [] [s, intB 0, strB ""])

def charLenDef : DefDecl := gdef 0 [.str] .int (a1 fun s => primB .strLen [s])
def prefixBytesDef : DefDecl := gdef 0 [.str, .int] .str (a2 fun s n => sliceB s (intB 0) n)

/-- The byte offset after the first `n` characters (the byte length if the string is shorter). -/
def charOffsetDef : DefDecl :=
  gdef 0 [.str, .int, .int] .int (a3 fun s i n =>
    iteB (orB (leB n (intB 0)) (leB (byteLenB s) i)) i (callT "std.str.char_offset" [] [s, addB i (width s i), subB n (intB 1)]))
def prefixCharsDef : DefDecl :=
  gdef 0 [.str, .int] .str (a2 fun s n => sliceB s (intB 0) (callT "std.str.char_offset" [] [s, intB 0, n]))

/-- `p` occurs in `s` at byte offset `off` (byte comparison; `off + len p <= len s`). -/
def matchAtDef : DefDecl :=
  gdef 0 [.str, .str, .int] .bool (a3 fun s p off =>
    appB (recB .int .bool fun go k =>
      iteB (leB (byteLenB p) k) trueB
        (andB (eqB (byteAtI s (addB off k)) (byteAtI p k)) (appB go (addB k (intB 1))))) (intB 0))

def matchAt (s p off : B) : B := callT "std.str.match_at" [] [s, p, off]

def startsWithDef : DefDecl :=
  gdef 0 [.str, .str] .bool (a2 fun s p => andB (leB (byteLenB p) (byteLenB s)) (matchAt s p (intB 0)))
def endsWithDef : DefDecl :=
  gdef 0 [.str, .str] .bool (a2 fun s p =>
    andB (leB (byteLenB p) (byteLenB s)) (matchAt s p (subB (byteLenB s) (byteLenB p))))
def findDef : DefDecl :=
  gdef 0 [.str, .str] .int (a2 fun s p =>
    appB (recB .int .int fun go off =>
      iteB (ltB (subB (byteLenB s) (byteLenB p)) off) (intB (-1))
        (iteB (matchAt s p off) off (appB go (addB off (intB 1))))) (intB 0))
def containsDef : DefDecl :=
  gdef 0 [.str, .str] .bool (a2 fun s p => leB (intB 0) (callT "std.str.find" [] [s, p]))

def isNfcDef : DefDecl :=
  gdef 0 [.str] .bool (a1 fun s =>
    iteB (callT "std.str.is_ascii" [] [s]) trueB
      (failB .bool "std.str.is_nfc: non-ASCII text needs the Unicode normalization tables (not provided)"))

def textDefs : List (DefId × DefDecl) := [
  ("std.utf8.width", utf8WidthDef), ("std.str.char_at", charAtDef), ("std.str.chars_from", charsFromDef), ("std.str.chars", charsDef),
  ("std.str.all_chars_go", allCharsGoDef), ("std.str.any_chars_go", anyCharsGoDef),
  ("std.str.all_chars", allCharsDef), ("std.str.any_chars", anyCharsDef),
  ("std.char.code", codeDef), ("std.char.is_whitespace", isWhitespaceDef), ("std.char.is_control", isControlDef),
  ("std.char.is_ascii", isAsciiDef), ("std.char.is_ascii_digit", isDigitDef), ("std.char.is_ascii_upper", isUpperDef),
  ("std.char.is_ascii_lower", isLowerDef), ("std.char.is_ascii_alpha", isAlphaDef),
  ("std.char.is_ascii_alnum", isAlnumDef), ("std.char.is_ascii_printable", isPrintableDef),
  ("std.str.has_control", strPredAny "std.char.is_control"), ("std.str.is_ascii", strPredAll "std.char.is_ascii"),
  ("std.str.is_printable_ascii", strPredAll "std.char.is_ascii_printable"),
  ("std.str.ws_start", wsStartDef), ("std.str.ws_end", wsEndDef),
  ("std.str.trim_start", trimStartDef), ("std.str.trim_end", trimEndDef), ("std.str.trim", trimDef),
  ("std.str.lower_ascii_from", caseMapDef "std.str.lower_ascii_from" 0x41 "abcdefghijklmnopqrstuvwxyz"),
  ("std.str.upper_ascii_from", caseMapDef "std.str.upper_ascii_from" 0x61 "ABCDEFGHIJKLMNOPQRSTUVWXYZ"),
  ("std.str.lower_ascii", lowerAsciiDef), ("std.str.upper_ascii", upperAsciiDef),
  ("std.str.char_len", charLenDef), ("std.str.prefix_bytes", prefixBytesDef),
  ("std.str.char_offset", charOffsetDef), ("std.str.prefix_chars", prefixCharsDef),
  ("std.str.match_at", matchAtDef), ("std.str.starts_with", startsWithDef), ("std.str.ends_with", endsWithDef),
  ("std.str.find", findDef), ("std.str.contains", containsDef), ("std.str.is_nfc", isNfcDef)]

end Noema.Stdlib
