/-!
# The Noema language, Tier 0: terms (WG-6693)

The canonical text of the Noema language is a sequence of Prolog-derivative clauses.  This module is the
context-free layer under it: the term type, its reader (with line and column on every refusal) and its printer.
It knows nothing of the kernel; `Noema.Lang.Class` maps Lean values to and from terms, and
`Noema.Lang.Store` writes a snapshot as clauses (`docs/design/noema-lang-tier0.md`).

Grammar (a subset of the productions of `docs/proposals/noema-lang-b.md` section 3.1, no operators, no
variables):

```
clause  ::= term end                 end   ::= '.' followed by white space or the end of the input
term    ::= atom | atom '(' term { ',' term } ')' | number | string | '[' [ term { ',' term } ] ']'
atom    ::= [a-z][A-Za-z0-9_]*('.'[A-Za-z0-9_]+)*   |   '\'' quoted '\''
number  ::= '-'? [0-9]+
string  ::= '"' quoted '"'          escapes: \" \\ \n \r \t \xHH ; every other character is itself (UTF-8)
```

A compound's `(` follows its functor with no white space.  Comments are not part of the language (VISION:
the store is the source; a dropped comment would be lost information, so the reader refuses it, as
`noema lang fmt` does in the proposals): a `%` outside a string or quoted atom is a refusal.  Variables
(capitalised words) are not part of Tier 0.

The reader is total (every input is a term list or a positioned `Err`), recursion is on a fuel that bounds
the nesting by the size of the input, and nothing here is `partial`.
-/
namespace Noema.Lang

/-- A source position: line and column, both counted from 1 (columns in characters).  `0:0` is a term that
was built by the printer side and never read from text. -/
structure Pos where
  line : Nat := 0
  col : Nat := 0
  deriving Repr, Inhabited, DecidableEq

/-- A refusal: where, and why.  Nothing is committed on any `Err`. -/
structure Err where
  pos : Pos
  msg : String
  deriving Repr, Inhabited

def Err.render (e : Err) : String := s!"{e.pos.line}:{e.pos.col}: {e.msg}"

/-- A term of the language. `atom` is a nullary constructor or an identifier; `app` a constructor with
fields; `list` a list-valued field. -/
inductive Term where
  | atom (p : Pos) (s : String)
  | num (p : Pos) (v : Int)
  | str (p : Pos) (s : String)
  | app (p : Pos) (f : String) (args : List Term)
  | list (p : Pos) (items : List Term)
  deriving Inhabited

def Term.pos : Term → Pos
  | .atom p _ | .num p _ | .str p _ | .app p _ _ | .list p _ => p

def Term.fail {α : Type} (t : Term) (msg : String) : Except Err α := .error ⟨t.pos, msg⟩

/-- A description of the head of a term, for refusals. -/
def Term.describe : Term → String
  | .atom _ s => s!"the atom '{s}'"
  | .num _ v => s!"the number {v}"
  | .str _ _ => "a string"
  | .app _ f args => s!"the compound {f}/{args.length}"
  | .list _ _ => "a list"

mutual
/-- The number of nodes; an upper bound of the nesting depth, used as the fuel of every decoder. -/
def Term.size : Term → Nat
  | .atom .. | .num .. | .str .. => 1
  | .app _ _ args => Term.sizeList args + 1
  | .list _ items => Term.sizeList items + 1
def Term.sizeList : List Term → Nat
  | [] => 0
  | t :: ts => Term.size t + Term.sizeList ts
end

/-! ## Printer -/

def hexDigit (n : Nat) : Char :=
  if n < 10 then Char.ofNat (48 + n) else Char.ofNat (87 + n)

def hexByte (out : String) (b : Nat) : String := (out.push (hexDigit (b / 16 % 16))).push (hexDigit (b % 16))

