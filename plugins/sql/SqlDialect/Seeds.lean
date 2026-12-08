import SqlDialect.Dump
import SqlDialect.Schema
/-!
# The corpus seed files, decoded to the rows the loader inserts (WG-6552)

`corpus/tools/seed.py` reads the seed files in their own encodings and inserts them: `members-latin1.csv` (Latin-1),
`members-utf16.csv` (UTF-16LE with a byte order mark), `tools.csv` (UTF-8 with a byte order mark), and the UTF-8
`settings.csv` and `audit_events.csv`. This module is the decoding of those files: the bytes to text by their
encoding, the CSV records (Python's `csv` rules for these files: `,` separator, `"` quoting with `""`, line breaks
inside quotes), and the values each column takes (an `INTEGER` column holds the canonical decimal, a `TEXT` column
the hex of its UTF-8 bytes; an empty `tools.widget` is NULL, as the loader writes it).

What the loader computes rather than reads (the reservations' fees, the fee ledger, the cancellation trigger's rows
and the seed's asset event) is not decoded here; the checker reports those tables as computed.
-/
namespace SqlDialect.Seeds
open SqlDialect.Dump SqlDialect.Schema

/-- Latin-1: every byte is the code point of the same value. -/
def decodeLatin1 (bs : List UInt8) : String :=
  String.ofList (bs.map fun b => Char.ofNat b.toNat)

/-- UTF-8 without its byte order mark (EF BB BF, dropped when present). -/
def decodeUtf8Bom (bs : List UInt8) : Option String :=
  let body := match bs with
    | 0xEF :: 0xBB :: 0xBF :: r => r
    | _ => bs
  String.fromUTF8? (ByteArray.mk body.toArray)

/-- UTF-16 code units combined into scalar values (surrogate pairs); none for an unpaired surrogate. -/
def combineUnits : List Nat → Option (List Char)
  | [] => some []
  | u :: rest =>
    if 0xD800 ≤ u && u ≤ 0xDBFF then
      match rest with
      | l :: rest' =>
        if 0xDC00 ≤ l && l ≤ 0xDFFF then
          (combineUnits rest').map fun cs => Char.ofNat (0x10000 + (u - 0xD800) * 1024 + (l - 0xDC00)) :: cs
        else none
      | [] => none
    else if 0xDC00 ≤ u && u ≤ 0xDFFF then none
    else (combineUnits rest).map fun cs => Char.ofNat u :: cs

/-- The little-endian code units of the bytes (none for an odd count). -/
def leUnits : List UInt8 → Option (List Nat)
  | [] => some []
  | [_] => none
  | a :: b :: rest => (leUnits rest).map fun us => (a.toNat + b.toNat * 256) :: us

/-- UTF-16LE after its byte order mark (FF FE, required). -/
def decodeUtf16LEBom (bs : List UInt8) : Option String :=
  match bs with
  | 0xFF :: 0xFE :: body => (leUnits body).bind combineUnits |>.map String.ofList
  | _ => none

/-- The CSV records of a text, as Python's `csv` reads these files: `,` separates fields, a field that starts with
`"` is quoted (`""` inside quotes is one quote, a line break inside quotes is kept), `` outside quotes is dropped.
The input is consumed one character per step; the step count is the length of the text plus one (fuel), so the
recursion is structural. -/
def csvRows (text : String) : List (List String) :=
  let cs := text.toList
  csvGo (cs.length + 1) false [] [] [] cs
where
  finishRow (fld : List Char) (row : List String) : List String :=
    (String.ofList fld.reverse :: row).reverse
  csvEnd (fld : List Char) (row : List String) (rows : List (List String)) : List (List String) :=
    if fld.isEmpty && row.isEmpty then rows.reverse else (finishRow fld row :: rows).reverse
  csvGo : Nat → Bool → List Char → List String → List (List String) → List Char → List (List String)
    | 0, _, fld, row, rows, _ => csvEnd fld row rows
    | _ + 1, _, fld, row, rows, [] => csvEnd fld row rows
    | n + 1, true, fld, row, rows, '"' :: '"' :: cs => csvGo n true ('"' :: fld) row rows cs
    | n + 1, true, fld, row, rows, '"' :: cs => csvGo n false fld row rows cs
    | n + 1, true, fld, row, rows, c :: cs => csvGo n true (c :: fld) row rows cs
    | n + 1, false, fld, row, rows, '"' :: cs =>
      if fld.isEmpty then csvGo n true fld row rows cs else csvGo n false ('"' :: fld) row rows cs
    | n + 1, false, fld, row, rows, ',' :: cs => csvGo n false [] (String.ofList fld.reverse :: row) rows cs
    | n + 1, false, fld, row, rows, '
' :: cs => csvGo n false [] [] (finishRow fld row :: rows) cs
    | n + 1, false, fld, row, rows, '' :: cs => csvGo n false fld row rows cs
    | n + 1, false, fld, row, rows, c :: cs => csvGo n false (c :: fld) row rows cs

/-- The hex of bytes, upper case, as the oracle writes it. -/
def hexOf (bs : List UInt8) : String :=
  let digits := "0123456789ABCDEF".toList
  String.ofList <| bs.flatMap fun b =>
    [digits.getD (b.toNat / 16) '0', digits.getD (b.toNat % 16) '0']

/-- The value a seed field takes in a column of the given declared type. An `INTEGER` column holds the canonical
decimal of the field; a `TEXT` column the hex of the field's UTF-8 bytes; the empty `tools.widget` is NULL. -/
def fieldValue (table col ty field : String) : Option Value :=
  if ty == "INTEGER" then (field.toInt?).map fun n => Value.int (toString n)
  else if table == "tools" && col == "widget" && field.isEmpty then some Value.null
  else some (Value.text (hexOf field.toUTF8.toList))

/-- The row a CSV record gives for a table: one value per column of the table, looked up by the column's name in the
file's header (a file's extra columns, such as `photo`, are not table columns and are not read). -/
def rowFor (cols : List Col) (table : String) (header fields : List String) : Option (List Value) :=
  cols.mapM fun c => do
    let i ← header.findIdx? (· == c.name)
    let f ← fields[i]?
    fieldValue table c.name c.ty f

/-- The rows of a CSV file (a header, then records) as table rows: none when a record does not fit the table. -/
def csvTableRows (cols : List Col) (table text : String) : Option (List (List Value)) :=
  match csvRows text with
  | header :: records => records.mapM (rowFor cols table header)
  | [] => some []

/-- The seeded rows of a table in the dump, in dump order. -/
def dumpRows (ls : List Line) (table : String) : List (List Value) :=
  ls.filterMap fun
    | .seeded t vs => if t == table then some vs else none
    | _ => none

/-- The order a table's rows are dumped in: by the first column when it is an integer key (the rowid), else as the
loader inserted them. -/
def sortByKey (intKey : Bool) (rows : List (List Value)) : List (List Value) :=
  if !intKey then rows
  else
    let key : List Value → Int := fun
      | v :: _ => (v.int?).getD 0
      | [] => 0
    (rows.toArray.qsort fun a b => key a < key b).toList

/-- Whether the dump's rows of a table begin with exactly the rows the seed files give, and how many rows the dump
holds beyond them (the rows the loader computes or the trigger writes). -/
def compareTable (ls : List Line) (table : String) (intKey : Bool) (fromSeed : List (List Value)) :
    Bool × Nat :=
  let got := sortByKey intKey (dumpRows ls table)
  let want := sortByKey intKey fromSeed
  (got.take want.length == want, got.length - want.length)

end SqlDialect.Seeds
