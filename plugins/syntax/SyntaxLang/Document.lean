import SyntaxLang.Repository
import Noema.Api.Json
import Noema.Graph.DataEval
import Noema.Layer1.SourceSeq
import DataFormats.Document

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
private def childTy := "markdown.Region"
private def childKey (sha : String) := "markdown.regions:" ++ sha
private def childSchema : SemObject :=
  let common := [Ty.int, .int, .str]
  .type ⟨0,[⟨"Unresolved", common ++ [.str]⟩,
            ⟨"Data", common ++ [.str,.str]⟩,
            ⟨"Comment", common ++ [.str]⟩,
            ⟨"LineBreak", common⟩, ⟨"ThematicBreak", common⟩, ⟨"BreakOpportunity", common⟩]⟩

private structure Site where
  lo : Nat
  hi : Nat
  language : String
  body : String
  rawHtml : Bool := false

/-- Collect the actual semantic code body, never the info string or delimiters.
Inline code and untyped examples are literal Markdown text. -/
private def sites (rows : List DataVal) : Except String (Array Site) := do
  let mut sites : Array Site := #[]
  let mut code : Option Site := none
  for row in rows do
    let .con _ ix [.lit (.int a),.lit (.int b),.lit (.str content),.lit (.str extra)] := row
      | throw "invalid Markdown event"
    let some k := kinds[ix]? | throw "unknown Markdown event"
    if k == "start:code_block" then
      unless code.isNone && ["fenced","indented"].contains extra do throw "invalid code block"
      let tag := (content.trimAscii.toString.takeWhile (fun (c : Char) => !c.isWhitespace)).toString.toLower
      if extra == "indented" && !tag.isEmpty then throw "unexpected indented language"
      code := some ⟨a.toNat,b.toNat,tag,"",false⟩
    else if k == "end:code_block" then
      let some site := code | throw "unexpected code end"
      if !site.language.isEmpty then sites := sites.push site
      code := (none : Option Site)
    else if let some site := code then
      unless k == "text" && a.toNat ≥ site.lo && b.toNat ≤ site.hi do throw "invalid code body"
      code := some {site with body := site.body ++ content}
    else if k == "html" || k == "inline_html" then
      sites := sites.push ⟨a.toNat,b.toNat,"html",content,true⟩
  unless code.isNone do throw "missing code end"
  return sites

private def dialect : String → Option (String × DataFormats.Document.Format)
  | "text" | "txt" | "plaintext" => some ("utf8-lines",.text)
  | "json" => some ("json",.json)
  | "toml" => some ("toml",.toml)
  | "yaml" | "yml" => some ("yaml",.yaml)
  | _ => none

private def Site.fields (s : Site) := [natD s.lo,natD s.hi,strD s.language]

/-- A raw CommonMark HTML token is considered inert only if it is exactly
one closed comment or one attribute-free break. An apparent placeholder in
angle brackets may be real markup, so unknown tags remain unresolved. -/
private def passive (s : Site) : Option DataVal := do
  let token := s.body.trimAscii.toString
  if token.startsWith "<!--" && token.endsWith "-->" && token.length ≥ 7 then
    let body := ((token.drop 4).dropEnd 3).toString
    guard (!body.contains "--" && !body.startsWith ">" && !body.startsWith "->" && !body.endsWith "-")
    return .con childTy 2 (s.fields ++ [strD body])
  let name ← match token.toLower with
    | "<br>" | "<br/>" | "<br />" => some 3
    | "<hr>" | "<hr/>" | "<hr />" => some 4
    | "<wbr>" | "<wbr/>" | "<wbr />" => some 5
    | _ => none
  return .con childTy name s.fields

private abbrev Objects := List (ObjId × SemObject)

private def project (s : Site) (r : RegionBody) : Except String (DataVal × Objects) := do
  let some (grammar,f) := dialect s.language | throw "no agreement checker for this language"
  unless r.plugin == grammar do throw "host and child grammars disagree"
  let child ← decode r.child
  let bytes ← printE 64 child
  unless child.base == r.lo && child.length == r.hi - r.lo && bytes == (← applyMap r.map bytes) do
    throw "child requires a decoding map"
  let some text := String.fromUTF8? bytes | throw "invalid child encoding"
  unless text.crlfToLf == s.body.crlfToLf do throw "document parser and child disagree on the body"
  let sha := Hash.sha256HexBA bytes
  let objs ← DataFormats.Document.objects f bytes
  let (written,_) ← DataFormats.Document.replay f (Snapshot.ofList objs) sha
  unless written == bytes do throw "data writer differs from child syntax"
  return (.con childTy 1 (s.fields ++ [strD f.name,strD sha]),objs)

