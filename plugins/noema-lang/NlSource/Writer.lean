import Noema.Lang.Gate
import Noema.Lib.Stdlib
import NoemaShell.Repo
import Noema.Lang.Print
import NoemaShell.Plugin
import Noema.Layer1.SourceSeq
import Noema.Layer1.Model
import Noema.Graph.Hash
import NlSource.Analysis

/-! An exact writer for Noema files with one canonically spelled clause per
nonempty line. Clauses are parsed with the language's own reader. The stored
values contain structured terms, line order and line endings. A rejected
program can still be written and submitted to the original checker. -/
namespace NlSource
open Noema Noema.Lang Noema.Layer1

private def termId := "nl.source.Term"
private def lineId := "nl.source.Line"
private def fileId := "nl.source.File"
private def endId := "nl.source.End"
private abbrev listTy := Noema.Layer1.SourceSeq.ty
private def termTy : Ty := .adt termId []
private def lineTy : Ty := .adt lineId []

def types : List (ObjId × SemObject) :=
  [Noema.Layer1.SourceSeq.object,
   (termId, .type ⟨0, [⟨"Atom", [.str]⟩, ⟨"Integer", [.int]⟩, ⟨"String", [.str]⟩,
     ⟨"Apply", [.str, listTy termTy]⟩, ⟨"List", [listTy termTy]⟩]⟩),
   (endId, .type ⟨0, [⟨"NoNewline", []⟩, ⟨"LF", []⟩, ⟨"CRLF", []⟩]⟩),
   (lineId, .type ⟨0, [⟨"Blank", [.adt endId []]⟩, ⟨"Clause", [termTy, .adt endId []]⟩]⟩),
   (fileId, .type ⟨0, [⟨"File", [listTy lineTy]⟩]⟩)]

private def listD (xs : List DataVal) : DataVal :=
  Noema.Layer1.SourceSeq.pack xs.toArray

private abbrev unlist := Noema.Layer1.SourceSeq.unpack

private partial def encode : Term → DataVal
  | .atom _ s => .con termId 0 [strD s]
  | .num _ n => .con termId 1 [.lit (.int n)]
  | .str _ s => .con termId 2 [strD s]
  | .app _ f xs => .con termId 3 [strD f, listD (xs.map encode)]
  | .list _ xs => .con termId 4 [listD (xs.map encode)]

private partial def decode : DataVal → Option Term
  | .con _ 0 [.lit (.str s)] => some (.atom {} s)
  | .con _ 1 [.lit (.int n)] => some (.num {} n)
  | .con _ 2 [.lit (.str s)] => some (.str {} s)
  | .con _ 3 [.lit (.str f), xs] => return .app {} f (← (← unlist xs).mapM decode)
  | .con _ 4 [xs] => return .list {} (← (← unlist xs).mapM decode)
  | _ => none

private def clauseText (t : Term) := (renderClause t).dropEnd 1 |>.toString

def read (bytes : ByteArray) : Except String DataVal := do
  let some src := String.fromUTF8? bytes | throw "expected UTF-8"
  let parts := (src.splitOn "\n").toArray
  let mut rows := #[]
  for h : i in [:parts.size] do
    let raw := parts[i]
    let last := i + 1 == parts.size
    if last && raw.isEmpty then break
    let crlf := !last && raw.endsWith "\r"
    let line := if crlf then (raw.dropEnd 1).toString else raw
    let ending := DataVal.con endId (if last then 0 else if crlf then 2 else 1) []
    if line.isEmpty then
      rows := rows.push (.con lineId 0 [ending])
    else
      let ts ← (parseSurface line).mapError fun e => s!"line {i+1}: {e.render}"
      let #[t] := ts | throw s!"line {i+1}: expected one complete clause"
      unless clauseText t == line do throw s!"line {i+1}: clause needs additional layout or spelling facts"
      rows := rows.push (.con lineId 1 [encode t, ending])
  return .con fileId 0 [listD rows.toList]

private def lineEnding : DataVal → Option String
  | .con _ 0 [] => some ""
  | .con _ 1 [] => some "\n"
  | .con _ 2 [] => some "\r\n"
  | _ => none

