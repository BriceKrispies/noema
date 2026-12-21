import Noema.Lib.Stdlib.Text
/-!
# The standard library: JSON text

`std.json.parse text` reads one JSON value (RFC 8259) from a string, accepting exactly what serde_json 1.0.154
`serde_json::from_str::<serde_json::Value>` accepts (default features), and on failure gives serde_json's error: its
code, line and column, so `std.json.error_text` is serde_json's `Display` text (`expected value at line 1 column 1`).
The definitions transcribe serde_json's `Deserializer` (`de.rs`, `read.rs`) step for step, so where an input is
refused and the position reported follow from the same steps:

- **Whitespace** is space, tab, line feed and carriage return only; a byte order mark or any other character is not.
- **Positions.** The input is read byte by byte. An error caused by a byte already consumed is reported at the
  number of bytes consumed; an error caused by a byte looked at but not consumed one byte further (capped at the end
  of the input). The line is one plus the line feeds before that offset, the column the bytes after the last of them.
- **Trailing characters** after the value (other than whitespace) are an error.
- **Recursion limit.** At most 127 arrays and objects can be open at once; the 128th opening bracket is refused with
  `recursion limit exceeded` (serde_json's `remaining_depth` of 128).
- **Strings.** A byte below `0x20` inside a string is an error; `\u` escapes must pair a leading surrogate with a
  trailing one, and a lone surrogate is an error.
- **Objects.** Keys are kept sorted (`std.Map` with `std.cmp.str`, the byte order of UTF-8, which is serde_json's
  `BTreeMap` order when `preserve_order` is off); a repeated key keeps its last value.
- **Numbers** keep serde_json's classification (`std.json.Number`): `PosInt` (a `u64`) for an integer literal without
  sign or fraction that fits, `NegInt` (an `i64`) for a negative one that fits (except `-0`), else `Float` (an `f64`),
  each with the number's source text. The `f64` is computed as serde_json computes it without its `float_roundtrip`
  feature: the first 19 or 20 significant digits as a `u64`, converted, then multiplied or divided by a power of ten
  from a table (`std.json.pow10`, the correctly rounded `1e0 ..= 1e308`), so the bits are serde_json's own, and a
  value that overflows is refused with `number out of range`. The source text is kept as well. An `f64` is written
  as serde_json writes it by `std.json.f64_text` (`Noema.Stdlib.FloatText`, owner decision D2).

The accessors follow `serde_json::Value`: `as_u64`, `as_i64`, `as_f64`, `is_u64`, `is_i64`, `is_f64`, `as_str`,
`as_bool`, `as_array`, `as_object`, `is_null`, `get` (an object member) and `get_index` (an array element), and for a
number `number_as_u64`, `number_as_i64`, `number_as_f64` and `number_text`.

Agreement: `NoemaTests/fixtures/json/serde_json_corpus.json`, written by `tools/serde-json-corpus` from serde_json
itself, is checked by `noema-lang-test` (`NoemaTests/JsonCorpus.lean`); `Vectors.lean` checks a subset at build time.

A decoded `\u` escape becomes text through `std.unicode.encode`, which uses a byte buffer.
-/
namespace Noema.Stdlib

open Noema Noema.Regex.Dsl

namespace Json

/-! ## Types -/

def valT : Ty := .adt "std.json.Value" []
def numT : Ty := .adt "std.json.Number" []
def codeT : Ty := .adt "std.json.ErrorCode" []
def errT : Ty := .adt "std.json.Error" []
def objT : Ty := mapT .str valT
/-- A member of an object as it is read: its key and value. -/
def memT : Ty := tup2T .str valT

/-- serde_json's error codes that `parse` can give, with their `Display` text, in constructor order. -/
def codes : List (String × String) :=
  [ ("EofWhileParsingList", "EOF while parsing a list"),
    ("EofWhileParsingObject", "EOF while parsing an object"),
    ("EofWhileParsingString", "EOF while parsing a string"),
    ("EofWhileParsingValue", "EOF while parsing a value"),
    ("ExpectedColon", "expected `:`"),
    ("ExpectedListCommaOrEnd", "expected `,` or `]`"),
    ("ExpectedObjectCommaOrEnd", "expected `,` or `}`"),
    ("ExpectedSomeIdent", "expected ident"),
    ("ExpectedSomeValue", "expected value"),
    ("InvalidEscape", "invalid escape"),
    ("InvalidNumber", "invalid number"),
    ("NumberOutOfRange", "number out of range"),
    ("ControlCharacterWhileParsingString", "control character (\\u0000-\\u001F) found while parsing a string"),
    ("KeyMustBeAString", "key must be a string"),
    ("LoneLeadingSurrogateInHexEscape", "lone leading surrogate in hex escape"),
    ("TrailingComma", "trailing comma"),
    ("TrailingCharacters", "trailing characters"),
    ("UnexpectedEndOfHexEscape", "unexpected end of hex escape"),
    ("RecursionLimitExceeded", "recursion limit exceeded") ]

/-- The constructor index of a code. -/
def code (n : String) : Nat := (codes.findIdx? (·.1 == n)).getD 0

def valueDecl : TypeDecl :=
  ⟨0, [⟨"Null", []⟩, ⟨"Bool", [.bool]⟩, ⟨"Number", [numT]⟩, ⟨"String", [.str]⟩, ⟨"Array", [.array valT]⟩,
       ⟨"Object", [objT]⟩]⟩
def numberDecl : TypeDecl := ⟨0, [⟨"PosInt", [.u64, .str]⟩, ⟨"NegInt", [.i64, .str]⟩, ⟨"Float", [.f64, .str]⟩]⟩
def codeDecl : TypeDecl := ⟨0, codes.map fun (n, _) => ⟨n, []⟩⟩
/-- `Mk(code, line, column)`. -/
def errorDecl : TypeDecl := ⟨0, [⟨"Mk", [codeT, .int, .int]⟩]⟩

def types : List (TypeId × TypeDecl) :=
  [ ("std.json.Value", valueDecl), ("std.json.Number", numberDecl), ("std.json.ErrorCode", codeDecl),
    ("std.json.Error", errorDecl) ]

/-! ## Builders -/

/-- An internal failure: the error code and the byte offset its position is computed from. -/
def failT : Ty := tup2T codeT .int
/-- The result of a step: a value and the offset after it, or a failure. -/
def stT (x : Ty) : Ty := resultT (tup2T x .int) failT

def okS (x : Ty) (v i : B) : B := okB (tup2T x .int) failT (pairB x .int v i)
def failS (x : Ty) (c : String) (p : B) : B :=
  errB (tup2T x .int) failT (pairB codeT .int (conT "std.json.ErrorCode" [] (code c) []) p)
/-- Run step `r` (of `x`) and continue with its value and offset, or pass its failure on (as a step of `y`). -/
def bindS (_x y : Ty) (r : B) (k : B → B → B) : B :=
  caseB r [(1, fun fs => unpair (fs.headD unitB) k), (1, fun fs => errB (tup2T y .int) failT (fs.headD unitB))]

def ch (c : Char) : B := intB c.toNat
def eqc (x : B) (c : Char) : B := eqB x (ch c)
def isDigit (c : B) : B := andB (leB (ch '0') c) (leB c (ch '9'))
/-- The byte at `i`, or `-1` at the end. -/
def peek (s i : B) : B := iteB (ltB i (byteLenB s)) (byteAtI s i) (intB (-1))
/-- The position of an error caused by a byte looked at but not consumed (serde_json's `peek_error`). -/
def peekPos (s i : B) : B := letB (addB i (intB 1)) fun j => iteB (ltB (byteLenB s) j) (byteLenB s) j
def u64Max : Int := 2 ^ 64 - 1
def i32Max : Int := 2 ^ 31 - 1

def nullV : B := conT "std.json.Value" [] 0 []
def boolV (b : B) : B := conT "std.json.Value" [] 1 [b]
def numV (n : B) : B := conT "std.json.Value" [] 2 [n]
def strV (s : B) : B := conT "std.json.Value" [] 3 [s]
def arrV (a : B) : B := conT "std.json.Value" [] 4 [a]
def objV (m : B) : B := conT "std.json.Value" [] 5 [m]

/-- The text of a number: the source bytes from `st` to `k`. -/
def text (s st k : B) : B := sliceB s st (subB k st)
def floatN (f t : B) : B := conT "std.json.Number" [] 2 [f, t]

def a6 (f : B → B → B → B → B → B → B) : List B → B := fun xs => match xs with
  | [a, b, c, d, e, g] => f a b c d e g | _ => failB .unit "std.arity"
def a7 (f : B → B → B → B → B → B → B → B) : List B → B := fun xs => match xs with
  | [a, b, c, d, e, g, h] => f a b c d e g h | _ => failB .unit "std.arity"
def a8 (f : B → B → B → B → B → B → B → B → B) : List B → B := fun xs => match xs with
  | [a, b, c, d, e, g, h, i] => f a b c d e g h i | _ => failB .unit "std.arity"

def call (d : String) (args : List B) : B := callT s!"std.json.{d}" [] args

/-! ## Whitespace and keywords -/

def skipWsDef : DefDecl :=
  gdef 0 [.str, .int] .int (a2 fun s i =>
    letB (peek s i) fun c =>
    iteB (orB (orB (eqc c ' ') (eqc c '\n')) (orB (eqc c '\t') (eqc c '\r'))) (call "skip_ws" [s, addB i (intB 1)]) i)

def skipDigitsDef : DefDecl :=
  gdef 0 [.str, .int] .int (a2 fun s i =>
    iteB (isDigit (peek s i)) (call "skip_digits" [s, addB i (intB 1)]) i)

/-- `ident s i w k`: the bytes of `w` from `k` follow at `i` (serde_json's `parse_ident`). -/
def identDef : DefDecl :=
  gdef 0 [.str, .int, .str, .int] (stT .unit) (a4 fun s i w k =>
    iteB (leB (byteLenB w) k) (okS .unit unitB i)
      (iteB (leB (byteLenB s) i) (failS .unit "EofWhileParsingValue" i)
        (iteB (eqB (byteAtI s i) (byteAtI w k)) (call "ident" [s, addB i (intB 1), w, addB k (intB 1)])
          (failS .unit "ExpectedSomeIdent" (addB i (intB 1))))))

/-! ## Numbers

The arguments common to the number steps: the input `s`, the offset `st` where the number starts (its sign, if any)
and whether it is positive. -/

/-- The table `POW10` of serde_json: `1e0 ..= 1e308`, correctly rounded. -/
def pow10Def : DefDecl :=
  cdef 0 (.array .f64) (arrOfB .f64 ((List.range 309).map fun k => fB (UInt64.ofNat (FloatWidth.f64.fmt.ofInt (10 ^ k)))))

/-- `f64_from_parts` after the conversion: scale `f` by `10^e`, then apply the sign. -/
def scaleDef : DefDecl :=
  gdef 0 [.str, .int, .bool, .f64, .int, .int] (stT numT) (a6 fun s st pos f e k =>
    let done (x : B) := okS numT (floatN (iteB pos x (fneg x)) (text s st k)) k
    letB (iteB (ltB e (intB 0)) (negB e) e) fun a =>
    iteB (andB (neB e (intB (-(2 ^ 31)))) (leB a (intB 308)))
      (letB (arrGetB .f64 (callT "std.json.pow10" [] []) a) fun p =>
        iteB (leB (intB 0) e)
          (letB (fmul f p) fun g =>
            iteB (feq (fabs g) (fB 0x7FF0000000000000)) (failS numT "NumberOutOfRange" k) (done g))
          (done (fdiv f p)))
      (iteB (feq f (fB 0)) (done f)
        (iteB (leB (intB 0) e) (failS numT "NumberOutOfRange" k)
          (call "scale" [s, st, pos, fdiv f (fB (UInt64.ofNat (FloatWidth.f64.fmt.ofInt (10 ^ 308)))),
            addB e (intB 308), k]))))

def fromParts (s st pos sig e k : B) : B := call "scale" [s, st, pos, fofInt sig, e, k]

/-- `exp_go s st pos sig e0 pe x k`: the exponent digits after the first (`x` so far; `pe`: the exponent is
positive). -/
def expGoDef : DefDecl :=
  gdef 0 [.str, .int, .bool, .int, .int, .bool, .int, .int] (stT numT) (a8 fun s st pos sig e0 pe x k =>
    letB (peek s k) fun c =>
    iteB (isDigit c)
      (letB (addB k (intB 1)) fun k1 =>
        letB (addB (mulB x (intB 10)) (subB c (ch '0'))) fun x1 =>
        iteB (ltB (intB i32Max) x1)
          -- `parse_exponent_overflow`: an error instead of infinity, else zero
          (iteB (andB (neB sig (intB 0)) pe) (failS numT "NumberOutOfRange" k1)
            (letB (call "skip_digits" [s, k1]) fun k2 =>
              okS numT (floatN (iteB pos (fB 0) (fB 0x8000000000000000)) (text s st k2)) k2))
          (call "exp_go" [s, st, pos, sig, e0, pe, x1, k1]))
      (letB (iteB pe (addB e0 x) (subB e0 x)) fun e =>
        -- `saturating_add` / `saturating_sub` on `i32`
        letB (iteB (ltB (intB i32Max) e) (intB i32Max) (iteB (ltB e (intB (-(2 ^ 31)))) (intB (-(2 ^ 31))) e)) fun e1 =>
        fromParts s st pos sig e1 k))

/-- `exponent s st pos sig e0 k`, `k` at the `e`. -/
def exponentDef : DefDecl :=
  gdef 0 [.str, .int, .bool, .int, .int, .int] (stT numT) (a6 fun s st pos sig e0 k =>
    letB (addB k (intB 1)) fun k1 =>
    letB (peek s k1) fun c =>
    letB (iteB (orB (eqc c '+') (eqc c '-')) (addB k1 (intB 1)) k1) fun k2 =>
    letB (notB (eqc c '-')) fun pe =>
    iteB (leB (byteLenB s) k2) (failS numT "EofWhileParsingValue" k2)
      (letB (byteAtI s k2) fun d =>
        iteB (isDigit d) (call "exp_go" [s, st, pos, sig, e0, pe, subB d (ch '0'), addB k2 (intB 1)])
          (failS numT "InvalidNumber" (addB k2 (intB 1)))))

/-- After the digits: an exponent, or the end of the number. -/
def expOrEnd (s st pos sig e k : B) : B :=
  letB (peek s k) fun c =>
  iteB (orB (eqc c 'e') (eqc c 'E')) (call "exponent" [s, st, pos, sig, e, k]) (fromParts s st pos sig e k)

/-- `decimal_go s st pos sig eb ea k`: the fraction digits (`eb`: the exponent before the point, `ea`: minus the
fraction digits read). -/
def decimalGoDef : DefDecl :=
  gdef 0 [.str, .int, .bool, .int, .int, .int, .int] (stT numT) (a7 fun s st pos sig eb ea k =>
    letB (peek s k) fun c =>
    iteB (isDigit c)
      (letB (addB (mulB sig (intB 10)) (subB c (ch '0'))) fun sig1 =>
        iteB (ltB (intB u64Max) sig1)
          -- `parse_decimal_overflow`: the remaining digits are ignored
          (letB (call "skip_digits" [s, k]) fun k1 => expOrEnd s st pos sig (addB eb ea) k1)
          (call "decimal_go" [s, st, pos, sig1, eb, subB ea (intB 1), addB k (intB 1)]))
      (iteB (eqB ea (intB 0))
        (iteB (ltB k (byteLenB s)) (failS numT "InvalidNumber" (peekPos s k))
          (failS numT "EofWhileParsingValue" (peekPos s k)))
        (expOrEnd s st pos sig (addB eb ea) k)))

/-- After the integer digits (`k` at the next byte): a fraction, an exponent or the end. -/
def afterInt (s st pos sig e k : B) (atEnd : B) : B :=
  letB (peek s k) fun c =>
  iteB (eqc c '.') (call "decimal_go" [s, st, pos, sig, e, intB 0, addB k (intB 1)])
    (iteB (orB (eqc c 'e') (eqc c 'E')) (call "exponent" [s, st, pos, sig, e, k]) atEnd)

/-- `long_int s st pos sig k e`: integer digits past the `u64` range, each counted in the exponent. -/
def longIntDef : DefDecl :=
  gdef 0 [.str, .int, .bool, .int, .int, .int] (stT numT) (a6 fun s st pos sig k e =>
    iteB (isDigit (peek s k)) (call "long_int" [s, st, pos, sig, addB k (intB 1), addB e (intB 1)])
      (afterInt s st pos sig e k (fromParts s st pos sig e k)))

/-- `number s st pos sig k`: serde_json's `parse_number`, after the integer digits. -/
def numberDef : DefDecl :=
  gdef 0 [.str, .int, .bool, .int, .int] (stT numT) (a5 fun s st pos sig k =>
    afterInt s st pos sig (intB 0) k
      (iteB pos (okS numT (conT "std.json.Number" [] 0 [ofIntB .u64 sig, text s st k]) k)
        (iteB (orB (eqB sig (intB 0)) (ltB (intB (2 ^ 63)) sig))
          (okS numT (floatN (fneg (fofInt sig)) (text s st k)) k)
          (okS numT (conT "std.json.Number" [] 1 [ofIntB .i64 (negB sig), text s st k]) k))))

def intDigitsDef : DefDecl :=
  gdef 0 [.str, .int, .bool, .int, .int] (stT numT) (a5 fun s st pos sig k =>
    letB (peek s k) fun c =>
    iteB (isDigit c)
      (letB (addB (mulB sig (intB 10)) (subB c (ch '0'))) fun sig1 =>
        iteB (ltB (intB u64Max) sig1) (call "long_int" [s, st, pos, sig, k, intB 0])
          (call "int_digits" [s, st, pos, sig1, addB k (intB 1)]))
      (call "number" [s, st, pos, sig, k]))

/-- `integer s st pos i`: serde_json's `parse_integer`, `i` at the first digit. -/
def integerDef : DefDecl :=
  gdef 0 [.str, .int, .bool, .int] (stT numT) (a4 fun s st pos i =>
    iteB (leB (byteLenB s) i) (failS numT "EofWhileParsingValue" i)
      (letB (byteAtI s i) fun c =>
        letB (addB i (intB 1)) fun i1 =>
        iteB (eqc c '0')
          (iteB (isDigit (peek s i1)) (failS numT "InvalidNumber" (peekPos s i1)) (call "number" [s, st, pos, intB 0, i1]))
          (iteB (isDigit c) (call "int_digits" [s, st, pos, subB c (ch '0'), i1])
            (failS numT "InvalidNumber" i1))))

/-! ## Strings -/

/-- The first offset from `i` on that holds `"`, `\` or a byte below `0x20`, else the length. -/
def strScanDef : DefDecl :=
  gdef 0 [.str, .int] .int (a2 fun s i =>
    iteB (leB (byteLenB s) i) i
      (letB (byteAtI s i) fun c =>
        iteB (orB (orB (eqc c '"') (eqc c '\\')) (ltB c (intB 0x20))) i (call "str_scan" [s, addB i (intB 1)])))

def hexDigitDef : DefDecl :=
  gdef 0 [.int] .int (a1 fun c =>
    iteB (isDigit c) (subB c (ch '0'))
      (iteB (andB (leB (ch 'a') c) (leB c (ch 'f'))) (subB c (intB 87))
        (iteB (andB (leB (ch 'A') c) (leB c (ch 'F'))) (subB c (intB 55)) (intB (-1)))))

/-- `hex4 s i`: four hex digits at `i` (serde_json's `decode_hex_escape`). -/
def hex4Def : DefDecl :=
  gdef 0 [.str, .int] (stT .int) (a2 fun s i =>
    iteB (ltB (byteLenB s) (addB i (intB 4))) (failS .int "EofWhileParsingString" (byteLenB s))
      (let h (k : Nat) : B := call "hex_digit" [byteAtI s (addB i (intB k))];
        letB (h 0) fun a => letB (h 1) fun b => letB (h 2) fun c => letB (h 3) fun d =>
        iteB (orB (orB (ltB a (intB 0)) (ltB b (intB 0))) (orB (ltB c (intB 0)) (ltB d (intB 0))))
          (failS .int "InvalidEscape" (addB i (intB 4)))
          (okS .int (addB (mulB (addB (mulB (addB (mulB a (intB 16)) b) (intB 16)) c) (intB 16)) d) (addB i (intB 4)))))

def cpStr (n : B) : B := callT "std.unicode.encode" [] [arrOfB .int [n]]
def inR (x : B) (lo hi : Nat) : B := andB (leB (intB lo) x) (leB x (intB hi))

/-- `unicode s i acc`, after `\u`: serde_json's `parse_unicode_escape` for a UTF-8 string. -/
def unicodeDef : DefDecl :=
  gdef 0 [.str, .int, .str] (stT .str) (a3 fun s i acc =>
    bindS .int .str (call "hex4" [s, i]) fun n k =>
    iteB (inR n 0xDC00 0xDFFF) (failS .str "LoneLeadingSurrogateInHexEscape" k)
      (iteB (notB (inR n 0xD800 0xDBFF)) (okS .str (appendB acc (cpStr n)) k)
        (iteB (leB (byteLenB s) k) (failS .str "EofWhileParsingString" k)
          (iteB (notB (eqc (byteAtI s k) '\\')) (failS .str "UnexpectedEndOfHexEscape" (addB k (intB 1)))
            (iteB (leB (byteLenB s) (addB k (intB 1))) (failS .str "EofWhileParsingString" (addB k (intB 1)))
              (iteB (notB (eqc (byteAtI s (addB k (intB 1))) 'u')) (failS .str "UnexpectedEndOfHexEscape" (addB k (intB 2)))
                (bindS .int .str (call "hex4" [s, addB k (intB 2)]) fun n2 k3 =>
                  iteB (inR n2 0xDC00 0xDFFF)
                    (okS .str (appendB acc (cpStr (addB (addB (mulB (subB n (intB 0xD800)) (intB 1024))
                      (subB n2 (intB 0xDC00))) (intB 0x10000)))) k3)
                    (failS .str "LoneLeadingSurrogateInHexEscape" k3))))))))

/-- `escape s i acc`, after `\`. -/
def escapeDef : DefDecl :=
  gdef 0 [.str, .int, .str] (stT .str) (a3 fun s i acc =>
    iteB (leB (byteLenB s) i) (failS .str "EofWhileParsingString" i)
      (letB (byteAtI s i) fun c =>
        letB (addB i (intB 1)) fun i1 =>
        let simple : List (Char × String) :=
          [('"', "\""), ('\\', "\\"), ('/', "/"), ('b', "\x08"), ('f', "\x0c"), ('n', "\n"), ('r', "\r"), ('t', "\t")]
        simple.foldr (fun (e, out) rest => iteB (eqc c e) (okS .str (appendB acc (strB out)) i1) rest)
          (iteB (eqc c 'u') (call "unicode" [s, i1, acc]) (failS .str "InvalidEscape" i1))))

/-- `string s i acc`: the rest of a string from `i` (after the opening quote or an escape), `acc` decoded so far. -/
def stringDef : DefDecl :=
  gdef 0 [.str, .int, .str] (stT .str) (a3 fun s i acc =>
    letB (call "str_scan" [s, i]) fun j =>
    iteB (leB (byteLenB s) j) (failS .str "EofWhileParsingString" j)
      (letB (byteAtI s j) fun c =>
        letB (appendB acc (sliceB s i (subB j i))) fun acc1 =>
        iteB (eqc c '"') (okS .str acc1 (addB j (intB 1)))
          (iteB (eqc c '\\')
            (bindS .str .str (call "escape" [s, addB j (intB 1), acc1]) fun acc2 k => call "string" [s, k, acc2])
            (failS .str "ControlCharacterWhileParsingString" (addB j (intB 1))))))

/-! ## Values -/

/-- `value s i d`: one value from `i` (serde_json's `deserialize_any`); `d` is the remaining depth. -/
def valueDef : DefDecl :=
  gdef 0 [.str, .int, .int] (stT valT) (a3 fun s i d =>
    letB (call "skip_ws" [s, i]) fun i1 =>
    letB (peek s i1) fun c =>
    let kw (w : String) (v : B) : B :=
      bindS .unit valT (call "ident" [s, addB i1 (intB 1), strB w, intB 0]) fun _ j => okS valT v j
    let num (r : B) : B := bindS numT valT r fun n j => okS valT (numV n) j
    let nested (k : B) : B :=
      iteB (eqB d (intB 1)) (failS valT "RecursionLimitExceeded" (peekPos s i1)) k
    iteB (eqB c (intB (-1))) (failS valT "EofWhileParsingValue" (peekPos s i1))
      (iteB (eqc c 'n') (kw "ull" nullV)
        (iteB (eqc c 't') (kw "rue" (boolV trueB))
          (iteB (eqc c 'f') (kw "alse" (boolV falseB))
            (iteB (eqc c '-') (num (call "integer" [s, i1, falseB, addB i1 (intB 1)]))
              (iteB (isDigit c) (num (call "integer" [s, i1, trueB, i1]))
                (iteB (eqc c '"')
                  (bindS .str valT (call "string" [s, addB i1 (intB 1), strB ""]) fun t j => okS valT (strV t) j)
                  (iteB (eqc c '[')
                    (nested (call "array" [s, addB i1 (intB 1), subB d (intB 1), trueB, arrEmptyB valT]))
                    (iteB (eqc c '{')
                      (nested (call "object" [s, addB i1 (intB 1), subB d (intB 1), trueB, arrEmptyB memT]))
                      (failS valT "ExpectedSomeValue" (peekPos s i1)))))))))))

/-- `array s i d first acc`: the rest of an array (serde_json's `SeqAccess`, then `end_seq`). -/
def arrayDef : DefDecl :=
  gdef 0 [.str, .int, .int, .bool, .array valT] (stT valT) (a5 fun s i d first acc =>
    let elem (j : B) : B :=
      bindS valT valT (call "value" [s, j, d]) fun v k => call "array" [s, k, d, falseB, arrPushB valT acc v]
    letB (call "skip_ws" [s, i]) fun j =>
    letB (peek s j) fun c =>
    iteB (eqB c (intB (-1))) (failS valT "EofWhileParsingList" (peekPos s j))
      (iteB (eqc c ']') (okS valT (arrV acc) (addB j (intB 1)))
        (iteB first (elem j)
          (iteB (eqc c ',')
            (letB (call "skip_ws" [s, addB j (intB 1)]) fun k =>
              letB (peek s k) fun c2 =>
              iteB (eqB c2 (intB (-1))) (failS valT "EofWhileParsingValue" (peekPos s k))
                (iteB (eqc c2 ']') (failS valT "TrailingComma" (peekPos s k)) (elem k)))
            (failS valT "ExpectedListCommaOrEnd" (peekPos s j))))))

/-- A member whose key's quote is at `q`, then the rest of the object (serde_json's `MapAccess` step): the key, the
colon, the value, then `object` again, a self tail call in the arm of the value's success, so the members of an object
are a loop (a separate `member` definition made `object` and `member` call each other, one stack frame each per
member on a target without mutual tail calls). -/
def member (s q d m : B) : B :=
  bindS .str valT (call "string" [s, addB q (intB 1), strB ""]) fun key k =>
    letB (call "skip_ws" [s, k]) fun k2 =>
    letB (peek s k2) fun c =>
    iteB (eqc c ':')
      (bindS valT valT (call "value" [s, addB k2 (intB 1), d]) fun v k3 =>
        call "object" [s, k3, d, falseB, arrPushB memT m (pairB .str valT key v)])
      (iteB (eqB c (intB (-1))) (failS valT "EofWhileParsingObject" (peekPos s k2))
        (failS valT "ExpectedColon" (peekPos s k2)))

/-- `object s i d first m`: the rest of an object (serde_json's `MapAccess`, then `end_map`). Tail-recursive. The
members read so far are `m`, in order; at the end they are the map `std.map.of_entries` makes of them (a later
duplicate key wins, as inserting each member did), sorted once instead of inserted one by one. -/
def objectDef : DefDecl :=
  gdef 0 [.str, .int, .int, .bool, .array memT] (stT valT) (a5 fun s i d first m =>
    letB (call "skip_ws" [s, i]) fun j =>
    letB (peek s j) fun c =>
    iteB (eqB c (intB (-1))) (failS valT "EofWhileParsingObject" (peekPos s j))
      (iteB (eqc c '}') (okS valT (objV (callT "std.map.of_entries" [.str, valT] [refT "std.cmp.str" [], m])) (addB j (intB 1)))
        (iteB first
          (iteB (eqc c '"') (member s j d m) (failS valT "KeyMustBeAString" (peekPos s j)))
          (iteB (eqc c ',')
            (letB (call "skip_ws" [s, addB j (intB 1)]) fun k =>
              letB (peek s k) fun c2 =>
              iteB (eqc c2 '"') (member s k d m)
                (iteB (eqc c2 '}') (failS valT "TrailingComma" (peekPos s k))
                  (iteB (eqB c2 (intB (-1))) (failS valT "EofWhileParsingValue" (peekPos s k))
                    (failS valT "KeyMustBeAString" (peekPos s k)))))
            (failS valT "ExpectedObjectCommaOrEnd" (peekPos s j))))))

/-! ## Errors and the entry point -/

/-- The offset just after the last line feed before `i` (0 if none). -/
def lineStartDef : DefDecl :=
  gdef 0 [.str, .int] .int (a2 fun s i =>
    iteB (leB i (intB 0)) (intB 0)
      (iteB (eqc (byteAtI s (subB i (intB 1))) '\n') i (call "line_start" [s, subB i (intB 1)])))

/-- The line feeds in `[i, n)`, added to `acc`. -/
def countNlDef : DefDecl :=
  gdef 0 [.str, .int, .int, .int] .int (a4 fun s i n acc =>
    iteB (leB n i) acc
      (call "count_nl" [s, addB i (intB 1), n, iteB (eqc (byteAtI s i) '\n') (addB acc (intB 1)) acc]))

/-- The error at byte offset `p`: its line and column as serde_json computes them (`position_of_index`). -/
def errorAtDef : DefDecl :=
  gdef 0 [.str, codeT, .int] errT (a3 fun s c p =>
    letB (call "line_start" [s, p]) fun st =>
    conT "std.json.Error" [] 0 [c, addB (intB 1) (call "count_nl" [s, intB 0, st, intB 0]), subB p st])

/-- `std.json.parse text`. -/
def parseDef : DefDecl :=
  gdef 0 [.str] (resultT valT errT) (a1 fun s =>
    let fail (f : B) := errB valT errT (unpair f fun c p => call "error_at" [s, c, p])
    caseB (call "value" [s, intB 0, intB 128])
      [(1, fun fs => unpair (fs.headD unitB) fun v i =>
          letB (call "skip_ws" [s, i]) fun j =>
          iteB (ltB j (byteLenB s))
            (errB valT errT (call "error_at" [s, conT "std.json.ErrorCode" [] (code "TrailingCharacters") [], peekPos s j]))
            (okB valT errT v)),
       (1, fun fs => fail (fs.headD unitB))])

/-- `std.json.error_message code`: the code's text. -/
def errorMessageDef : DefDecl :=
  gdef 0 [codeT] .str (a1 fun c => caseB c (codes.map fun (_, m) => (0, fun _ => strB m)))

/-- `std.json.error_text e`: serde_json's `Display` of the error, `<message> at line <l> column <c>`. -/
def errorTextDef : DefDecl :=
  gdef 0 [errT] .str (a1 fun e =>
    caseB e [(3, fun fs => match fs with
      | [c, l, col] =>
        appendB (appendB (appendB (call "error_message" [c]) (strB " at line ")) (primB .strOfInt [l]))
          (appendB (strB " column ") (primB .strOfInt [col]))
      | _ => failB .str "std.arity")])

/-! ## Accessors -/

/-- `case v` on a `std.json.Value`: `f` for constructor `k` (one field), `none` for the others. -/
def onValue (v : B) (k : Nat) (cod : Ty) (f : B → B) : B :=
  caseB v ((List.range 6).map fun j =>
    if j == k then (1, fun fs => f (fs.headD unitB)) else (if j == 0 then 0 else 1, fun _ => noneB cod))

def onNumber (n : B) (pos neg flt : B → B) : B :=
  caseB n [(2, fun fs => pos (fs.headD unitB)), (2, fun fs => neg (fs.headD unitB)), (2, fun fs => flt (fs.headD unitB))]

def numberAsU64Def : DefDecl :=
  gdef 0 [numT] (optT .u64) (a1 fun n => onNumber n (someB .u64) (fun _ => noneB .u64) (fun _ => noneB .u64))
def numberAsI64Def : DefDecl :=
  gdef 0 [numT] (optT .i64) (a1 fun n => onNumber n
    (fun u => letB (toIntB .u64 u) fun x =>
      iteB (leB x (intB (2 ^ 63 - 1))) (someB .i64 (ofIntB .i64 x)) (noneB .i64))
    (someB .i64) (fun _ => noneB .i64))
def numberAsF64Def : DefDecl :=
  gdef 0 [numT] (optT .f64) (a1 fun n => onNumber n
    (fun u => someB .f64 (fofInt (toIntB .u64 u))) (fun i => someB .f64 (fofInt (toIntB .i64 i))) (someB .f64))
def numberTextDef : DefDecl :=
  gdef 0 [numT] .str (a1 fun n => caseB n ((List.range 3).map fun _ => (2, fun fs => fs.getD 1 unitB)))

def numberIsF64 (n : B) : B := onNumber n (fun _ => falseB) (fun _ => falseB) (fun _ => trueB)
def isSome (o : B) : B := caseB o [(0, fun _ => falseB), (1, fun _ => trueB)]
/-- `v` is a number and `p` holds of it. -/
def numPred (v : B) (p : B → B) : B :=
  caseB v ((List.range 6).map fun j =>
    if j == 2 then (1, fun fs => p (fs.headD unitB)) else (if j == 0 then 0 else 1, fun _ => falseB))

def viaNumber (d : String) (t : Ty) : DefDecl :=
  gdef 0 [valT] (optT t) (a1 fun v => onValue v 2 t fun n => call d [n])

def accessorDefs : List (DefId × DefDecl) :=
  [ ("std.json.number_as_u64", numberAsU64Def), ("std.json.number_as_i64", numberAsI64Def),
    ("std.json.number_as_f64", numberAsF64Def), ("std.json.number_text", numberTextDef),
    ("std.json.as_u64", viaNumber "number_as_u64" .u64), ("std.json.as_i64", viaNumber "number_as_i64" .i64),
    ("std.json.as_f64", viaNumber "number_as_f64" .f64),
    ("std.json.is_u64", gdef 0 [valT] .bool (a1 fun v => numPred v fun n => isSome (call "number_as_u64" [n]))),
    ("std.json.is_i64", gdef 0 [valT] .bool (a1 fun v => numPred v fun n => isSome (call "number_as_i64" [n]))),
    ("std.json.is_f64", gdef 0 [valT] .bool (a1 fun v => numPred v numberIsF64)),
    ("std.json.as_bool", gdef 0 [valT] (optT .bool) (a1 fun v => onValue v 1 .bool (someB .bool))),
    ("std.json.as_str", gdef 0 [valT] (optT .str) (a1 fun v => onValue v 3 .str (someB .str))),
    ("std.json.as_array", gdef 0 [valT] (optT (.array valT)) (a1 fun v => onValue v 4 (.array valT) (someB (.array valT)))),
    ("std.json.as_object", gdef 0 [valT] (optT objT) (a1 fun v => onValue v 5 objT (someB objT))),
    ("std.json.is_null", gdef 0 [valT] .bool (a1 fun v =>
      caseB v ((List.range 6).map fun j => if j == 0 then (0, fun _ => trueB) else (1, fun _ => falseB)))),
    ("std.json.get", gdef 0 [valT, .str] (optT valT) (a2 fun v k =>
      onValue v 5 valT fun m => callT "std.map.get" [.str, valT] [refT "std.cmp.str" [], m, k])),
    ("std.json.get_index", gdef 0 [valT, .int] (optT valT) (a2 fun v i =>
      onValue v 4 valT fun a =>
        iteB (andB (leB (intB 0) i) (ltB i (arrLenB valT a))) (someB valT (arrGetB valT a i)) (noneB valT))) ]

end Json

open Json in
def jsonDefs : List (DefId × DefDecl) :=
  [ ("std.json.skip_ws", skipWsDef), ("std.json.skip_digits", skipDigitsDef), ("std.json.ident", identDef),
    ("std.json.pow10", pow10Def), ("std.json.scale", scaleDef), ("std.json.exp_go", expGoDef),
    ("std.json.exponent", exponentDef), ("std.json.decimal_go", decimalGoDef), ("std.json.long_int", longIntDef),
    ("std.json.number", numberDef), ("std.json.int_digits", intDigitsDef), ("std.json.integer", integerDef),
    ("std.json.str_scan", strScanDef), ("std.json.hex_digit", hexDigitDef), ("std.json.hex4", hex4Def),
    ("std.json.unicode", unicodeDef), ("std.json.escape", escapeDef), ("std.json.string", stringDef),
    ("std.json.value", valueDef), ("std.json.array", arrayDef),
    ("std.json.object", objectDef), ("std.json.line_start", lineStartDef), ("std.json.count_nl", countNlDef),
    ("std.json.error_at", errorAtDef), ("std.json.parse", parseDef), ("std.json.error_message", errorMessageDef),
    ("std.json.error_text", errorTextDef) ] ++ accessorDefs

/-- The JSON types and definitions. -/
def jsonObjects : Objs := Json.types.map (fun (n, d) => (n, SemObject.type d)) ++ defs jsonDefs

end Noema.Stdlib