/-- A character is written as itself unless it is the delimiter, the escape character or a control
character. -/
def escapeInto (q : Char) (s : String) (out : String) : String :=
  s.foldl (init := out) fun acc c =>
    if c == q then (acc.push '\\').push c
    else if c == '\\' then acc ++ "\\\\"
    else if c == '\n' then acc ++ "\\n"
    else if c == '\r' then acc ++ "\\r"
    else if c == '\t' then acc ++ "\\t"
    else if c.toNat < 32 || c.toNat == 127 then hexByte (acc ++ "\\x") c.toNat
    else acc.push c

def isLower (c : Char) : Bool := 'a' ≤ c && c ≤ 'z'
def isAlnumU (c : Char) : Bool := ('a' ≤ c && c ≤ 'z') || ('A' ≤ c && c ≤ 'Z') || ('0' ≤ c && c ≤ '9') || c == '_'

/-- Whether an atom is written without quotes: `[a-z][A-Za-z0-9_]*('.'[A-Za-z0-9_]+)*`. -/
def bareAtom (s : String) : Bool := Id.run do
  let cs := s.toList
  match cs with
  | [] => return false
  | c :: _ =>
    if !isLower c then return false
    let mut prevDot := false
    let mut first := true
    for d in cs do
      if first then first := false; continue
      if d == '.' then
        if prevDot then return false
        prevDot := true
      else if isAlnumU d then prevDot := false
      else return false
    return !prevDot

def atomInto (s : String) (out : String) : String :=
  if bareAtom s then out ++ s else (escapeInto '\'' s (out.push '\'')).push '\''

mutual
/-- Append the canonical text of a term. -/
def Term.into : Term → String → String
  | .atom _ s, out => atomInto s out
  | .num _ v, out => out ++ toString v
  | .str _ s, out => (escapeInto '"' s (out.push '"')).push '"'
  | .app _ f args, out => (Term.intoArgs args true ((atomInto f out).push '(')).push ')'
  | .list _ items, out => (Term.intoArgs items true (out.push '[')).push ']'
def Term.intoArgs : List Term → Bool → String → String
  | [], _, out => out
  | t :: ts, first, out => Term.intoArgs ts false (Term.into t (if first then out else out ++ ", "))
end

def Term.render (t : Term) : String := Term.into t ""

/-- A clause: the term and the end mark, one line. -/
def Term.clauseInto (t : Term) (out : String) : String := (Term.into t out ++ ".\n")

/-! ## Reader -/

/-- A cursor: the byte index and the line and column it stands at. -/
structure Cur where
  i : Nat := 0
  line : Nat := 1
  col : Nat := 1

def Cur.pos (c : Cur) : Pos := ⟨c.line, c.col⟩

/-- Step over the byte `b` at the cursor (a UTF-8 continuation byte does not advance the column). -/
def Cur.step (c : Cur) (b : UInt8) : Cur :=
  if b == 10 then { i := c.i + 1, line := c.line + 1, col := 1 }
  else if b &&& 0xC0 == 0x80 then { c with i := c.i + 1 }
  else { c with i := c.i + 1, col := c.col + 1 }

def errAt {α : Type} (c : Cur) (msg : String) : Except Err α := .error ⟨c.pos, msg⟩

def isWs (b : UInt8) : Bool := b == 32 || b == 10 || b == 13 || b == 9
def isDigitB (b : UInt8) : Bool := 48 ≤ b && b ≤ 57
def isLowerB (b : UInt8) : Bool := 97 ≤ b && b ≤ 122
def isAlnumB (b : UInt8) : Bool := isLowerB b || (65 ≤ b && b ≤ 90) || isDigitB b || b == 95

/-- Skip white space; a comment is refused. -/
def skipWs (bs : ByteArray) (c : Cur) : Except Err Cur := do
  let mut c := c
  for _ in [0:bs.size + 1] do
    match bs[c.i]? with
    | some b =>
      if isWs b then c := c.step b
      else if b == 37 then
        throw ⟨c.pos, "comments are not part of the language (a '%' outside a string); the store is the source, record documentation as a note"⟩
      else break
    | none => break
  return c

def hexVal? (b : UInt8) : Option Nat :=
  if 48 ≤ b && b ≤ 57 then some (b.toNat - 48)
  else if 97 ≤ b && b ≤ 102 then some (b.toNat - 87)
  else if 65 ≤ b && b ≤ 70 then some (b.toNat - 55)
  else none

