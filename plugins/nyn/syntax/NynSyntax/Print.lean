import NynSyntax.Lex
/-!
# The canonical printer for nyn (WG-6480)

`canon b` prints the tokens of a nyn file in one fixed style and nothing else: comments and layout are dropped
(owner decision of 2026-12-07, `docs/VISION.md`, "Seeds"), every other token is kept with its exact bytes.  The
style is a function of the token sequence alone, so it is deterministic and idempotent whenever printing keeps the
token sequence (the checker `tokensOf` compares the two sequences; a printer rule that glued two tokens into a
different one would show there).

The style:

* one space between tokens, except: none after `(` `[` `.` `@` `#`, none before `)` `]` `,` `;` `?` `:` `.`, none
  between a callee and its `(` or `[`, none after a prefix `!` `~` and a prefix `-` `*` `&`;
* a body `{` ends its line and the body is indented by four spaces per level; the closing `}` stands on its own line;
  an empty body is `{}`; an initialiser `T.{ a, b }` stays on one line;
* a `;` ends the line, and so does a `,` directly inside a body; a `;` or `,` inside `( )` or `[ ]` does not;
* a `}` ends its line unless an `else`, `;`, `,`, `)`, `]`, `.` or `?` follows;
* the top-level items are separated by one line break, or by a blank line when either of two neighbours is longer
  than one line; the file ends with one line break.
-/
namespace NynSyntax

inductive Frame where
  | block | init | paren | bracket
  deriving BEq

private def tstr (t : Tok) : String := (String.fromUTF8? t.text).getD ""
private def isP (t : Tok) (s : String) : Bool := t.kind == kPunct && tstr t == s

/-- Whether an operator after this token is binary (the token ends an operand). -/
private def operandEnd (t : Tok) : Bool :=
  if t.kind == kIdent || t.kind == kInteger || t.kind == kFloat || t.kind == kString || t.kind == kRune then true
  else if t.kind == kKeyword then ["true", "false", "null"].contains (tstr t)
  else if t.kind == kPunct then [")", "]", "}", "?"].contains (tstr t)
  else false

/-- A token that may follow a glued prefix operator without forming a longer token. -/
private def operandStart (t : Tok) : Bool :=
  t.kind == kIdent || t.kind == kInteger || t.kind == kFloat || t.kind == kString || t.kind == kRune
    || t.kind == kKeyword || isP t "(" || isP t "["

private def isNum (t : Tok) : Bool := t.kind == kInteger || t.kind == kFloat

structure PState where
  units : Array ByteArray := #[]
  cur : ByteArray := ByteArray.empty
  indent : Nat := 0
  frames : List Frame := []
  /-- 0 none, 1 soft (after a body `}`), 2 hard, 3 after a body `{` (an immediate `}` cancels it). -/
  nl : Nat := 0
  prev : Option Tok := none
  /-- the current output is at the start of a line (after the indentation) -/
  fresh : Bool := true
  /-- the previous token is a prefix operator that glues to what follows -/
  unary : Bool := false
  deriving Inhabited

private def spaceBetween (s : PState) (p t : Tok) : Bool :=
  if isP p "(" || isP p "[" || isP p "." || isP p "@" || isP p "#" then false
  else if s.unary && operandStart t then false
  else if isP t ")" || isP t "]" || isP t "," || isP t ";" || isP t "?" || isP t ":" then false
  else if isP t "." then isNum p
  else if isP t "(" || isP t "[" then
    !(p.kind == kIdent || isP p ")" || isP p "]" || isP p "?")
  else if isP p "{" && s.frames.head? == some .init then !isP t "}"
  else if isP t "}" && s.frames.head? == some .init then !isP p "{"
  else true

private def stmtLevelOf (fs : List Frame) : Bool :=
  match fs with
  | [] => true
  | .block :: _ => true
  | _ => false

