import SyntaxLang.Repository
import Noema.Api.Json
import Noema.Graph.DataEval
import Noema.Layer1.SourceSeq

/-! CommonMark with tables. Ordered begin/end events encode the document
hierarchy without depth-dependent store recursion. A printed text run uses
its decoded value when the spelling is canonical. Its source interval records
where layout, escapes and alternate spellings belong in the syntax tree. -/
namespace SyntaxLang.Document
open Noema Noema.Layer1
open Noema.Json (J)

private def events := "markdown.Event"
private def document := "markdown.Document"
private def key (sha : String) := "markdown.document:" ++ sha
private def containers := ["paragraph","heading","block_quote","code_block","html_block","list",
  "item","table","table_head","table_row","table_cell","emphasis","strong","link","image"]
private def kinds := containers.map ("start:" ++ ·) ++ containers.map ("end:" ++ ·) ++
  ["text","code","html","inline_html","soft_break","hard_break","rule"]

private def types : List (ObjId × SemObject) :=
  [SourceSeq.object,(events,.type ⟨0,kinds.map fun k => ⟨k,[.int,.int,.str,.str]⟩⟩),
   (document,.type ⟨0,[⟨"Document",[.str,.str,SourceSeq.ty (.adt events [])]⟩]⟩)]

private def pin := "pulldown-cmark 0.12.2 + tables"

def read (sha : String) (data : ByteArray) : Except String (List (ObjId × SemObject)) := do
  let some text := String.fromUTF8? data | throw "invalid Markdown response"
  let .arr rows ← Noema.Json.parse text | throw "missing Markdown events"
  let mut items := #[]
  for row in rows do
    let .arr [.str k,.num lo,.num hi,.str content,.str extra] := row | throw "invalid Markdown event"
    let some ix := kinds.idxOf? k | throw s!"unsupported Markdown event {k}"
    items := items.push (.con events ix [.lit (.int lo),.lit (.int hi),strD content,strD extra])
  let model := SourceSeq.pack items
  let digest := Hash.sha256HexBA (Fast.encodeDataBA model)
  let v := DataVal.con document 0 [strD pin,strD digest,model]
  return types ++ [(key sha,.value ⟨.adt document [],v⟩)]

structure Result where
  bytes : ByteArray
  embedded : Bool
  selected : Array J

def replay (snap : Snapshot) (sha : String) (bytes : ByteArray)
    (selectKind : Option String := none) : Except String Result := do
  let some (.value v) := snap.get? (key sha) | throw "missing Markdown document"
  for (id,ty) in types do
    unless snap.get? id == some ty do throw "changed Markdown schema"
  unless v.ty == .adt document [] && DataVal.check (Snapshot.ofList types).toProgram v.ty v.val do
    throw "malformed document value"
  let .con _ 0 [.lit (.str version),.lit (.str digest),model] := v.val | throw "invalid document"
  unless version == pin && Hash.sha256HexBA (Fast.encodeDataBA model) == digest do
    throw "Markdown document changed"
  let some rows := SourceSeq.unpack model | throw "invalid Markdown event sequence"
  let mut stack : List String := []
  let mut source := ByteArray.empty
  let mut pos := 0
  let mut embedded := false
  let mut selected := #[]
  for row in rows do
    let .con _ ix [.lit (.int a),.lit (.int b),.lit (.str content),.lit (.str extra)] := row
      | throw "invalid Markdown event"
    let some k := kinds[ix]? | throw "invalid Markdown event kind"
    unless 0 ≤ a && a ≤ b && b.toNat ≤ bytes.size do throw s!"invalid {k} span"
    let lo := a.toNat
    let hi := b.toNat
    if k.startsWith "start:" then
      stack := (k.drop 6).toString :: stack
      if k == "start:heading" && !["1","2","3","4","5","6"].contains content then throw "invalid heading"
      if k == "start:code_block" && extra == "fenced" && !content.isEmpty then embedded := true
    else if k.startsWith "end:" then
      unless stack.head? == some (k.drop 4).toString do throw "unbalanced Markdown document"
      stack := stack.drop 1
    else if k == "html" || k == "inline_html" then embedded := true
    else if k == "text" && pos ≤ lo && hi - lo == content.utf8ByteSize &&
        bytes.extract lo hi == content.toUTF8 then
      source := (source.append (bytes.extract pos lo)).append content.toUTF8
      pos := hi
    if selectKind.any (fun s => s == "*" || s == k) then
      selected := selected.push (J.obj [("kind",.str k),("start",.num a),("end",.num b),
        ("content",.str content),("extra",.str extra)])
  unless stack.isEmpty do throw "unclosed Markdown container"
  source := source.append (bytes.extract pos bytes.size)
  unless Hash.sha256HexBA source == sha do throw "Markdown reconstruction differs from Git"
  return ⟨source,embedded,selected⟩

def writer (snap : Snapshot) (path sha : String) : Option (Except String ByteArray) := do
  let rendered ← Repository.writer snap path sha
  return do
    let bytes ← rendered
    if (snap.get? (key sha)).isSome && (claimFirst plugins path).any (·.name == "markdown") then
      return (← replay snap sha bytes).bytes
    return bytes

def query (snap : Snapshot) (sha kind : String) : Except String J := do
  let some raw := Repository.writer snap "document.md" sha | throw "missing Markdown syntax"
  let r ← replay snap sha (← raw) (some kind)
  return .obj [("grammar",.str pin),("embedded",.bool r.embedded),("events",.arr r.selected.toList)]

end SyntaxLang.Document
