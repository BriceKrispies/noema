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
/-- The specification of the compact, deterministic rendering (object keys in the order given): each
value's text concatenated with its neighbours'.  Appending to the right-nested tail copies the tail at
every element, so it is quadratic in the length of a long array; `J.render` computes the same text. -/
def J.renderSpec : J → String
  | .null => "null"
  | .bool b => if b then "true" else "false"
  | .num n => toString n
  | .str s => quote s
  | .arr xs => "[" ++ J.renderListSpec xs ++ "]"
  | .obj kvs => "{" ++ J.renderObjSpec kvs ++ "}"
def J.renderListSpec : List J → String
  | [] => ""
  | [x] => J.renderSpec x
  | x :: xs => J.renderSpec x ++ "," ++ J.renderListSpec xs
def J.renderObjSpec : List (String × J) → String
  | [] => ""
  | [(k, v)] => quote k ++ ":" ++ J.renderSpec v
  | (k, v) :: kvs => quote k ++ ":" ++ J.renderSpec v ++ "," ++ J.renderObjSpec kvs
end

/-- `acc` followed by the JSON string literal of `s`. -/
def quoteInto (acc : String) (s : String) : String := (s.foldl quoteChar (acc.push '"')).push '"'

mutual
/-- Compact, deterministic rendering: the text is appended to one string, so rendering is linear in the
size of the value (`J.render_eq`: the text of `J.renderSpec`). -/
def J.renderAcc : J → String → String
  | .null, acc => acc ++ "null"
  | .bool b, acc => acc ++ (if b then "true" else "false")
  | .num n, acc => acc ++ toString n
  | .str s, acc => quoteInto acc s
  | .arr xs, acc => (J.renderListAcc xs (acc.push '[')).push ']'
  | .obj kvs, acc => (J.renderObjAcc kvs (acc.push '{')).push '}'
def J.renderListAcc : List J → String → String
  | [], acc => acc
  | [x], acc => J.renderAcc x acc
  | x :: xs, acc => J.renderListAcc xs ((J.renderAcc x acc).push ',')
def J.renderObjAcc : List (String × J) → String → String
  | [], acc => acc
  | [(k, v)], acc => J.renderAcc v ((quoteInto acc k).push ':')
  | (k, v) :: kvs, acc => J.renderObjAcc kvs ((J.renderAcc v ((quoteInto acc k).push ':')).push ',')
end

/-- Compact, deterministic rendering (object keys in the order given). -/
def J.render (j : J) : String := J.renderAcc j ""

theorem quoteChar_acc (acc : String) (c : Char) : quoteChar acc c = acc ++ quoteChar "" c := by
  unfold quoteChar
  split
  · rfl
  · rfl
  · rfl
  · rfl
  · rfl
  · split <;> simp only [String.push_eq_append, String.empty_append]

theorem foldl_quoteChar_acc : (cs : List Char) → (acc : String) →
    cs.foldl quoteChar acc = acc ++ cs.foldl quoteChar ""
  | [], acc => by simp
  | c :: cs, acc => by
    simp only [List.foldl_cons]
    rw [foldl_quoteChar_acc cs (quoteChar acc c), foldl_quoteChar_acc cs (quoteChar "" c), quoteChar_acc acc c,
      String.append_assoc]

theorem quoteInto_eq (acc s : String) : quoteInto acc s = acc ++ quote s := by
  unfold quoteInto quote
  simp only [String.foldl_eq_foldl_toList]
  rw [show acc.push '"' = acc ++ "\"" by simp [String.push_eq_append]]
  rw [foldl_quoteChar_acc s.toList (acc ++ "\""), foldl_quoteChar_acc s.toList "\""]
  simp [String.push_eq_append, String.append_assoc]

mutual
theorem J.renderAcc_eq : (j : J) → (acc : String) → J.renderAcc j acc = acc ++ J.renderSpec j
  | .null, acc => by simp [J.renderAcc, J.renderSpec]
  | .bool b, acc => by cases b <;> simp [J.renderAcc, J.renderSpec]
  | .num n, acc => by simp [J.renderAcc, J.renderSpec]
  | .str s, acc => by simp [J.renderAcc, J.renderSpec, quoteInto_eq]
  | .arr xs, acc => by
    simp only [J.renderAcc, J.renderSpec, J.renderListAcc_eq, String.push_eq_append, String.append_assoc]
    rfl
  | .obj kvs, acc => by
    simp only [J.renderAcc, J.renderSpec, J.renderObjAcc_eq, String.push_eq_append, String.append_assoc]
    rfl
