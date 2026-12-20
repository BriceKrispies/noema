import Noema.Core.Machine
import Noema.Core.Check
import Noema.Lib.Stdlib
/-!
# Test vectors for the standard library (checked at build time, WG-6706)

Every `#guard` below runs a library definition on the reference machine (`runFast`) when the module is built. The
BLAKE3 vectors are the outputs of the BLAKE3 reference C implementation (1.8.7); the `f64` vectors are the bits the
pure-Rust `libm` crate (0.2.16) returns for the same inputs (contracts §10 rule 3), recorded from a run of that crate.
-/
namespace Noema.Stdlib.Vectors

open Noema Noema.Stdlib Noema.Regex.Dsl

-- the library type checks
#guard (match Check.checkSnapshot snapshot with | .ok _ => true | .error _ => false)

def run (b : B) : Outcome := (runFast program 50000000 (.start b.run)).1

def lit? : Outcome → Option Lit
  | .value (.lit l) => some l
  | _ => none

def failed? : Outcome → Option String
  | .failed m => some m
  | _ => none

def hex (b : B) : Option String :=
  match run b with
  | .value (.arr xs) => some (String.join (xs.toList.map fun v => match v with
      | .lit (.u8 x) => let s := String.ofList (Nat.toDigits 16 x.toNat); if s.length < 2 then "0" ++ s else s
      | _ => "?"))
  | _ => none

def f64Of (d : String) (args : List B) : Option UInt64 :=
  match lit? (run (callT d [] args)) with
  | some (.f64 b) => some b
  | _ => none

/-! ## BLAKE3 and seeds -/

#guard hex (callT "std.hash.blake3" [] [arrEmptyB .u8]) == some "af1349b9f5f9a1a6a0404dea36dcc9499bcb25c9adc112b7cc9a93cae41f3262"
#guard hex (callT "std.hash.blake3" [] [callT "std.str.bytes" [] [strB "abc"]]) == some "6437b3ac38465133ffb63b75273a8db548c558465d79db03fd359c6cd5bd9d85"
#guard hex (callT "std.hash.blake3_derive_key" [] [strB "ctx", arrEmptyB .u8]) == some "94f45251bbb27e4cb8a340c51e46cf90977244a2ffd30dcb139e62e204fe48bb"
-- le8(42) ++ "leg.front.left" under "eidovra.seed.v1": the first eight bytes 02 e4 4c 45 05 9f 07 a2
#guard lit? (run (callT "std.rand.derive" [] [strB "eidovra.seed.v1", u64B 42, strB "leg.front.left"])) == some (.u64 11675475403967620098)
-- SplitMix64 of seed + index * 0x9E3779B97F4A7C15
#guard lit? (run (callT "std.rand.draw_u64" [] [u64B 1, u64B 2])) == some (.u64 13757245211066428519)

/-! ## SHA-256 (FIPS 180-4 examples; the last from Python's hashlib) -/

#guard hex (callT "std.crypto.sha256" [] [arrEmptyB .u8]) == some "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
#guard hex (callT "std.crypto.sha256" [] [callT "std.str.bytes" [] [strB "abc"]]) == some "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
-- 56 bytes: the length no longer fits the first block, so the padding takes a second one
#guard hex (callT "std.crypto.sha256" [] [callT "std.str.bytes" [] [strB "abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq"]]) == some "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1"
#guard hex (callT "std.crypto.sha256" [] [callT "std.array.tabulate" [.u8] [intB 1000, fnB .int .u8 fun j => ofIntB .u8 (modB j (intB 251))]]) == some "4e4c294b331f7a2099a379bec34b9f9fc03dc46ab465d998f4d683da53487e6d"
#guard lit? (run (callT "std.crypto.sha256_hex" [] [callT "std.str.bytes" [] [strB "abc"]])) == some (.str "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")

/-! ## int -/

