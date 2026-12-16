import DataFormats.Value
/-!
# TOML (WG-6552)

The subset the corpus uses, decoded to the value tree that the pinned reference (tomli 2.2.1) gives:

* comment lines, blank lines, trailing comments;
* `[table]` and `[[array of tables]]` headers, bare and quoted key segments, dotted keys;
* `key = value` with basic strings (with escapes), literal strings, decimal integers, booleans, single-line arrays
  (a trailing comma allowed) and single-line inline tables.

Integers are carried in canonical decimal (`+7` is `7`, `-0` is `0`), which is what the reference's `str` of the
integer gives. Everything else (multi-line strings and arrays, dates and times, floats, hex/octal/binary integers,
underscores in numbers, dotted keys inside inline tables, duplicate keys and tables) is a refusal.

Print-back: every line of the document becomes one item carrying its raw text, and the items' raw texts joined by
newlines must equal the input.
-/
namespace DataFormats.Toml

def isBareC (c : Char) : Bool := c.isAlphanum || c == '_' || c == '-'

def skipWs (cs : List Char) : List Char := cs.dropWhile fun c => c == ' ' || c == '\t'

def hexDigitsValue (cs : List Char) : Option Nat :=
  cs.foldlM (fun acc c =>
    if '0' ≤ c && c ≤ '9' then some (acc * 16 + (c.toNat - '0'.toNat))
    else if 'a' ≤ c && c ≤ 'f' then some (acc * 16 + (c.toNat - 'a'.toNat + 10))
    else if 'A' ≤ c && c ≤ 'F' then some (acc * 16 + (c.toNat - 'A'.toNat + 10))
    else none) 0

def scalarC (v : Nat) : Option Char :=
  if (0xD800 ≤ v && v ≤ 0xDFFF) || 0x10FFFF < v then none else some (Char.ofNat v)

/-- The body of a basic string after its opening quote: the decoded characters and the rest after the closing quote. -/
def basicBody : List Char → Option (List Char × List Char)
  | [] => none
  | '"' :: rest => some ([], rest)
  | '\\' :: 'u' :: a :: b :: c :: d :: rest => do
    let v ← hexDigitsValue [a, b, c, d]
    let ch ← scalarC v
    (basicBody rest).map fun (xs, r) => (ch :: xs, r)
  | '\\' :: 'U' :: a :: b :: c :: d :: e :: f :: g :: h :: rest => do
    let v ← hexDigitsValue [a, b, c, d, e, f, g, h]
    let ch ← scalarC v
    (basicBody rest).map fun (xs, r) => (ch :: xs, r)
  | '\\' :: c :: rest => do
    let e ← (if c == 'b' then some (Char.ofNat 8)
      else if c == 't' then some '\t'
      else if c == 'n' then some '\n'
      else if c == 'f' then some (Char.ofNat 12)
      else if c == 'r' then some '\r'
      else if c == '"' then some '"'
      else if c == '\\' then some '\\'
      else none)
    (basicBody rest).map fun (xs, r) => (e :: xs, r)
  | c :: rest =>
    if c.toNat < 0x20 && c != '\t' then none
    else (basicBody rest).map fun (xs, r) => (c :: xs, r)

/-- The body of a literal string after its opening quote. -/
def literalBody : List Char → Option (List Char × List Char)
  | [] => none
  | '\'' :: rest => some ([], rest)
  | c :: rest =>
    if c.toNat < 0x20 && c != '\t' then none
    else (literalBody rest).map fun (xs, r) => (c :: xs, r)

/-- A key segment, bare or quoted. -/
def keySeg (cs : List Char) : Option (String × List Char) :=
  match cs with
  | '"' :: r => (basicBody r).map fun (xs, rest) => (String.ofList xs, rest)
  | '\'' :: r => (literalBody r).map fun (xs, rest) => (String.ofList xs, rest)
  | _ =>
    let (b, rest) := cs.span isBareC
    if b.isEmpty then none else some (String.ofList b, rest)

/-- A dotted key, with the whitespace after it skipped. Fuel is one unit per segment. -/
def keyPathGo : Nat → List Char → Option (List String × List Char)
  | 0, _ => none
  | n + 1, cs => do
    let (s, rest) ← keySeg cs
    let rest1 := skipWs rest
    match rest1 with
    | '.' :: r => do
      let (more, rest2) ← keyPathGo n (skipWs r)
      pure (s :: more, rest2)
    | _ => pure ([s], rest1)

