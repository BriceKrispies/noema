import DataFormats.Value
/-!
# YAML (WG-6552)

The block subset the corpus uses, decoded to the value tree that the pinned reference (PyYAML 6.0.3, SafeLoader)
gives:

* comment lines and trailing comments (` #` after a plain scalar); blank lines;
* `---` document markers: a stream is its documents; one document is its value, several are an array of their
  values, no document is null; text before the first marker is a document only when it has content;
* block mappings and block sequences by indentation: `key: value`, `key:` with a deeper block (or a sequence at the
  key's own indentation), `key:` with nothing under it (null), `- item` with a scalar, a mapping or a nested block;
* literal block scalars `|` and `|-`;
* anchors `&name` on scalars and blocks, aliases `*name` (a copy of the anchored value), and the merge key `<<` with an
  alias to a mapping: merged pairs come first, explicit keys replace their value in place (PyYAML order);
* plain scalars under YAML 1.1 resolvers for this subset: null (`~`, `null`, `Null`, `NULL`, empty), booleans (`true`,
  `false`, `yes`, `no`, `on`, `off` and their capitalisations), decimal integers (canonical text: `+7` is `7`). A
  mapping key resolves the same way (`on:` is the boolean key `true`), and the dump gives it its own segment;
* double-quoted (`\" \\ \n \t`) and single-quoted (`''`) scalars on one line, as strings.

Refused by name: flow collections, folded block scalars (`>`), keep and strip-all block scalars (`|+`), multi-line
quoted or plain scalars, floats, timestamps, octal, hex and underscore integers, duplicate explicit keys in one
mapping, unknown aliases, tabs in indentation, `...` document ends, and any other construct.

Print-back: every line of the stream is classified and keeps its raw text; the raw texts joined by newlines must equal
the input, so no line of the file goes unclassified.
-/
namespace DataFormats.Yaml

inductive Kind where
  | blank
  | comment
  | marker
  | content

/-- A line of the stream: its raw text (with any carriage return), the line without its carriage return, its
indentation, its text after the indentation (trailing spaces removed), and its kind. -/
structure Line where
  raw : String
  body : String
  indent : Nat
  text : String
  kind : Kind

def leadCount (cs : List Char) : Nat := (cs.takeWhile fun c => c == ' ').length

def rstripList (cs : List Char) : List Char := (cs.reverse.dropWhile fun c => c == ' ' || c == '\t').reverse

/-- Classifies one line (without its line feed). Tabs in indentation and `...` are refused. -/
def classifyLine (raw : String) : Option Line :=
  let cs0 := raw.toList
  let cs := if cs0.getLast? == some '\r' then cs0.dropLast else cs0
  let ind := leadCount cs
  if (cs.takeWhile fun c => c == ' ' || c == '\t').contains '\t' then none
  else
    let rest := cs.drop ind
    let txt := String.ofList (rstripList rest)
    if txt == "..." then none
    else
      let kind :=
        if rest.isEmpty then Kind.blank
        else if rest.head? == some '#' then Kind.comment
        else if ind == 0 && txt == "---" then Kind.marker
        else Kind.content
      some { raw := raw, body := String.ofList cs, indent := ind, text := txt, kind := kind }

/-- The scalar text with a trailing comment removed (a comment starts at a space or tab followed by `#`). -/
def stripComment (s : String) : String :=
  let rec go : Char → List Char → List Char
    | _, [] => []
    | prev, c :: rest => if c == '#' && (prev == ' ' || prev == '\t') then [] else c :: go c rest
  String.ofList (rstripList (go ' ' s.toList))

def dqDecode : List Char → Option (List Char)
  | [] => some []
  | '\\' :: 'n' :: r => (dqDecode r).map ('\n' :: ·)
  | '\\' :: 't' :: r => (dqDecode r).map ('\t' :: ·)
  | '\\' :: '"' :: r => (dqDecode r).map ('"' :: ·)
  | '\\' :: '\\' :: r => (dqDecode r).map ('\\' :: ·)
  | '\\' :: _ => none
  | '"' :: _ => none
  | c :: r => (dqDecode r).map (c :: ·)

def sqDecode : List Char → Option (List Char)
  | [] => some []
  | '\'' :: '\'' :: r => (sqDecode r).map ('\'' :: ·)
  | '\'' :: _ => none
  | c :: r => (sqDecode r).map (c :: ·)

/-- The value of a plain scalar under the YAML 1.1 resolvers of the subset. -/
def plainValue (s : String) : Option Value :=
  if s == "" || s == "~" || s == "null" || s == "Null" || s == "NULL" then some Value.null
  else if ["yes", "Yes", "YES", "true", "True", "TRUE", "on", "On", "ON"].contains s then some (Value.bool true)
  else if ["no", "No", "NO", "false", "False", "FALSE", "off", "Off", "OFF"].contains s then some (Value.bool false)
  else
    let (neg, digits) := match s.toList with
      | '-' :: r => (true, r)
      | '+' :: r => (false, r)
      | r => (false, r)
    if !digits.isEmpty && digits.all (fun c => '0' ≤ c && c ≤ '9') then
      if digits.length > 1 && digits.head? == some '0' then none
      else
        let body := String.ofList digits
        if neg && body != "0" then some (Value.num ("-" ++ body)) else some (Value.num body)
    else if s.toList.all (fun c => '0' ≤ c && c ≤ '9' || c == '-' || c == '+' || c == '.' || c == '_' || c == 'e' || c == 'E')
        && s.toList.any (fun c => '0' ≤ c && c ≤ '9') then
      -- numeric-looking text outside the integer rule above (floats, timestamps, underscores): refused
      none
    else if s.startsWith "0x" || s.startsWith "0o" || s.startsWith "0b" || s.startsWith "+0x" || s.startsWith "-0x" then
      none
    else some (Value.str s)

/-- A scalar as written after `key:` or `- `: quoted (on one line) or plain. -/
def scalarOf (s : String) : Option Value :=
  match s.toList with
  | '"' :: r =>
    match r.reverse with
    | '"' :: inner => (dqDecode inner.reverse).map fun xs => Value.str (String.ofList xs)
    | _ => none
  | '\'' :: r =>
    match r.reverse with
    | '\'' :: inner => (sqDecode inner.reverse).map fun xs => Value.str (String.ofList xs)
    | _ => none
  | _ => plainValue (stripComment s)

/-- Flow collections, folded scalars and the block-scalar forms outside the subset. -/
def refusedStart (after : String) : Bool :=
  after == "-" || after.startsWith "- " || after.startsWith "[" || after.startsWith "{"
    || after.startsWith ">" || after.startsWith "|+" || after.startsWith "|2" || after.startsWith "|1"

def isSeqStart (t : String) : Bool := t == "-" || t.startsWith "- "

/-- A key and the text after its colon: the colon is followed by a space or the end of the line. -/
def splitEntry (text : String) : Option (String × String) :=
  let rec go : Nat → List Char → Option (List Char × List Char)
    | 0, _ => none
    | _, [] => none
    | n + 1, ':' :: r =>
      match r with
      | [] => some ([], [])
      | ' ' :: r2 => some ([], r2)
      | _ => (go n r).map fun (k, v) => (':' :: k, v)
    | n + 1, c :: r => (go n r).map fun (k, v) => (c :: k, v)
  match go (text.toList.length + 1) text.toList with
  | some (k, v) =>
    let key := String.ofList k
    if key.isEmpty then none else some (key, String.ofList v)
  | none => none

/-- A mapping key: a quoted string, or a plain scalar as the resolvers give it. -/
def keyOf (t : String) : Option Key :=
  if t.startsWith "\"" || t.startsWith "'" then
    match scalarOf t with
    | some (Value.str s) => some (Key.str s)
    | _ => none
  else
    match plainValue t with
    | some Value.null => some Key.null
    | some (Value.bool b) => some (Key.bool b)
    | some (Value.num n) => some (Key.num n)
    | some (Value.str s) => some (Key.str s)
    | _ => none

/-- Anchors of the current document, most recent first. -/
abbrev Anchors := List (String × Value)

def findAnchor (as : Anchors) (name : String) : Option Value :=
  (as.find? fun p => p.1 == name).map (·.2)

/-- Inserts or replaces (the first position is kept). -/
def putPair (ps : List (Key × Value)) (k : Key) (v : Value) : List (Key × Value) :=
  if ps.any (fun p => p.1 == k) then ps.map fun p => if p.1 == k then (k, v) else p
  else ps ++ [(k, v)]

def isContent : Kind → Bool
  | Kind.content => true
  | _ => false

def isBlank : Kind → Bool
  | Kind.blank => true
  | _ => false

def dropTrivia : List Line → List Line
  | [] => []
  | l :: ls => if isContent l.kind then l :: ls else dropTrivia ls

/-- The lines of a literal block scalar: the lines more indented than the key, with blank lines between them. -/
def collectBlock (ind : Nat) : List Line → List Line × List Line
  | [] => ([], [])
  | l :: ls =>
    if isBlank l.kind || l.indent > ind then
      let (a, b) := collectBlock ind ls
      (l :: a, b)
    else ([], l :: ls)

/-- The value of a literal block scalar: its lines without their common indentation, clipped (one final line feed)
or stripped (none). A non-blank line less indented than the first is refused. -/
def blockValue (strip : Bool) (blk : List Line) : Option String :=
  match blk.find? fun l => !isBlank l.kind with
  | none => some ""
  | some first =>
    let bi := first.indent
    if blk.any (fun l => !isBlank l.kind && l.indent < bi) then none
    else
      let texts := blk.map fun l => if isBlank l.kind then "" else String.ofList (l.body.toList.drop bi)
      let trimmed := (texts.reverse.dropWhile (· == "")).reverse
      let joined := String.intercalate "\n" trimmed
      if trimmed.isEmpty then some ""
      else if strip then some joined
      else some (joined ++ "\n")

mutual
  /-- The node that starts at the first content line of `lines`: a sequence, a mapping, or a scalar. The value, the
  lines after it and the anchors. Fuel is one unit per nested node. -/
  def parseNode : Nat → List Line → Anchors → Option (Value × List Line × Anchors)
    | 0, _, _ => none
    | n + 1, lines, as =>
      match dropTrivia lines with
      | [] => some (Value.null, lines, as)
      | l :: rest =>
        if isSeqStart l.text then parseSeq n l.indent (l :: rest) as
        else match splitEntry l.text with
          | some _ => parseMap n l.indent (l :: rest) as
          | none =>
            if l.text.startsWith "&" || l.text.startsWith "*" then none
            else if refusedStart l.text || l.text.startsWith "|" then none
            else match scalarOf l.text with
              | some v => some (v, rest, as)
              | none => none

  /-- A block sequence at indentation `ind`. -/
  def parseSeq : Nat → Nat → List Line → Anchors → Option (Value × List Line × Anchors)
    | 0, _, _, _ => none
    | n + 1, ind, lines, as => seqLoop n ind lines [] as

  def seqLoop : Nat → Nat → List Line → List Value → Anchors → Option (Value × List Line × Anchors)
    | 0, _, _, _, _ => none
    | n + 1, ind, lines, acc, as =>
      match dropTrivia lines with
      | l :: rest =>
        if l.indent == ind && isSeqStart l.text then
          let afterDash := l.text.toList.drop 1
          let spaces := leadCount afterDash
          let itemText := String.ofList (afterDash.drop spaces)
          if itemText.isEmpty then
            match dropTrivia rest with
            | m :: _ =>
              if m.indent > ind then
                match parseNode n rest as with
                | some (v, rem, as') => seqLoop n ind rem (v :: acc) as'
                | none => none
              else seqLoop n ind rest (Value.null :: acc) as
            | [] => seqLoop n ind rest (Value.null :: acc) as
          else
            -- the item starts on the dash line: its first line is the text at its own column
            let synth : Line := { raw := l.raw, body := itemText, indent := ind + 1 + spaces, text := itemText,
                                  kind := Kind.content }
            match parseNode n (synth :: rest) as with
            | some (v, rem, as') => seqLoop n ind rem (v :: acc) as'
            | none => none
        else some (Value.arr acc.reverse, lines, as)
      | [] => some (Value.arr acc.reverse, lines, as)

  /-- A block mapping at indentation `ind`: merged pairs first, then the explicit pairs. -/
  def parseMap : Nat → Nat → List Line → Anchors → Option (Value × List Line × Anchors)
    | 0, _, _, _ => none
    | n + 1, ind, lines, as =>
      match mapLoop n ind lines [] [] as with
      | none => none
      | some (merges, explicit, rem, as') =>
        let merged := merges.foldl (fun acc p => putPair acc p.1 p.2) []
        let all := explicit.foldl (fun acc p => putPair acc p.1 p.2) merged
        some (Value.obj all, rem, as')

  def mapLoop : Nat → Nat → List Line → List (Key × Value) → List (Key × Value) → Anchors
      → Option (List (Key × Value) × List (Key × Value) × List Line × Anchors)
    | 0, _, _, _, _, _ => none
    | n + 1, ind, lines, merges, explicit, as =>
      match dropTrivia lines with
      | [] => some (merges, explicit, lines, as)
      | l :: rest =>
        if l.indent < ind then some (merges, explicit, lines, as)
        else if l.indent > ind || isSeqStart l.text then none
        else match splitEntry l.text with
          | none => none
          | some (keyText, valText) =>
            match keyOf keyText with
            | none => none
            | some key =>
              match entryValue n ind valText rest as with
              | none => none
              | some (v, rem, as') =>
                if key == Key.str "<<" then
                  match v with
                  | Value.obj ps => mapLoop n ind rem (merges ++ ps) explicit as'
                  | _ => none
                else if explicit.any (fun p => p.1 == key) then none
                else mapLoop n ind rem merges (explicit ++ [(key, v)]) as'

  /-- The value of a mapping entry at indentation `ind`, from the text after its colon and the lines after its key
  line. An anchor on the entry binds the value it gives. -/
  def entryValue : Nat → Nat → String → List Line → Anchors → Option (Value × List Line × Anchors)
    | 0, _, _, _, _ => none
    | n + 1, ind, valText, rest, as =>
      let (anchor, after) :=
        if valText.startsWith "&" then
          let cs := valText.toList.drop 1
          let nm := String.ofList (cs.takeWhile fun c => c != ' ')
          (some nm, String.ofList ((cs.dropWhile fun c => c != ' ').dropWhile fun c => c == ' '))
        else (none, valText)
      let bind := fun (v : Value) (as2 : Anchors) =>
        match anchor with
        | some nm => (nm, v) :: as2
        | none => as2
      if after == "|" || after == "|-" then
        let (blk, rem) := collectBlock ind rest
        match blockValue (after == "|-") blk with
        | some s => some (Value.str s, rem, bind (Value.str s) as)
        | none => none
      else if after.startsWith "*" then
        match findAnchor as (String.ofList (after.toList.drop 1)) with
        | some v => some (v, rest, bind v as)
        | none => none
      else if after.isEmpty then
        match dropTrivia rest with
        | m :: _ =>
          if m.indent > ind then
            match parseNode n rest as with
            | some (v, rem, as2) => some (v, rem, bind v as2)
            | none => none
          else if m.indent == ind && isSeqStart m.text then
            match parseSeq n ind (dropTrivia rest) as with
            | some (v, rem, as2) => some (v, rem, bind v as2)
            | none => none
          else some (Value.null, rest, bind Value.null as)
        | [] => some (Value.null, rest, bind Value.null as)
      else if refusedStart after then none
      else
        match scalarOf after with
        | some v => some (v, rest, bind v as)
        | none => none
end

/-- The lines of a text, each classified. -/
def lineItems (text : String) : Option (List Line) :=
  (text.splitOn "\n").mapM classifyLine

/-- The documents of a stream: the segments between markers. The text before the first marker is a document only
when it has content; each segment after a marker is one (an empty one is null). -/
def documents (lines : List Line) : List (List Line) :=
  let rec split : List Line → List Line → List (List Line) → List (List Line)
    | [], cur, acc => acc ++ [cur]
    | l :: rest, cur, acc =>
      match l.kind with
      | Kind.marker => split rest [] (acc ++ [cur])
      | _ => split rest (cur ++ [l]) acc
  match split lines [] [] with
  | [] => []
  | first :: others =>
    let hasContent := first.any fun l => isContent l.kind
    (if hasContent then [first] else []) ++ others

def parseDoc (lines : List Line) : Option Value :=
  -- fuel: each line takes at most a few nested calls (node, map or sequence, entry, value), so four per line bounds them
  match parseNode (4 * lines.length + 8) lines [] with
  | some (v, rem, _) => if (dropTrivia rem).isEmpty then some v else none
  | none => none

/-- The value of a stream: no document is null; one is its value; several are an array of their values. -/
def streamValue (docs : List (List Line)) : Option Value :=
  match docs.mapM parseDoc with
  | none => none
  | some [] => some Value.null
  | some [v] => some v
  | some vs => some (Value.arr vs)

/-- Decodes a YAML stream to its value, or refuses it. -/
def decode (text : String) : Except String Value :=
  match lineItems text with
  | none => .error "a line outside the supported YAML subset"
  | some lines =>
    if String.intercalate "\n" (lines.map (·.raw)) != text then .error "print-back differs from the input"
    else
      match streamValue (documents lines) with
      | some v => .ok v
      | none => .error "a construct outside the supported YAML subset (or a refused scalar, duplicate key or alias)"

end DataFormats.Yaml
