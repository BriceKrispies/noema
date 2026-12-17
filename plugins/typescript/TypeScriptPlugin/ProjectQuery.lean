import Lean.Data.Json
import Noema.Api.Json
import Noema.Query.Model
import Noema.Query.CallSites

/-! Publish project-local compiler symbols, references, inferred types and
resolved signatures into the ordinary cross-language query graph. -/
namespace TypeScriptPlugin.ProjectQuery
open Noema Noema.Layer1 Noema.Query
abbrev J := Lean.Json
abbrev Pos := Nat × Nat
abbrev Positions := Std.HashMap Pos (Pos × Nat)
private def dialect := "ts-project"
private def symbolTy := "ts.project.Symbol"
def fileKey (project path : String) := "ts.project.file:" ++ project ++ ":" ++ path

def validName (s : String) : Bool :=
  !s.isEmpty && s.toList.all (fun c => c.isAlphanum || ['.','_','-'].contains c) && s != "." && s != ".."

private structure At where
  file : String
  startPos : Pos
  endPos : Pos

private def atOf (j : J) : Except String At := do
  let file ← j.getObjValAs? String "file"
  let span ← j.getObjValAs? (List Nat) "span"
  let [sl,sc,el,ec] := span | throw "expected four TypeScript span coordinates"
  unless sl > 0 && sc > 0 && el > 0 && ec > 0 && (sl < el || (sl == el && sc <= ec)) do
    throw s!"invalid TypeScript span in {file}"
  return ⟨file,(sl,sc),(el,ec)⟩

/-- TypeScript counts UTF-16 code units and four kinds of line break. The shared
graph counts UTF-8 bytes and LF. Only materialize requested character boundaries. -/
private def convert (text : String) (wanted : Std.HashSet Pos) : Except String Positions := do
  let mut sl := 1
  let mut sc := 1
  let mut bl := 1
  let mut bc := 1
  let mut offset := 0
  let mut result : Positions := {}
  let mut precedingCR := false
  for c in text.toSlice do
    if precedingCR && c != '\n' then
      sl := sl + 1
      sc := 1
    if wanted.contains (sl,sc) then result := result.insert (sl,sc) ((bl,bc),offset)
    precedingCR := c == '\r'
    if c == '\n' || c.toNat == 0x2028 || c.toNat == 0x2029 then
      sl := sl + 1
      sc := 1
    else sc := sc + (if c.toNat > 0xffff then 2 else 1)
    if c == '\n' then
      bl := bl + 1
      bc := 1
    else bc := bc + c.utf8Size
    offset := offset + c.utf8Size
  if precedingCR then
    sl := sl + 1
    sc := 1
  if wanted.contains (sl,sc) then result := result.insert (sl,sc) ((bl,bc),offset)
  unless result.size == wanted.size do throw "TypeScript span is outside the source or splits a surrogate pair"
  return result

private def site (p : String) (positions : Std.HashMap String Positions) (a : At) : Except String Site := do
  let some ps := positions[a.file]? | throw s!"missing TypeScript source {a.file}"
  let some ((sl,sc),_) := ps[a.startPos]? | throw "missing checked span start"
  let some ((el,ec),_) := ps[a.endPos]? | throw "missing checked span end"
  return ⟨fileKey p a.file,a.file,sl,sc,el,ec⟩

private def nonempty (j : J) (k : String) : Except String String := do
  let s ← j.getObjValAs? String k
  if s.isEmpty then throw s!"empty compiler field {k}"
  return s

private def scope (p : String) := dialect ++ ":" ++ p ++ ":"

private def symbolRelations := ["calls","references","reads","writes","exports","exports-value","exports-type",
  "export-binding","binding-target","signature","type-declaration","index-signature",
  "return-field","value-field","left-binding","right-binding"]
private def textRelations := ["type","export-name","constant","type-member","binding-name","export-space",
  "import-form","import-usage","import-module","checker-property","checker-symbol-property","checker-property-count",
  "index-key-type","index-value-type","signature-count","signature-return-type",
  "field-path","field-type","binary-operator"]

