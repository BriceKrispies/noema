/-!
# The SQL oracle dump, decoded (WG-6552)

`plugins/sql/oracle/oracle.sh` writes what the pinned sqlite3 CLI makes of a corpus SQL file: one record per line,
fields separated by `|`. A value is `-` (NULL), `i<decimal>` (integer), `r<text>` (real, as sqlite printed it),
`t<hex>` (text: the hex of its UTF-8 bytes) or `b<hex>` (blob). This module is the codec: `parse` and `print`
are exact inverses on every well-formed dump (`print (parse s) = s`), so no byte of the oracle is lost.

Records: `S` (a `sqlite_schema` row), `C` (a `pragma_table_info` row), `F` (`pragma_foreign_key_list`), `I`
(`pragma_index_list`), `X` (`pragma_index_info`), `R` (one seeded row, its table named in plain text), and `ERROR`
(the engine refused the file; the message is the oracle's answer).
-/
namespace SqlDialect.Dump

/-- One field of a record, as the dump writes it. Text and blobs keep their hex, so the bytes are exact. -/
inductive Value where
  | null
  | int (lit : String)
  | real (lit : String)
  | text (hex : String)
  | blob (hex : String)
  deriving BEq, Repr, Inhabited

/-- One line of a dump. -/
inductive Line where
  /-- `S`, `C`, `F`, `I` or `X`: a tag and its fields. -/
  | record (tag : String) (fields : List Value)
  /-- `R`: a seeded row of the named table. -/
  | seeded (table : String) (values : List Value)
  /-- `ERROR`: the engine refused the file; the message is the text after `ERROR `. -/
  | refused (message : String)
  deriving BEq, Repr

def hexDigit (c : Char) : Bool := c.isDigit || ('A' ≤ c && c ≤ 'F')

def isHex (s : String) : Bool := s.length % 2 == 0 && s.all hexDigit

def hexVal (c : Char) : Nat :=
  if c.isDigit then c.toNat - '0'.toNat else c.toNat - 'A'.toNat + 10

/-- The bytes of an upper-case hex string (none when a character is not hex or the length is odd). -/
def hexBytes : List Char → Option (List UInt8)
  | [] => some []
  | [_] => none
  | a :: b :: rest =>
    if hexDigit a && hexDigit b then
      (hexBytes rest).map fun bs => (hexVal a * 16 + hexVal b).toUInt8 :: bs
    else none

/-- The UTF-8 text of a hex string, when the hex is well formed and the bytes are UTF-8. -/
def hexText (h : String) : Option String :=
  (hexBytes h.toList).bind fun bs => String.fromUTF8? (ByteArray.mk bs.toArray)

def Value.encode : Value → String
  | .null => "-"
  | .int s => "i" ++ s
  | .real s => "r" ++ s
  | .text h => "t" ++ h
  | .blob h => "b" ++ h

def Value.decode (s : String) : Option Value :=
  if s == "-" then some .null
  else match s.toList with
    | 'i' :: r => if (String.ofList r).toInt?.isSome then some (.int (String.ofList r)) else none
    | 'r' :: r => if r.isEmpty then none else some (.real (String.ofList r))
    | 't' :: r => if isHex (String.ofList r) then some (.text (String.ofList r)) else none
    | 'b' :: r => if isHex (String.ofList r) then some (.blob (String.ofList r)) else none
    | _ => none

/-- The text a value holds (NULL and non-text values give none). -/
def Value.text? : Value → Option String
  | .text h => hexText h
  | _ => none

/-- The integer a value holds (non-integer values give none). -/
def Value.int? : Value → Option Int
  | .int s => s.toInt?
  | _ => none

def Line.encode : Line → String
  | .record tag fs => "|".intercalate (tag :: fs.map Value.encode)
  | .seeded t vs => "|".intercalate ("R" :: t :: vs.map Value.encode)
  | .refused m => "ERROR " ++ m

def decodeValues : List String → Option (List Value)
  | [] => some []
  | s :: ss => (Value.decode s).bind fun v => (decodeValues ss).map (v :: ·)

def Line.decode (s : String) : Option Line :=
  if s.startsWith "ERROR " then some (.refused (s.drop 6).toString)
  else match s.splitOn "|" with
    | "R" :: t :: vs => (decodeValues vs).map (.seeded t)
    | tag :: vs =>
      if ["S", "C", "F", "I", "X"].contains tag && !vs.isEmpty then
        (decodeValues vs).map (.record tag)
      else none
    | [] => none

/-- The whole dump: one line per record, each ended by a line break. -/
def print (ls : List Line) : String :=
  ls.foldl (fun acc l => acc ++ l.encode ++ "\n") ""

/-- Parses a dump. A dump is a list of lines each ended by `\n`; anything else is `none`. -/
def parse (s : String) : Option (List Line) :=
  if !s.isEmpty && !s.endsWith "\n" then none
  else
    let ls := (s.splitOn "\n").dropLast
    ls.mapM Line.decode

end SqlDialect.Dump