#guard lit? (run (callT "std.int.and" [] [intB (-12345678901234567890123), intB 98765432109876543210])) == some (.int 1729664867975313952)
#guard lit? (run (callT "std.int.div_round_half_even" [] [intB (-5), intB 2])) == some (.int (-2))
#guard failed? (run (callT "std.int.div_floor" [] [intB 1, intB 0])) == some "division by zero"
-- total on a negative count or exponent (WG-6877): the shift goes the other way, a negative power is 0
#guard lit? (run (callT "std.int.shr" [] [intB 5, intB (-2)])) == some (.int 20)
#guard lit? (run (callT "std.int.shl" [] [intB 20, intB (-2)])) == some (.int 5)
#guard lit? (run (callT "std.int.pow2" [] [intB (-3)])) == some (.int 0)
#guard lit? (run (callT "std.int.pow2" [] [intB 100])) == some (.int 1267650600228229401496703205376)
#guard lit? (run (callT "std.int.pow" [] [intB 3, intB 40])) == some (.int 12157665459056928801)
#guard lit? (run (callT "std.int.xor" [] [intB (-5), intB 3])) == some (.int (-8))
#guard lit? (run (callT "std.int.bit_length" [] [intB 1000])) == some (.int 10)
#guard lit? (run (callT "std.int.bit_length" [] [intB 0])) == some (.int 0)

/-! ## f64 (libm 0.2.16 bits) -/

#guard f64Of "std.f64.sin" [fB 0x3FE6666666666666] == some 4603977816617654712
#guard f64Of "std.f64.exp" [fB 0x4086340000000000] == some 0x7FF0000000000000
#guard f64Of "std.f64.round_half_even" [fB 0xC004000000000000] == some 0xC000000000000000
#guard f64Of "std.f64.floor" [fB 0x8000000000000000] == some 0x8000000000000000
-- f64.pow (mechanical-forms.md section 2): ((1.0 * X) * X) ... * X, N factors, 1.0 for N = 0
#guard f64Of "std.f64.powi" [fB 0x3FF8000000000000, intB 0] == some 0x3FF0000000000000
#guard f64Of "std.f64.powi" [fB 0x3FF8000000000000, intB 1] == some 0x3FF8000000000000
#guard f64Of "std.f64.powi" [fB 0x3FF8000000000000, intB 2] == some 0x4002000000000000
#guard f64Of "std.f64.powi" [fB 0x3FF8000000000000, intB 3] == some 0x400B000000000000
#guard f64Of "std.f64.powi" [fB 0xC004000000000000, intB 3] == some 0xC02F400000000000
-- 0.1^4 by the left-to-right product is ...432F; libm pow gives ...432E and squaring gives ...4330
#guard f64Of "std.f64.powi" [fB 0x3FB999999999999A, intB 4] == some 0x3F1A36E2EB1C432F
#guard failed? (run (callT "std.f64.powi" [] [fB 0x3FF8000000000000, intB (-1)])) == some "std.f64.powi: negative exponent"
-- 1e300: the Payne-Hanek reduction (values from a correctly rounded reference)
#guard f64Of "std.f64.sin" [fB 0x7E37E43C8800759C] == some 0xBFEA2C16B010E385
#guard f64Of "std.f64.cos" [fB 0x7E37E43C8800759C] == some 0xBFE2699022ADC4C1

/-! ## Maps iterate in key order -/

def mStr : List Ty := [.str, .int]
def ins (m : B) (k : String) (v : Int) : B := callT "std.map.insert" mStr [refT "std.cmp.str" [], m, strB k, intB v]
#guard lit? (run (arrFoldB .str .str (callT "std.map.keys" mStr [ins (ins (ins (refT "std.map.empty" mStr) "pear" 2) "apple" 1) "fig" 3])
  (strB "") (lam2 .str .str .str fun acc k => primB .strAppend [acc, k]))) == some (.str "applefigpear")

/-! ## Text -/

#guard lit? (run (callT "std.str.trim" [] [strB " \t héllo 　\n"])) == some (.str "héllo")
#guard lit? (run (callT "std.str.nfd" [] [strB "é"])) == some (.str "e\u0301")
#guard lit? (run (callT "std.str.nfc" [] [strB "e\u0301"])) == some (.str "é")
#guard lit? (run (callT "std.str.is_nfc" [] [strB "é"])) == some (.bool true)
#guard lit? (run (callT "std.str.is_nfc" [] [strB "e\u0301"])) == some (.bool false)

/-! ## Unicode properties, lowercasing, grapheme clusters (the full conformance run is `UnicodePropTest`) -/

def chr (c : Char) : B := litB (.char c)
def strs? : Outcome → Option (List String)
  | .value (.arr xs) => xs.toList.mapM fun v => match v with | .lit (.str s) => some s | _ => none
  | _ => none