/-- A quoted token body starting after the opening quote `q`; returns the text and the cursor after the closing
quote. -/
def lexQuoted (bs : ByteArray) (c0 : Cur) (q : UInt8) (what : String) : Except Err (String × Cur) := do
  let start := c0
  let mut c := c0
  let mut buf : ByteArray := ByteArray.empty
  for _ in [0:bs.size + 1] do
    match bs[c.i]? with
    | none => throw ⟨start.pos, s!"unterminated {what} (no closing quote before the end of the input)"⟩
    | some b =>
      if b == q then
        match String.fromUTF8? buf with
        | some s => return (s, c.step b)
        | none => throw ⟨start.pos, s!"the {what} is not valid UTF-8"⟩
      else if b == 92 then
        let c1 := c.step b
        match bs[c1.i]? with
        | none => throw ⟨c.pos, s!"unterminated escape in a {what}"⟩
        | some e =>
          if e == 110 then buf := buf.push 10; c := c1.step e
          else if e == 114 then buf := buf.push 13; c := c1.step e
          else if e == 116 then buf := buf.push 9; c := c1.step e
          else if e == 92 || e == 34 || e == 39 then buf := buf.push e; c := c1.step e
          else if e == 120 then
            let c2 := c1.step e
            match bs[c2.i]?.bind hexVal?, bs[c2.i + 1]?.bind hexVal? with
            | some h, some l =>
              if h * 16 + l ≥ 128 then throw ⟨c.pos, "\\xHH escapes are for control characters (below 128)"⟩
              buf := buf.push (h * 16 + l).toUInt8
              c := (c2.step (bs[c2.i]?.getD 0)).step (bs[c2.i + 1]?.getD 0)
            | _, _ => throw ⟨c.pos, "\\x needs two hexadecimal digits"⟩
          else throw ⟨c.pos, s!"unknown escape '\\{Char.ofNat e.toNat}' in a {what}"⟩
      else if b == 10 || b == 13 || b == 9 then
        throw ⟨c.pos, s!"a raw line break or tab inside a {what} (write \\n, \\r or \\t)"⟩
      else if b < 32 || b == 127 then
        throw ⟨c.pos, s!"a raw control character inside a {what} (write \\xHH)"⟩
      else
        buf := buf.push b
        c := c.step b
  throw ⟨start.pos, s!"unterminated {what}"⟩

/-- A bare atom `[a-z][A-Za-z0-9_]*('.'[A-Za-z0-9_]+)*` starting at the cursor. -/
def lexBare (bs : ByteArray) (c0 : Cur) : String × Cur := Id.run do
  let mut c := c0
  let mut buf : ByteArray := ByteArray.empty
  for _ in [0:bs.size + 1] do
    match bs[c.i]? with
    | some b =>
      if isAlnumB b then buf := buf.push b; c := c.step b
      else if b == 46 then
        match bs[c.i + 1]? with
        | some n => if isAlnumB n then buf := buf.push b; c := c.step b else break
        | none => break
      else break
    | none => break
  return ((String.fromUTF8? buf).getD "", c)

/-- A number `-?[0-9]+` starting at the cursor. -/
def lexNum (bs : ByteArray) (c0 : Cur) : Except Err (Int × Cur) := do
  let mut c := c0
  let mut neg := false
  if bs[c.i]? == some 45 then neg := true; c := c.step 45
  let mut v : Nat := 0
  let mut n := 0
  for _ in [0:bs.size + 1] do
    match bs[c.i]? with
    | some b => if isDigitB b then v := v * 10 + (b.toNat - 48); n := n + 1; c := c.step b else break
    | none => break
  if n == 0 then throw ⟨c0.pos, "expected digits after '-'"⟩
  match bs[c.i]? with
  | some b =>
    if isAlnumB b || b == 46 && (bs[c.i + 1]?.map isDigitB).getD false then
      throw ⟨c.pos, "a number is a decimal integer (no suffix, no fraction)"⟩
  | none => pure ()
  return (if neg then -(v : Int) else (v : Int), c)