private def isContinuation (t : Tok) : Bool :=
  (t.kind == kKeyword && tstr t == "else")
    || (t.kind == kPunct && [";", ",", ")", "]", ".", "?"].contains (tstr t))

private def spaces (n : Nat) : ByteArray := ByteArray.mk (Array.replicate n 32)

/-- Start the line of the next token: finish a top-level unit, or break the line and indent. -/
private def flushNl (s : PState) (indent : Nat) : PState :=
  if s.nl == 0 then s
  else if s.frames.isEmpty && s.nl != 3 then
    { s with units := s.units.push s.cur, cur := ByteArray.empty, nl := 0, fresh := true }
  else
    { s with cur := (s.cur.push 10) ++ spaces (4 * indent), nl := 0, fresh := true }

private def step (s0 : PState) (t : Tok) : PState := Id.run do
  let mut s := s0
  -- a soft break is cancelled by a continuation
  if s.nl == 1 && isContinuation t then s := { s with nl := 0 }
  let closesBody := isP t "}" && s.frames.head? == some .block
  let emptyBody := closesBody && s.nl == 3
  let mut ind := s.indent
  if emptyBody then s := { s with nl := 0 }
  else if closesBody then
    ind := s.indent - 1
    if s.nl == 0 then s := { s with nl := 2 }
    s := flushNl s ind
  else
    s := flushNl s s.indent
  -- separator
  let mut cur := s.cur
  match s.prev with
  | some p => if !s.fresh && spaceBetween s p t then cur := cur.push 32
  | none => pure ()
  cur := cur ++ t.text
  -- frames, indentation and pending breaks
  let mut frames := s.frames
  let mut indent := s.indent
  let mut nl := 0
  let isDot := match s.prev with | some p => isP p "." | none => false
  if isP t "{" then
    if isDot then frames := .init :: frames
    else
      frames := .block :: frames
      indent := indent + 1
      nl := 3
  else if isP t "(" then frames := .paren :: frames
  else if isP t "[" then frames := .bracket :: frames
  else if isP t "}" then
    match frames with
    | .block :: r =>
      frames := r
      indent := indent - 1
      nl := if stmtLevelOf r then 1 else 0
    | .init :: r => frames := r
    | _ => pure ()
  else if isP t ")" then
    match frames with | .paren :: r => frames := r | _ => pure ()
  else if isP t "]" then
    match frames with | .bracket :: r => frames := r | _ => pure ()
  else if isP t ";" || isP t "," then
    if stmtLevelOf frames then nl := 2
  -- a prefix operator glues to its operand
  let unary :=
    if isP t "!" || isP t "~" then true
    else if isP t "-" || isP t "*" || isP t "&" then
      match s.prev with | some p => !operandEnd p | none => true
    else false
  return { s with cur := cur, indent := indent, frames := frames, nl := nl, prev := some t, fresh := false, unary := unary }

/-- Group of the units into the file text. -/
private def joinUnits (us : Array ByteArray) : ByteArray := Id.run do
  let mut out := ByteArray.empty
  let mut prev : Option ByteArray := none
  for u in us do
    match prev with
    | some p =>
      let multi := (p.data.contains 10) || (u.data.contains 10)
      out := out.push 10
      if multi then out := out.push 10
    | none => pure ()
    out := out ++ u
    prev := some u
  if us.isEmpty then return out else return out.push 10

/-- The canonical text of a file's bytes. -/
def canon (b : ByteArray) : ByteArray :=
  let toks := (lex b).filter fun t => !isTrivia t.kind
  let s := toks.foldl step {}
  let units := if s.cur.isEmpty then s.units else s.units.push s.cur
  joinUnits units

/-- The non-trivia tokens of a file as `(kind, text)`: what the canonical form must keep. -/
def sigTokens (b : ByteArray) : Array (Nat × ByteArray) :=
  ((lex b).filter fun t => !isTrivia t.kind).map fun t => (t.kind, t.text)

end NynSyntax
