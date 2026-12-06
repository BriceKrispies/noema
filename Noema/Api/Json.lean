/-!
# JSON values (pure)

JSON-RPC is a transport, not the language.  This module gives the pure core a
total JSON printer and parser so that request decoding and response encoding
are part of the functional core (the shell only moves bytes).

Numbers: only integers are accepted (Noema's API never needs fractions);
a fractional or exponent number is a parse error, reported, never rounded.
-/
namespace Noema.Json

inductive J where
  | null
  | bool (b : Bool)
  | num (n : Int)
  | str (s : String)
  | arr (xs : List J)
  | obj (kvs : List (String × J))
  deriving Inhabited

def hexDigit (n : Nat) : Char :=
  if n < 10 then Char.ofNat (48 + n) else Char.ofNat (87 + n)

def escapeChar (c : Char) : String :=
  match c with
  | '"' => "\\\""
  | '\\' => "\\\\"
  | '\n' => "\\n"
  | '\r' => "\\r"
  | '\t' => "\\t"
  | c =>
    if c.toNat < 0x20 then
      let n := c.toNat
      "\\u00" ++ (hexDigit (n / 16)).toString ++ (hexDigit (n % 16)).toString
    else c.toString

/-- `acc` followed by the escaped character (an unescaped one is pushed without building a string). -/
@[inline] def quoteChar (acc : String) (c : Char) : String :=
  match c with
  | '"' | '\\' | '\n' | '\r' | '\t' => acc ++ escapeChar c
  | c => if c.toNat < 0x20 then acc ++ escapeChar c else acc.push c

/-- The JSON string literal of `s`: one pass over the characters, appending to one string (a native
program's outcome is rendered here, and its value may be a megabyte of text). -/
def quote (s : String) : String :=
  (s.foldl quoteChar "\"").push '"'

-- `quote` is the characters' escapes concatenated between quotes
#guard ["", "abc", "a\"b\\c\nd\re\tf\u0001g\u001fh ä€😀", "\u007f"].all fun s =>
  quote s == "\"" ++ String.join (s.toList.map escapeChar) ++ "\""

mutual
/-- Compact, deterministic rendering (object keys in the order given). -/
def J.render : J → String
  | .null => "null"
  | .bool b => if b then "true" else "false"
  | .num n => toString n
  | .str s => quote s
  | .arr xs => "[" ++ J.renderList xs ++ "]"
  | .obj kvs => "{" ++ J.renderObj kvs ++ "}"
def J.renderList : List J → String
  | [] => ""
  | [x] => J.render x
  | x :: xs => J.render x ++ "," ++ J.renderList xs
def J.renderObj : List (String × J) → String
  | [] => ""
  | [(k, v)] => quote k ++ ":" ++ J.render v
  | (k, v) :: kvs => quote k ++ ":" ++ J.render v ++ "," ++ J.renderObj kvs
end

instance : Repr J := ⟨fun j _ => Std.Format.text j.render⟩

/-! ## Parser: total, fuel bounded by input length -/

abbrev PResult (α : Type) := Except String (α × List Char)

def skipWs : List Char → List Char
  | c :: cs => if c = ' ' ∨ c = '\n' ∨ c = '\r' ∨ c = '\t' then skipWs cs else c :: cs
  | [] => []

def hexVal (c : Char) : Option Nat :=
  if '0' ≤ c ∧ c ≤ '9' then some (c.toNat - 48)
  else if 'a' ≤ c ∧ c ≤ 'f' then some (c.toNat - 87)
  else if 'A' ≤ c ∧ c ≤ 'F' then some (c.toNat - 55)
  else none

def hex4 (a b c d : Char) : Option Nat := do
  let a ← hexVal a; let b ← hexVal b; let c ← hexVal c; let d ← hexVal d
  pure (((a * 16 + b) * 16 + c) * 16 + d)

/-- String body after the opening quote. Surrogate pairs are combined;
lone surrogates are rejected. -/
def parseStrBody : List Char → List Char → PResult String
  | [], _ => .error "unterminated string"
  | '"' :: rest, acc => .ok (String.ofList acc.reverse, rest)
  | '\\' :: 'u' :: a :: b :: c :: d :: rest, acc =>
    match hex4 a b c d with
    | none => .error "bad unicode escape"
    | some n =>
      if 0xD800 ≤ n ∧ n < 0xDC00 then
        match rest with
        | '\\' :: 'u' :: a' :: b' :: c' :: d' :: rest' =>
          match hex4 a' b' c' d' with
          | some m =>
            if 0xDC00 ≤ m ∧ m < 0xE000 then
              parseStrBody rest' (Char.ofNat (0x10000 + (n - 0xD800) * 0x400 + (m - 0xDC00)) :: acc)
            else .error "bad surrogate pair"
          | none => .error "bad unicode escape"
        | _ => .error "lone surrogate"
      else if 0xDC00 ≤ n ∧ n < 0xE000 then .error "lone surrogate"
      else parseStrBody rest (Char.ofNat n :: acc)
  | '\\' :: c :: rest, acc =>
    match c with
    | '"' => parseStrBody rest ('"' :: acc)
    | '\\' => parseStrBody rest ('\\' :: acc)
    | '/' => parseStrBody rest ('/' :: acc)
    | 'b' => parseStrBody rest (Char.ofNat 8 :: acc)
    | 'f' => parseStrBody rest (Char.ofNat 12 :: acc)
    | 'n' => parseStrBody rest ('\n' :: acc)
    | 'r' => parseStrBody rest ('\n' :: acc)
    | 't' => parseStrBody rest ('\t' :: acc)
    | _ => .error "bad escape"
  | c :: rest, acc =>
    if c.toNat < 0x20 then .error "control character in string" else parseStrBody rest (c :: acc)

def digitsOf : List Char → List Char × List Char
  | c :: cs => if c.isDigit then let (d, r) := digitsOf cs; (c :: d, r) else ([], c :: cs)
  | [] => ([], [])

def parseNum (cs : List Char) : PResult Int :=
  let (neg, cs) := match cs with | '-' :: r => (true, r) | r => (false, r)
  let (ds, rest) := digitsOf cs
  if ds.isEmpty then .error "expected number"
  else if ds.length > 1 ∧ ds.head? = some '0' then .error "leading zero"
  else match rest with
    | '.' :: _ | 'e' :: _ | 'E' :: _ => .error "only integers are accepted"
    | _ =>
      let n : Nat := ds.foldl (fun acc d => acc * 10 + (d.toNat - 48)) 0
      .ok (if neg then -(n : Int) else n, rest)

def expectLit (word : List Char) (v : J) (cs : List Char) : PResult J :=
  if word.isPrefixOf cs then .ok (v, cs.drop word.length) else .error "unexpected token"

mutual
def parseValue : Nat → List Char → PResult J
  | 0, _ => .error "nesting too deep"
  | fuel + 1, cs =>
    match skipWs cs with
    | 'n' :: _ => expectLit "null".toList .null (skipWs cs)
    | 't' :: _ => expectLit "true".toList (.bool true) (skipWs cs)
    | 'f' :: _ => expectLit "false".toList (.bool false) (skipWs cs)
    | '"' :: rest => (parseStrBody rest []).map fun (s, r) => (.str s, r)
    | '[' :: rest =>
      match skipWs rest with
      | ']' :: r => .ok (.arr [], r)
      | _ => (parseElems fuel rest []).map fun (xs, r) => (.arr xs, r)
    | '{' :: rest =>
      match skipWs rest with
      | '}' :: r => .ok (.obj [], r)
      | _ => (parseMembers fuel rest []).map fun (kvs, r) => (.obj kvs, r)
    | c :: rest =>
      if c = '-' ∨ c.isDigit then (parseNum (c :: rest)).map fun (n, r) => (.num n, r)
      else .error s!"unexpected character '{c}'"
    | [] => .error "unexpected end of input"
def parseElems : Nat → List Char → List J → PResult (List J)
  | 0, _, _ => .error "nesting too deep"
  | fuel + 1, cs, acc =>
    match parseValue fuel cs with
    | .error e => .error e
    | .ok (v, rest) =>
      match skipWs rest with
      | ',' :: r => parseElems fuel r (v :: acc)
      | ']' :: r => .ok ((v :: acc).reverse, r)
      | _ => .error "expected ',' or ']'"
def parseMembers : Nat → List Char → List (String × J) → PResult (List (String × J))
  | 0, _, _ => .error "nesting too deep"
  | fuel + 1, cs, acc =>
    match skipWs cs with
    | '"' :: rest =>
      match parseStrBody rest [] with
      | .error e => .error e
      | .ok (k, rest) =>
        match skipWs rest with
        | ':' :: rest =>
          match parseValue fuel rest with
          | .error e => .error e
          | .ok (v, rest) =>
            match skipWs rest with
            | ',' :: r => parseMembers fuel r ((k, v) :: acc)
            | '}' :: r => .ok (((k, v) :: acc).reverse, r)
            | _ => .error "expected ',' or '}'"
        | _ => .error "expected ':'"
    | _ => .error "expected object key"
end

/-- Parse a complete JSON document.  Fuel (nesting and element budget) is
proportional to the input length, so parsing always terminates. -/
def parse (s : String) : Except String J :=
  let cs := s.toList
  match parseValue (2 * cs.length + 2) cs with
  | .error e => .error e
  | .ok (v, rest) => if (skipWs rest).isEmpty then .ok v else .error "trailing characters"

/-! ## Accessors -/

def J.get? (j : J) (k : String) : Option J :=
  match j with
  | .obj kvs => kvs.lookup k
  | _ => none

def J.getStr? : J → Option String | .str s => some s | _ => none
def J.getInt? : J → Option Int | .num n => some n | _ => none
def J.getNat? : J → Option Nat | .num n => if 0 ≤ n then some n.toNat else none | _ => none
def J.getBool? : J → Option Bool | .bool b => some b | _ => none
def J.getArr? : J → Option (List J) | .arr xs => some xs | _ => none

end Noema.Json