/-- One term.  `fuel` bounds the nesting. -/
def parseTerm (bs : ByteArray) : Nat → Cur → Except Err (Term × Cur)
  | 0, c => errAt c "terms nested too deeply"
  | fuel + 1, c0 => do
    let c ← skipWs bs c0
    let p := c.pos
    let some b := bs[c.i]? | errAt c "unexpected end of input, expected a term"
    let compound (name : String) (c : Cur) : Except Err (Term × Cur) := do
      if bs[c.i]? == some 40 then
        let mut cur := c.step 40
        let mut args : Array Term := #[]
        let mut closed := false
        for _ in [0:bs.size + 1] do
          let (t, c1) ← parseTerm bs fuel cur
          args := args.push t
          let c2 ← skipWs bs c1
          match bs[c2.i]? with
          | some 44 => cur := c2.step 44
          | some 41 => cur := c2.step 41; closed := true; break
          | some _ => throw ⟨c2.pos, "expected ',' or ')' in the arguments of a compound"⟩
          | none => throw ⟨c2.pos, "unexpected end of input in the arguments of a compound"⟩
        unless closed do throw ⟨p, "unterminated compound"⟩
        return (.app p name args.toList, cur)
      else return (.atom p name, c)
    if b == 34 then
      let (s, c1) ← lexQuoted bs (c.step b) 34 "string"
      return (.str p s, c1)
    else if b == 39 then
      let (s, c1) ← lexQuoted bs (c.step b) 39 "quoted atom"
      compound s c1
    else if b == 91 then
      let mut cur := c.step b
      let c1 ← skipWs bs cur
      if bs[c1.i]? == some 93 then return (.list p [], c1.step 93)
      let mut items : Array Term := #[]
      let mut closed := false
      for _ in [0:bs.size + 1] do
        let (t, c2) ← parseTerm bs fuel cur
        items := items.push t
        let c3 ← skipWs bs c2
        match bs[c3.i]? with
        | some 44 => cur := c3.step 44
        | some 93 => cur := c3.step 93; closed := true; break
        | some _ => throw ⟨c3.pos, "expected ',' or ']' in a list"⟩
        | none => throw ⟨c3.pos, "unexpected end of input in a list"⟩
      unless closed do throw ⟨p, "unterminated list"⟩
      return (.list p items.toList, cur)
    else if isDigitB b || b == 45 then
      let (v, c1) ← lexNum bs c
      return (.num p v, c1)
    else if isLowerB b then
      let (s, c1) := lexBare bs c
      compound s c1
    else if (65 ≤ b && b ≤ 90) || b == 95 then
      errAt c "variables are not part of Tier 0 terms"
    else if b == 41 || b == 44 || b == 93 then
      errAt c s!"unexpected '{Char.ofNat b.toNat}', expected a term"
    else if b == 46 then errAt c "unexpected '.', expected a term"
    else errAt c s!"unexpected character '{Char.ofNat b.toNat}'"

/-- The clauses of a text: each is a term and the end mark (`.` followed by white space or the end of the
input). -/
def parseClauses (text : String) : Except Err (Array Term) := do
  let bs := text.toUTF8
  let mut c : Cur := {}
  let mut out : Array Term := #[]
  for _ in [0:bs.size + 1] do
    let c0 ← skipWs bs c
    if c0.i ≥ bs.size then return out
    let (t, c1) ← parseTerm bs (bs.size + 1) c0
    let c2 ← skipWs bs c1
    match bs[c2.i]? with
    | some 46 =>
      let nxt := bs[c2.i + 1]?
      if nxt.isNone || (nxt.map isWs).getD false then
        out := out.push t
        c := c2.step 46
      else throw ⟨c2.pos, "a clause ends with '.' followed by white space"⟩
    | some _ => throw ⟨c2.pos, "expected '.' to end the clause"⟩
    | none => throw ⟨c2.pos, "the last clause has no end mark '.'"⟩
  return out

end Noema.Lang
