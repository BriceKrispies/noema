import DataFormats.Value
/-!
# JSON (WG-6552)

RFC 8259 text, one document. The lexer keeps every byte as a token with its raw text (whitespace included), so the
print-back check is the concatenation of the raw texts equal to the input. The parser reads the non-whitespace tokens
into a `Value`. A duplicate object key, a lone surrogate escape, a BOM or any other byte outside the grammar is a
refusal, not a value. Numbers are kept as their source text.
-/
namespace DataFormats.Json

inductive TokKind where
  | ws
  | punct
  | str
  | num
  | lit
  deriving BEq

structure Tok where
  kind : TokKind
  raw : String

def isWsC (c : Char) : Bool := c == ' ' || c == '\t' || c == '\n' || c == '\r'

def isDigitC (c : Char) : Bool := '0' ≤ c && c ≤ '9'

def isLetterC (c : Char) : Bool := 'a' ≤ c && c ≤ 'z'

def isNumC (c : Char) : Bool := isDigitC c || c == '-' || c == '+' || c == '.' || c == 'e' || c == 'E'

/-- The exponent tail of a number: nothing, or e/E, an optional sign and digits, then nothing else. -/
def expTail (cs : List Char) : Option (List Char) :=
  match cs with
  | [] => some []
  | e :: r =>
    if e == 'e' || e == 'E' then
      let r1 := match r with
        | '+' :: x => x
        | '-' :: x => x
        | x => x
      let (ds, r2) := r1.span isDigitC
      if ds.isEmpty then none else some r2
    else none

/-- The RFC 8259 number grammar, applied to a whole run of characters. -/
def isJsonNumber (cs : List Char) : Bool :=
  let cs1 := match cs with
    | '-' :: r => r
    | _ => cs
  let (ip, cs2) := cs1.span isDigitC
  let intOk := match ip with
    | '0' :: r => r.isEmpty
    | r => !r.isEmpty
  let frac : Option (List Char) := match cs2 with
    | '.' :: r =>
      let (fd, r2) := r.span isDigitC
      if fd.isEmpty then none else some r2
    | r => some r
  match frac with
  | none => false
  | some r3 =>
    match expTail r3 with
    | some [] => intOk
    | _ => false

/-- The body of a string after its opening quote: the raw body characters and the rest after the closing quote. -/
def scanStr : Nat → List Char → Option (List Char × List Char)
  | 0, _ => none
  | _ + 1, [] => none
  | _ + 1, '"' :: rest => some ([], rest)
  | n + 1, '\\' :: c :: rest => (scanStr n rest).map fun (a, b) => ('\\' :: c :: a, b)
  | n + 1, c :: rest =>
    if c.toNat < 0x20 then none
    else (scanStr n rest).map fun (a, b) => (c :: a, b)

def unhexC (c : Char) : Option Nat :=
  if '0' ≤ c && c ≤ '9' then some (c.toNat - '0'.toNat)
  else if 'a' ≤ c && c ≤ 'f' then some (c.toNat - 'a'.toNat + 10)
  else if 'A' ≤ c && c ≤ 'F' then some (c.toNat - 'A'.toNat + 10)
  else none

def hex4 (a b c d : Char) : Option Nat := do
  let x ← unhexC a
  let y ← unhexC b
  let z ← unhexC c
  let w ← unhexC d
  pure (((x * 16 + y) * 16 + z) * 16 + w)

/-- A code point as a character; surrogates and values past U+10FFFF are refused. -/
def scalar (v : Nat) : Option Char :=
  if (0xD800 ≤ v && v ≤ 0xDFFF) || 0x10FFFF < v then none else some (Char.ofNat v)

def simpleEsc (c : Char) : Option Char :=
  if c == '"' then some '"'
  else if c == '\\' then some '\\'
  else if c == '/' then some '/'
  else if c == 'b' then some (Char.ofNat 8)
  else if c == 'f' then some (Char.ofNat 12)
  else if c == 'n' then some '\n'
  else if c == 'r' then some '\r'
  else if c == 't' then some '\t'
  else none

/-- The characters of a string body with its escapes decoded. -/
def unesc : List Char → Option (List Char)
  | [] => some []
  | '\\' :: 'u' :: a :: b :: c :: d :: rest => do
    let v ← hex4 a b c d
    if 0xD800 ≤ v && v ≤ 0xDBFF then
      match rest with
      | '\\' :: 'u' :: e :: f :: g :: h :: rest2 => do
        let w ← hex4 e f g h
        if 0xDC00 ≤ w && w ≤ 0xDFFF then
          let ch ← scalar (0x10000 + (v - 0xD800) * 0x400 + (w - 0xDC00))
          (unesc rest2).map (ch :: ·)
        else none
      | _ => none
    else do
      let ch ← scalar v
      (unesc rest).map (ch :: ·)
  | '\\' :: c :: rest => do
    let e ← simpleEsc c
    (unesc rest).map (e :: ·)
  | [ '\\' ] => none
  | c :: rest => (unesc rest).map (c :: ·)

/-- The decoded value of a string token, whose raw text is the quoted form. -/
def strValue (raw : String) : Option String :=
  let inner := ((raw.toList.drop 1).dropLast)
  (unesc inner).map String.ofList

