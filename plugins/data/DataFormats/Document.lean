import DataFormats.JsonSource
import DataFormats.Assignments
import DataFormats.RegistryManifest
import DataFormats.Checksum
import DataFormats.GitRules
import DataFormats.GitConfig
import DataFormats.TomlSource
import DataFormats.TsvStore
import DataFormats.Oracle
import Noema.Graph.DataEval
import Noema.Layer1.Plugin

/-! Checked data files (WG-6996). Config values are first-order Noema values,
with a separate exact source model. Replaying a document independently reads the
printed bytes and compares every key, number spelling, string and array element.
This establishes the data language, without interpreting an application's schema. -/
namespace DataFormats.Document
open Noema Noema.Layer1
open Noema.Json (J)

inductive Format where
  | json | jsonl | tsv | text | yaml | toml | sha256 | gitignore | gitattributes | assignments | manifest
  | gitconfig
  deriving BEq

def Format.name : Format → String
  | .json => "json" | .jsonl => "jsonl" | .tsv => "tsv" | .text => "text" | .yaml => "yaml"
  | .toml => "toml"
  | .sha256 => "sha256" | .gitignore => "gitignore" | .gitattributes => "gitattributes"
  | .assignments => "assignments" | .manifest => "manifest" | .gitconfig => "gitconfig"

def Format.all : List Format :=
  [.json,.jsonl,.tsv,.text,.yaml,.toml,.sha256,.gitignore,.gitattributes,.assignments,.manifest,.gitconfig]

def Format.ofPath (path : String) : Option Format := do
  -- Cargo specifies TOML for its lockfile. Other lock formats have no
  -- common grammar and must be claimed by their respective languages.
  let name := (path.splitOn "/").getLastD ""
  if name == "Cargo.lock" then return .toml
  if name == ".gitignore" then return .gitignore
  if name == ".gitattributes" then return .gitattributes
  -- git configuration syntax, wherever it appears under these names (WG-7309)
  if name == ".gitmodules" || name == ".gitconfig" then return .gitconfig
  match ← extensionOf path with
  | "json" => some .json
  | "jsonl" | "ndjson" => some .jsonl
  | "tsv" => some .tsv
  | "toml" => some .toml
  | "sha256" => some .sha256
  | "scene" => some .assignments
  | "manifest" => some .manifest
  | "yaml" | "yml" => some .yaml
  | "txt" => some .text
  | _ => none

private def endTy := "data.text.End"
private def endTypes : List (ObjId × SemObject) :=
  [(endTy,.type ⟨0,[⟨"None",[]⟩,⟨"LF",[]⟩,⟨"CRLF",[]⟩,⟨"CR",[]⟩]⟩)]

private def yamlLine := "data.yaml.Line"
private def yamlStyle := "data.yaml.Style"
private def yamlTypes : List (ObjId × SemObject) :=
  endTypes ++
  [(yamlStyle,.type ⟨0,[⟨"Plain",[]⟩,⟨"SingleQuoted",[]⟩,⟨"DoubleQuoted",[]⟩,
    ⟨"Literal",[.bool,SourceSeq.ty (.adt endTy [])]⟩]⟩),
   (yamlLine,.type ⟨0,[⟨"Trivia",[.str,.adt endTy []]⟩,
    ⟨"Field",[.adt yamlStyle [],.adt endTy []]⟩]⟩)]

def types (f : Format) := Oracle.valueTypes ++
  match f with
  | .json => JsonSource.types
  | .jsonl => JsonSource.Lines.types
  | .tsv => TsvStore.types
  | .toml => TomlSource.types
  | .sha256 => Checksum.types
  | .assignments => Assignments.types
  | .manifest => RegistryManifest.types
  | .gitignore | .gitattributes => GitRules.types
  | .gitconfig => GitConfig.types
  | .text => endTypes
  | .yaml => yamlTypes

def key (f : Format) (sha : String) := "data.value:" ++ f.name ++ ":" ++ sha

