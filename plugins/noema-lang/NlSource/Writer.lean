import Noema.Lang.Print
import NoemaShell.Plugin
import Noema.Layer1.SourceSeq
import Noema.Layer1.Model
import Noema.Graph.Hash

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

def sourceKey (digest : String) := "nl.source.file:" ++ digest

def format : NoemaShell.SourceFormat where
  name := "noema-lang"
  claims := (·.endsWith ".nl")
  key := sourceKey
  types := types
  read := fun bytes => return ⟨.adt fileId [], ← read bytes⟩
  write := fun v => write v.val

private def fixturePath := "examples/noema-lang/eidovra-slice/negative/dangling-id.nl"
private def fixtureDigest := "f7bed6ffd07467617b336e8a1b9964934290848a27fc631d2328591347c8397f"
private def receiptId := "nl.source.ExpectedDiagnostic"
private def receiptKey (sha checker : String) := "nl.source.diagnostic:" ++ sha ++ ":" ++ checker

/-- Replay the program against the same spec prerequisites as the command-line
regression. Supplying the missing requirement must make this program elaborate. -/
private def diagnostic (bytes : ByteArray) (checker : String) : Except String SemObject := do
  unless Hash.sha256HexBA bytes == fixtureDigest do throw "expected-failure fixture changed"
  let some text := String.fromUTF8? bytes | throw "invalid Noema source encoding"
  let root := "eid.spec.root"
  let seed := Snapshot.ofList [(root, .defn ⟨0,.unit,.lit .unit⟩),
    (specNoteId "cmd:sprite.create", .note root "sprite.create")]
  let tok := "REQ-ASE-99999"
  let id := specNoteId tok
  let rule := "lang.dangling_id"
  let .error err := elabFile {store := some seed} text | throw "expected the missing requirement to be rejected"
  unless err.msg == s!"{rule}: {tok} is not in the spec store ({id} does not exist)" do throw err.render
  let supplied := Snapshot.ofList ((id, .note root tok) :: seed.entries)
  let _ ← (elabFile {store := some supplied} text).mapError fun e => s!"positive control failed: {e.render}"
  return .value ⟨.adt receiptId [], .con receiptId 0
    ([fixtureDigest, checker, (Hash.snapshotId seed).hex, rule, tok, err.render].map strD)⟩

def negativeFixture (sources : List (String × String)) : NoemaShell.SourceElaborator :=
  let checker := Hash.sha256HexBA (String.intercalate "\n" (sources.map fun (p,h) => p ++ " " ++ h)).toUTF8
  {name := "nl-negative-fixture"
   claims := (· == fixturePath)
   inputs := sources.map fun (p,h) => (p, fun b => (String.fromUTF8? b).any fun s => Hash.sha256HexBA s.crlfToLf.toUTF8 == h)
   read := fun _ _ bytes => pure do
     let model ← format.read bytes
     let some rebuilt := format.write model | throw "Noema source writer failed"
     let evidence ← diagnostic rebuilt checker
     let ty := SemObject.type ⟨0,[⟨"Expected",List.replicate 6 .str⟩]⟩
     return {objects := types ++ [(sourceKey fixtureDigest,.value model), (receiptId,ty), (receiptKey fixtureDigest checker,evidence)],
             level := .meaning, reason := "Reconstructed fixture reproduced lang.dangling_id for REQ-ASE-99999"}
   writer := fun snap _ sha => do
     let receipt ← snap.get? (receiptKey sha checker)
     let result ← format.writer snap fixturePath sha
     return do
       let bytes ← result
       unless (← diagnostic bytes checker) == receipt do throw "stored diagnostic differs from replay"
       return bytes}

def plugin : NoemaShell.Plugin where
  name := "noema-lang-source"
  formats := [format]

end NlSource
