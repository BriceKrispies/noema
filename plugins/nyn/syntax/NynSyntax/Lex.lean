/-!
# A lossless lexer for nyn source (WG-6469)

The lexer of nyn's compiler (`modules/nyn-lexing`, the grammar reference) cuts a file into tokens such that every
byte belongs to exactly one token: whitespace, comments and unrecognised bytes are tokens too.  This is the same
cut, written over bytes.  `lex b` returns tokens whose texts concatenate to `b`, for every input (a bad file
still lexes: an unterminated string or block comment runs to its end, an unknown byte is an `unknown` token).

The module depends on `Init` only.
-/
namespace NynSyntax

/-- Token kind codes.  The names are the store's `nyn.kinds` table (`kindNames`, the position is the code). -/
def kWs : Nat := 0
def kLineComment : Nat := 1
def kBlockComment : Nat := 2
def kIdent : Nat := 3
def kKeyword : Nat := 4
def kInteger : Nat := 5
def kFloat : Nat := 6
def kString : Nat := 7
def kRune : Nat := 8
def kPunct : Nat := 9
def kUnknown : Nat := 10
/-- Branch kinds: a group is its opener, its contents and its closer. -/
def kParen : Nat := 11
def kBracket : Nat := 12
def kBrace : Nat := 13

def kindNames : List String :=
  ["whitespace", "line_comment", "block_comment", "identifier", "keyword", "integer", "float", "string", "rune",
   "punctuator", "unknown", "paren_group", "bracket_group", "brace_group"]

def isTrivia (k : Nat) : Bool := k == kWs || k == kLineComment || k == kBlockComment

structure Tok where
  kind : Nat
  text : ByteArray
  deriving Inhabited

/-- The 40 reserved words of nyn (spec §103). -/
def keywords : List String :=
  ["as", "break", "comptime", "const", "continue", "defer", "distinct", "dyn", "else", "enum", "false", "fn", "for",
   "foreign", "if", "impl", "import", "in", "interface", "loop", "match", "module", "move", "mut", "never", "null",
   "own", "pub", "recur", "return", "struct", "true", "type", "uninit", "union", "unsafe", "variant", "where",
   "while", "with"]

/-- The 51 punctuators of nyn. -/
def punctuators : List String :=
  ["!", "!=", "#", "%", "%=", "&", "&&", "&=", "(", ")", "*", "*=", "+", "+=", ",", "-", "-=",
   "->", ".", "..", "..<", "..=", "/", "/=", ":", "::", ":=", ";", "<", "<<", "<<=", "<=", "=",
   "==", "=>", ">", ">=", ">>", ">>=", "?", "@", "[", "]", "^", "^=", "{", "|", "|=", "||", "}",
   "~"]

def isWs (c : UInt8) : Bool := c == 9 || c == 10 || c == 11 || c == 12 || c == 13 || c == 32
def isWord (c : UInt8) : Bool := (c ≥ 65 && c ≤ 90) || c == 95 || (c ≥ 97 && c ≤ 122)
def isDigit (c : UInt8) : Bool := c ≥ 48 && c ≤ 57

/-- The digit value of `c` in a radix (letters count as 10..35), `none` when it is not a digit. -/
def digitVal (c : UInt8) : Option Nat :=
  if c ≥ 48 && c ≤ 57 then some (c.toNat - 48)
  else if c ≥ 97 && c ≤ 122 then some (c.toNat - 87)
  else if c ≥ 65 && c ≤ 90 then some (c.toNat - 55)
  else none

def isDigitOf (radix : Nat) (c : UInt8) : Bool :=
  match digitVal c with | some v => v < radix | none => false

def isDigitRun (radix : Nat) (c : UInt8) : Bool := c == 95 || isDigitOf radix c

/-- The end of the run of bytes from `start` that satisfy `keep` (fuel is the remaining length). -/
def runEndF (keep : UInt8 → Bool) (b : ByteArray) : Nat → Nat → Nat
  | 0, i => i
  | f + 1, i => if i < b.size && keep (b[i]?.getD default) then runEndF keep b f (i + 1) else i

def runEnd (keep : UInt8 → Bool) (b : ByteArray) (start : Nat) : Nat := runEndF keep b (b.size + 1) start

def byteAt (b : ByteArray) (i : Nat) : Nat := if i < b.size then (b[i]?.getD default).toNat else 0

/-- `"`...`"` or `'`...`'`: the end, and whether it closed.  A backslash escapes the next byte; an unescaped
newline ends the literal without being part of it; the end of the file ends it unclosed. -/
def delimitedEndF (b : ByteArray) (q : UInt8) : Nat → Nat → Bool → Nat
  | 0, i, _ => i
  | f + 1, i, esc =>
    if i ≥ b.size then b.size
    else
      let c := (b[i]?.getD default)
      if esc then delimitedEndF b q f (i + 1) false
      else if c == q then i + 1
      else if c == 10 then i
      else delimitedEndF b q f (i + 1) (c == 92)

def delimitedEnd (b : ByteArray) (open_ : Nat) (q : UInt8) : Nat := delimitedEndF b q (b.size + 1) (open_ + 1) false