/-- Only the named project's products can be removed or replaced on its next
commit. Standard schemas are shared and checked for identical contents. -/
def owned (project id : String) : Bool :=
  id == "coherent.seal:ts:" ++ project ||
  id == "ts.runtime.index:" ++ project ||
  ["ts.runtime:", "ts.runtime.construct:", "l2.link:ts-runtime:", "l2.up:ts-runtime:",
   "q.fact:translation:ts-runtime:", "q.fact:dependency:ts-runtime:", "q.fact:effect:ts-runtime:",
   "q.fact:origin:ts-runtime:"].any (fun p => id.startsWith (p ++ project ++ ":")) ||
  id == Noema.Query.CallSites.key project ||
  ["ts.project.file:" ++ project ++ ":", "ts.project.symbol:" ++ project ++ ":",
    "ts.project.constant:" ++ project ++ ":", "q.tokens:" ++ project ++ ":",
    "l2.link:" ++ scope project, "q.source:ts.project.file:" ++ project ++ ":"].any (id.startsWith ·) ||
  (symbolRelations ++ textRelations).any (fun rel =>
    ["q.fact:","q.unknown:"].any (fun k => id.startsWith (k ++ rel ++ ":" ++ scope project)))

private def literal (kind value : String) : Except String Noema.Lit := do
  match kind with
  | "string" => return .str value
  | "boolean" =>
    if value == "true" then return .bool true
    if value == "false" then return .bool false
    throw "invalid compiler boolean literal"
  | "f64" =>
    unless value.length == 16 do throw "expected sixteen hexadecimal digits for a float64"
    let mut bits := 0
    for c in value.toSlice do
      unless ('0' <= c && c <= '9') || ('a' <= c && c <= 'f') do throw "invalid float64 hex digit"
      let some nibble := Noema.Json.hexVal c | throw "invalid float64 hex digit"
      bits := bits * 16 + nibble
    return .f64 bits.toUInt64
  | _ => throw s!"unsupported compiler constant type {kind}"