def sourceKey (f : Format) (sha : String) :=
  match f with
  | .json => "data.json.source:" ++ sha
  | .jsonl => "data.json.lines:" ++ sha
  | .tsv => "tsv.source:" ++ sha
  | .toml => "data.toml.source:" ++ sha
  | .sha256 => "data.sha256.source:" ++ sha
  | .assignments => "data.assignments.source:" ++ sha
  | .manifest => "data.registry.source:" ++ sha
  | .gitignore | .gitattributes => "data.git.source:" ++ f.name ++ ":" ++ sha
  | .gitconfig => "data.gitconfig.source:" ++ sha
  | .text => "data.text.endings:" ++ sha
  | .yaml => "data.yaml.layout:" ++ sha

/-- CR, LF and CRLF are layout. Every other Unicode scalar, including U+FEFF,
is content. No phantom row after a final newline. -/
def readText (b : ByteArray) : Except String (ValueDecl × Value) := do
  let some s := String.fromUTF8? b | throw "invalid UTF-8 text"
  let mut endings := #[]
  let mut rows := #[]
  let mut line := ""
  let mut cr := false
  for c in s do
    if cr then
      rows := rows.push (Value.str line)
      endings := endings.push (DataVal.con endTy (if c == '\n' then 2 else 3) [])
      line := ""
      cr := false
      if c == '\n' then continue
    if c == '\r' then cr := true
    else if c == '\n' then
      rows := rows.push (Value.str line)
      endings := endings.push (DataVal.con endTy 1 [])
      line := ""
    else line := line.push c
  if cr || !line.isEmpty then
    rows := rows.push (Value.str line)
    endings := endings.push (DataVal.con endTy (if cr then 3 else 0) [])
  return (⟨SourceSeq.ty (.adt endTy []),SourceSeq.pack endings⟩,.arr rows.toList)

def writeText (v : ValueDecl) (content : Value) : Option ByteArray := do
  let .arr lines := content | none
  let endings ← SourceSeq.unpack v.val
  guard (lines.length == endings.length)
  let mut result := ""
  for line in lines, ending in endings do
    let .str s := line | none
    let .con _ k [] := ending | none
    let eol ← ["","\n","\r\n","\r"][k]?
    result := result ++ s ++ eol
  return result.toUTF8

/-! A block YAML dialect. The writer derives keys, sequence dashes, scalar
values and literal bodies from the semantic value. Only trivia, quote styles
and endings survive as layout. The independent YAML 1.1 resolver must agree,
including for strings that resemble nulls, booleans or numbers. -/

private def identifier (s : String) : Bool :=
  s.toList.head?.any (fun c => c.isAlpha || c == '_') &&
    s.toList.all (fun c => c.isAlphanum || ['_', '-', '.'].contains c)

private def yamlScalar (s : String) : Except String (Value × DataVal) := do
  let style := fun n => DataVal.con yamlStyle n []
  if s.startsWith "\"" then
    let .ok (.str text) := Noema.Json.parse s | throw "invalid YAML double-quoted string"
    unless Noema.Json.quote text == s do throw "noncanonical YAML escape"
    return (.str text,style 2)
  if s.startsWith "'" && s.endsWith "'" && s.length ≥ 2 then
    let text := ((s.drop 1).dropEnd 1).toString.replace "''" "'"
    unless text.replace "'" "''" == ((s.drop 1).dropEnd 1).toString do throw "unpaired YAML quote"
    return (.str text,style 1)
  if s == "true" || s == "false" then return (.bool (s == "true"),style 0)
  if s == "null" then return (.null,style 0)
  if let some n := s.toInt? then
    unless toString n == s do throw "noncanonical YAML integer"
    return (.num s,style 0)
  unless identifier s do throw "unsupported YAML scalar or collection"
  return (.str s,style 0)