-- a family ZWJ sequence, a base with a combining mark and a flag (two regional indicators) are one cluster each
#guard strs? (run (callT "std.str.graphemes" [] [strB "👨‍👩‍👧"])) == some ["👨‍👩‍👧"]
#guard strs? (run (callT "std.str.graphemes" [] [strB "e\u0301"])) == some ["e\u0301"]
#guard strs? (run (callT "std.str.graphemes" [] [strB "🇫🇷"])) == some ["🇫🇷"]
#guard strs? (run (callT "std.str.graphemes" [] [strB "🇫🇷🇩🇪x\r\n"])) == some ["🇫🇷", "🇩🇪", "x", "\r\n"]
#guard strs? (run (callT "std.str.graphemes" [] [strB ""])) == some []
#guard lit? (run (callT "std.str.grapheme_count" [] [strB "👨‍👩‍👧e\u0301🇫🇷"])) == some (.int 3)
-- Devanagari KSSA: KA, VIRAMA, SSA is one cluster (GB9c)
#guard lit? (run (callT "std.str.grapheme_count" [] [strB "\u0915\u094D\u0937"])) == some (.int 1)
#guard lit? (run (callT "std.char.is_alphanumeric" [] [chr 'é'])) == some (.bool true)
#guard lit? (run (callT "std.char.is_alphanumeric" [] [chr '٣'])) == some (.bool true)
#guard lit? (run (callT "std.char.is_alphanumeric" [] [chr '_'])) == some (.bool false)
#guard lit? (run (callT "std.char.is_alphabetic" [] [chr '٣'])) == some (.bool false)
#guard lit? (run (callT "std.char.is_numeric" [] [chr '٣'])) == some (.bool true)
#guard lit? (run (callT "std.char.is_numeric" [] [chr '½'])) == some (.bool true)
#guard lit? (run (callT "std.char.is_numeric" [] [chr 'Ⅻ'])) == some (.bool true)
#guard lit? (run (callT "std.char.is_emoji" [] [chr '#'])) == some (.bool true)
#guard lit? (run (callT "std.char.is_emoji_presentation" [] [chr '#'])) == some (.bool false)
#guard lit? (run (callT "std.char.is_emoji_presentation" [] [chr '😀'])) == some (.bool true)
#guard lit? (run (callT "std.char.is_extended_pictographic" [] [chr '©'])) == some (.bool true)
#guard lit? (run (callT "std.char.is_emoji_modifier" [] [chr (Char.ofNat 0x1F3FB)])) == some (.bool true)
-- Final_Sigma as Rust's str::to_lowercase: final after a cased letter, not before one
#guard lit? (run (callT "std.str.to_lowercase" [] [strB "ΟΔΟΣ"])) == some (.str "οδος")
#guard lit? (run (callT "std.str.to_lowercase" [] [strB "ΟΔΟΣ ΣΑ Σ"])) == some (.str "οδος σα σ")
#guard lit? (run (callT "std.str.to_lowercase" [] [strB "AΣ'. HELLO İ"])) == some (.str "aς'. hello i\u0307")
#guard lit? (run (callT "std.char.to_lowercase" [] [chr 'İ'])) == some (.str "i\u0307")
#guard (match run (callT "std.char.to_lowercase_chars" [] [chr 'İ']) with
  | .value (.arr xs) => xs.toList.mapM (fun v => match v with | .lit (.char c) => some c | _ => none) == some ['i', '\u0307']
  | _ => false)
#guard lit? (run (callT "std.char.to_lowercase" [] [chr 'Σ'])) == some (.str "σ")
#guard lit? (run (callT "std.char.to_lowercase" [] [chr '1'])) == some (.str "1")
-- uppercase as Rust's char::to_uppercase / str::to_uppercase: full mapping, SpecialCasing expansions, no context
#guard lit? (run (callT "std.str.to_uppercase" [] [strB "stra\u00DFe \u0149 \uFB01nd \u03C3\u03C2 caf\u00E9"])) ==
  some (.str "STRASSE \u02BCN FIND \u03A3\u03A3 CAF\u00C9")
