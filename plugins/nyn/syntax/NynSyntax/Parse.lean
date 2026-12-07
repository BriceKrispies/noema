import NynSyntax.Tree
/-!
# Cutting a nyn file into items (WG-6469)

`parse b` cuts a file's bytes into top-level items, losslessly: the file is the concatenation, in order, of
`gap`, then for every item `attached ++ core ++ trailing`, and the final `tail`.

* `core` runs from the item's first token (an attribute, a modifier or the declaration) to its end: a top-level
  `;`, or the closing bracket of a body `{ ... }` (not an initialiser `T.{ ... }`, whose brace follows a `.`),
  taking a following `;` and continuing over `else` or an operator that continues the expression (the rule of
  nyn's statement splitter, `modules/nyn-parsing/src/scan.rs`).
* `trailing` is what follows on the item's last line (a comment and the newline).
* the trivia before an item is split at the last blank line: up to it is the `gap` (the file's layout), after
  it the `attached` comments that document the item.  A file without items is all `tail`.

Every item is classified (`kind`, `name`) from its tokens: `module`, `import`, `fn`, `struct`, `enum`, `variant`,
`union`, `interface`, `const`, `typed`, `inferred`, `impl`, `foreign`, `directive`, `tuple` or `other`.
Nothing is refused: text that is not a well-formed item is an `other` item.
-/
namespace NynSyntax

structure ItemSlice where
  kind : String
  name : String
  gap : ByteArray
  attached : ByteArray
  core : ByteArray
  trailing : ByteArray
  deriving Inhabited

structure Parsed where
  /-- The module the file declares (`module a.b;`), `""` when it has no `module` item. -/
  module : String
  items : Array ItemSlice
  tail : ByteArray

/-! ## Token helpers -/

def Tok.str (t : Tok) : String := (String.fromUTF8? t.text).getD ""
def Tok.isP (t : Tok) (s : String) : Bool := t.kind == kPunct && t.str == s
def Tok.isK (t : Tok) (s : String) : Bool := t.kind == kKeyword && t.str == s

/-- For every token index: the index of its closing bracket when it opens a group that closes. -/
def closers (toks : Array Tok) : Array (Option Nat) := Id.run do
  let mut res : Array (Option Nat) := Array.replicate toks.size none
  let mut stack : List (Nat × Nat) := []
  for i in [0:toks.size] do
    let t := (toks[i]?.getD default)
    match isOpen t with
    | some k => stack := (k, i) :: stack
    | none =>
      match isClose t, stack with
      | some k, (fk, oi) :: rest =>
        if k == fk then
          res := res.setIfInBounds oi (some i)
          stack := rest
      | _, _ => pure ()
  return res

/-- The next significant (non-trivia) token index at or after `i`. -/
def nextSigF (toks : Array Tok) : Nat → Nat → Nat
  | 0, i => i
  | f + 1, i => if i < toks.size && isTrivia (toks[i]?.getD default).kind then nextSigF toks f (i + 1) else i

def nextSig (toks : Array Tok) (i : Nat) : Nat := nextSigF toks (toks.size + 1) i

/-- The previous significant token index before `i`, `none` when there is none. -/
def prevSigF (toks : Array Tok) : Nat → Nat → Option Nat
  | 0, _ => none
  | f + 1, i =>
    if i == 0 then none
    else if isTrivia (toks[i - 1]?.getD default).kind then prevSigF toks f (i - 1) else some (i - 1)

def prevSig (toks : Array Tok) (i : Nat) : Option Nat := prevSigF toks (toks.size + 1) i

/-- Operators after which a body brace is an operand, and operators that continue an expression after it. -/
def continuing : List String :=
  [".", "(", "[", "+", "-", "*", "/", "%", "&", "|", "^", "<<", ">>", "==", "!=", "<", ">", "<=", ">=", "&&", "||",
   "..", "..<", "..="]
def introducing : List String :=
  [":", "::", ":=", "=", "+", "-", "*", "/", "%", "&", "|", "^", "<<", ">>", "==", "!=", "<", ">", "<=", ">=", "&&",
   "||", "..", "..<", "..=", "~", "!", ","]

/-- The last token index of the item that starts at the significant token `s`. -/
def itemEnd (toks : Array Tok) (cl : Array (Option Nat)) (s : Nat) : Nat := Id.run do
  let n := toks.size
  let mut j := s
  let mut res := n - 1
  let mut done := false
  for _ in [0:n + 1] do
    if !done then
      if j ≥ n then
        res := n - 1
        done := true
      else
        let t := (toks[j]?.getD default)
        if isTrivia t.kind then j := j + 1
        else if t.isP ";" then
          res := j
          done := true
        else if (isOpen t).isSome then
          let c := ((cl[j]?.getD default)).getD (n - 1)
          let afterDot := match prevSig toks j with
            | some p => (toks[p]?.getD default).isP "."
            | none => false
          if t.isP "{" && !afterDot then
            let nx := nextSig toks (c + 1)
            if nx < n && (toks[nx]?.getD default).isP ";" then
              res := nx
              done := true
            else if nx < n && (toks[nx]?.getD default).isK "else" then j := nx
            else
              -- an operand block that an operator continues
              let before := match prevSig toks j with
                | some p => if (toks[p]?.getD default).isK "unsafe" then prevSig toks p else some p
                | none => none
              let introduced := match before with
                | some p => (toks[p]?.getD default).kind == kPunct && introducing.contains (toks[p]?.getD default).str
                | none => false
              if introduced && nx < n && (toks[nx]?.getD default).kind == kPunct && continuing.contains (toks[nx]?.getD default).str then j := nx
              else
                res := c
                done := true
          else j := c + 1
        else j := j + 1
  return res

/-! ## Classification -/

/-- The text of the tokens in `[a, b)` that are not trivia, joined by `sep`. -/
def sigText (toks : Array Tok) (a b : Nat) (sep : String) : String :=
  let parts := (List.range (b - a)).filterMap fun k =>
    let t := (toks[a + k]?.getD default)
    if isTrivia t.kind then none else some t.str
  sep.intercalate parts

/-- The depth-0 token index after the attributes `@name(args)` and modifiers `pub`, `mut` that start at `s`. -/
def headIndex (toks : Array Tok) (cl : Array (Option Nat)) (e s : Nat) : Nat := Id.run do
  let mut i := nextSig toks s
  for _ in [0:e + 2] do
    if i ≤ e then
      let t := (toks[i]?.getD default)
      if t.isP "@" then
        -- `@` name (`.` name)* [group]
        let mut k := nextSig toks (i + 1)
        let mut after := nextSig toks (k + 1)
        for _ in [0:8] do
          if after ≤ e && (toks[after]?.getD default).isP "." then
            k := nextSig toks (after + 1)
            after := nextSig toks (k + 1)
        if after ≤ e && (toks[after]?.getD default).isP "(" then i := nextSig toks (((cl[after]?.getD default)).getD e + 1) else i := after
      else if t.isK "pub" || t.isK "mut" then i := nextSig toks (i + 1)
  return i

def declKind (toks : Array Tok) (e m : Nat) : String :=
  -- `m` is the marker token index
  let mk := (toks[m]?.getD default).str
  if mk == "::" then
    let v := nextSig toks (m + 1)
    if v ≤ e then
      let w := (toks[v]?.getD default)
      let w := if w.isK "distinct" || w.isK "dyn" then ((toks[nextSig toks (v + 1)]?.getD default)) else w
      if w.kind == kKeyword && ["fn", "struct", "enum", "variant", "union", "interface"].contains w.str then w.str
      else "const"
    else "const"
  else if mk == ":" then "typed" else "inferred"

/-- Kind and name of the item `[s, e]`. -/
def classify (toks : Array Tok) (cl : Array (Option Nat)) (s e : Nat) : String × String :=
  let h := headIndex toks cl e s
  if h > e then ("other", "")
  else
    let t := (toks[h]?.getD default)
    let nx := nextSig toks (h + 1)
    let fin := if (toks[e]?.getD default).isP ";" then e else e + 1
    if t.isK "module" then ("module", sigText toks (h + 1) fin "")
    else if t.isK "import" then
      -- the path before `.{` (or the whole path)
      let stop := (List.range (e - h)).find? fun k =>
        let i := h + 1 + k
        i ≤ e && (toks[i]?.getD default).isP "{"
      let b := match stop with | some k => h + 1 + k | none => fin
      let p := sigText toks (h + 1) b ""
      ("import", if p.endsWith "." then (p.dropEnd 1).toString else p)
    else if t.isK "impl" || t.isK "foreign" then
      let stop := (List.range (e - h)).find? fun k => let i := h + 1 + k; i ≤ e && (toks[i]?.getD default).isP "{"
      let b := match stop with | some k => h + 1 + k | none => e + 1
      (t.str, sigText toks h b " ")
    else if t.isP "#" then
      ("directive", "#" ++ (if nx ≤ e then (toks[nx]?.getD default).str else ""))
    else if t.isP "(" then
      ("tuple", sigText toks h (((cl[h]?.getD default)).getD e + 1) "")
    else if t.kind == kIdent && nx ≤ e && (toks[nx]?.getD default).kind == kPunct && [":", "::", ":="].contains (toks[nx]?.getD default).str then
      (declKind toks e nx, t.str)
    else
      -- a statement such as `program.add_source_directory("src");`: its head path and first string argument
      let stop := (List.range (e + 1 - h)).find? fun k => let i := h + k; (isOpen (toks[i]?.getD default)).isSome || (toks[i]?.getD default).isP ";"
      let b := match stop with | some k => h + k | none => e + 1
      let head := sigText toks h b ""
      let arg := if b ≤ e && (toks[b]?.getD default).isP "(" then
          let a := nextSig toks (b + 1)
          if a ≤ e && (toks[a]?.getD default).kind == kString then "(" ++ (toks[a]?.getD default).str ++ ")" else ""
        else ""
      ("statement", head ++ arg)

/-! ## Cutting -/

/-- The end of the trailing trivia of an item that ends at token `e` (a byte offset). -/
def trailingEnd (toks : Array Tok) (starts : Array Nat) (e : Nat) : Nat := Id.run do
  let n := toks.size
  let mut res := (starts[e]?.getD default) + (toks[e]?.getD default).text.size
  let mut i := e + 1
  let mut stop := false
  for _ in [0:n + 1] do
    if !stop && i < n then
      let t := (toks[i]?.getD default)
      if t.kind == kWs then
        match (List.range t.text.size).find? (fun q => (t.text[q]?.getD default) == 10) with
        | some q =>
          res := (starts[i]?.getD default) + q + 1
          stop := true
        | none =>
          res := (starts[i]?.getD default) + t.text.size
          i := i + 1
      else if isTrivia t.kind then
        res := (starts[i]?.getD default) + t.text.size
        i := i + 1
      else stop := true
  return res

/-- Split trivia bytes at the end of their last blank line: `(gap, attached)`.  `atLineStart`: the bytes start at
the start of a line. -/
def splitGap (region : ByteArray) (atLineStart : Bool) : ByteArray × ByteArray := Id.run do
  let toks := lex region
  let mut off := 0
  let mut blank := atLineStart
  let mut split := 0
  for t in toks do
    if t.kind == kWs then
      for q in [0:t.text.size] do
        if (t.text[q]?.getD default) == 10 then
          if blank then split := off + q + 1
          blank := true
    else blank := false
    off := off + t.text.size
  return (region.extract 0 split, region.extract split region.size)

def parse (b : ByteArray) : Parsed := Id.run do
  let toks := lex b
  let n := toks.size
  let cl := closers toks
  let mut starts : Array Nat := Array.mkEmpty n
  let mut off := 0
  for t in toks do
    starts := starts.push off
    off := off + t.text.size
  let mut items : Array ItemSlice := #[]
  let mut module := ""
  let mut prevEnd := 0   -- byte offset where the next item's leading trivia starts
  let mut next := 0      -- token index to search from
  for _ in [0:n + 1] do
    let s := nextSig toks next
    if s < n then
      let e := itemEnd toks cl s
      let e := if e < s then s else e
      let coreStart := (starts[s]?.getD default)
      let coreEnd := (starts[e]?.getD default) + (toks[e]?.getD default).text.size
      let tEnd := trailingEnd toks starts e
      let region := b.extract prevEnd coreStart
      let (gap, attached) := splitGap region (prevEnd == 0 || (b[prevEnd - 1]?.getD default) == 10)
      let (kind, name) := classify toks cl s e
      if kind == "module" && module == "" then module := name
      items := items.push
        { kind, name, gap, attached, core := b.extract coreStart coreEnd, trailing := b.extract coreEnd tEnd }
      prevEnd := tEnd
      next := e + 1
  return { module, items, tail := b.extract prevEnd b.size }

/-- The file's bytes: the parts in order. -/
def Parsed.print (p : Parsed) : ByteArray :=
  (p.items.foldl (fun o it => o ++ it.gap ++ it.attached ++ it.core ++ it.trailing) ByteArray.empty) ++ p.tail

end NynSyntax