private def readYaml (b : ByteArray) : Except String (ValueDecl × Value) := do
  let (ends,.arr lines) ← readText b | throw "invalid YAML encoding"
  for line in lines do
    let .str s := line | throw "invalid YAML text"
    for c in s do
      let u := c.toNat
      if (u < 32 && u != 9) || (127 ≤ u && u ≤ 159) ||
          [0x2028,0x2029,0xFEFF,0xFFFE,0xFFFF].contains u then
        throw "unsupported YAML control character, byte order mark or line break"
  let some eols := SourceSeq.unpack ends.val | throw "invalid YAML line endings"
  let rows := (lines.zip eols).toArray
  let mut layout := #[]
  let mut docs := #[]
  let mut fields := #[]
  let mut sequence := false
  let mut next := 0
  for i in [:rows.size] do
    if i < next then continue
    let some (.str line,eol) := rows[i]? | throw "missing YAML line"
    if line.trimAscii.isEmpty || line.trimAsciiStart.startsWith "#" then
      layout := layout.push (DataVal.con yamlLine 0 [strD line,eol])
      continue
    if line.startsWith "- " then
      unless fields.isEmpty || sequence do throw "mixed YAML block forms"
      sequence := true
      if !fields.isEmpty then
        docs := docs.push (Value.obj fields.toList)
        fields := #[]
    else if sequence && !line.startsWith "  " then throw "expected YAML sequence item or field"
    let body := if sequence then (line.drop 2).toString else line
    let key := (body.takeWhile (· != ':')).toString
    unless identifier key && body.startsWith (key ++ ": ") do throw "expected a scalar YAML field"
    let s := (body.drop (key.length+2)).toString
    let (value,style) ← if s == "|" || s == "|-" then do
      let indent := if sequence then "    " else "  "
      let mut parts := #[]
      let mut breaks := #[]
      for j in [i+1:rows.size] do
        let some (.str part,br) := rows[j]? | throw "missing YAML literal line"
        unless part.startsWith indent do break
        let content := (part.drop indent.length).toString
        if content.trimAscii.isEmpty then throw "blank indented YAML literal line"
        parts := parts.push content
        breaks := breaks.push br
      if parts.isEmpty then throw "empty YAML literal block"
      let strip := s == "|-"
      if !strip && breaks.back? == some (.con endTy 0 []) then throw "unterminated clipped literal"
      let text := "\n".intercalate parts.toList ++ (if strip then "" else "\n")
      pure (Value.str text,DataVal.con yamlStyle 3 [.lit (.bool strip),SourceSeq.pack breaks])
    else yamlScalar s
    if let .con _ 3 [_,bodyEnds] := style then
      let some bs := SourceSeq.unpack bodyEnds | throw "invalid YAML body endings"
      next := i + 1 + bs.length
    fields := fields.push (Key.str key,value)
    layout := layout.push (DataVal.con yamlLine 1 [style,eol])
  if fields.isEmpty then throw "expected a block mapping or a sequence of block mappings"
  let last := Value.obj fields.toList
  let result := if sequence then Value.arr (docs.push last).toList else last
  return (⟨SourceSeq.ty (.adt yamlLine []),SourceSeq.pack layout⟩,result)

private def yamlEnd : DataVal → Option String
  | .con _ 0 [] => some ""
  | .con _ 1 [] => some "\n"
  | .con _ 2 [] => some "\r\n"
  | _ => none

private def writeYaml (v : ValueDecl) (content : Value) : Option ByteArray := do
  let (sequence,docs) := match content with
    | .arr xs => (true,xs)
    | _ => (false,[content])
  let mut fields := #[]
  for doc in docs do
    let .obj pairs := doc | none
    let mut first := true
    for (k,x) in pairs do
      let .str key := k | none
      let lead := if !sequence then "" else if first then "- " else "  "
      fields := fields.push (lead ++ key ++ ": ",x)
      first := false
  let mut i := 0
  let mut text := ""
  for row in ← SourceSeq.unpack v.val do
    match row with
    | .con _ 0 [.lit (.str line),eol] =>
      guard (line.trimAscii.isEmpty || line.trimAsciiStart.startsWith "#")
      text := text ++ line ++ (← yamlEnd eol)
    | .con _ 1 [style,eol] =>
      let (lead,x) ← fields[i]?
      i := i+1
      text := text ++ lead
      let nl ← yamlEnd eol
      match style,x with
      | .con _ 0 [],.str s | .con _ 0 [],.num s => text := text ++ s ++ nl
      | .con _ 0 [],.bool b => text := text ++ toString b ++ nl
      | .con _ 0 [],.null => text := text ++ "null" ++ nl
      | .con _ 1 [],.str s => text := text ++ "'" ++ s.replace "'" "''" ++ "'" ++ nl
      | .con _ 2 [],.str s => text := text ++ Noema.Json.quote s ++ nl
      | .con _ 3 [.lit (.bool strip),ends],.str s =>
        text := text ++ (if strip then "|-" else "|") ++ nl
        let lines := (if strip then s else (s.dropEnd 1).toString).splitOn "\n"
        let breaks ← SourceSeq.unpack ends
        guard (lines.length == breaks.length)
        for line in lines,br in breaks do
          text := text ++ (if sequence then "    " else "  ") ++ line ++ (← yamlEnd br)
      | _,_ => none
    | _ => none
  guard (i == fields.size)
  return text.toUTF8

