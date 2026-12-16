import DataFormats.Json
import Noema.Api.Json
import Noema.Layer1.SourceSeq

/-! Store JSON values with the layout of each delimiter and scalar. The value
selects punctuation, key order and ordinary literal spelling on every write. -/
namespace DataFormats.JsonSource
open Noema Noema.Layer1

private def node := "data.json.Node"
private def member := "data.json.Element"
private def field := "data.json.Field"
private def file := "data.json.File"
private def nodeTy : Ty := .adt node []

def types : List (ObjId × SemObject) :=
  [SourceSeq.object,
   (node,.type ⟨0,[⟨"Null",[.str]⟩,⟨"Bool",[.str,.bool]⟩,⟨"Number",[.str,.str]⟩,
     ⟨"String",[.str,.str,.str]⟩,⟨"Array",[.str,SourceSeq.ty (.adt member []),.str]⟩,
     ⟨"Object",[.str,SourceSeq.ty (.adt field []),.str]⟩]⟩),
   (member,.type ⟨0,[⟨"Element",[.str,nodeTy]⟩]⟩),
   (field,.type ⟨0,[⟨"Field",[.str,.str,.str,.str,.str,nodeTy]⟩]⟩),
   (file,.type ⟨0,[⟨"File",[nodeTy,.str]⟩]⟩)]

private abbrev Reader := StateT (List Json.Tok) (Except String)

private def whitespace : Reader String := do
  match ← get with
  | t :: ts =>
    if t.kind == .ws then
      set ts
      return t.raw
    return ""
  | [] => return ""

private def takeToken : Reader Json.Tok := do
  let t :: ts ← get | throw "missing JSON token"
  set ts
  return t

private def literal (s : String) : Reader String := do
  let gap ← whitespace
  let t ← takeToken
  unless t.raw == s do throw s!"expected JSON token {s}"
  return gap

private def stringToken (s : String) : Reader (String × String) := do
  let gap ← whitespace
  let t ← takeToken
  unless t.kind == .str && Json.strValue t.raw == some s do throw "JSON string disagrees with decoded value"
  return (gap,if t.raw == Noema.Json.quote s then "" else t.raw)

private def encode : Nat → Value → Reader DataVal
  | 0, _ => throw "JSON nesting exceeds the source model limit"
  | _+1,.null => do return .con node 0 [strD (← literal "null")]
  | _+1,.bool b => do return .con node 1 [strD (← literal (toString b)),.lit (.bool b)]
  | _+1,.num s => do return .con node 2 [strD (← literal s),strD s]
  | _+1,.str s => do
    let (gap,spelling) ← stringToken s
    return .con node 3 [strD gap,strD s,strD spelling]
  | n+1,.arr vs => do
    let gap ← literal "["
    let mut elements := #[]
    for v in vs do
      let comma ← if elements.isEmpty then pure "" else literal ","
      elements := elements.push (.con member 0 [strD comma,← encode n v])
    return .con node 4 [strD gap,SourceSeq.pack elements,strD (← literal "]")]
  | n+1,.obj pairs => do
    let gap ← literal "{"
    let mut fields := #[]
    for (k,v) in pairs do
      let .str key := k | throw "non-string JSON key"
      let comma ← if fields.isEmpty then pure "" else literal ","
      let (before,spelling) ← stringToken key
      let colon ← literal ":"
      fields := fields.push (.con field 0 [strD comma,strD before,strD key,strD spelling,strD colon,← encode n v])
    return .con node 5 [strD gap,SourceSeq.pack fields,strD (← literal "}")]

def readDocument (bytes : ByteArray) : Except String (ValueDecl × Value) := do
  let some s := String.fromUTF8? bytes | throw "expected UTF-8 JSON"
  let cs := s.toList
  let some ts := Json.lexAt (cs.length + 1) cs | throw "invalid JSON token"
  let sig := ts.filter (fun t => t.kind != .ws)
  -- Bound structural recursion before entering either parser. A wide array
  -- never consumes nesting budget.
  let mut depth := 0
  for t in sig do
    if t.kind == .punct then
      if t.raw == "[" || t.raw == "{" then depth := depth + 1
      if t.raw == "]" || t.raw == "}" then depth := depth - 1
      if depth > 256 then throw "JSON nesting exceeds 256 levels"
  let some (v,[]) := Json.parseValue (sig.length + 1) sig | throw "invalid JSON document or duplicate key"
  let (root,rest) ← (encode 4096 v).run ts
  let (tail,[]) ← whitespace.run rest | throw "unconsumed JSON tokens"
  return (⟨.adt file [], .con file 0 [root,strD tail]⟩, v)

