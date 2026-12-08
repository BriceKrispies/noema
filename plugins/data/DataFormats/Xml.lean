import DataFormats.Value
/-!
# XML subset for MSBuild files (WG-6552)

The subset the corpus's project files (`.csproj`, `.props`) use, decoded to the element model of Python's
ElementTree (the pinned reference): an element is an object with `tag`, `attrib` (in document order), `text` (the
character data before its first child, or null), `children`, and `tail` (the character data after it, up to the next
sibling, or null). Comments and processing instructions (including the XML declaration) are not part of the value,
as ElementTree drops them.

Lexing keeps every byte as a token with its raw text, so the print-back is the concatenation of the raw texts, which
must equal the input. Parsing reads tags, attributes and character data, decoding the predefined entities and
character references, and normalising line ends (CRLF and CR to LF in text; in attributes, also tab and line feed to
space).

Refused by name: CDATA sections, DOCTYPE declarations, unknown named entities, namespaces (a `{` in a name would be
ElementTree's expanded form; a prefixed name is refused too), unclosed or mismatched tags, duplicate attributes, and
any content outside an element other than comments, processing instructions and white space.
-/
namespace DataFormats.Xml

inductive Tok where
  | text (raw : String)
  | comment (raw : String)
  | pi (raw : String)
  | open (raw : String) (name : String) (attrs : List (String × String)) (selfClose : Bool)
  | close (raw : String) (name : String)

def tokRaw : Tok → String
  | .text r => r
  | .comment r => r
  | .pi r => r
  | .open r _ _ _ => r
  | .close r _ => r

def isNameStart (c : Char) : Bool := c.isAlpha || c == '_'

def isNameChar (c : Char) : Bool := c.isAlphanum || c == '_' || c == '-' || c == '.'

def isWsX (c : Char) : Bool := c == ' ' || c == '\t' || c == '\r' || c == '\n'

/-- Decodes character data: line ends normalised; in attributes, tab and line feed become spaces; the predefined
entities and character references are decoded. -/
def decodeCharsN : Nat → Bool → List Char → Option (List Char)
  | 0, _, cs => if cs.isEmpty then some [] else none
  | n + 1, isAttr, cs => match cs with
  | [] => some []
  | '\r' :: '\n' :: r => (decodeCharsN n isAttr r).map ((if isAttr then ' ' else '\n') :: ·)
  | '\r' :: r => (decodeCharsN n isAttr r).map ((if isAttr then ' ' else '\n') :: ·)
  | '\n' :: r => (decodeCharsN n isAttr r).map ((if isAttr then ' ' else '\n') :: ·)
  | '\t' :: r => (decodeCharsN n isAttr r).map ((if isAttr then ' ' else '\t') :: ·)
  | '&' :: r =>
    let (ref, rest) := r.span fun c => c != ';'
    match rest with
    | ';' :: after =>
      let chOpt : Option Char :=
        match ref with
        | ['a', 'm', 'p'] => some '&'
        | ['l', 't'] => some '<'
        | ['g', 't'] => some '>'
        | ['q', 'u', 'o', 't'] => some '"'
        | ['a', 'p', 'o', 's'] => some '\''
        | '#' :: 'x' :: hs =>
          if hs.isEmpty then none
          else
            (hs.foldlM (fun acc c =>
              if '0' ≤ c && c ≤ '9' then some (acc * 16 + (c.toNat - '0'.toNat))
              else if 'a' ≤ c && c ≤ 'f' then some (acc * 16 + (c.toNat - 'a'.toNat + 10))
              else if 'A' ≤ c && c ≤ 'F' then some (acc * 16 + (c.toNat - 'A'.toNat + 10))
              else none) 0).bind fun v =>
              if (0xD800 ≤ v && v ≤ 0xDFFF) || 0x10FFFF < v then none else some (Char.ofNat v)
        | '#' :: ds =>
          if ds.isEmpty || !ds.all (fun c => '0' ≤ c && c ≤ '9') then none
          else
            let v := ds.foldl (fun acc c => acc * 10 + (c.toNat - '0'.toNat)) 0
            if (0xD800 ≤ v && v ≤ 0xDFFF) || 0x10FFFF < v then none else some (Char.ofNat v)
        | _ => none
      match chOpt with
      | some ch => (decodeCharsN n isAttr after).map (ch :: ·)
      | none => none
    | _ => none
  | '<' :: _ => none
  | c :: r => (decodeCharsN n isAttr r).map (c :: ·)

/-- Decodes character data (fuel: one unit per character). -/
def decodeChars (isAttr : Bool) (cs : List Char) : Option (List Char) :=
  decodeCharsN (cs.length + 1) isAttr cs

/-- Lexes a tag or a comment or a text run starting at `<` or at text. Fuel is one unit per token. -/
def lexAt : Nat → List Char → Option (List Tok)
  | 0, [] => some []
  | 0, _ => none
  | _ + 1, [] => some []
  | n + 1, '<' :: '!' :: '-' :: '-' :: rest =>
    let (body, after) := spanEnd ['-', '-', '>'] rest
    match after with
    | some r => (lexAt n r).map fun ts => Tok.comment (String.ofList ('<' :: '!' :: '-' :: '-' :: body ++ ['-', '-', '>'])) :: ts
    | none => none
  | n + 1, '<' :: '?' :: rest =>
    let (body, after) := spanEnd ['?', '>'] rest
    match after with
    | some r => (lexAt n r).map fun ts => Tok.pi (String.ofList ('<' :: '?' :: body ++ ['?', '>'])) :: ts
    | none => none
  | n + 1, '<' :: '/' :: rest =>
    let (nm, r1) := rest.span isNameChar
    let r2 := r1.dropWhile isWsX
    match r2 with
    | '>' :: r3 =>
      let startsName := match nm with
        | c :: _ => isNameStart c
        | [] => false
      if !startsName then none
      else
        let ws := r1.take (r1.length - r2.length)
        (lexAt n r3).map fun ts => Tok.close (String.ofList (['<', '/'] ++ nm ++ ws ++ ['>'])) (String.ofList nm) :: ts
    | _ => none
  | n + 1, '<' :: rest =>
    match lexTag rest with
    | none => none
    | some (tok, after) => (lexAt n after).map (tok :: ·)
  | n + 1, cs =>
    let (txt, after) := cs.span fun c => c != '<'
    (lexAt n after).map (Tok.text (String.ofList txt) :: ·)
where
  /-- The characters up to and including the end marker, and the rest after it. -/
  spanEnd : List Char → List Char → List Char × Option (List Char)
    | _, [] => ([], none)
    | m, c :: r =>
      if (c :: r).take m.length == m then ([], some ((c :: r).drop m.length))
      else
        let (b, a) := spanEnd m r
        (c :: b, a)
  /-- A start tag after `<`: its name, attributes and the closing `>` or `/>`. -/
  lexTag (cs : List Char) : Option (Tok × List Char) :=
    match cs with
    | [] => none
    | c :: _ =>
      if !isNameStart c then none
      else
        let (nm, r) := cs.span isNameChar
        match attrsGo (cs.length + 1) r [] with
        | none => none
        | some (attrs, selfClose, after) =>
          let consumed := cs.length - after.length
          let raw := '<' :: cs.take consumed
          some (Tok.open (String.ofList raw) (String.ofList nm) attrs selfClose, after)
  attrsGo : Nat → List Char → List (String × String) → Option (List (String × String) × Bool × List Char)
    | 0, _, _ => none
    | n + 1, cs, acc =>
      let r := cs.dropWhile isWsX
      match r with
      | '/' :: '>' :: after => some (acc, true, after)
      | '>' :: after => some (acc, false, after)
      | c :: _ =>
        if !isNameStart c then none
        else
          let (an, r1) := r.span isNameChar
          let r2 := r1.dropWhile isWsX
          match r2 with
          | '=' :: r3 =>
            let r4 := r3.dropWhile isWsX
            match r4 with
            | q :: r5 =>
              if q != '"' && q != '\'' then none
              else
                let (v, r6) := r5.span fun c => c != q && c != '<'
                match r6 with
                | q2 :: r7 =>
                  if q2 != q then none
                  else
                    match decodeChars true v with
                    | none => none
                    | some dv =>
                      let name := String.ofList an
                      if acc.any (fun p => p.1 == name) then none
                      else attrsGo n r7 (acc ++ [(name, String.ofList dv)])
                | [] => none
            | [] => none
          | _ => none
      | [] => none

/-- An element of the value model, before its tail is assigned. -/
structure Elem where
  tag : String
  attrs : List (String × String)
  text : Option String
  children : List Elem
  tail : Option String

/-- The content of an element: text runs and child elements, in order. -/
inductive Item where
  | txt (s : String)
  | elem (e : Elem)

def mergeTxt : List Item → List Item
  | Item.txt a :: rest =>
    match mergeTxt rest with
    | Item.txt b :: more => Item.txt (a ++ b) :: more
    | other => Item.txt a :: other
  | x :: rest => x :: mergeTxt rest
  | [] => []

/-- The children with their tails, from a list of items. -/
def childrenWithTails : List Item → List Elem
  | [] => []
  | Item.elem e :: Item.txt s :: rest => { e with tail := some s } :: childrenWithTails rest
  | Item.elem e :: rest => { e with tail := none } :: childrenWithTails rest
  | Item.txt _ :: rest => childrenWithTails rest

/-- The tokens of the element content up to its closing tag: the items, and the closing token and the rest. -/
def parseContent : Nat → List Tok → Option (List Item × String × List Tok)
  | 0, _ => none
  | _ + 1, [] => none
  | n + 1, t :: ts =>
    match t with
    | Tok.close _ name => some ([], name, t :: ts)
    | Tok.text raw =>
      match decodeChars false raw.toList with
      | none => none
      | some dv =>
        (parseContent n ts).map fun (items, nm, rest) => (mergeTxt (Item.txt (String.ofList dv) :: items), nm, rest)
    | Tok.comment _ => parseContent n ts
    | Tok.pi _ => parseContent n ts
    | Tok.open _ name attrs selfClose =>
      if selfClose then
        (parseContent n ts).map fun (items, nm, rest) => (mergeTxt (Item.elem { tag := name, attrs := attrs, text := none, children := [], tail := none } :: items), nm, rest)
      else
        match parseContent n ts with
        | none => none
        | some (inner, closeName, rest) =>
          if closeName != name then none
          else
            let (lead, kids) := match inner with
              | Item.txt s :: more => (some s, more)
              | _ => (none, inner)
            let e : Elem := { tag := name, attrs := attrs, text := lead, children := childrenWithTails kids, tail := none }
            match rest with
            | Tok.close _ _ :: _ => (parseContent n rest.tail).map fun (items, nm, r2) =>
              (mergeTxt (Item.elem e :: items), nm, r2)
            | _ => none

/-- An element given its opening token, then the rest after its closing tag. -/
def parseElement (n : Nat) (ts : List Tok) : Option (Elem × List Tok) :=
  match ts with
  | Tok.open _ name attrs selfClose :: rest =>
    if selfClose then some ({ tag := name, attrs := attrs, text := none, children := [], tail := none }, rest)
    else
      match parseContent n rest with
      | none => none
      | some (inner, closeName, after) =>
        if closeName != name then none
        else
          match after with
          | Tok.close _ _ :: r2 =>
            let (lead, kids) := match inner with
              | Item.txt s :: more => (some s, more)
              | _ => (none, inner)
            some ({ tag := name, attrs := attrs, text := lead, children := childrenWithTails kids, tail := none }, r2)
          | _ => none
  | _ => none

/-- Prolog and epilog tokens are trivia: comments, processing instructions and white space outside the root. -/
def isTrivia : Tok → Bool
  | Tok.comment _ => true
  | Tok.pi _ => true
  | Tok.text r => r.toList.all isWsX
  | _ => false

/-- The document: the root element, with trivia only before and after it. -/
def document (ts : List Tok) : Option Elem :=
  match parseElement (ts.length + 1) (ts.dropWhile isTrivia) with
  | some (e, after) => if after.all isTrivia then some e else none
  | none => none

/-- No namespace prefix and no expanded name anywhere in the element (depth fuel bounds the recursion). -/
def plainNamesAt : Nat → Elem → Bool
  | 0, _ => false
  | n + 1, e =>
    !(e.tag.contains '{' || e.tag.contains ':')
      && e.attrs.all (fun p => !(p.1.contains '{' || p.1.contains ':'))
      && e.children.all (plainNamesAt n)

/-- ElementTree's element model as a value (depth fuel bounds the recursion; a deeper tree is refused). -/
def elemValueAt : Nat → Elem → Option Value
  | 0, _ => none
  | n + 1, e =>
    match e.children.mapM (elemValueAt n) with
    | none => none
    | some kids =>
      some (Value.obj [
        (Key.str "tag", Value.str e.tag),
        (Key.str "attrib", Value.obj (e.attrs.map fun (k, v) => (Key.str k, Value.str v))),
        (Key.str "text", match e.text with | some s => Value.str s | none => Value.null),
        (Key.str "children", Value.arr kids),
        (Key.str "tail", match e.tail with | some s => Value.str s | none => Value.null)
      ])

/-- Decodes an XML document of the subset to its ElementTree-model value, or refuses it. -/
def decode (text : String) : Except String Value :=
  match lexAt (text.toList.length + 1) text.toList with
  | none => .error "a construct outside the XML subset (CDATA, DOCTYPE, unknown entity, or malformed markup)"
  | some toks =>
    if String.join (toks.map tokRaw) != text then .error "print-back differs from the input"
    else
      match document toks with
      | none => .error "not a single well-formed element of the subset"
      | some e =>
        if !plainNamesAt 512 e then .error "a namespace prefix or an expanded name"
        else
          match elemValueAt 512 e with
          | some v => .ok v
          | none => .error "nesting deeper than the subset allows"



end DataFormats.Xml