private def read : Format → ByteArray → Except String (ValueDecl × Value)
  | .json => JsonSource.readDocument
  | .jsonl => JsonSource.Lines.readDocument
  | .tsv => TsvStore.readDocument
  | .toml => TomlSource.readDocument
  | .sha256 => Checksum.readDocument
  | .assignments => Assignments.readDocument
  | .manifest => RegistryManifest.readDocument
  | .gitignore => GitRules.readDocument false
  | .gitattributes => GitRules.readDocument true
  | .gitconfig => GitConfig.readDocument
  | .text => readText
  | .yaml => readYaml

/-- Noema's separate RPC JSON decoder accepts integer tokens. Supply it a
lossless number table: replace each numeric token outside strings with its slot,
preserving number vs string, exponent spelling, negative zero and precision.
The source decoder already validates the RFC 8259 number grammar. -/
private def numbered (b : ByteArray) : Except String (J × Array String) := do
  let mut start := 0
  let mut next := 0
  let mut buf := ByteArray.empty
  let mut nums := #[]
  for i in [:b.size] do
    if i < next then continue
    let c := Noema.Json.byteAt b i
    if c == 34 then
      let .ok _ j := Noema.Json.parseStrBodyB b "" (i+1) (i+1) | throw "invalid JSON string"
      next := j
    else if c == 45 || (48 ≤ c && c ≤ 57) then
      let mut j := i
      for k in [i:b.size] do
        unless Json.isNumC (Char.ofNat (Noema.Json.byteAt b k).toNat) do break
        j := k + 1
      let raw := Noema.Json.sliceStr b i j
      unless Json.isJsonNumber raw.toList do throw "invalid JSON number"
      buf := (buf.append (b.extract start i)).append (toString nums.size).toUTF8
      nums := nums.push raw
      start := j
      next := j
  let some s := String.fromUTF8? (buf.append (b.extract start b.size)) | throw "invalid UTF-8 JSON"
  return (← Noema.Json.parse s,nums)

private def restore (nums : Array String) : Nat → J → Option Value
  | 0,_ => none
  | _+1,.null => some .null
  | _+1,.bool b => some (.bool b)
  | _+1,.num i => do
    guard (i ≥ 0)
    return .num (← nums[i.toNat]?)
  | _+1,.str s => some (.str s)
  | n+1,.arr xs => return .arr (← xs.mapM (restore nums n))
  | n+1,.obj xs => do
    let pairs ← xs.mapM fun (k,v) => do
      return (Key.str k,← restore nums n v)
    return .obj pairs

def jsonReference (b : ByteArray) : Except String Value := do
  let (j,nums) ← numbered b
  let some v := restore nums 258 j | throw "invalid decoded number or nesting"
  return v

/-- Independent byte scanner for tabular or line-oriented text. The source
decoder splits Unicode strings, whereas this one decodes bounded UTF-8 slices. -/
private def scan (table : Bool) (b : ByteArray) : Except String Value := do
  let mut start := if table && b.extract 0 3 == ByteArray.mk #[239,187,191] then 3 else 0
  let mut rows := #[]
  let mut cells := #[]
  for i in [:b.size+1] do
    if i < start then continue
    let c := b[i]?
    let tab := table && c == some 9
    if !tab && c.isSome && c != some 10 && c != some 13 then continue
    if c.isNone && i == start && cells.isEmpty then break
    let some s := String.fromUTF8? (b.extract start i) | throw "invalid UTF-8 cell"
    start := i+1
    if table then cells := cells.push (Value.str s)
    if tab then continue
    if c == some 13 then
      if b[start]? == some 10 then start := start+1
      else if table then throw "unexpected carriage return in TSV"
    rows := rows.push (if table then Value.arr cells.toList else Value.str s)
    cells := #[]
  return .arr rows.toList

