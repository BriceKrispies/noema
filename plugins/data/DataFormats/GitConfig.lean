import DataFormats.Value
import Noema.Layer1.SourceSeq

/-! Git configuration files (WG-7309): `.gitmodules`, `.gitconfig`. The text is a sequence of lines; the source model
keeps every line's exact layout (indentation, the spelling between a key and its value, the raw value text with its
quotes, escapes and trailing comment, the section header's trailing text, and the line ending) so the writer prints the
bytes back exactly. The data value is the ordered list of sections, each with its name, its subsection (or null) and its
entries, a value being the string git reads (quotes and escapes resolved, trailing blanks and comment removed) or null
for a key written without `=`.

Refused by name, never copied: a byte-order mark, invalid UTF-8, a NUL or a lone CR, a line continuation (a value ending
in a backslash), an unknown escape, an unterminated quote, the dotted header `[a.b]`, a header followed by anything but
blanks and a comment, an entry before the first section, a key that is not letters, digits and `-` starting with a letter,
and a header that does not spell its subsection as `[name "sub"]` with exactly one space and only the escapes `\\` and `\"`. -/
namespace DataFormats.GitConfig
open Noema Noema.Layer1

private def line := "data.gitconfig.Line"

def types : List (ObjId × SemObject) :=
  [(line,.type ⟨0,[⟨"Blank",[.str,.str]⟩,⟨"Comment",[.str,.str,.str]⟩,
     ⟨"Section",[.str,.str,.bool,.str,.str,.str]⟩,⟨"Entry",[.str,.str,.bool,.str,.str,.str]⟩]⟩)]

private def isWs (c : Char) : Bool := c == ' ' || c == '\t'
private def isName (c : Char) : Bool := c.isAlphanum || c == '-'

private def unescape : Char → Option String
  | 'n' => some "\n"
  | 't' => some "\t"
  | 'b' => some "\x08"
  | '\\' => some "\\"
  | '"' => some "\""
  | _ => none

/-- The string git reads from the raw text of a value. -/
private def decodeAux : List Char → Bool → String → String → Except String String
  | [], q, acc, _ => if q then .error "unterminated quote in a Git config value" else .ok acc
  | ['\\'], _, _, _ => .error "a Git config line continuation is unsupported"
  | '\\' :: c :: rest, q, acc, ws =>
    match unescape c with
    | none => .error s!"unsupported escape in a Git config value: \\{c}"
    | some e => decodeAux rest q (acc ++ ws ++ e) ""
  | '"' :: rest, q, acc, ws => decodeAux rest (!q) (acc ++ ws) ""
  | c :: rest, q, acc, ws =>
    if q then decodeAux rest q ((acc ++ ws).push c) ""
    else if c == ';' || c == '#' then .ok acc
    else if isWs c then decodeAux rest q acc (ws.push c)
    else decodeAux rest q ((acc ++ ws).push c) ""

private def subAux : List Char → String → Except String (String × List Char)
  | [], _ => .error "unterminated Git subsection name"
  | '"' :: rest, acc => .ok (acc, rest)
  | '\\' :: '"' :: rest, acc => subAux rest (acc.push '"')
  | '\\' :: '\\' :: rest, acc => subAux rest (acc.push '\\')
  | '\\' :: _, _ => .error "unsupported escape in a Git subsection name"
  | c :: rest, acc => subAux rest (acc.push c)

private def escapeSub (s : String) : String := (s.replace "\\" "\\\\").replace "\"" "\\\""

private def headerTail : List Char → Except String (Option String × List Char)
  | ']' :: tail => .ok (none, tail)
  | ' ' :: '"' :: tail => do
    let (s, r) ← subAux tail ""
    match r with
    | ']' :: t => .ok (some s, t)
    | _ => .error "expected ']' after a Git subsection name"
  | _ => .error "unsupported Git config section header (only [name] and [name \"subsection\"])"

private def commentOrBlank (cs : List Char) : Bool :=
  match cs.dropWhile isWs with
  | [] => true
  | c :: _ => c == '#' || c == ';'