/-- Canonical decimal text of a TOML integer, or none when the lexeme is not one the subset allows. -/
def intText (tok : String) : Option String :=
  let cs := tok.toList
  let (neg, digits) := match cs with
    | '-' :: r => (true, r)
    | '+' :: r => (false, r)
    | r => (false, r)
  if digits.isEmpty || !digits.all (fun c => '0' ≤ c && c ≤ '9') then none
  else if digits.length > 1 && digits.head? == some '0' then none
  else
    let body := String.ofList digits
    if neg && body != "0" then some ("-" ++ body) else some body

mutual
  /-- A value starting at the first character (no leading whitespace). Fuel is one unit per nesting level. -/
  def parseVal : Nat → List Char → Option (Value × List Char)
    | 0, _ => none
    | n + 1, cs =>
      match cs with
      | '"' :: rest => (basicBody rest).map fun (xs, r) => (Value.str (String.ofList xs), r)
      | '\'' :: rest => (literalBody rest).map fun (xs, r) => (Value.str (String.ofList xs), r)
      | '[' :: rest => parseArrayItems n (skipWs rest) []
      | '{' :: rest => parseInlineStart n (skipWs rest)
      | _ =>
        let (tok, after) := cs.span fun c => c.isAlphanum || c == '_' || c == '-' || c == '+'
        let t := String.ofList tok
        if t == "true" then some (Value.bool true, after)
        else if t == "false" then some (Value.bool false, after)
        else (intText t).map fun s => (Value.num s, after)

  /-- Array items after the opening bracket (whitespace skipped). `acc` is in reverse order. -/
  def parseArrayItems : Nat → List Char → List Value → Option (Value × List Char)
    | 0, _, _ => none
    | n + 1, cs, acc =>
      match cs with
      | ']' :: rest => some (Value.arr acc.reverse, rest)
      | _ =>
        match parseVal n cs with
        | none => none
        | some (v, rest) =>
          let r := skipWs rest
          match r with
          | ',' :: r2 => parseArrayItems n (skipWs r2) (v :: acc)
          | ']' :: r2 => some (Value.arr (v :: acc).reverse, r2)
          | _ => none

  /-- An inline table after its opening brace (whitespace skipped). -/
  def parseInlineStart : Nat → List Char → Option (Value × List Char)
    | 0, _ => none
    | n + 1, cs =>
      match cs with
      | '}' :: rest => some (Value.obj [], rest)
      | _ => parseInlinePair n cs []

  /-- One `key = value` of an inline table, then the separator or the closing brace. -/
  def parseInlinePair : Nat → List Char → List (Key × Value) → Option (Value × List Char)
    | 0, _, _ => none
    | n + 1, cs, acc =>
      let (k, rest) := cs.span isBareC
      if k.isEmpty then none
      else
        match skipWs rest with
        | '=' :: r =>
          match parseVal n (skipWs r) with
          | none => none
          | some (v, after) =>
            let key := String.ofList k
            if acc.any (fun p => p.1 == Key.str key) then none
            else
              match skipWs after with
              | '}' :: r2 => some (Value.obj ((Key.str key, v) :: acc).reverse, r2)
              | ',' :: r2 => parseInlinePair n (skipWs r2) ((Key.str key, v) :: acc)
              | _ => none
        | _ => none
end

/-- The value of a whole line's right-hand side: it must end the line, apart from a trailing comment. -/
def tailOk (cs : List Char) : Bool :=
  let r := skipWs cs
  r.isEmpty || r.head? == some '#'

/-- One line of a document. -/
inductive Item where
  | blank
  | header (path : List String) (array : Bool)
  | pair (path : List String) (v : Value)

/-- Parses one line (its content, without the line feed or a trailing carriage return). -/
def parseLine (content : String) : Option Item :=
  let cs := skipWs content.toList
  match cs with
  | [] => some Item.blank
  | '#' :: _ => some Item.blank
  | '[' :: '[' :: rest => do
    let (path, r) ← keyPathGo (rest.length + 1) (skipWs rest)
    match r with
    | ']' :: ']' :: tl => if tailOk tl then some (Item.header path true) else none
    | _ => none
  | '[' :: rest => do
    let (path, r) ← keyPathGo (rest.length + 1) (skipWs rest)
    match r with
    | ']' :: tl => if tailOk tl then some (Item.header path false) else none
    | _ => none
  | _ => do
    let (path, r) ← keyPathGo (cs.length + 1) cs
    match r with
    | '=' :: r2 => do
      let (v, after) ← parseVal (r2.length + 1) (skipWs r2)
      if tailOk after then some (Item.pair path v) else none
    | _ => none

/-- Replaces the value under `k` in an object's pairs, or appends it when absent (the first position is kept). -/
def setPair (ps : List (Key × Value)) (k : String) (v : Value) : List (Key × Value) :=
  if ps.any (fun p => p.1 == Key.str k) then ps.map fun p => if p.1 == Key.str k then (Key.str k, v) else p
  else ps ++ [(Key.str k, v)]