/-- The lexer: every byte becomes a token. Fuel is one unit per token, and a token is at least one byte. -/
private def lexWithBound (charBound : Nat) : Nat → List Char → Option (List Tok)
  | 0, [] => some []
  | 0, _ => none
  | _ + 1, [] => some []
  | n + 1, c :: rest =>
    if isWsC c then
      let (run, after) := (c :: rest).span isWsC
      (lexWithBound charBound n after).map fun ts => ⟨TokKind.ws, String.ofList run⟩ :: ts
    else if c == '"' then
      match scanStr charBound rest with
      | none => none
      | some (body, after) =>
        (lexWithBound charBound n after).map fun ts => ⟨TokKind.str, String.ofList ('"' :: body ++ ['"'])⟩ :: ts
    else if c == '{' || c == '}' || c == '[' || c == ']' || c == ':' || c == ',' then
      (lexWithBound charBound n rest).map fun ts => ⟨TokKind.punct, String.ofList [c]⟩ :: ts
    else if c == '-' || isDigitC c then
      let (run, after) := (c :: rest).span isNumC
      if isJsonNumber run then
        (lexWithBound charBound n after).map fun ts => ⟨TokKind.num, String.ofList run⟩ :: ts
      else none
    else if isLetterC c then
      let (run, after) := (c :: rest).span isLetterC
      (lexWithBound charBound n after).map fun ts => ⟨TokKind.lit, String.ofList run⟩ :: ts
    else none

def lexAt (tokens : Nat) (cs : List Char) : Option (List Tok) :=
  lexWithBound (cs.length + 1) tokens cs

mutual
  /-- A value, from the first token on. Fuel is one unit per nesting level. -/
  def parseValue : Nat → List Tok → Option (Value × List Tok)
    | 0, _ => none
    | _ + 1, [] => none
    | n + 1, t :: ts =>
      if t.kind == TokKind.punct && t.raw == "{" then parseMembers n ts []
      else if t.kind == TokKind.punct && t.raw == "[" then parseElemList n ts []
      else if t.kind == TokKind.str then (strValue t.raw).map fun s => (Value.str s, ts)
      else if t.kind == TokKind.num then some (Value.num t.raw, ts)
      else if t.kind == TokKind.lit then
        if t.raw == "true" then some (Value.bool true, ts)
        else if t.raw == "false" then some (Value.bool false, ts)
        else if t.raw == "null" then some (Value.null, ts)
        else none
      else none

  /-- The next object member (or the closing brace, when none has been read yet). `acc` is in reverse order. -/
  def parseMembers : Nat → List Tok → List (Key × Value) → Option (Value × List Tok)
    | 0, _, _ => none
    | _ + 1, [], _ => none
    | n + 1, t :: ts, acc =>
      if t.kind == TokKind.punct && t.raw == "}" && acc.isEmpty then some (Value.obj [], ts)
      else if t.kind == TokKind.str then
        match ts with
        | colon :: vs =>
          if colon.kind == TokKind.punct && colon.raw == ":" then
            match strValue t.raw, parseValue n vs with
            | some k, some (v, rest) =>
              if acc.any (fun p => p.1 == Key.str k) then none
              else memberTail n rest ((Key.str k, v) :: acc)
            | _, _ => none
          else none
        | [] => none
      else none

  def memberTail : Nat → List Tok → List (Key × Value) → Option (Value × List Tok)
    | 0, _, _ => none
    | _ + 1, [], _ => none
    | n + 1, t :: ts, acc =>
      if t.kind == TokKind.punct && t.raw == "}" then some (Value.obj acc.reverse, ts)
      else if t.kind == TokKind.punct && t.raw == "," then parseMembers n ts acc
      else none

  /-- The next array element (or the closing bracket, when none has been read yet). `acc` is in reverse order. -/
  def parseElemList : Nat → List Tok → List Value → Option (Value × List Tok)
    | 0, _, _ => none
    | _ + 1, [], _ => none
    | n + 1, t :: ts, acc =>
      if t.kind == TokKind.punct && t.raw == "]" && acc.isEmpty then some (Value.arr [], ts)
      else
        match parseValue n (t :: ts) with
        | some (v, rest) => elemTail n rest (v :: acc)
        | none => none

  def elemTail : Nat → List Tok → List Value → Option (Value × List Tok)
    | 0, _, _ => none
    | _ + 1, [], _ => none
    | n + 1, t :: ts, acc =>
      if t.kind == TokKind.punct && t.raw == "]" then some (Value.arr acc.reverse, ts)
      else if t.kind == TokKind.punct && t.raw == "," then parseElemList n ts acc
      else none
end

/-- The raw text of a token list, concatenated: the print-back of the lexer's output. -/
def printBack (toks : List Tok) : String :=
  String.join (toks.map fun t => t.raw)

/-- Decodes a JSON document (given as text) to a value, or refuses it with the reason. -/
def decode (s : String) : Except String Value :=
  match lexAt (s.toList.length + 1) s.toList with
  | none => .error "lexical error: a byte outside the JSON grammar"
  | some toks =>
    if printBack toks != s then .error "print-back differs from the input"
    else
      let sig := toks.filter fun t => t.kind != TokKind.ws
      match parseValue (sig.length + 1) sig with
      | some (v, []) => .ok v
      | _ => .error "not a JSON document (or a duplicate key, lone surrogate or bad escape)"

end DataFormats.Json
