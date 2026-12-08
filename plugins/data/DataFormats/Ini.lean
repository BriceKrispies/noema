import DataFormats.Value
/-!
# INI (WG-6552)

The configparser subset the corpus uses (`config/quarry.ini`), decoded to the value tree that Python's configparser
gives with interpolation off, option names kept as written (no lowercasing), and strict duplicate checks:

* full-line comments starting with `#` or `;` (after leading whitespace); blank lines;
* `[section]` headers (the line must end with `]`);
* `key = value` or `key : value` at column 0; the first `=` or `:` is the delimiter; key and value are stripped;
* indented continuation lines of an option (stripped, joined with line feeds; blank lines inside a value are kept and
  the value is right-stripped, as configparser does).

The value of every option is a string. A section is an object of its options; the root is an object of sections.

Refused by name: the DEFAULT section, an option before the first section, an indented header or option, a header not
ending in `]`, an option without a delimiter, an empty key, a continuation without an option, duplicate sections or
options, and a byte-order mark before the first line.
-/
namespace DataFormats.Ini

/-- The classification of one line. -/
inductive Line where
  | blank
  | comment
  | header (name : String)
  | option (key value : String)
  | cont (text : String)

/-- The entries of a file: a header, or an option with its value parts (the first part and each continuation). -/
inductive Entry where
  | header (name : String)
  | option (key : String) (parts : List String)

def isWsCh (c : Char) : Bool := c == ' ' || c == '\t' || c == '\r' || c == '\n' || c == '\x0b' || c == '\x0c'

def stripStr (s : String) : String :=
  let cs := s.toList.dropWhile isWsCh
  String.ofList ((cs.reverse.dropWhile isWsCh).reverse)

def rstripStr (s : String) : String :=
  String.ofList ((s.toList.reverse.dropWhile isWsCh).reverse)

/-- The first `=` or `:`, as the key before it and the value after it. -/
def splitOption (s : String) : Option (String × String) :=
  let rec go : Nat → List Char → Option (List Char × List Char)
    | 0, _ => none
    | _, [] => none
    | n + 1, c :: r => if c == '=' || c == ':' then some ([], r) else (go n r).map fun (k, v) => (c :: k, v)
  match go (s.toList.length + 1) s.toList with
  | some (k, v) => some (stripStr (String.ofList k), stripStr (String.ofList v))
  | none => none

/-- Classifies one raw line. -/
def classifyLine (raw : String) : Option Line :=
  let cs0 := raw.toList
  let cs := if cs0.getLast? == some '\r' then cs0.dropLast else cs0
  let ind := (cs.takeWhile fun c => c == ' ' || c == '\t').length
  let body := cs.drop ind
  let t := stripStr (String.ofList cs)
  if t.isEmpty then some Line.blank
  else if t.startsWith "#" || t.startsWith ";" then some Line.comment
  else if t.startsWith "[" then
    if ind > 0 || !(t.endsWith "]") then none
    else
      let name := String.ofList ((t.toList.drop 1).dropLast)
      if name.isEmpty then none else some (Line.header name)
  else if ind > 0 then some (Line.cont (stripStr (String.ofList body)))
  else
    match splitOption t with
    | some (k, v) => if k.isEmpty then none else some (Line.option k v)
    | none => none

/-- Folds the lines into entries. Blank lines inside an option's value are kept as empty parts (the final right-strip
removes trailing ones); comments do not end a value. -/
def gather : List Line → List Entry → Option (List Entry)
  | [], acc => some acc.reverse
  | l :: rest, acc =>
    match l, acc with
    | Line.blank, Entry.option k parts :: acc' => gather rest (Entry.option k (parts ++ [""]) :: acc')
    | Line.blank, _ => gather rest acc
    | Line.comment, _ => gather rest acc
    | Line.header name, _ => gather rest (Entry.header name :: acc)
    | Line.option k v, _ => gather rest (Entry.option k [v] :: acc)
    | Line.cont t, Entry.option k parts :: acc' => gather rest (Entry.option k (parts ++ [t]) :: acc')
    | Line.cont _, _ => none

/-- Sections and their options, in file order, with duplicate and placement checks. -/
def sections (es : List Entry) : Option (List (String × List (String × String))) := go [] none es
where
  go : List (String × List (String × String)) → Option String → List Entry → Option (List (String × List (String × String)))
    | acc, _, [] => some acc
    | acc, _, Entry.header name :: rest =>
      if name == "DEFAULT" then none
      else if acc.any (fun p => p.1 == name) then none
      else go (acc ++ [(name, [])]) (some name) rest
    | _, none, Entry.option _ _ :: _ => none
    | acc, some sec, Entry.option k parts :: rest =>
      let value := rstripStr (String.intercalate "\n" parts)
      let acc' := acc.map fun p =>
        if p.1 == sec then
          if p.2.any (fun q => q.1 == k) then (p.1, p.2) else (p.1, p.2 ++ [(k, value)])
        else p
      if acc.any (fun p => p.1 == sec && p.2.any (fun q => q.1 == k)) then none
      else go acc' (some sec) rest

/-- The lines of a text, each classified. A byte-order mark makes the first line a refusal. -/
def lineItems (text : String) : Option (List Line) :=
  (text.splitOn "\n").mapM classifyLine

/-- Decodes an INI text to its value, or refuses it. -/
def decode (text : String) : Except String Value :=
  if text.startsWith "﻿" then .error "a byte-order mark"
  else
    match lineItems text with
    | none => .error "a line outside the supported configparser subset"
    | some lines =>
      match gather lines [] with
      | none => .error "a continuation without an option"
      | some entries =>
        match sections entries with
        | none => .error "an option before a section, a duplicate section or option, or the DEFAULT section"
        | some secs =>
          .ok (Value.obj (secs.map fun (name, opts) =>
            (Key.str name, Value.obj (opts.map fun (k, v) => (Key.str k, Value.str v)))))

end DataFormats.Ini