private def reference (f : Format) (b : ByteArray) : Except String Value := do
  match f with
  | .text => scan false b
  | .sha256 => Checksum.reference b
  | .assignments => Assignments.reference b
  | .manifest => RegistryManifest.reference b
  | .gitignore | .gitattributes => GitRules.reference b
  | .gitconfig => GitConfig.reference b
  | .toml =>
    let some s := String.fromUTF8? b | throw "invalid TOML encoding"
    Toml.decodeDocument s
  | .yaml =>
    let some s := String.fromUTF8? b | throw "invalid YAML encoding"
    Yaml.decode s
  | .tsv => scan true b
  | .json => jsonReference b
  | .jsonl =>
    let some s := String.fromUTF8? b | throw "invalid UTF-8 JSON Lines"
    let parts := s.splitOn "\n"
    let lines := if s.isEmpty || s.endsWith "\n" then parts.dropLast else parts
    return .arr (← lines.mapM fun line => jsonReference line.toUTF8)

private def lower (value : Value) : Except String ValueDecl := do
  let some d := Oracle.encode 260 value | throw "document exceeds value depth"
  return ⟨.adt Oracle.valueId [],d⟩

def objects (f : Format) (b : ByteArray) : Except String (List (ObjId × SemObject)) := do
  let (source,v) ← read f b
  let d ← lower v
  let sha := Hash.sha256HexBA b
  return types f ++ [(sourceKey f sha,.value source),(key f sha,.value d)]

/-- Verify the layer-3 value, source facts and independent read on every
print or query. A failed comparison invalidates the entire document. -/
def replay (f : Format) (snap : Snapshot) (sha : String) : Except String (ByteArray × Value) := do
  let some (.value source) := snap.get? (sourceKey f sha) | throw "missing data source model"
  let some (.value d) := snap.get? (key f sha) | throw "missing semantic data value"
  for (id,ty) in types f do
    unless snap.get? id == some ty do throw s!"changed data schema {id}"
  let prog := (Snapshot.ofList (types f)).toProgram
  unless DataVal.check prog d.ty d.val && DataVal.check prog source.ty source.val do
    throw "malformed document or data value"
  let some value := Oracle.decode 260 d.val | throw "invalid configuration value"
  let some b := (match f with
    | .json => JsonSource.write source
    | .jsonl => JsonSource.Lines.write source
    | .tsv => TsvStore.write source
    | .toml => TomlSource.write source
    | .sha256 => Checksum.write source
    | .assignments => Assignments.write source
    | .manifest => RegistryManifest.write source
    | .gitignore | .gitattributes => GitRules.write source
    | .gitconfig => GitConfig.write source
    | .yaml => writeYaml source value
    | .text => writeText source value) | throw "invalid data layout"
  unless Hash.sha256HexBA b == sha do throw "data writer output differs from the Git blob"
  let (again,v) ← read f b
  unless again == source && (← lower v) == d do throw "source model and data value disagree"
  unless (← lower (← reference f b)) == d do throw "independent data decoder disagrees"
  return (b,value)

/-- A bounded response, even for a large document. Navigate an array by index
and an object by key. Numbers are exact text, distinct from strings. -/
def query (value : Value) (path : List J) : Except String J := do
  let mut v := value
  for part in path do
    match v,part with
    | .obj fields,k =>
      let wanted ← match k with
        | .str s => pure (Key.str s)
        | .bool b => pure (.bool b)
        | .null => pure .null
        | .obj [("number",.str n)] => pure (.num n)
        | _ => throw "expected a string, boolean, null or tagged number key"
      let some (_,item) := fields.find? (fun (key,_) => key == wanted) | throw "unknown key"
      v := item
    | .arr items,.num n =>
      if n < 0 then throw "negative index"
      let some item := items[n.toNat]? | throw s!"index out of range {n}"
      v := item
    | _,_ => throw "expected a string key for objects or an integer index for arrays"
  let scalar := fun k x => J.obj [("kind",.str k),("value",x)]
  match v with
  | .null => return scalar "null" .null
  | .bool b => return scalar "bool" (.bool b)
  | .str s => return scalar "string" (.str s)
  | .num s => return scalar "number" (.str s)
  | .arr items => return .obj [("kind",.str "array"),("length",.num items.length)]
  | .obj fields =>
    let keys := fields.map fun (k,_) => match k with
      | .str s => J.str s
      | .bool b => .bool b
      | .null => .null
      | .num n => .obj [("number",.str n)]
    return .obj [("kind",.str "object"),("keys",.arr keys)]

end DataFormats.Document