theorem J.renderListAcc_eq : (xs : List J) → (acc : String) → J.renderListAcc xs acc = acc ++ J.renderListSpec xs
  | [], acc => by simp [J.renderListAcc, J.renderListSpec]
  | [x], acc => by simp [J.renderListAcc, J.renderListSpec, J.renderAcc_eq]
  | x :: y :: xs, acc => by
    simp only [J.renderListAcc, J.renderListSpec]
    rw [J.renderListAcc_eq (y :: xs), J.renderAcc_eq x acc]
    simp [String.push_eq_append, String.append_assoc]
theorem J.renderObjAcc_eq : (kvs : List (String × J)) → (acc : String) →
    J.renderObjAcc kvs acc = acc ++ J.renderObjSpec kvs
  | [], acc => by simp [J.renderObjAcc, J.renderObjSpec]
  | [(k, v)], acc => by
    simp [J.renderObjAcc, J.renderObjSpec, J.renderAcc_eq, quoteInto_eq, String.push_eq_append, String.append_assoc]
  | (k, v) :: e :: kvs, acc => by
    simp only [J.renderObjAcc, J.renderObjSpec]
    rw [J.renderObjAcc_eq (e :: kvs), J.renderAcc_eq v]
    simp [quoteInto_eq, String.push_eq_append, String.append_assoc]
end

/-- **`J.render` is the specification's text.** -/
theorem J.render_eq (j : J) : J.render j = J.renderSpec j := by
  simp [J.render, J.renderAcc_eq]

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
    | 'r' => parseStrBody rest ('\r' :: acc)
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

/-- The specification of the parser: a document as a list of characters.  A 100 MB request is 2.4 GB of
list cells, so `parse` reads the UTF-8 bytes in place; the two accept the same documents and give the same
values (`#guard`s below). -/
def parseSpec (s : String) : Except String J :=
  let cs := s.toList
  match parseValue (2 * cs.length + 2) cs with
  | .error e => .error e
  | .ok (v, rest) => if (skipWs rest).isEmpty then .ok v else .error "trailing characters"

/-! ## Parser on the UTF-8 bytes (WG-6436)

The delimiters of JSON are ASCII and never occur inside the encoding of another character, so the document
is scanned as bytes, and the text between delimiters (always valid UTF-8, as a slice of a string between
ASCII bytes) is turned back into a `String` in one copy. -/

/-- A parse result: a value and the index after it, or the reason it failed. -/
inductive PR (α : Type) where
  | err (msg : String)
  | ok (v : α) (next : Nat)

/-- The byte at `i`, or 0 past the end (no panicking accessor). -/
def byteAt (b : ByteArray) (i : Nat) : UInt8 := if h : i < b.size then b[i] else 0

def isWsB (c : UInt8) : Bool := c == 32 || c == 10 || c == 13 || c == 9

def skipWsB (b : ByteArray) (i : Nat) : Nat :=
  if h : i < b.size then (if isWsB b[i] then skipWsB b (i + 1) else i) else i
termination_by b.size - i

def hexValB (c : UInt8) : Option Nat :=
  if 48 ≤ c ∧ c ≤ 57 then some (c.toNat - 48)
  else if 97 ≤ c ∧ c ≤ 102 then some (c.toNat - 87)
  else if 65 ≤ c ∧ c ≤ 70 then some (c.toNat - 55)
  else none

/-- The four hex digits at `i`. -/
def hex4B (b : ByteArray) (i : Nat) : Option Nat :=
  if i + 4 ≤ b.size then do
    let a ← hexValB (byteAt b (i))
    let c ← hexValB (byteAt b (i + 1))
    let d ← hexValB (byteAt b (i + 2))
    let e ← hexValB (byteAt b (i + 3))
    pure (((a * 16 + c) * 16 + d) * 16 + e)
  else none

/-- The slice `[a, z)` of the document as text. -/
def sliceStr (b : ByteArray) (a z : Nat) : String :=
  match String.fromUTF8? (b.extract a z) with
  | some t => t
  | none => ""