def write (v : DataVal) : Option ByteArray := do
  let .con _ 0 [lines] := v | none
  let mut text := ""
  for line in ← unlist lines do
    match line with
    | .con _ 0 [eol] => text := text ++ (← lineEnding eol)
    | .con _ 1 [t, eol] => text := text ++ clauseText (← decode t) ++ (← lineEnding eol)
    | _ => return ← none
  return text.toUTF8

/-! Multiline clauses and noncanonical spelling. The printer supplies a
dictionary of tokens from the stored term trees. Whitespace and exceptional
lexemes are recorded separately. We verify both the parse and the layout
after writing, including the exact spelling of quoted literals. -/
private def layoutId := "nl.layout.File"
private def tokenId := "nl.layout.Token"

private def tokens (text : String) : Except String (Array (String × String)) := do
  let b := text.toUTF8
  let mut cur : Cur := {}
  let mut out := #[]
  for _ in [:b.size + 1] do
    let start := cur.i
    cur ← (skipWs b cur).mapError Err.render
    let some gap := String.fromUTF8? (b.extract start cur.i) | throw "invalid whitespace"
    let some c := b[cur.i]? | return out.push (gap, "")
    let pos := cur.i
    if c == 34 || c == 39 then
      cur := (← (lexQuoted b (cur.step c) c "literal").mapError Err.render).2
    else if isAlnumB c then
      cur := (lexBare b cur).2
    else
      cur := cur.step c
    let some word := String.fromUTF8? (b.extract pos cur.i) | throw "invalid token boundary"
    out := out.push (gap,word)
  throw "invalid source extent"

private def dictionary (terms : Array Term) : Except String (Array String) := do
  let words ← tokens (String.join (terms.toList.map renderClause))
  return words.map Prod.snd

private def layout (bytes : ByteArray) : Except String ValueDecl := do
  let some text := String.fromUTF8? bytes | throw "expected UTF-8"
  let terms ← (parseSurface text).mapError Err.render
  let words ← dictionary terms
  let mut index : Std.HashMap String Nat := {}
  for word in words, i in [:words.size] do index := index.insert word i
  let items := (← tokens text).map fun (gap,t) =>
    match index[t]? with
    | some i => DataVal.con tokenId 0 [strD gap,natD i]
    | none => .con tokenId 1 [strD gap,strD t]
  return ⟨.adt layoutId [],.con layoutId 0 [SourceSeq.pack (terms.map encode),SourceSeq.pack items]⟩

private def writeLayout (v : ValueDecl) : Option ByteArray := do
  let .con _ 0 [ts,items] := v.val | none
  let terms ← (← unlist ts).mapM decode
  let words ← (dictionary terms.toArray).toOption
  let mut text := ""
  for item in ← unlist items do
    match item with
    | .con _ 0 [.lit (.str gap),.lit (.int i)] =>
      guard (i >= 0)
      text := text ++ gap ++ (← words[i.toNat]?)
    | .con _ 1 [.lit (.str gap),.lit (.str word)] => text := text ++ gap ++ word
    | _ => return ← none
  let bytes := text.toUTF8
  guard ((layout bytes).toOption == some v)
  return bytes

def sourceKey (digest : String) := "nl.source.file:" ++ digest

def format : NoemaShell.SourceFormat where
  name := "noema-lang"
  claims := fun path => path.endsWith ".nl" || path.endsWith ".noema"
  key := sourceKey
  types := types ++ [
    (tokenId,.type ⟨0,[⟨"Printed",[.str,.int]⟩,⟨"Spelling",[.str,.str]⟩]⟩),
    (layoutId,.type ⟨0,[⟨"File",[listTy termTy,listTy (.adt tokenId [])]⟩]⟩)]
  read := fun bytes => match read bytes with
    | .ok val => .ok ⟨.adt fileId [],val⟩
    | .error _ => layout bytes
  write := fun v => if v.ty == .adt layoutId [] then writeLayout v else write v.val

private def fixturePath := "examples/noema-lang/eidovra-slice/negative/dangling-id.nl"
private def receiptId := "nl.source.ExpectedDiagnostic"
private def receiptKey (sha checker : String) := "nl.source.diagnostic:" ++ sha ++ ":" ++ checker