#guard lit? (run (callT "std.str.to_uppercase" [] [strB ""])) == some (.str "")
#guard (match run (callT "std.char.to_uppercase_chars" [] [chr '\u00DF']) with
  | .value (.arr xs) => xs.toList.mapM (fun v => match v with | .lit (.char c) => some c | _ => none) == some ['S', 'S']
  | _ => false)
#guard (match run (callT "std.char.to_uppercase_chars" [] [chr '1']) with
  | .value (.arr xs) => xs.toList.mapM (fun v => match v with | .lit (.char c) => some c | _ => none) == some ['1']
  | _ => false)
#guard lit? (run (callT "std.char.simple_fold" [] [chr '\u212A'])) == some (.char 'k')
#guard lit? (run (callT "std.char.simple_fold" [] [chr 'ẞ'])) == some (.char 'ß')
#guard lit? (run (callT "std.char.simple_fold" [] [chr 'ß'])) == some (.char 'ß')
/-! ## JSON (serde_json 1.0.154 outcomes; the whole corpus is `NoemaTests/JsonCorpus.lean`) -/

def jparse (t : String) : B := callT "std.json.parse" [] [strB t]
/-- The error text of `parse t`, or the empty string when it succeeds. -/
def jerr (t : String) : Option Lit :=
  lit? (run (caseB (jparse t) [(1, fun _ => strB ""), (1, fun fs => callT "std.json.error_text" [] [fs.headD unitB])]))
/-- `f` of the parsed value (`parse t` must succeed). -/
def jget (t : String) (f : B → B) : Outcome :=
  run (caseB (jparse t) [(1, fun fs => f (fs.headD unitB)), (1, fun _ => failB .unit "json.parse failed")])
def jsome? (o : Outcome) : Option Lit :=
  match o with | .value (.con "std.Option" 1 [.lit l]) => some l | _ => none
def jnone? (o : Outcome) : Bool :=
  match o with | .value (.con "std.Option" 0 []) => true | _ => false

#guard jerr "" == some (.str "EOF while parsing a value at line 1 column 0")
#guard jerr "[1," == some (.str "EOF while parsing a value at line 1 column 3")
#guard jerr "[1 2]" == some (.str "expected `,` or `]` at line 1 column 4")
#guard jerr "[1,]" == some (.str "trailing comma at line 1 column 4")
#guard jerr "{1:2}" == some (.str "key must be a string at line 1 column 2")
#guard jerr "{\"a\" 1}" == some (.str "expected `:` at line 1 column 6")
#guard jerr "\"\\x\"" == some (.str "invalid escape at line 1 column 3")
#guard jerr "\"\\uDE00\"" == some (.str "lone leading surrogate in hex escape at line 1 column 7")
#guard jerr "\"a\nb\"" == some (.str "control character (\\u0000-\\u001F) found while parsing a string at line 2 column 0")
#guard jerr "[\n1,\n2\n,]" == some (.str "trailing comma at line 4 column 2")
#guard jerr "1e400" == some (.str "number out of range at line 1 column 5")
#guard jerr "\uFEFFnull" == some (.str "expected value at line 1 column 1")
#guard jerr "null x" == some (.str "trailing characters at line 1 column 6")
#guard jerr (String.ofList (List.replicate 127 '[') ++ String.ofList (List.replicate 127 ']')) == some (.str "")
#guard jerr (String.ofList (List.replicate 128 '[') ++ String.ofList (List.replicate 128 ']')) == some (.str "recursion limit exceeded at line 1 column 128")
-- classification and accessors (serde_json's `Number::as_u64`, `as_i64`, `as_f64`)
#guard jsome? (jget "18446744073709551615" fun v => callT "std.json.as_u64" [] [v]) == some (.u64 18446744073709551615)
#guard jnone? (jget "18446744073709551615" fun v => callT "std.json.as_i64" [] [v])
#guard jnone? (jget "18446744073709551616" fun v => callT "std.json.as_u64" [] [v])
#guard lit? (jget "18446744073709551616" fun v => callT "std.json.is_f64" [] [v]) == some (.bool true)
#guard jsome? (jget "-9223372036854775808" fun v => callT "std.json.as_i64" [] [v]) == some (.i64 0x8000000000000000)
#guard jnone? (jget "-1" fun v => callT "std.json.as_u64" [] [v])
#guard jsome? (jget "-0" fun v => callT "std.json.as_f64" [] [v]) == some (.f64 0x8000000000000000)
#guard jsome? (jget "0.1" fun v => callT "std.json.as_f64" [] [v]) == some (.f64 0x3FB999999999999A)
#guard jsome? (jget "7" fun v => callT "std.json.as_f64" [] [v]) == some (.f64 0x401C000000000000)
#guard jsome? (jget "[1.50e1]" fun v => caseB (callT "std.json.get_index" [] [v, intB 0])
  [(0, fun _ => failB (optT .str) "none"), (1, fun fs => caseB (fs.headD unitB)
    [(0, fun _ => noneB .str), (1, fun _ => noneB .str), (1, fun fs => someB .str (callT "std.json.number_text" [] [fs.headD unitB])),
     (1, fun _ => noneB .str), (1, fun _ => noneB .str), (1, fun _ => noneB .str)])]) == some (.str "1.50e1")