/-- String body from index `i` (after the opening quote); `acc` is the text so far, `start` the start of the
current unescaped run. -/
def parseStrBodyB (b : ByteArray) (acc : String) (start j : Nat) : PR String :=
  if h : j < b.size then
    let c := b[j]
    if c == 34 then .ok (acc ++ sliceStr b start j) (j + 1)
    else if c == 92 then
      let acc := acc ++ sliceStr b start j
      if j + 1 < b.size then
        let e := (byteAt b (j + 1))
        if e == 117 then
          match hex4B b (j + 2) with
          | none => if j + 6 ≤ b.size then .err "bad unicode escape" else .err "bad escape"
          | some n =>
            if 0xD800 ≤ n ∧ n < 0xDC00 then
              if j + 12 ≤ b.size ∧ (byteAt b (j + 6)) == 92 ∧ (byteAt b (j + 7)) == 117 then
                match hex4B b (j + 8) with
                | some m =>
                  if 0xDC00 ≤ m ∧ m < 0xE000 then
                    parseStrBodyB b (acc.push (Char.ofNat (0x10000 + (n - 0xD800) * 0x400 + (m - 0xDC00)))) (j + 12) (j + 12)
                  else .err "bad surrogate pair"
                | none => .err "bad unicode escape"
              else .err "lone surrogate"
            else if 0xDC00 ≤ n ∧ n < 0xE000 then .err "lone surrogate"
            else parseStrBodyB b (acc.push (Char.ofNat n)) (j + 6) (j + 6)
        else
          match e with
          | 34 => parseStrBodyB b (acc.push '"') (j + 2) (j + 2)
          | 92 => parseStrBodyB b (acc.push '\\') (j + 2) (j + 2)
          | 47 => parseStrBodyB b (acc.push '/') (j + 2) (j + 2)
          | 98 => parseStrBodyB b (acc.push (Char.ofNat 8)) (j + 2) (j + 2)
          | 102 => parseStrBodyB b (acc.push (Char.ofNat 12)) (j + 2) (j + 2)
          | 110 => parseStrBodyB b (acc.push '\n') (j + 2) (j + 2)
          | 114 => parseStrBodyB b (acc.push '\r') (j + 2) (j + 2)
          | 116 => parseStrBodyB b (acc.push '\t') (j + 2) (j + 2)
          | _ => .err "bad escape"
      else .err "unterminated string"
    else if c < 32 then .err "control character in string"
    else parseStrBodyB b acc start (j + 1)
  else .err "unterminated string"
termination_by b.size - j
decreasing_by all_goals (simp_wf; omega)

/-- Digits from `i`: the number they spell and the index after them. -/
def digitsB (b : ByteArray) (i : Nat) (acc : Nat) (count : Nat) : Nat × Nat × Nat :=
  if h : i < b.size then
    let c := b[i]
    if 48 ≤ c ∧ c ≤ 57 then digitsB b (i + 1) (acc * 10 + (c.toNat - 48)) (count + 1) else (acc, i, count)
  else (acc, i, count)
termination_by b.size - i

def parseNumB (b : ByteArray) (i : Nat) : PR Int :=
  let neg := i < b.size && (byteAt b (i)) == 45
  let i0 := if neg then i + 1 else i
  let (n, j, count) := digitsB b i0 0 0
  if count == 0 then .err "expected number"
  else if count > 1 ∧ (byteAt b (i0)) == 48 then .err "leading zero"
  else if j < b.size ∧ ((byteAt b (j)) == 46 ∨ (byteAt b (j)) == 101 ∨ (byteAt b (j)) == 69) then .err "only integers are accepted"
  else .ok (if neg then -(n : Int) else n) j

def expectLitB (b : ByteArray) (word : String) (v : J) (i : Nat) : PR J :=
  let w := word.toUTF8
  if i + w.size ≤ b.size ∧ (b.extract i (i + w.size)) == w then .ok v (i + w.size) else .err "unexpected token"

mutual
def parseValueB (b : ByteArray) : Nat → Nat → PR J
  | 0, _ => .err "nesting too deep"
  | fuel + 1, i0 =>
    let i := skipWsB b i0
    if h : i < b.size then
      let c := b[i]
      if c == 110 then expectLitB b "null" .null i
      else if c == 116 then expectLitB b "true" (.bool true) i
      else if c == 102 then expectLitB b "false" (.bool false) i
      else if c == 34 then
        match parseStrBodyB b "" (i + 1) (i + 1) with
        | .ok s j => .ok (.str s) j
        | .err e => .err e
      else if c == 91 then
        let j := skipWsB b (i + 1)
        if j < b.size ∧ (byteAt b (j)) == 93 then .ok (.arr []) (j + 1)
        else match parseElemsB b fuel (i + 1) [] with
          | .ok xs k => .ok (.arr xs) k
          | .err e => .err e
      else if c == 123 then
        let j := skipWsB b (i + 1)
        if j < b.size ∧ (byteAt b (j)) == 125 then .ok (.obj []) (j + 1)
        else match parseMembersB b fuel (i + 1) [] with
          | .ok kvs k => .ok (.obj kvs) k
          | .err e => .err e
      else if c == 45 ∨ (48 ≤ c ∧ c ≤ 57) then
        match parseNumB b i with
        | .ok n j => .ok (.num n) j
        | .err e => .err e
      else .err s!"unexpected character '{sliceStr b i (min b.size (i + 4))}'"
    else .err "unexpected end of input"
