import SyntaxLang.All
import Noema.Graph.DataEval
import Noema.Layer1.SourceSeq
import NoemaShell.Repo

/-! NSYN trees and the exporter's grammar descriptions and kind tables as
data. Reproducing a tree with recovery nodes verifies the archived parser
result only. The source reader still refuses those very same diagnostics. -/
namespace NoemaDist.Archive
open Noema Noema.Layer1 NoemaShell
open Noema.Json (J)

def claims (path : String) : Bool :=
  (extensionOf path).any fun ext => ["nsyn", "describe", "kinds"].contains ext

private abbrev Request := String → ByteArray → IO (Except String ByteArray)
private def key (sha : String) := "syn.archive:" ++ sha
private def lang := "syn.GrammarLanguage"
private def desc := "syn.GrammarDescription"
private def kind := "syn.GrammarKind"
private def metadataTy := "syn.GrammarMetadata"
private def types : List (ObjId × SemObject) :=
  [SourceSeq.object,
   (lang,.type ⟨0,[⟨"Language",[.str,SourceSeq.ty .str]⟩]⟩),
   (desc,.type ⟨0,[⟨"Grammar",[.str,.str,.int,.int,SourceSeq.ty (.adt lang [])]⟩]⟩),
   (kind,.type ⟨0,[⟨"Kind",[.int,.bool,.str]⟩]⟩),
   (metadataTy,.type ⟨0,[⟨"Descriptions",[SourceSeq.ty (.adt desc [])]⟩,
                   ⟨"Kinds",[.adt desc [],SourceSeq.ty (.adt kind [])]⟩]⟩)]

private def grammar (name pin : String) : Except String SyntaxPlugin := do
  let some g := SyntaxLang.plugins.find? (·.name == name) | throw "unknown archive grammar"
  unless g.pin == pin do throw "archive grammar pin differs"
  return g

private def languageData (g : SyntaxPlugin) : DataVal :=
  SourceSeq.pack (g.languages.toArray.map fun (name,exts) =>
    .con lang 0 [strD name,SourceSeq.pack (exts.toArray.map strD)])

private def languageJson (g : SyntaxPlugin) : J :=
  .arr (g.languages.map fun (name,exts) =>
    .obj [("language",.str name),("extensions",.arr (exts.map J.str))])

private def description (s : String) : Except String DataVal := do
  let .obj [("plugin",.str tag),("pin",.str pin),("abi",.num abi),
            ("nodeKinds",.num count),("languages",languages)] ← Noema.Json.parse s
    | throw "invalid grammar description"
  let g ← grammar tag pin
  unless abi > 0 && count > 0 && (languageJson g).render == languages.render do
    throw "grammar languages or header disagree"
  return .con desc 0 [strD tag,strD pin,natD abi.toNat,natD count.toNat,languageData g]

private def renderDescription (v : DataVal) : Except String (String × Nat) := do
  let .con _ 0 [.lit (.str tag),.lit (.str pin),.lit (.int abi),.lit (.int count),langs] := v
    | throw "invalid stored description"
  let g ← grammar tag pin
  unless abi > 0 && count > 0 && languageData g == langs do throw "invalid grammar metadata"
  -- The exporter uses comma-space between extensions, bare commas elsewhere.
  let languages := g.languages.map fun (n,exts) =>
    "{\"language\":" ++ jsonStr n ++ ",\"extensions\":[" ++ ", ".intercalate (exts.map jsonStr) ++ "]}"
  let text := "{\"plugin\":" ++ jsonStr tag ++ ",\"pin\":" ++ jsonStr pin ++
    ",\"abi\":" ++ toString abi ++ ",\"nodeKinds\":" ++ toString count ++
    ",\"languages\":[" ++ ",".intercalate languages ++ "]}"
  unless (← description text) == v do throw "grammar description readback changed"
  return (text,count.toNat)

private def lines (bytes : ByteArray) : Except String (List String) := do
  let some s := String.fromUTF8? bytes | throw "non-UTF-8 grammar metadata"
  unless s.endsWith "\n" do throw "missing final newline"
  return (s.dropEnd 1).toString.splitOn "\n"

private def kindRows (bytes : ByteArray) : Except String DataVal := do
  let mut entries := #[]
  for row in ← lines bytes do
    let [code,named,name] := row.splitOn "\t" | throw "invalid grammar kind row"
    unless code == toString entries.size && ["0","1"].contains named do
      throw "nonconsecutive grammar kind code or invalid named flag"
    entries := entries.push (.con kind 0 [natD entries.size,.lit (.bool (named == "1")),strD name])
  return SourceSeq.pack entries