private inductive Item where
  | section (name : String) (sub : Option String)
  | entry (key : String) (value : Option String)

private def parseLine (body eol : String) : Except String (DataVal × Option Item) := do
  let (ind, rest) := body.toList.span isWs
  let indent := String.ofList ind
  match rest with
  | [] => return (.con line 0 [strD indent, strD eol], none)
  | c :: tl =>
    if c == '#' || c == ';' then
      return (.con line 1 [strD indent, strD (String.ofList rest), strD eol], none)
    else if c == '[' then
      let (name, after) := tl.span isName
      if name.isEmpty then throw "empty or unsupported Git config section name"
      let (sub, closing) ← headerTail after
      unless commentOrBlank closing do throw "unexpected text after a Git config section header"
      let nameS := String.ofList name
      return (.con line 2 [strD indent, strD nameS, .lit (.bool sub.isSome), strD (sub.getD ""),
        strD (String.ofList closing), strD eol], some (.section nameS sub))
    else
      let (key, after) := rest.span isName
      unless key.head?.any Char.isAlpha do throw "invalid Git config key"
      let keyS := String.ofList key
      let (w1, r1) := after.span isWs
      match r1 with
      | [] | '#' :: _ | ';' :: _ =>
        return (.con line 3 [strD indent, strD keyS, .lit (.bool false), strD (String.ofList after), strD "",
          strD eol], some (.entry keyS none))
      | '=' :: r2 =>
        let (w2, r3) := r2.span isWs
        let value ← decodeAux r3 false "" ""
        return (.con line 3 [strD indent, strD keyS, .lit (.bool true),
          strD (String.ofList w1 ++ "=" ++ String.ofList w2), strD (String.ofList r3), strD eol],
          some (.entry keyS (some value)))
      | _ => throw "invalid Git config key or missing '='"

private def parse (bytes : ByteArray) : Except String (ValueDecl × List Item) := do
  let some s := String.fromUTF8? bytes | throw "expected UTF-8 Git config"
  if s.startsWith "\uFEFF" then throw "a byte-order mark in a Git config file is unsupported"
  let parts := (s.splitOn "\n").toArray
  let mut rows := #[]
  let mut items := #[]
  for h : i in [:parts.size] do
    let raw := parts[i]
    let last := i+1 == parts.size
    if last && raw.isEmpty then break
    let cr := !last && raw.endsWith "\r"
    let body := if cr then (raw.dropEnd 1).toString else raw
    if body.contains '\x00' || body.contains '\r' then throw "invalid control character in a Git config file"
    let eol := if last then "" else if cr then "\r\n" else "\n"
    let (row, item) ← (parseLine body eol).mapError (fun msg => s!"Git config line {i+1}: {msg}")
    rows := rows.push row
    if let some it := item then items := items.push it
  return (⟨SourceSeq.ty (.adt line []), SourceSeq.pack rows⟩, items.toList)

private def sectionValue (name : String) (sub : Option String) (entries : Array (String × Option String)) : Value :=
  .obj [(.str "section", .str name),
    (.str "subsection", match sub with | some s => .str s | none => .null),
    (.str "entries", .arr (entries.toList.map fun (k, v) =>
      .obj [(.str "key", .str k), (.str "value", match v with | some s => .str s | none => .null)]))]

