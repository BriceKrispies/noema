import RustStd.Sx
import Noema.Layer1.SourceSeq
import Noema.Graph.Hash

/-! Lossless syntax for model S-expressions. Lists own their delimiter style,
strings own any noncanonical escape spelling, and trivia is ordered among the
children of its containing list. Root forms are passed to the native reader
individually so it never scans the entire file for one small form. -/
namespace RustStd.Source
open Noema Noema.Layer1

private def node := "model.sx.Node"
private def doc := "model.sx.File"
private def siblings := SourceSeq.ty (.adt node [])
def key (sha : String) := "model.sx:" ++ sha
def types : List (ObjId × SemObject) :=
  [SourceSeq.object,
   (node,.type ⟨0,[⟨"Atom",[.str]⟩,⟨"String",[.str,.str]⟩,⟨"Space",[.str]⟩,
     ⟨"Comment",[.str]⟩,⟨"List",[.bool,siblings]⟩]⟩),
   (doc,.type ⟨0,[⟨"File",[siblings]⟩]⟩)]

private def delim (c : Char) := c.isWhitespace || ['(',')','[',']','"',';'].contains c

private def quoted (text : String) : String := Id.run do
  let mut out := "\""
  for c in text do
    out := match c with
      | '\n' => out ++ "\\n"
      | '\r' => out ++ "\\r"
      | '\t' => out ++ "\\t"
      | '\\' => out ++ "\\\\"
      | '"' => out ++ "\\\""
      | _ => if c.toNat == 0 then out ++ "\\0" else out.push c
  return out ++ "\""

private def stringBody : List Char → List Char → Except String (String × List Char)
  | [], _ => throw "unterminated model string"
  | '\\' :: c :: rest, acc => stringBody rest (c :: '\\' :: acc)
  | '"' :: rest, acc => return (String.ofList ('"' :: acc).reverse, rest)
  | c :: rest, acc => stringBody rest (c :: acc)

private abbrev Frame := Bool × Array DataVal
private def scan : Nat → List Char → List Frame → Array DataVal → Except String DataVal
  | _, [], [], xs => .ok (.con doc 0 [SourceSeq.pack xs])
  | _, [], _, _ => throw "unclosed model list"
  | 0, _, _, _ => throw "model lexer failed to advance"
  | fuel+1, c :: rest, stack, xs => do
    if c == '(' || c == '[' then
      if stack.length ≥ 128 then throw "model nesting exceeds 128"
      return ← scan fuel rest ((c == '[',xs) :: stack) #[]
    if c == ')' || c == ']' then
      let (bracket,outer) :: parents := stack | throw "unexpected closing delimiter"
      unless bracket == (c == ']') do throw "mismatched model delimiters"
      return ← scan fuel rest parents (outer.push (.con node 4 [.lit (.bool bracket),SourceSeq.pack xs]))
    if c == '"' then
      let (raw,next) ← stringBody rest ['"']
      let [.str text] ← readSx raw | throw "invalid model string"
      let alt := if quoted text == raw then "" else raw
      return ← scan fuel next stack (xs.push (.con node 1 [strD text,strD alt]))
    let k := if c.isWhitespace then 2 else if c == ';' then 3 else 0
    let (part,next) := rest.span (fun ch => if k == 2 then ch.isWhitespace else
      if k == 3 then ch != '\n' else !(delim ch))
    scan fuel next stack (xs.push (.con node k [strD (String.ofList (c :: part))]))

def read (bytes : ByteArray) : Except String ValueDecl := do
  let some text := String.fromUTF8? bytes | throw "expected UTF-8 model source"
  return ⟨.adt doc [], ← scan (text.length+1) text.toList [] #[]⟩

private def printNode : Nat → DataVal → Except String String
  | 0,_ => throw "invalid model nesting"
  | _+1,.con _ 0 [.lit (.str s)] => do
    if s.isEmpty || s.toList.any delim then throw "invalid model atom"
    return s
  | _+1,.con _ 1 [.lit (.str s),.lit (.str alt)] => do
    if alt.isEmpty then return quoted s
    let [.str decoded] ← readSx alt | throw "invalid string spelling"
    unless decoded == s do throw "string spelling differs from value"
    return alt
  | _+1,.con _ 2 [.lit (.str s)] => do
    unless s.toList.all Char.isWhitespace do throw "invalid space"
    return s
  | _+1,.con _ 3 [.lit (.str s)] => do
    unless s.startsWith ";" && !s.contains '\n' do throw "invalid comment"
    return s
  | n+1,.con _ 4 [.lit (.bool bracket),seq] => do
    let some xs := SourceSeq.unpack seq | throw "invalid model children"
    let mut s := if bracket then "[" else "("
    for x in xs do s := s ++ (← printNode n x)
    return s ++ (if bracket then "]" else ")")
  | _,_ => throw "invalid model node"

def write (v : ValueDecl) : Except String (ByteArray × List Sx) := do
  let .con _ 0 [seq] := v.val | throw "invalid model document"
  let some xs := SourceSeq.unpack seq | throw "invalid model forms"
  let mut text := ""
  let mut forms := #[]
  for x in xs do
    let raw ← printNode 130 x
    text := text ++ raw
    let .con _ k _ := x | throw "invalid model entry"
    unless k == 2 || k == 3 do
      let [form] ← readSx raw | throw "invalid top-level model form"
      forms := forms.push form
  let b := text.toUTF8
  unless (← read b) == v do throw "model writer changed syntax or trivia"
  return (b,forms.toList)

end RustStd.Source