private def renderMetadata (value : DataVal) : Except String (String × ByteArray × J) := do
  unless DataVal.check (Snapshot.ofList types).toProgram (.adt metadataTy []) value do
    throw "ill-typed grammar metadata"
  match value with
  | .con _ 0 [items] =>
    let some ds := SourceSeq.unpack items | throw "invalid description list"
    unless !ds.isEmpty && SourceSeq.pack ds.toArray == items do throw "noncanonical description list"
    let mut text := ""
    let mut reports := #[]
    for d in ds do
      let (line,_) ← renderDescription d
      text := text ++ line ++ "\n"
      reports := reports.push (← Noema.Json.parse line)
    return ("describe",text.toUTF8,.obj [("format",.str "describe"),("grammars",.arr reports.toList)])
  | .con _ 1 [d,items] =>
    let (header,n) ← renderDescription d
    let some rows := SourceSeq.unpack items | throw "invalid kind table"
    unless rows.length == n do throw "wrong grammar kind count"
    let mut text := ""
    let mut reports := #[]
    for row in rows do
      let .con _ 0 [.lit (.int code),.lit (.bool named),.lit (.str name)] := row
        | throw "invalid stored kind"
      text := text ++ toString code ++ "\t" ++ (if named then "1" else "0") ++ "\t" ++ name ++ "\n"
      reports := reports.push (J.obj [("code",.num code),("named",.bool named),("name",.str name)])
    unless (← kindRows text.toUTF8) == items do throw "kind table readback changed"
    return ("kinds",text.toUTF8,.obj [("format",.str "kinds"),("grammar",← Noema.Json.parse header),
      ("entries",.arr reports.toList)])
  | _ => throw "invalid metadata constructor"

/-- Tree-sitter reserves UINT16_MAX for ERROR. Resolve branch widths bottom-up
so even nested diagnostics report half-open physical source spans. -/
private def diagnostics (t : Tree) : Except String (Nat × Nat × J) := do
  let mut widths := #[]
  let mut children : List Nat := []
  for j in [:t.items.size] do
    let some it := t.items[t.items.size - j - 1]? | throw "invalid tree index"
    if it.form == .region then throw "nested archive needs separate region objects"
    unless it.kind < t.kindCount || it.kind == 65535 do throw "unknown archive node kind"
    let mut width := it.text.size
    for _ in [:it.count] do
      let n :: rest := children | throw "invalid archive child count"
      width := width + n
      children := rest
    children := width :: children
    widths := widths.push width
  unless children == [t.length] do throw "archive length mismatch"
  let mut errors := 0
  let mut missing := 0
  let mut pos := 0
  let mut reports := #[]
  for it in t.items, i in [:t.items.size] do
    if it.kind == 65535 || it.form == .missing then
      let some width := widths[t.items.size - i - 1]? | throw "missing node width"
      if it.kind == 65535 then errors := errors + 1
      if it.form == .missing then missing := missing + 1
      reports := reports.push (J.obj [("node",.num i),("kind",.num it.kind),
        ("error",.bool (it.kind == 65535)),("missing",.bool (it.form == .missing)),
        ("start",.num pos),("end",.num (pos + width))])
    pos := pos + it.text.size
  return (errors,missing,.arr reports.toList)

private def treeResult (v : DataVal) : Except String (ByteArray × J) := do
  let some info := fileInfo? v | throw "invalid archived file value"
  unless info.head.source.isEmpty && info.head.unit.isEmpty && info.head.base == 0 do
    throw "invalid archive provenance"
  let _ ← grammar info.head.grammar info.head.pin
  let some t := dataToTree v | throw "invalid stored archive tree"
  let (errors,missing,issues) ← diagnostics t
  let src ← printE 64 t
  return (encode t, .obj [("format",.str "nsyn"),("plugin",.str t.grammar),("pin",.str t.pin),
    ("abi",.num t.abi),("nodeKinds",.num t.kindCount),("nodes",.num t.items.size),
    ("sourceSha256",.str (Hash.sha256HexBA src)),("sourceBytes",.num src.size),
    ("errors",.num errors),("missing",.num missing),("diagnostics",issues)])

