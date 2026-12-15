import Lean.Data.Json
import Noema.Layer1.SourceSeq
import Noema.Ingest.Repo
import Noema.Query.Link

/-! The checked project's complete syntax trees. Each branch records its compiler
kind and arity in preorder. A terminal owns its leading trivia. The EOF terminal
owns the last trivia of the file. Separate constructors distinguish canonical
spellings from spellings whose decoded UTF-16 value differs from the source. -/
namespace TypeScriptPlugin.ProjectSource
open Noema Noema.Layer1
private abbrev J := Lean.Json
private def triviaId := "ts.project.Trivia"
private def nodeId := "ts.project.Node"
private def fileId := "ts.project.File"
private def triviaTags := ["space","line","block","shebang"]
private def forms := ["fixed","word","single","double","spelled","eof"]
private def triviaTy := SourceSeq.ty (.adt triviaId [])
private def types : List (ObjId × SemObject) :=
  [SourceSeq.object,(triviaId,.type ⟨0,triviaTags.map fun n => ⟨n,[.str]⟩⟩),
   (nodeId,.type ⟨0, [⟨"Branch",[.str,.int]⟩] ++ (forms.map fun n => ⟨n,[.str,.str,.str,triviaTy]⟩)⟩),
   (fileId,.type ⟨0,[⟨"File",[.str,SourceSeq.ty (.adt nodeId [])]⟩]⟩)]

private def encodeNode (j : J) : Except String DataVal := do
  match ← j.getArr? with
  | #[k,count] => return .con nodeId 0 [strD (← k.getStr?),natD (← count.getNat?)]
  | #[k,tag,v,s,t] =>
    let some i := forms.idxOf? (← tag.getStr?) | throw "unknown terminal form"
    let trivia ← (← t.getArr?).mapM fun row => do
      let #[role,payload] ← row.getArr? | throw "invalid TypeScript trivia"
      let some which := triviaTags.idxOf? (← role.getStr?) | throw "unknown TypeScript trivia"
      return DataVal.con triviaId which [strD (← payload.getStr?)]
    return .con nodeId (i+1) [strD (← k.getStr?),strD (← v.getStr?),strD (← s.getStr?),SourceSeq.pack trivia]
  | _ => throw "invalid TypeScript syntax node"

private def fileParts (o : SemObject) : Except String (String × List DataVal) := do
  let .value ⟨_,.con ty 0 [.lit (.str sk),tree]⟩ := o | throw "invalid TypeScript file"
  unless ty == fileId do throw "unexpected TypeScript file object type"
  let some ns := SourceSeq.unpack tree | throw "invalid TypeScript node sequence"
  return (sk,ns)

private structure Printed where
  scriptKind : String
  rows : Array J
  text : String
  tokens : Array Query.Tok

private def advance (p : Nat × Nat) (s : String) : Nat × Nat :=
  s.foldl (fun (line,column) c => if c == '\n' then (line+1,1) else (line,column+c.utf8Size)) p

private def parts (o : SemObject) (withRows withTokens : Bool) : Except String Printed := do
  let (sk,nodes) ← fileParts o
  let mut needed := 1
  let mut rows := #[]
  let mut out := ""
  let mut eof := false
  let mut pos := (1,1)
  let mut tokens := #[]
  for n in nodes do
    if needed == 0 || eof then throw "nodes after end of TypeScript tree"
    needed := needed - 1
    match n with
    | .con _ 0 [.lit (.str k),count] =>
      let some arity := natOf? count | throw "invalid TypeScript branch arity"
      needed := needed + arity
      if withRows then rows := rows.push (.arr #[.str k,Lean.toJson arity])
    | .con _ (i+1) [.lit (.str k),.lit (.str v),.lit (.str spelling),trivia] =>
      let some form := forms[i]? | throw "invalid TypeScript terminal"
      let some ts := SourceSeq.unpack trivia | throw "invalid leading trivia"
      let mut leading := #[]
      for t in ts do
        let .con _ tag [.lit (.str s)] := t | throw "invalid trivia value"
        let some role := triviaTags[tag]? | throw "unknown trivia constructor"
        let printed ← match role with
          | "space" => pure s
          | "line" => pure ("//" ++ s)
          | "block" => pure ("/*" ++ s ++ "*/")
          | "shebang" => pure ("#!" ++ s)
          | _ => throw "unknown trivia"
        out := out ++ printed
        if withTokens then pos := advance pos printed
        if withRows then leading := leading.push (.arr #[.str role,.str s])
      unless spelling.isEmpty || form == "spelled" do throw "unexpected literal spelling"
      let token ← match form with
        | "word" | "fixed" => pure v
        | "single" => pure ("'" ++ v ++ "'")
        | "double" => pure ("\"" ++ v ++ "\"")
        | "spelled" => pure spelling
        | "eof" => do
          unless v.isEmpty && needed == 0 do throw "invalid EOF"
          pure ""
        | _ => throw "unknown terminal"
      eof := form == "eof"
      if withTokens && !token.isEmpty then
        let finish := advance pos token
        tokens := tokens.push ⟨k,token,pos.1,pos.2,finish.1,finish.2⟩
        pos := finish
      out := out ++ token
      if withRows then rows := rows.push (.arr #[.str k,.str form,.str v,.str spelling,.arr leading])
    | _ => throw "malformed TypeScript node"
  unless needed == 0 && eof do throw "incomplete TypeScript tree"
  return ⟨sk,rows,out,tokens⟩

def decode (path : String) (o : SemObject) (withRows : Bool) : Except String J := do
  let printed ← parts o withRows false
  let source : List (String × J) := [("path",.str path),("rendered",.str printed.text)]
  let model : List (String × J) := if withRows then [("scriptKind",.str printed.scriptKind),("nodes",.arr printed.rows)] else []
  return Lean.Json.mkObj (source ++ model)

structure Encoded where
  objects : List (ObjId × SemObject)
  texts : Std.HashMap String String
  tokens : Array (String × Array Query.Tok)

def encode (envelope : J) : Except String Encoded := do
  let project ← envelope.getObjValAs? String "project"
  unless !project.isEmpty && project.toList.all (fun c => c.isAlphanum || ['_','-','.'].contains c) do
    throw "invalid TypeScript project name"
  let mut texts := {}
  let mut tokens := #[]
  let mut objects := types.toArray
  let expected ← envelope.getObjVal? "expected"
  for f in ← (← envelope.getObjVal? "files").getArr? do
    let p ← f.getObjValAs? String "path"
    unless Noema.Ingest.safePath p && !p.contains ':' && !texts.contains p do throw s!"invalid or duplicate TypeScript project path {p}"
    let sk ← f.getObjValAs? String "scriptKind"
    let ns ← (← (← f.getObjVal? "nodes").getArr?).mapM encodeNode
    let obj := SemObject.value ⟨.adt fileId [],.con fileId 0 [strD sk,SourceSeq.pack ns]⟩
    let printed ← parts obj false true
    unless Hash.sha256HexBA printed.text.toUTF8 == (← expected.getObjValAs? String p) do
      throw s!"TypeScript writer differs from the proposed source at {p}"
    texts := texts.insert p printed.text
    tokens := tokens.push (p,printed.tokens)
    objects := objects.push ("ts.project.file:" ++ project ++ ":" ++ p,obj)
  return ⟨objects.toList,texts,tokens⟩

end TypeScriptPlugin.ProjectSource