/-- Every parser-reported site must have its own checked interpretation.
An extra syntax region or unmatched event remains visible as a refusal.
Recomputing this table at write time also checks the data objects and their
independent decoder, even if other files have identical child contents. -/
private def compose (rows : List DataVal) (data : ByteArray) : Except String (Array DataVal × Objects) := do
  let mut regions := #[]
  for region in ← Repository.regions "markdown" data do
    if region.plugin == "gfm-table" then
      -- A recovered GFM table belongs to the Markdown document itself.
      -- Confirm that the full document recognized the same table as the
      -- independent region parser, including its span up to the final EOL.
      let child ← decode region.child
      let body ← printE 64 child
      let endPos := region.hi - (if body[body.size-1]? == some 10 then
        if body[body.size-2]? == some 13 then 2 else 1 else 0)
      let matchesHost := rows.any fun row => match row with
        | .con _ ix [.lit (.int a),.lit (.int b),_,_] =>
          kinds[ix]? == some "start:table" && a == Int.ofNat region.lo &&
            (b == Int.ofNat region.hi || b == Int.ofNat endPos)
        | _ => false
      if matchesHost && child.base == region.lo && body.size == region.hi - region.lo then continue
    regions := regions.push region
  let mut index := 0
  let mut links := #[]
  let mut children := []
  for s in ← sites rows do
    let blocked := fun why => DataVal.con childTy 0 (s.fields ++ [strD why])
    if s.rawHtml then
      links := links.push ((passive s).getD (blocked "no checked HTML interpretation"))
      continue
    let some r := regions[index]? | do
      links := links.push (blocked "missing syntax region")
      continue
    unless s.lo ≤ r.lo && r.hi ≤ s.hi do
      links := links.push (blocked "document and syntax region spans disagree")
      continue
    index := index + 1
    match project s r with
    | .error why => links := links.push (blocked why)
    | .ok (receipt,objs) =>
      links := links.push receipt
      children := objs ++ children
  for r in regions[index:] do
    links := links.push (.con childTy 0 [natD r.lo,natD r.hi,strD r.plugin,strD "unmatched syntax region"])
  return (links,children)

private def records (sha : String) (links : Array DataVal) : Objects :=
  [(childTy,childSchema),(childKey sha,.value ⟨SourceSeq.ty (.adt childTy []),SourceSeq.pack links⟩)]

def read (sha : String) (data tree : ByteArray) : Except String (List (ObjId × SemObject)) := do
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
  let (links,children) ← compose items.toList tree
  return types ++ [(key sha,.value ⟨.adt document [],v⟩)] ++ records sha links ++ children

structure Result where
  bytes : ByteArray
  embedded : Bool
  complete : Bool
  regions : Array J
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
    else if k.startsWith "end:" then
      unless stack.head? == some (k.drop 4).toString do throw "unbalanced Markdown document"
      stack := stack.drop 1
    else if k == "html" || k == "inline_html" then
      let some token := String.fromUTF8? (bytes.extract lo hi) | throw "invalid HTML span"
      unless token.crlfToLf == content.crlfToLf do throw "HTML token differs from source"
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
  let (links,children) ← compose rows (← Repository.regionTree snap "markdown" sha)
  for (id,obj) in records sha links ++ children do
    unless snap.get? id == some obj do throw s!"missing or changed Markdown region object {id}"
  let mut complete := true
  let mut report := #[]
  for link in links do
    let .con _ ix (.lit (.int lo) :: .lit (.int hi) :: .lit (.str lang) :: payload) := link
      | throw "invalid region"
    if ix == 0 then complete := false
    if selectKind.isSome then
      let evidence ← match ix,payload with
        | 0,[.lit (.str why)] => pure [("reason",J.str why)]
        | 1,[.lit (.str format),.lit (.str digest)] =>
          pure [("format",J.str format),("sha256",J.str digest)]
        | 2,[.lit (.str body)] => pure [("comment",J.str body)]
        | 3,[] => pure [("tag",J.str "br")]
        | 4,[] => pure [("tag",J.str "hr")]
        | 5,[] => pure [("tag",J.str "wbr")]
        | _,_ => throw "invalid embedded evidence"
      report := report.push (J.obj ([("start",.num lo),("end",.num hi),("language",.str lang),
        ("checked",.bool (ix != 0))] ++ evidence))
  return ⟨source,!links.isEmpty,complete,report,selected⟩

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
  return .obj [("grammar",.str pin),("embedded",.bool r.embedded),("complete",.bool r.complete),
    ("regions",.arr r.regions.toList),("events",.arr r.selected.toList)]

end SyntaxLang.Document