private def replay (snap : Snapshot) (sha : String) : Except String (String × ByteArray × J) := do
  let some (.value ⟨.adt ty [],v⟩) := snap.get? (key sha) | throw "missing syntax archive"
  for (id,obj) in (if ty == tFile then typeObjects else types) do
    unless snap.get? id == some obj do throw "changed syntax archive schema"
  let (ext,bytes,report) ← if ty == tFile then do
      let (bytes,report) ← treeResult v
      pure ("nsyn",bytes,report)
    else if ty == metadataTy then renderMetadata v
    else throw "unsupported syntax archive type"
  unless Hash.sha256HexBA bytes == sha do throw "syntax archive digest mismatch"
  return (ext,bytes,report)

private def readTree (request : Request) (bytes : ByteArray) : IO (Except String SourceElaboration) := do
  let .ok t := decode bytes | return .error "invalid NSYN archive"
  let .ok _ := grammar t.grammar t.pin | return .error "unknown archive grammar or pin"
  unless t.base == 0 && encode t == bytes do return .error "noncanonical or nonzero-based archive"
  let .ok (errors,missing,_) := diagnostics t | return .error "unsupported NSYN structure"
  let .ok src := printE 64 t | return .error "invalid NSYN source ranges"
  let response ← request ("archive:" ++ t.grammar) src
  return do
    let data ← response
    let (e,p) ← readNum data 0
    let (m,p) ← readNum data p
    unless e == errors && m == missing && data.extract p data.size == bytes do
      throw "exporter disagrees with archive or diagnostics"
    let some v := fileOfTree t "" "" | throw "unsupported NSYN tree"
    unless (← treeResult v).1 == bytes do throw "NSYN model readback changed"
    return {
      objects := typeObjects ++ [(key (Hash.sha256HexBA bytes),.value ⟨.adt tFile [],v⟩)]
      level := .meaning
      reason := s!"{t.pin}: regenerated parser archive with {e} ERROR, {m} MISSING nodes. Source behavior unverified"}

private def readMetadata (request : Request) (ext : String) (bytes : ByteArray) :
    IO (Except String SourceElaboration) := do
  let result ← show IO (Except String DataVal) from do
    if ext == "kinds" then
      let header ← request "identify-kinds" bytes
      return do
        let some text := String.fromUTF8? (← header) | throw "invalid grammar name"
        return .con metadataTy 1 [← description text,← kindRows bytes]
    let .ok rows := lines bytes | return .error "invalid grammar description file"
    let mut ds := #[]
    for line in rows do
      let .ok d := description line | return .error "unknown or invalid grammar description"
      let .con _ _ (.lit (.str tag) :: _) := d | return .error "missing grammar name"
      let .ok expected ← request ("describe:" ++ tag) ByteArray.empty
        | return .error "cannot regenerate grammar description"
      unless expected == line.toUTF8 do return .error "exporter disagrees with grammar description"
      ds := ds.push d
    return .ok (.con metadataTy 0 [SourceSeq.pack ds])
  return do
    let v ← result
    let (format,rendered,_) ← renderMetadata v
    unless ext == format && rendered == bytes do throw "grammar metadata readback changed"
    return {
      objects := types ++ [(key (Hash.sha256HexBA bytes),.value ⟨.adt metadataTy [],v⟩)]
      level := .meaning
      reason := "Typed grammar metadata verified against the pinned exporter and exact writer"}

def elaborator (request : Request) : SourceElaborator where
  name := "syntax-archive"
  claims
  read := fun _ path bytes => do
    let some ext := extensionOf path | return .error "missing syntax archive extension"
    if ext == "nsyn" then readTree request bytes else readMetadata request ext bytes
  writer := fun snap path sha => do
    guard (claims path && (snap.get? (key sha)).isSome)
    return do
      let (format,bytes,_) ← replay snap sha
      unless extensionOf path == some format do throw "wrong syntax archive format"
      return bytes

def methods : List ShellMethod :=
  [("syntax.archive","Read a checked parser archive, diagnostics or grammar table by sha256.",
    fun sv p => pure do
      let some sha := Repo.param? p "sha256" | Repo.errOf Api.eParams "sha256 is required"
      let some snap := Repo.headSnapshot sv | Repo.errOf Api.eNotFound "missing snapshot"
      ((replay snap sha).map (·.2.2)).mapError (fun m => (Api.eRejected,m,.null)))]

end NoemaDist.Archive