def read (bytes : ByteArray) : Except String ValueDecl := Prod.fst <$> readDocument bytes

private def gap (d : DataVal) : Option String := do
  let .lit (.str s) := d | none
  guard (s.toList.all Json.isWsC)
  return s

private def spelling (s alt : String) : Option String := do
  if alt.isEmpty then return Noema.Json.quote s
  let some [t] := Json.lexAt (alt.length+1) alt.toList | none
  guard (t.kind == .str && Json.strValue alt == some s)
  return alt

private def separator (first : Bool) (ws : DataVal) : Option String := do
  let before ← gap ws
  if first then
    guard before.isEmpty
    return ""
  return before ++ ","

private def printNode : Nat → DataVal → Option String
  | 0,_ => none
  | _+1,.con _ 0 [w] => return (← gap w) ++ "null"
  | _+1,.con _ 1 [w,.lit (.bool b)] => return (← gap w) ++ toString b
  | _+1,.con _ 2 [w,.lit (.str s)] => do
    guard (Json.isJsonNumber s.toList)
    return (← gap w) ++ s
  | _+1,.con _ 3 [w,.lit (.str s),.lit (.str alt)] => return (← gap w) ++ (← spelling s alt)
  | n+1,.con _ 4 [w,items,e] => do
    let mut parts := #[]
    for item in ← SourceSeq.unpack items do
      let .con _ 0 [comma,v] := item | none
      parts := parts.push ((← separator parts.isEmpty comma) ++ (← printNode n v))
    return (← gap w) ++ "[" ++ String.join parts.toList ++ (← gap e) ++ "]"
  | n+1,.con _ 5 [w,items,e] => do
    let mut parts := #[]
    for item in ← SourceSeq.unpack items do
      let .con _ 0 [comma,before,.lit (.str k),.lit (.str alt),colon,v] := item | none
      parts := parts.push ((← separator parts.isEmpty comma) ++ (← gap before) ++ (← spelling k alt) ++
        (← gap colon) ++ ":" ++ (← printNode n v))
    return (← gap w) ++ "{" ++ String.join parts.toList ++ (← gap e) ++ "}"
  | _+1,_ => none

def write (v : ValueDecl) : Option ByteArray := do
  let .con _ 0 [root,tail] := v.val | none
  return ((← printNode 4096 root) ++ (← gap tail)).toUTF8

/-! JSON Lines is a sequence of complete JSON values. Keep the newline as
part of the preceding document's trailing whitespace, including a CRLF. -/
namespace Lines
private def stream := "data.json.Lines"
def types := JsonSource.types ++ [(stream,SemObject.type ⟨0,
  [⟨"Lines",[SourceSeq.ty (.adt file [])]⟩]⟩)]

def readDocument (b : ByteArray) : Except String (ValueDecl × Value) := do
  let mut rows := #[]
  let mut values := #[]
  let mut pos := 0
  for i in [:b.size + 1] do
    if b[i]? != some 10 && i != b.size then continue
    if pos == b.size then break
    let stop := min b.size (i+1)
    let (row,v) ← (JsonSource.readDocument (b.extract pos stop)).mapError fun e => s!"line {rows.size + 1}: {e}"
    rows := rows.push row.val
    values := values.push v
    pos := stop
  return (⟨.adt stream [],.con stream 0 [SourceSeq.pack rows]⟩,.arr values.toList)

def read (b : ByteArray) : Except String ValueDecl := Prod.fst <$> readDocument b

def write (v : ValueDecl) : Option ByteArray := do
  let .con _ 0 [xs] := v.val | none
  let mut bytes := ByteArray.empty
  for row in ← SourceSeq.unpack xs do
    bytes := bytes.append (← JsonSource.write ⟨.adt file [],row⟩)
  guard ((read bytes).toOption == some v)
  return bytes
end Lines

end DataFormats.JsonSource
