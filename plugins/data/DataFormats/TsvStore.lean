import Noema.Layer1.SourceSeq
import DataFormats.Value

/-! Noema's tab-separated fixtures and manifests. A tab separates cells,
including empty cells. Their values are UTF-8 strings. Each row owns its line
ending; the file owns its optional byte order mark. Schema interpretation is
left to the consumer of the table. -/
namespace DataFormats.TsvStore
open Noema Noema.Layer1

private def rowId := "tsv.Row"
private def endId := "tsv.End"
private def tableId := "tsv.Table"
private def tableTy : Ty := .adt tableId []

def types : List (ObjId × SemObject) :=
  [SourceSeq.object, (endId, .type ⟨0, [⟨"None", []⟩, ⟨"LF", []⟩, ⟨"CRLF", []⟩]⟩),
   (rowId, .type ⟨0, [⟨"Row", [SourceSeq.ty .str, .adt endId []]⟩]⟩),
   (tableId, .type ⟨0, [⟨"Table", [.bool, SourceSeq.ty (.adt rowId [])]⟩]⟩)]

private def bom := String.singleton (Char.ofNat 0xfeff)

def readDocument (bytes : ByteArray) : Except String (ValueDecl × Value) := do
  let some text := String.fromUTF8? bytes | throw "expected a UTF-8 table"
  let marked := text.startsWith bom
  let body := if marked then (text.drop 1).toString else text
  let parts := (body.splitOn "\n").toArray
  let mut rows := #[]
  let mut values := #[]
  for h : i in [:parts.size] do
    let raw := parts[i]
    let last := i + 1 == parts.size
    if last && raw.isEmpty then break
    let crlf := !last && raw.endsWith "\r"
    let line := if crlf then (raw.dropEnd 1).toString else raw
    if line.contains '\r' then throw s!"row {i+1}: unexpected carriage return inside a cell"
    let fields := line.splitOn "\t"
    let cells := fields.toArray.map strD
    values := values.push (Value.arr (fields.map Value.str))
    let ending := if last then 0 else if crlf then 2 else 1
    rows := rows.push (.con rowId 0 [SourceSeq.pack cells, .con endId ending []])
  return (⟨tableTy, .con tableId 0 [.lit (.bool marked), SourceSeq.pack rows]⟩, .arr values.toList)

def read (bytes : ByteArray) : Except String ValueDecl := Prod.fst <$> readDocument bytes

private def cell (v : DataVal) : Option String := do
  let .lit (.str s) := v | none
  guard (!s.contains '\t' && !s.contains '\r' && !s.contains '\n')
  return s

def write (v : ValueDecl) : Option ByteArray := do
  let .con _ 0 [.lit (.bool marked), tree] := v.val | none
  let rows := (← SourceSeq.unpack tree).toArray
  let mut output := if marked then bom else ""
  for h : i in [:rows.size] do
    let .con _ 0 [cells, .con _ eol []] := rows[i] | none
    let values ← (← SourceSeq.unpack cells).mapM cell
    guard (!values.isEmpty)
    let ending ← match eol with
      | 0 => if i + 1 == rows.size then some "" else none
      | 1 => some "\n"
      | 2 => some "\r\n"
      | _ => none
    output := output ++ "\t".intercalate values ++ ending
  return output.toUTF8

end DataFormats.TsvStore