/-- A nested block comment starting at `start`: the end (the file's end when never closed).  `/*` and `*/`
do not overlap (`/*/` opens and stays open). -/
def blockEndF (b : ByteArray) : Nat → Nat → Nat → Nat
  | 0, i, _ => i
  | f + 1, i, depth =>
    if i + 1 ≥ b.size then b.size
    else
      let c := (b[i]?.getD default)
      let n := (b[i + 1]?.getD default)
      if c == 47 && n == 42 then blockEndF b f (i + 2) (depth + 1)
      else if c == 42 && n == 47 then
        if depth == 1 then i + 2 else blockEndF b f (i + 2) (depth - 1)
      else blockEndF b f (i + 1) depth

def blockEnd (b : ByteArray) (start : Nat) : Nat := blockEndF b (b.size + 1) (start + 2) 1

def radixOfMarker (c : UInt8) : Nat :=
  let f := c ||| 0x20
  if f == 98 then 2 else if f == 111 then 8 else if f == 120 then 16 else 0

/-- A number starting at `start` (a digit): its end and whether it is a float. -/
def scanNumber (b : ByteArray) (start : Nat) : Nat × Bool :=
  let marked := if byteAt b start == 48 && start + 1 < b.size then radixOfMarker (b[start + 1]?.getD default) else 0
  let prefixed := marked != 0
  let radix := if prefixed then marked else 10
  let digitsStart := if prefixed then start + 2 else start
  let intEnd := runEnd (isDigitRun radix) b digitsStart
  let dotDigit := intEnd + 1 < b.size && (b[intEnd]?.getD default) == 46 && isDigitOf 10 (b[intEnd + 1]?.getD default)
  let fractional := !prefixed && dotDigit
  let fracEnd := if fractional then runEnd (isDigitRun 10) b (intEnd + 1) else intEnd
  let marker := fracEnd < b.size && ((b[fracEnd]?.getD default) == 101 || (b[fracEnd]?.getD default) == 69)
  let sign := if fracEnd + 1 < b.size && ((b[fracEnd + 1]?.getD default) == 43 || (b[fracEnd + 1]?.getD default) == 45) then 1 else 0
  let expDigits := fracEnd + 1 + sign
  let exponent := !prefixed && marker && expDigits < b.size && isDigitOf 10 (b[expDigits]?.getD default)
  let e := if exponent then runEnd (isDigitRun 10) b expDigits else fracEnd
  (e, fractional || exponent)

/-- Whether `b` has the ASCII text `s` at `i`. -/
def hasAt (b : ByteArray) (i : Nat) (s : String) : Bool :=
  let sb := s.toUTF8
  i + sb.size ≤ b.size && (List.range sb.size).all fun k => (b[i + k]?.getD default) == (sb[k]?.getD default)

/-- The longest punctuator at `i`: its length. -/
def punctLen (b : ByteArray) (i : Nat) : Nat :=
  if punctuators.any (fun p => p.length == 3 && hasAt b i p) then 3
  else if punctuators.any (fun p => p.length == 2 && hasAt b i p) then 2
  else if punctuators.any (fun p => p.length == 1 && hasAt b i p) then 1
  else 0

/-- Length of the UTF-8 sequence led by `c` (1 for a stray continuation byte). -/
def utf8Len (c : UInt8) : Nat :=
  if c < 0xC0 then 1 else if c < 0xE0 then 2 else if c < 0xF0 then 3 else 4

/-- One token at `start` (`start < b.size`): its kind and end.  Always advances. -/
def scanOne (b : ByteArray) (start : Nat) : Nat × Nat :=
  let c := (b[start]?.getD default)
  if isWs c then (kWs, runEnd isWs b start)
  else if isWord c then
    let e := runEnd (fun x => isWord x || isDigit x) b start
    let text := ((String.fromUTF8? (b.extract start e)).getD "")
    (if keywords.contains text then kKeyword else kIdent, e)
  else if isDigit c then
    let (e, fl) := scanNumber b start
    (if fl then kFloat else kInteger, e)
  else if c == 34 then (kString, delimitedEnd b start 34)
  else if c == 39 then (kRune, delimitedEnd b start 39)
  else if c == 47 && byteAt b (start + 1) == 47 then (kLineComment, runEnd (fun x => x != 10) b start)
  else if c == 47 && byteAt b (start + 1) == 42 then (kBlockComment, blockEnd b start)
  else
    let n := punctLen b start
    if n > 0 then (kPunct, start + n)
    else
      let len := utf8Len c
      -- continuation bytes only
      let e := (List.range (len - 1)).foldl (fun e k =>
        if e == start + 1 + k && e < b.size && (b[e]?.getD default) ≥ 0x80 && (b[e]?.getD default) < 0xC0 then e + 1 else e) (start + 1)
      (kUnknown, e)

/-- The tokens of `b`, in order; their texts concatenate to `b`. -/
def lex (b : ByteArray) : Array Tok := Id.run do
  let mut toks : Array Tok := #[]
  let mut pos := 0
  for _ in [0:b.size + 1] do
    if pos < b.size then
      let (k, e) := scanOne b pos
      let e := if e ≤ pos then pos + 1 else e
      toks := toks.push ⟨k, b.extract pos e⟩
      pos := e
  return toks

end NynSyntax