def parseElemsB (b : ByteArray) : Nat → Nat → List J → PR (List J)
  | 0, _, _ => .err "nesting too deep"
  | fuel + 1, i, acc =>
    match parseValueB b fuel i with
    | .err e => .err e
    | .ok v j =>
      let k := skipWsB b j
      if k < b.size ∧ (byteAt b (k)) == 44 then parseElemsB b fuel (k + 1) (v :: acc)
      else if k < b.size ∧ (byteAt b (k)) == 93 then .ok ((v :: acc).reverse) (k + 1)
      else .err "expected ',' or ']'"
def parseMembersB (b : ByteArray) : Nat → Nat → List (String × J) → PR (List (String × J))
  | 0, _, _ => .err "nesting too deep"
  | fuel + 1, i, acc =>
    let i := skipWsB b i
    if i < b.size ∧ (byteAt b (i)) == 34 then
      match parseStrBodyB b "" (i + 1) (i + 1) with
      | .err e => .err e
      | .ok k j =>
        let j := skipWsB b j
        if j < b.size ∧ (byteAt b (j)) == 58 then
          match parseValueB b fuel (j + 1) with
          | .err e => .err e
          | .ok v l =>
            let m := skipWsB b l
            if m < b.size ∧ (byteAt b (m)) == 44 then parseMembersB b fuel (m + 1) ((k, v) :: acc)
            else if m < b.size ∧ (byteAt b (m)) == 125 then .ok (((k, v) :: acc).reverse) (m + 1)
            else .err "expected ',' or '}'"
        else .err "expected ':'"
    else .err "expected object key"
end

/-- Parse a complete JSON document.  Fuel (nesting and element budget) is
proportional to the input length, so parsing always terminates. -/
def parse (s : String) : Except String J :=
  let b := s.toUTF8
  match parseValueB b (2 * b.size + 2) 0 with
  | .err e => .error e
  | .ok v i => if skipWsB b i == b.size then .ok v else .error "trailing characters"

/-- The two parsers agree on a document: the same value, or both refuse it. -/
def parsersAgree (s : String) : Bool :=
  match parse s, parseSpec s with
  | .ok a, .ok b => a.render == b.render
  | .error _, .error _ => true
  | _, _ => false

#guard [r##""##, r##" "##, r##"null"##, r##" true "##, r##"false"##, r##"nul"##, r##"nulll"##, r##"[]"##, r##"[ ]"##,
  r##"{}"##, r##"{ }"##, r##"[1,2,3]"##, r##"[1,2,"##, r##"[1 2]"##, r##"{"a":1,"b":[true,null,"x"]}"##,
  r##"{"a" 1}"##, r##"{"a":1,}"##, r##"{a:1}"##, r##"[1,]"##, r##"-0"##, r##"-12"##, r##"012"##, r##"1.5"##,
  r##"1e3"##, r##"1E3"##, r##""abc""##, r##""a\"b\\c\/d\be\ff\ng\rh\ti""##, r##""\u0041\u00e9\u20ac""##,
  r##""\ud83d\ude00""##, r##""\ud83d""##, r##""\ude00""##, r##""\ud83dx""##, r##""\ud83d\u0041""##, r##""\u12""##,
  r##""\u12zz""##, r##""\q""##, r##""unterminated"##, r##""é€😀""##, r##"{"é":"€"}"##, r##"["\\"]"##,
  r##"  [ 1 , { "k" : [ ] } ]  "##, r##"[[[[[[1]]]]]]"##, r##"1 2"##, r##"tru"##, r##""\"##,
  r##"123456789012345678901234567890"##, r##"[-]"##, r##"-"##, r##"{"a":{"b":{"c":[1,2,{"d":null}]}}}"##,
  r##"[1,2]x"##, "\"tab\there\"", "\"a\u0001b\"", "\"\\r\"", "[\"\\r\\n\"]"].all parsersAgree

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