private def toValue (items : List Item) : Except String Value := do
  let mut secs : Array (String × Option String × Array (String × Option String)) := #[]
  for it in items do
    match it with
    | .section n s => secs := secs.push (n, s, #[])
    | .entry k v =>
      let some (n, s, es) := secs.back? | throw "a Git config entry before any section"
      secs := secs.pop.push (n, s, es.push (k, v))
  return .arr (secs.toList.map fun (n, s, es) => sectionValue n s es)

def readDocument (b : ByteArray) : Except String (ValueDecl × Value) := do
  let (doc, items) ← parse b
  return (doc, ← toValue items)

def write (doc : ValueDecl) : Option ByteArray := do
  let mut out := ""
  for d in ← SourceSeq.unpack doc.val do
    match d with
    | .con _ 0 [.lit (.str ws), .lit (.str eol)] => out := out ++ ws ++ eol
    | .con _ 1 [.lit (.str i), .lit (.str t), .lit (.str eol)] => out := out ++ i ++ t ++ eol
    | .con _ 2 [.lit (.str i), .lit (.str n), .lit (.bool h), .lit (.str s), .lit (.str tr), .lit (.str eol)] =>
      out := out ++ i ++ "[" ++ n ++ (if h then " \"" ++ escapeSub s ++ "\"" else "") ++ "]" ++ tr ++ eol
    | .con _ 3 [.lit (.str i), .lit (.str k), _, .lit (.str sep), .lit (.str raw), .lit (.str eol)] =>
      out := out ++ i ++ k ++ sep ++ raw ++ eol
    | _ => none
  return out.toUTF8

/-- The value text read by a left-to-right fold with an explicit escape flag, where `decodeAux` recurses on the
characters: a second implementation of the same rule. -/
private def decodeRef (raw : String) : Except String String := do
  let step := fun (s : Except String (String × String × Bool × Bool × Bool)) (c : Char) => do
    let (out, ws, q, esc, done) ← s
    if done then return (out, ws, q, esc, done)
    if esc then
      let some e := unescape c | throw s!"unsupported escape in a Git config value: \\{c}"
      return (out ++ ws ++ e, "", q, false, false)
    if c == '\\' then return (out, ws, q, true, false)
    if c == '"' then return (out ++ ws, "", !q, false, false)
    if q then return ((out ++ ws).push c, "", q, false, false)
    if c == '#' || c == ';' then return (out, "", q, false, true)
    if isWs c then return (out, ws.push c, q, false, false)
    return ((out ++ ws).push c, "", q, false, false)
  let (out, _, q, esc, _) ← raw.toList.foldl step (.ok ("", "", false, false, false))
  if esc then throw "a Git config line continuation is unsupported"
  if q then throw "unterminated quote in a Git config value"
  return out

/-- Read the whole text independently of the layout reader: the line endings are normalised first, each line is
classified from its first non-blank character, and values go through `decodeRef`. -/
def reference (b : ByteArray) : Except String Value := do
  let some s := String.fromUTF8? b | throw "invalid Git config encoding"
  if s.startsWith "\uFEFF" then throw "a byte-order mark in a Git config file is unsupported"
  let text := s.replace "\r\n" "\n"
  if text.contains '\r' || text.contains '\x00' then throw "invalid control character in a Git config file"
  let pieces := text.splitOn "\n"
  let lines := if text.isEmpty || text.endsWith "\n" then pieces.dropLast else pieces
  let mut secs : Array (String × Option String × Array (String × Option String)) := #[]
  for t in lines do
    match t.toList.dropWhile isWs with
    | [] => pure ()
    | '#' :: _ | ';' :: _ => pure ()
    | '[' :: tl =>
      let name := tl.takeWhile isName
      if name.isEmpty then throw "empty or unsupported Git config section name"
      let (sub, closing) ← headerTail (tl.dropWhile isName)
      unless commentOrBlank closing do throw "unexpected text after a Git config section header"
      secs := secs.push (String.ofList name, sub, #[])
    | u =>
      let key := String.ofList (u.takeWhile isName)
      unless key.toList.head?.any Char.isAlpha do throw "invalid Git config key"
      let some (n, s, es) := secs.back? | throw "a Git config entry before any section"
      match (u.dropWhile isName).dropWhile isWs with
      | [] | '#' :: _ | ';' :: _ => secs := secs.pop.push (n, s, es.push (key, none))
      | '=' :: r => secs := secs.pop.push (n, s, es.push (key, some (← decodeRef (String.ofList (r.dropWhile isWs)))))
      | _ => throw "invalid Git config key or missing '='"
  return .arr (secs.toList.map fun (n, s, es) => sectionValue n s es)

end DataFormats.GitConfig