def objects (p : String) (files : Std.HashMap String String) (query : J) :
    Except String (List (ObjId × SemObject)) := do
  unless validName p do throw "invalid TypeScript project name"
  let symbols ← query.getObjValAs? (Array J) "symbols"
  let facts ← query.getObjValAs? (Array J) "facts"
  let table := (query.getObjVal? "identifierCalls").toOption
  let calls ← match table with
    | some doc => doc.getObjValAs? (Array J) "calls"
    | none => pure #[]
  let mut wanted : Std.HashMap String (Std.HashSet Pos) := {}
  for row in symbols ++ facts ++ calls do
    let a ← atOf row
    unless files.contains a.file do throw s!"unknown TypeScript project file {a.file}"
    wanted := wanted.insert a.file (((wanted.getD a.file {}).insert a.startPos).insert a.endPos)
  let mut positions : Std.HashMap String Positions := {}
  for (path,points) in wanted.toList do
    let some text := files[path]? | throw s!"missing project file {path}"
    positions := positions.insert path (← (convert text points).mapError (fun e => path ++ ": " ++ e))
  let mut names : Std.HashMap String String := {}
  let mut symbolFiles : Std.HashMap String String := {}
  let mut out := (Noema.Layer2.typeObjects ++ Noema.Query.typeObjects ++ [
    (symbolTy,SemObject.type ⟨0,[⟨"Symbol",[.str,.str,.str,.str]⟩]⟩)]).toArray
  for s in symbols do
    let id ← nonempty s "id"
    let name ← nonempty s "name"
    let kind ← nonempty s "kind"
    if names.contains id then throw s!"duplicate project symbol {id}"
    let a ← site p positions (← atOf s)
    -- A length prefix separates an arbitrary compiler identity from its display name.
    let key := p ++ ":" ++ toString id.utf8ByteSize ++ ":" ++ id ++ ":" ++ name
    names := names.insert id (dialect ++ ":" ++ key)
    symbolFiles := symbolFiles.insert id a.file
    let v : DataVal := .con symbolTy 0 [strD id,strD name,strD kind,strD a.file]
    let link : Noema.Layer2.Link := ⟨dialect,kind,key,[.node a.site 3 a.sl a.sc a.el a.ec]⟩
    out := (out.push ("ts.project.symbol:" ++ key,.value ⟨.adt symbolTy [],v⟩)).push link.object
  if let some doc := table then
    unless (← doc.getObjValAs? Nat "version") == 1 do throw "unsupported TypeScript identifier call-site version"
    let mut entries := #[]
    let mut declarations : Std.HashSet String := {}
    for b in (← doc.getObjValAs? (Array J) "bindings") do
      let id ← nonempty b "declaration"
      let file ← nonempty b "file"
      let some declaration := names[id]? | throw s!"missing compiler binding {id}"
      unless symbolFiles[id]? == some file && !declarations.contains id do throw s!"invalid binding declaration {id}"
      declarations := declarations.insert id
      let target ← match b.getObjVal? "target" with
        | .error _ => pure ""
        | .ok j => do
          let raw ← j.getStr?
          let some t := names[raw]? | throw s!"missing compiler target {raw}"
          pure t
      entries := entries.push (Noema.Query.CallSites.binding file (← nonempty b "name") declaration target)
    let bytes := Std.HashMap.ofList (files.toList.map (fun (path,s) => (path,s.toUTF8)))
    let mut seen : Std.HashSet (String × Pos) := {}
    for call in calls do
      let at_ ← atOf call
      let some ps := positions[at_.file]? | throw "missing call-site file"
      let some (_,lo) := ps[at_.startPos]? | throw "missing call-site start"
      let some (_,hi) := ps[at_.endPos]? | throw "missing call-site end"
      let some source := bytes[at_.file]? | throw "missing call-site source"
      let written ← nonempty call "callee"
      unless at_.startPos.1 == at_.endPos.1 && source.extract lo hi == written.toUTF8 do
        throw s!"identifier call spelling differs from stored source in {at_.file}"
      if seen.contains (at_.file,at_.startPos) then throw "duplicate identifier call site"
      seen := seen.insert (at_.file,at_.startPos)
      let (known,evidence) ← match call.getObjVal? "target",call.getObjVal? "reason" with
        | .ok t,.error _ => do
          let raw ← t.getStr?
          let some target := names[raw]? | throw s!"missing identifier call binding {raw}"
          pure (true,target)
        | .error _,.ok _ => pure (false,← nonempty call "reason")
        | _,_ => throw "identifier call requires a binding or a reason"
      entries := entries.push (Noema.Query.CallSites.occurrence at_.file at_.startPos.1 at_.startPos.2
        written (← nonempty call "name") evidence known)
    out := (out.push Noema.Query.CallSites.schema).push (Noema.Query.CallSites.object p entries)
  for f in facts do
    let rel ← nonempty f "rel"
    unless symbolRelations.contains rel || textRelations.contains rel do throw s!"unsupported compiler relation {rel}"
    let src ← nonempty f "src"
    let some owner := names[src]? | throw s!"missing source symbol {src}"
    let a ← site p positions (← atOf f)
    let fact ← match f.getObjVal? "dst",f.getObjVal? "reason" with
      | .ok d,.error _ => do
        let dst ← d.getStr?
        let target ← if textRelations.contains rel then pure dst else do
          let some target := names[dst]? | throw s!"{rel}: missing target symbol {dst}"
          pure target
        pure (Fact.edge rel owner target "typescript-checker" a)
      | .error _,.ok r => do
        let reason ← r.getStr?
        if reason.isEmpty then throw "empty compiler unknown reason"
        let hint ← match f.getObjVal? "hint" with
          | .ok h => h.getStr?
          | .error _ => pure ""
        let target := (names[hint]?).getD (scope p ++ "*")
        let detail := if hint.isEmpty || names.contains hint then reason else reason ++ " (" ++ hint ++ ")"
        pure (Fact.unknown rel owner target detail a)
      | _,_ => throw "compiler fact needs exactly one of dst and reason"
    out := out.push fact.object
  let constants ← match query.getObjVal? "constants" with
    | .ok values => values.getArr?
    | .error _ => pure #[]
  let mut distinct : Std.HashSet String := {}
  for c in constants do
    let id ← nonempty c "symbol"
    unless names.contains id && !distinct.contains id do throw s!"unknown or duplicate compiler constant {id}"
    distinct := distinct.insert id
    let lit ← literal (← nonempty c "kind") (← c.getObjValAs? String "value")
    out := out.push ("ts.project.constant:" ++ p ++ ":" ++ id, .defn ⟨0,lit.ty,.lit lit⟩)
  return out.toList
end TypeScriptPlugin.ProjectQuery