/-- Replay the program against the same spec prerequisites as the command-line
regression. Supplying the missing requirement must make this program elaborate. -/
private def diagnostic (bytes : ByteArray) (checker : String) : Except String SemObject := do
  let digest := Hash.sha256HexBA bytes
  let some text := String.fromUTF8? bytes | throw "invalid Noema source encoding"
  let root := "eid.spec.root"
  let seed := Snapshot.ofList [(root, .defn ⟨0,.unit,.lit .unit⟩),
    (specNoteId "cmd:sprite.create", .note root "sprite.create")]
  let tok := "REQ-PXL-99999"
  let id := specNoteId tok
  let rule := "lang.dangling_id"
  let .error err := elabFile {store := some seed} text | throw "expected-failure fixture changed: program succeeded"
  unless err.msg == s!"{rule}: {tok} is not in the spec store ({id} does not exist)" do
    throw s!"expected-failure fixture changed: {err.render}"
  let supplied := Snapshot.ofList ((id, .note root tok) :: seed.entries)
  let _ ← (elabFile {store := some supplied} text).mapError fun e => s!"positive control failed: {e.render}"
  return .value ⟨.adt receiptId [], .con receiptId 0
    ([digest, checker, (Hash.snapshotId seed).hex, rule, tok, err.render].map strD)⟩

def negativeFixture (sources : List (String × String)) : NoemaShell.SourceElaborator :=
  let checker := Hash.sha256HexBA (String.intercalate "\n" (sources.map fun (p,h) => p ++ " " ++ h)).toUTF8
  {name := "nl-negative-fixture"
   claims := (· == fixturePath)
   inputs := sources.map fun (p,h) => (p, fun b => (String.fromUTF8? b).any fun s => Hash.sha256HexBA s.crlfToLf.toUTF8 == h)
   read := fun _ _ bytes => pure do
     let model ← format.read bytes
     let some rebuilt := format.write model | throw "Noema source writer failed"
     let evidence ← diagnostic rebuilt checker
     let digest := Hash.sha256HexBA rebuilt
     let ty := SemObject.type ⟨0,[⟨"Expected",List.replicate 6 .str⟩]⟩
     return {objects := format.types ++ [(sourceKey digest,.value model), (receiptId,ty), (receiptKey digest checker,evidence)],
             level := .meaning, reason := "Reconstructed fixture reproduced lang.dangling_id for REQ-PXL-99999"}
   writer := fun snap _ sha => do
     let receipt ← snap.get? (receiptKey sha checker)
     let result ← format.writer snap fixturePath sha
     return do
       let bytes ← result
       unless (← diagnostic bytes checker) == receipt do throw "stored diagnostic differs from replay"
       return bytes}

/-! Preserve a program as canonical Noema objects under the source digest.
Ingestion never installs a target's definitions in the host namespace. -/
private def programId := "nl.program.Checked"
def programKey (sha : String) := "nl.program:" ++ sha

def objectsOf (v : ValueDecl) : Except String (List (ObjId × SemObject)) := do
  let .con _ 0 [seq] := v.val | throw "invalid program"
  let some rows := unlist seq | throw "invalid object sequence"
  rows.mapM fun row => do
    let some term := decode row | throw "invalid canonical term"
    (decodeObject term).mapError Err.render

def checked (bytes : ByteArray) : Except String (ValueDecl × Nat) := do
  let some src := String.fromUTF8? bytes | throw "expected UTF-8"
  let lib := Noema.Stdlib.snapshot
  let p ← (elabFile {store := some lib} src).mapError Err.render
  let mut snap := lib
  let mut defs := []
  for (id,obj) in p.objs do
    if (snap.get? id).isSome then throw s!"duplicate or shadowed definition {id}"
    match obj with
    | .defn _ => defs := id :: defs
    | .type _ | .value _ | .note .. => pure ()
    | _ => throw s!"{id}: needs a project transaction"
    snap := ⟨snap.map.insert id obj⟩
  if defs.isEmpty then throw "no executable definition"
  for (id,obj) in p.objs do
    for dep in obj.deps do
      if (snap.get? dep).isNone then throw s!"{id}: missing dependency {dep}"
  if let (id,diag) :: _ := Check.checkEntries snap.toProgram p.objs.toList then
    throw s!"{id}: {reprStr diag}"
  let gates := requiredPropsOf snap defs
  unless gates.problems.isEmpty && gates.required.isEmpty do throw "requires project gate verification"
  unless (reachableHoles snap defs).isEmpty do throw "reachable hole or refusal"
  let rows := p.objs.map fun (id,obj) => encode (objectTerm id obj)
  let v : ValueDecl := ⟨.adt programId [],.con programId 0 [SourceSeq.pack rows]⟩
  unless (← objectsOf v) == p.objs.toList do throw "program changed during canonical reconstruction"
  return (v,defs.length)