def findVal (ps : List (Key × Value)) (k : String) : Option Value :=
  (ps.find? fun p => p.1 == Key.str k).map (·.2)

/-- Applies `g` to the value at a path, creating the intermediate tables. An array on the way is entered at its last
element (the rule for `[[...]]` tables). `g` receives the old value, or none when there is none. -/
def alterObj : List String → (Option Value → Option Value) → List (Key × Value) → Option (List (Key × Value))
  | [], _, _ => none
  | [k], g, ps => do
    let nv ← g (findVal ps k)
    pure (setPair ps k nv)
  | k :: ks, g, ps =>
    match findVal ps k with
    | none => do
      let sub ← alterObj ks g []
      pure (ps ++ [(Key.str k, Value.obj sub)])
    | some (Value.obj sub) => do
      let sub' ← alterObj ks g sub
      pure (setPair ps k (Value.obj sub'))
    | some (Value.arr items) => do
      let items' ← match items.getLast? with
        | some (Value.obj lastPs) => do
          let lastPs' ← alterObj ks g lastPs
          pure (items.dropLast ++ [Value.obj lastPs'])
        | _ => none
      pure (setPair ps k (Value.arr items'))
    | some _ => none

def tableG : Option Value → Option Value
  | none => some (Value.obj [])
  | some (Value.obj ps) => some (Value.obj ps)
  | some _ => none

def arrayG : Option Value → Option Value
  | none => some (Value.arr [Value.obj []])
  | some (Value.arr items) => some (Value.arr (items ++ [Value.obj []]))
  | some _ => none

/-- Applies the items in order to the root table. `cur` is the current table's path; `defs` the table headers seen. -/
def applyItems : List Item → List (Key × Value) → List String → List (List String) → Option (List (Key × Value))
  | [], ps, _, _ => some ps
  | it :: rest, ps, cur, defs =>
    match it with
    | Item.blank => applyItems rest ps cur defs
    | Item.header path array =>
      if !array && defs.contains path then none
      else
        let g := if array then arrayG else tableG
        match alterObj path g ps with
        | none => none
        | some ps' => applyItems rest ps' path (path :: defs)
    | Item.pair path v =>
      match alterObj (cur ++ path) (fun old => match old with
        | none => some v
        | some _ => none) ps with
      | none => none
      | some ps' => applyItems rest ps' cur defs

/-- The lines of a document: each line's raw text (with any carriage return) and its parsed item. -/
def lineItems (text : String) : Option (List (String × Item)) :=
  (text.splitOn "\n").mapM fun raw =>
    let content := if raw.endsWith "\r" then String.ofList raw.toList.dropLast else raw
    (parseLine content).map fun it => (raw, it)

/-- Decodes a TOML document to its value, or refuses it. -/
def decode (text : String) : Except String Value :=
  match lineItems text with
  | none => .error "a line outside the supported TOML subset"
  | some items =>
    if String.intercalate "\n" (items.map (·.1)) != text then .error "print-back differs from the input"
    else
      match applyItems (items.map (·.2)) [] [] [] with
      | some ps => .ok (Value.obj ps)
      | none => .error "a duplicate key or table, or a value conflicting with a table"

/-- Project multiline array trivia onto a separator for the line decoder.
Strings and comments are scanned independently of the source model. Newlines
cannot split keys, headers, inline tables or single-line strings. -/
def decodeDocument (text : String) : Except String Value := do
  let mut normalized := ""
  let mut depth := 0
  let mut inlineDepth := 0
  let mut rhs := false
  let mut quote := none
  let mut escaping := false
  let mut comment := false
  for c in (text.replace "\r\n" "\n") do
    if c == '\r' then throw "unexpected carriage return in TOML"
    if c == '\n' then
      if quote.isSome || inlineDepth > 0 then throw "multiline TOML string or inline table"
      comment := false
      if depth == 0 then rhs := false
      normalized := normalized.push (if depth == 0 then '\n' else ' ')
    else if !comment then
      if let some q := quote then
        if escaping then escaping := false
        else if q == '"' && c == '\\' then escaping := true
        else if q == c then quote := none
      else if c == '#' then comment := true
      else if c == '"' || c == '\'' then quote := some c
      else if c == '=' then rhs := true
      else if rhs && c == '[' then depth := depth + 1
      else if rhs && c == ']' then depth := depth - 1
      else if rhs && c == '{' then inlineDepth := inlineDepth + 1
      else if rhs && c == '}' then inlineDepth := inlineDepth - 1
      if !comment then normalized := normalized.push c
  decode normalized

end DataFormats.Toml
