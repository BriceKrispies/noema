import Noema.Lang.Print
import NoemaShell.Plugin
import Noema.Layer1.SourceSeq
import Noema.Layer1.Model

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

def plugin : NoemaShell.Plugin where
  name := "noema-lang-source"
  formats := [format]

end NlSource