private def replay (snap : Snapshot) (sha : String) : Except String (ByteArray × Analysis.Report) := do
  let some (.value model) := snap.get? (sourceKey sha) | throw "missing native syntax"
  let some bytes := format.write model | throw "invalid native syntax"
  unless Hash.sha256HexBA bytes == sha && (← format.read bytes) == model do
    throw "native source no longer matches the stored syntax"
  let report ← Analysis.analyse bytes
  unless snap.get? (Analysis.key sha) == some (report.value sha) do throw "native gate analysis changed"
  return (bytes,report)

/-- Ordered outputs of a successful program step, shared by ingestion and replay. -/
def programObjects (sha : String) (model v : ValueDecl) : List (ObjId × SemObject) :=
  format.types ++ [(sourceKey sha,.value model),
    (programId,.type ⟨0,[⟨"Program",[listTy termTy]⟩]⟩),(programKey sha,.value v)]

def program : NoemaShell.SourceElaborator where
  name := "noema-program"
  claims := format.claims
  read := fun _ _ bytes => pure do
    let model ← format.read bytes
    let sha := Hash.sha256HexBA bytes
    let .ok (v,n) := checked bytes | do
      let report ← Analysis.analyse bytes
      return {objects := format.types ++ Analysis.types ++
                [(sourceKey sha,.value model), (Analysis.key sha,report.value sha)],
              level := if report.complete then .meaning else .semantics, reason := report.reason}
    return {objects := programObjects sha model v,
            level := .meaning, reason := s!"{n} native definitions, kernel checked and recovered as identical Noema objects"}
  writer := fun snap path sha => do
    guard (format.claims path)
    if (snap.get? (Analysis.key sha)).isSome then return (replay snap sha).map Prod.fst
    let program ← snap.get? (programKey sha)
    return do
      let some result := format.writer snap path sha | throw "missing source of native program"
      let bytes ← result
      let (v,_) ← checked bytes
      unless program == .value v do throw "source and checked program disagree"
      return bytes

def plugin : NoemaShell.Plugin where
  name := "noema-lang-source"
  formats := [format]
  elaborators := [program]
  methods := fun _ => [("nl.program","Read the isolated checked objects of a native file by sha256.",fun sv p => pure do
    let some sha := NoemaShell.Repo.param? p "sha256" | NoemaShell.Repo.errOf Api.eParams "sha256 is required"
    let some (.value v) := (NoemaShell.Repo.headSnapshot sv).bind (·.get? (programKey sha))
      | NoemaShell.Repo.errOf Api.eNotFound "no checked program for that digest"
    let rows ← (objectsOf v).mapError fun e => (Api.eRejected,e,.null)
    return .arr (rows.map fun (id,o) => .arr [.str id,Api.encObject o])),
    ("nl.analysis","Replay a native file's unresolved dependencies, gates and emission refusals by sha256.",fun sv p => pure do
      let some sha := NoemaShell.Repo.param? p "sha256" | NoemaShell.Repo.errOf Api.eParams "sha256 is required"
      let some snap := NoemaShell.Repo.headSnapshot sv | NoemaShell.Repo.errOf Api.eNotFound "missing snapshot"
      unless (snap.get? (Analysis.key sha)).isSome do
        NoemaShell.Repo.errOf Api.eNotFound "no native gate analysis for that source"
      let (_,report) ← (replay snap sha).mapError fun msg => (Api.eRejected,msg,.null)
      return report.json)]

end NlSource