-- a repeated key keeps its last value; keys are sorted
#guard jsome? (jget "{\"b\":1,\"a\":2,\"b\":\"x\"}" fun v => caseB (callT "std.json.get" [] [v, strB "b"])
  [(0, fun _ => noneB .str), (1, fun fs => callT "std.json.as_str" [] [fs.headD unitB])]) == some (.str "x")
#guard jsome? (jget "\"\\ud83d\\ude00\"" fun v => callT "std.json.as_str" [] [v]) == some (.str "😀")
-- the error messages of `std.json.error_message` are the table the corpus test renders with
#guard Json.codes.length == 19 && (List.range 19).all fun k =>
  lit? (run (callT "std.json.error_message" [] [conT "std.json.ErrorCode" [] k []])) == ((Json.codes[k]?).map fun c => .str c.2)

/-! ## f64 text (serde_json 1.0.154 / zmij 1.0.23; the whole sample is `NoemaTests/JsonCorpus.lean`) -/

def ftext (d : String) (bits : UInt64) : Option Lit := lit? (run (callT d [] [fB bits]))

#guard ftext "std.json.f64_text" 0x0000000000000000 == some (.str "0.0")
#guard ftext "std.json.f64_text" 0x8000000000000000 == some (.str "-0.0")
#guard ftext "std.json.f64_text" 0x3FF0000000000000 == some (.str "1.0")
#guard ftext "std.json.f64_text" 0x3FB999999999999A == some (.str "0.1")
#guard ftext "std.json.f64_text" 0x3FD3333333333334 == some (.str "0.30000000000000004")
-- the layout switches: positional for decimal exponents -5 ..= 15, else scientific with a signed exponent
#guard ftext "std.json.f64_text" 0x430C6BF526340000 == some (.str "1000000000000000.0")
#guard ftext "std.json.f64_text" 0x4341C37937E08000 == some (.str "1e+16")
#guard ftext "std.json.f64_text" 0x3EE4F8B588E368F1 == some (.str "0.00001")
#guard ftext "std.json.f64_text" 0x3EB0C6F7A0B5ED8D == some (.str "1e-6")
#guard ftext "std.json.f64_text" 0xC3351CE328DC941A == some (.str "-5942736479622170.0")
#guard ftext "std.json.f64_text" 0x42FEF283C71D933A == some (.str "544431068535091.6")
#guard ftext "std.json.f64_text" 0x7FEFFFFFFFFFFFFF == some (.str "1.7976931348623157e+308")
#guard ftext "std.json.f64_text" 0x0000000000000001 == some (.str "5e-324")
#guard ftext "std.json.f64_text" 0x000FFFFFFFFFFFFF == some (.str "2.225073858507201e-308")
-- serde_json writes null for NaN and the infinities; std.f64.to_text writes zmij's words
#guard ftext "std.json.f64_text" 0x7FF8000000000000 == some (.str "null")
#guard ftext "std.json.f64_text" 0xFFF0000000000000 == some (.str "null")
#guard ftext "std.f64.to_text" 0xFFF8000000000000 == some (.str "NaN")
#guard ftext "std.f64.to_text" 0x7FF0000000000000 == some (.str "inf")
#guard ftext "std.f64.to_text" 0xFFF0000000000000 == some (.str "-inf")
#guard ftext "std.f64.to_text" 0x3E8000000000000A == some (.str "1.1920928955078151e-7")

end Noema.Stdlib.Vectors
